/// Gestão de lotes em disco — recebe, processa e armazena resultados.
///
/// O LoteStore gerencia lotes como pastas no filesystem:
/// ```
/// data/lotes/
///   ultimo_id.txt
///   <id>/
///     lote.json
///     folha_01/ (crua.jpg, alinhada.png, alta.png, leitura.png, gabarito.pdf)
///     leituras/ (versionamento)
/// ```
///
/// A fonte de verdade é o `lote.json` em disco. O banco SQLite é espelho.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:banco/banco.dart';

import '../arquivos/pdf_generator.dart';
import '../leitura/cnn_classificador.dart';
import '../leitura/contrato.dart';
import '../leitura/folha.dart';
import '../leitura/omr_engine.dart';

class LoteStore {
  final String raiz;
  final Banco? banco;
  final CnnClassificador? cnn;

  LoteStore(this.raiz, {this.banco, this.cnn}) {
    Directory(raiz).createSync(recursive: true);
  }

  // ── Criação ─────────────────────────────────────────────────────────────

  /// Cria um lote a partir de bytes (JPEG direto ou ZIP com imagens).
  Future<Map<String, dynamic>> criarLote(
    Uint8List corpo, {
    DateTime? inicioEnvio,
  }) async {
    final fotos = _fotosDoCorpo(corpo);
    if (fotos.isEmpty) {
      throw const FormatException('Nenhuma imagem encontrada no envio.');
    }

    final id = _proximoId();
    final pasta = Directory('$raiz/$id');
    pasta.createSync(recursive: true);

    for (var i = 0; i < fotos.length; i++) {
      final dir = Directory('${pasta.path}/folha_${_pad(i + 1)}');
      dir.createSync();
      File('${dir.path}/crua.jpg').writeAsBytesSync(fotos[i]);
    }

    final agora = inicioEnvio ?? DateTime.now();
    final lote = {
      'id': id,
      'criadoEm': agora.toIso8601String(),
      'total': fotos.length,
      'folhas': <Map<String, dynamic>>[],
    };
    _salvarJson(id, lote);

    banco?.salvarLote(
      id: id,
      criadoEm: agora.toIso8601String(),
      total: fotos.length,
    );

    unawaited(_lerFolhas(id, fotos.length));

    return {'id': id, 'folhas': fotos.length};
  }

  // ── Leitura ─────────────────────────────────────────────────────────────

  /// Retoma lotes que ficaram pendentes (servidor reiniciado durante leitura).
  void retomarPendentes() {
    final dir = Directory(raiz);
    if (!dir.existsSync()) return;
    for (final sub in dir.listSync().whereType<Directory>()) {
      final id = int.tryParse(sub.uri.pathSegments.last);
      if (id == null) continue;
      final json = _lerJson(id);
      if (json == null) continue;
      final folhas = (json['folhas'] as List?) ?? [];
      final total = json['total'] as int? ?? 0;
      if (folhas.length < total || json['relendo'] == true) {
        unawaited(_lerFolhas(id, total));
      }
    }
  }

  // ── Consultas ───────────────────────────────────────────────────────────

  List<Map<String, dynamic>> listarLotes({bool todos = false}) {
    final dir = Directory(raiz);
    if (!dir.existsSync()) return [];
    final ids = <int>[];
    for (final sub in dir.listSync().whereType<Directory>()) {
      final id = int.tryParse(sub.uri.pathSegments.last);
      if (id != null) ids.add(id);
    }
    ids.sort((a, b) => b.compareTo(a));
    return [
      for (final id in ids)
        if (_lerJson(id) case final json?) _resumo(id, json),
    ];
  }

  Map<String, dynamic> paginaDeLotes({
    required int pagina,
    required int porPagina,
    required String ordem,
    required String busca,
  }) {
    var todos = listarLotes(todos: true);
    if (busca.isNotEmpty) {
      final q = busca.toLowerCase();
      todos = todos
          .where((l) =>
              '${l['id']}'.contains(q) ||
              (l['nome'] as String? ?? '').toLowerCase().contains(q))
          .toList();
    }

    final total = todos.length;
    final pp = porPagina.clamp(1, 100);
    final totalPaginas = (total / pp).ceil();
    final p = pagina.clamp(1, totalPaginas == 0 ? 1 : totalPaginas);
    final inicio = (p - 1) * pp;
    final lotes = todos.skip(inicio).take(pp).toList();

    return {
      'lotes': lotes,
      'pagina': p,
      'porPagina': pp,
      'total': total,
      'totalPaginas': totalPaginas,
    };
  }

  Map<String, dynamic>? lerLote(int id) => _lerJson(id);

  // ── Mutações ────────────────────────────────────────────────────────────

  Map<String, dynamic>? renomearLote(int id, String nome) {
    final json = _lerJson(id);
    if (json == null) return null;
    json['nome'] = nome.trim().isEmpty ? 'Lote $id' : nome.trim();
    _salvarJson(id, json);
    banco?.renomearLote(id, json['nome'] as String);
    return _resumo(id, json);
  }

  bool apagarLote(int id) {
    final pasta = Directory('$raiz/$id');
    if (!pasta.existsSync()) return false;
    pasta.deleteSync(recursive: true);
    banco?.apagarLote(id);
    return true;
  }

  Map<String, dynamic>? apagarFolha(int loteId, int numero) {
    final json = _lerJson(loteId);
    if (json == null) return null;
    final folhas = (json['folhas'] as List).cast<Map<String, dynamic>>();
    folhas.removeWhere((f) => f['numero'] == numero);
    json['total'] = (json['total'] as int) - 1;
    _salvarJson(loteId, json);

    final dir = Directory('$raiz/$loteId/folha_${_pad(numero)}');
    if (dir.existsSync()) dir.deleteSync(recursive: true);

    banco?.apagarFolha(loteId, numero);
    return _resumo(loteId, json);
  }

  // ── Reprocessamento ─────────────────────────────────────────────────────

  List<Map<String, dynamic>> reprocessarTodos() {
    final resultados = <Map<String, dynamic>>[];
    final dir = Directory(raiz);
    if (!dir.existsSync()) return resultados;
    for (final sub in dir.listSync().whereType<Directory>()) {
      final id = int.tryParse(sub.uri.pathSegments.last);
      if (id == null) continue;
      final r = reprocessarLote(id);
      if (r != null) resultados.add(r);
    }
    return resultados;
  }

  Map<String, dynamic>? reprocessarLote(int id) {
    final json = _lerJson(id);
    if (json == null) return null;
    if (json['relendo'] == true) {
      throw StateError('Lote $id já está sendo relido.');
    }

    _guardarLeituraAnterior(id, json);

    json['relendo'] = true;
    json['folhas'] = <Map<String, dynamic>>[];
    _salvarJson(id, json);

    final total = json['total'] as int? ?? 0;
    unawaited(_lerFolhas(id, total));

    return _resumo(id, json);
  }

  // ── Decisão humana ──────────────────────────────────────────────────────

  Map<String, dynamic>? decidirQuestao(
      int loteId, int folha, int questao, String resposta) {
    final json = _lerJson(loteId);
    if (json == null) return null;
    final folhas = (json['folhas'] as List).cast<Map<String, dynamic>>();
    final f = folhas.where((f) => f['numero'] == folha).firstOrNull;
    if (f == null) return null;
    final questoes =
        ((f['questoes'] as List?) ?? []).cast<Map<String, dynamic>>();
    final q = questoes.where((q) => q['numero'] == questao).firstOrNull;
    if (q == null) return null;

    q['decisaoHumana'] = resposta;
    _salvarJson(loteId, json);
    return q;
  }

  // ── Leituras anteriores ─────────────────────────────────────────────────

  List<Map<String, dynamic>> leiturasAnteriores(int id) {
    final dir = Directory('$raiz/$id/leituras');
    if (!dir.existsSync()) return [];
    final resultado = <Map<String, dynamic>>[];
    for (final sub in dir.listSync().whereType<Directory>()) {
      final n = int.tryParse(sub.uri.pathSegments.last);
      if (n == null) continue;
      final info = File('${sub.path}/info.json');
      if (info.existsSync()) {
        resultado.add(jsonDecode(info.readAsStringSync()) as Map<String, dynamic>);
      }
    }
    resultado.sort((a, b) => (b['numero'] as int).compareTo(a['numero'] as int));
    return resultado;
  }

  Map<String, dynamic>? leituraAnterior(int id, int numero) {
    final f = File('$raiz/$id/leituras/$numero/lote.json');
    if (!f.existsSync()) return null;
    return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
  }

  File? arquivoDaLeituraAnterior(
      int id, int leitura, int folha, String arquivo) {
    final f = File('$raiz/$id/leituras/$leitura/folha_${_pad(folha)}/$arquivo');
    return f.existsSync() ? f : null;
  }

  // ── PDF ─────────────────────────────────────────────────────────────────

  Future<Uint8List?> pdfDoLote(int id) async {
    final json = _lerJson(id);
    if (json == null) return null;
    final folhas = (json['folhas'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final lidas = folhas.where((f) => f['ok'] == true).toList();
    if (lidas.isEmpty) return null;

    final gabaritos = <List<QuestionInfo>>[];
    final materias = <List<Map<String, dynamic>>>[];
    for (final f in lidas) {
      final questoes = (f['questoes'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      gabaritos.add([
        for (var i = 0; i < questoes.length; i++)
          QuestionInfo(
            number: questoes[i]['numero'] as int,
            column: 0,
            row: 0,
            bounds: (0, 0, 0, 0),
            alternatives: [
              for (final e in (questoes[i]['alternativas'] as Map? ?? {}).entries)
                CellInfo(
                  position: 'ABCDEFGHIJ'.indexOf(e.key as String),
                  label: e.key as String,
                  center: (0, 0),
                  radius: 0,
                  fillPercent: (e.value as num).toDouble(),
                  state: questoes[i]['resposta'] == e.key ? 1 : 0,
                ),
            ],
            status: questoes[i]['status'] as String? ?? '',
            answer: questoes[i]['resposta'] as String? ?? '',
          ),
      ]);
      materias.add(
        ((f['materias'] as List?) ?? []).cast<Map<String, dynamic>>(),
      );
    }

    return gerarPdfLote(gabaritos, materias: materias);
  }

  // ── Arquivos ────────────────────────────────────────────────────────────

  File? arquivo(int loteId, int folha, String nome) {
    final ext = switch (nome) {
      'crua' => 'crua.jpg',
      'alinhada' => 'alinhada.png',
      'alta' => 'alta.png',
      'leitura' => 'leitura.png',
      'gabarito' => 'gabarito.pdf',
      _ => null,
    };
    if (ext == null) return null;
    final f = File('$raiz/$loteId/folha_${_pad(folha)}/$ext');
    return f.existsSync() ? f : null;
  }

  // ── Internos ────────────────────────────────────────────────────────────

  int _proximoId() {
    final f = File('$raiz/ultimo_id.txt');
    final atual = f.existsSync() ? int.tryParse(f.readAsStringSync().trim()) ?? 0 : 0;
    final proximo = atual + 1;
    f.writeAsStringSync('$proximo');
    return proximo;
  }

  Map<String, dynamic>? _lerJson(int id) {
    final f = File('$raiz/$id/lote.json');
    if (!f.existsSync()) return null;
    return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
  }

  void _salvarJson(int id, Map<String, dynamic> json) {
    final f = File('$raiz/$id/lote.json');
    final tmp = File('${f.path}.tmp');
    tmp.writeAsStringSync(jsonEncode(json));
    tmp.renameSync(f.path);
  }

  List<Uint8List> _fotosDoCorpo(Uint8List corpo) {
    if (corpo.length >= 2 && corpo[0] == 0x50 && corpo[1] == 0x4B) {
      return _extrairZip(corpo);
    }
    return [corpo];
  }

  List<Uint8List> _extrairZip(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final fotos = <Uint8List>[];
    final arquivos = archive.files.where((f) => !f.isDirectory).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    for (final file in arquivos) {
      final nome = file.name.toLowerCase();
      if (nome.startsWith('__macosx') || nome.startsWith('.')) continue;
      if (!nome.endsWith('.jpg') &&
          !nome.endsWith('.jpeg') &&
          !nome.endsWith('.png')) {
        continue;
      }
      final content = file.content;
      if (content.isNotEmpty) {
        fotos.add(Uint8List.fromList(content));
      }
    }
    return fotos;
  }

  void _guardarLeituraAnterior(int id, Map<String, dynamic> json) {
    final leiturasDir = Directory('$raiz/$id/leituras');
    leiturasDir.createSync(recursive: true);
    final existentes = leiturasDir
        .listSync()
        .whereType<Directory>()
        .map((d) => int.tryParse(d.uri.pathSegments.last) ?? 0);
    final numero = existentes.isEmpty ? 1 : existentes.reduce((a, b) => a > b ? a : b) + 1;

    final dest = Directory('${leiturasDir.path}/$numero');
    dest.createSync();
    File('${dest.path}/lote.json').writeAsStringSync(jsonEncode(json));
    File('${dest.path}/info.json').writeAsStringSync(jsonEncode({
      'numero': numero,
      'data': DateTime.now().toIso8601String(),
    }));
  }

  Future<void> _lerFolhas(int id, int total) async {
    for (var i = 1; i <= total; i++) {
      final crua = File('$raiz/$id/folha_${_pad(i)}/crua.jpg');
      if (!crua.existsSync()) continue;

      final resultado = await processarFoto(crua.readAsBytesSync(), cnn: cnn);
      final dir = Directory('$raiz/$id/folha_${_pad(i)}');

      if (resultado.alinhada != null) {
        File('${dir.path}/alinhada.png').writeAsBytesSync(resultado.alinhada!);
      }
      if (resultado.alta != null) {
        File('${dir.path}/alta.png').writeAsBytesSync(resultado.alta!);
      }
      if (resultado.leitura != null) {
        File('${dir.path}/leitura.png').writeAsBytesSync(resultado.leitura!);
      }
      if (resultado.pdf != null) {
        File('${dir.path}/gabarito.pdf').writeAsBytesSync(resultado.pdf!);
      }

      final folha = <String, dynamic>{
        'numero': i,
        'ok': resultado.ok,
        if (!resultado.ok) 'motivo': resultado.motivo,
        if (resultado.ok)
          'questoes': [for (final q in resultado.questoes) questaoJson(q)],
        if (resultado.materias.isNotEmpty) 'materias': resultado.materias,
        'atualizadoEm': DateTime.now().toIso8601String(),
      };

      // Atualiza lote.json incrementalmente.
      final json = _lerJson(id);
      if (json == null) return;
      final folhas = (json['folhas'] as List).cast<Map<String, dynamic>>();
      folhas.removeWhere((f) => f['numero'] == i);
      folhas.add(folha);
      folhas.sort((a, b) => (a['numero'] as int).compareTo(b['numero'] as int));
      _salvarJson(id, json);

      // Espelha no banco.
      banco?.salvarFolha(id, folha);
    }

    // Remove flag de releitura.
    final json = _lerJson(id);
    if (json == null) return;
    json.remove('relendo');
    _salvarJson(id, json);
  }

  Map<String, dynamic> _resumo(int id, Map<String, dynamic> json) {
    final folhas = (json['folhas'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final total = json['total'] as int? ?? 0;
    final ok = folhas.where((f) => f['ok'] == true).length;
    final erros = folhas.where((f) => f['ok'] == false).length;
    return {
      'id': id,
      'nome': json['nome'] ?? 'Lote $id',
      'criadoEm': json['criadoEm'],
      'total': total,
      'lidas': folhas.length,
      'ok': ok,
      'erros': erros,
      'processando': folhas.length < total || json['relendo'] == true,
    };
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');
}
