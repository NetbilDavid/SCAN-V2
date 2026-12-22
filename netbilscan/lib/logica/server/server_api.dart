// Cliente HTTP para a API SCAN-V2.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

// ── Exceção ──────────────────────────────────────────────────────────────────

class ServidorException implements Exception {
  final String mensagem;
  const ServidorException(this.mensagem);
  @override
  String toString() => mensagem;
}

// ── Modelos ──────────────────────────────────────────────────────────────────

class LoteResumo {
  final int id;
  final String nome;
  final String criadoEm;
  final int total;
  final int lidas;
  final int ok;
  final int erros;
  final bool processando;

  LoteResumo({
    required this.id,
    required this.nome,
    required this.criadoEm,
    required this.total,
    required this.lidas,
    required this.ok,
    required this.erros,
    required this.processando,
  });

  factory LoteResumo.fromJson(Map<String, dynamic> json) => LoteResumo(
        id: json['id'] as int,
        nome: (json['nome'] as String?) ?? 'Lote ${json['id']}',
        criadoEm: (json['criadoEm'] as String?) ?? '',
        total: json['total'] as int? ?? 0,
        lidas: json['lidas'] as int? ?? 0,
        ok: json['ok'] as int? ?? 0,
        erros: json['erros'] as int? ?? 0,
        processando: json['processando'] as bool? ?? false,
      );
}

class QuestaoInfo {
  final int numero;
  final String? resposta;
  final String? decisaoHumana;
  final String status;
  final Map<String, double> alternativas;

  QuestaoInfo({
    required this.numero,
    this.resposta,
    this.decisaoHumana,
    required this.status,
    required this.alternativas,
  });

  String get respostaFinal => decisaoHumana ?? resposta ?? '';

  factory QuestaoInfo.fromJson(Map<String, dynamic> json) => QuestaoInfo(
        numero: json['numero'] as int,
        resposta: json['resposta'] as String?,
        decisaoHumana: json['decisaoHumana'] as String?,
        status: (json['status'] as String?) ?? '',
        alternativas: (json['alternativas'] as Map<String, dynamic>?)
                ?.map((k, v) => MapEntry(k, (v as num).toDouble())) ??
            {},
      );
}

class FolhaInfo {
  final int numero;
  final bool ok;
  final String? motivo;
  final List<QuestaoInfo> questoes;
  final List<String> materias;
  final String? atualizadoEm;

  FolhaInfo({
    required this.numero,
    required this.ok,
    this.motivo,
    required this.questoes,
    required this.materias,
    this.atualizadoEm,
  });

  factory FolhaInfo.fromJson(Map<String, dynamic> json) => FolhaInfo(
        numero: json['numero'] as int,
        ok: json['ok'] as bool? ?? false,
        motivo: json['motivo'] as String?,
        questoes: (json['questoes'] as List?)
                ?.map((q) =>
                    QuestaoInfo.fromJson(q as Map<String, dynamic>))
                .toList() ??
            [],
        materias: (json['materias'] as List?)
                ?.map((m) => m as String)
                .toList() ??
            [],
        atualizadoEm: json['atualizadoEm'] as String?,
      );
}

class LoteDetalhe {
  final int id;
  final String nome;
  final String criadoEm;
  final int total;
  final bool processando;
  final List<FolhaInfo> folhas;

  LoteDetalhe({
    required this.id,
    required this.nome,
    required this.criadoEm,
    required this.total,
    required this.processando,
    required this.folhas,
  });

  int get lidas => folhas.where((f) => f.atualizadoEm != null).length;
  int get ok => folhas.where((f) => f.ok).length;
  int get erros => lidas - ok;

  factory LoteDetalhe.fromJson(Map<String, dynamic> json) => LoteDetalhe(
        id: json['id'] as int,
        nome: (json['nome'] as String?) ?? 'Lote ${json['id']}',
        criadoEm: (json['criadoEm'] as String?) ?? '',
        total: json['total'] as int? ?? 0,
        processando: json['processando'] as bool? ?? false,
        folhas: (json['folhas'] as List?)
                ?.map((f) => FolhaInfo.fromJson(f as Map<String, dynamic>))
                .toList() ??
            [],
      );
}

// ── API ──────────────────────────────────────────────────────────────────────

class ServerApi extends ChangeNotifier {
  static const _enderecoDefault = 'http://192.168.15.42:3101';
  static const _timeout = Duration(seconds: 10);
  static const _envioTimeout = Duration(minutes: 5);

  String _endereco = _enderecoDefault;
  String get endereco => _endereco;

  bool _online = false;
  bool get online => _online;

  // ── Persistência ─────────────────────────────────────────────────────────

  Future<void> carregar() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/servidor.txt');
      if (f.existsSync()) {
        final valor = f.readAsStringSync().trim();
        if (valor.isNotEmpty) _endereco = valor;
      }
    } catch (_) {}
    await verificar();
  }

  Future<void> setEndereco(String valor) async {
    _endereco = valor.trim();
    try {
      final dir = await getApplicationSupportDirectory();
      File('${dir.path}/servidor.txt').writeAsStringSync(_endereco);
    } catch (_) {}
    await verificar();
    notifyListeners();
  }

  // ── Health check ─────────────────────────────────────────────────────────

  Future<bool> verificar() async {
    try {
      final res = await http
          .get(Uri.parse('$_endereco/saude'))
          .timeout(_timeout);
      _online = res.statusCode == 200;
    } catch (_) {
      _online = false;
    }
    notifyListeners();
    return _online;
  }

  // ── Lotes ────────────────────────────────────────────────────────────────

  Future<List<LoteResumo>> listarLotes() async {
    final res = await _get('/lotes?todos=1');
    final lista = (jsonDecode(utf8.decode(res.bodyBytes)) as List)
        .cast<Map<String, dynamic>>();
    return [for (final j in lista) LoteResumo.fromJson(j)];
  }

  Future<Map<String, dynamic>> enviarLote(Uint8List bytes,
      {String contentType = 'application/zip'}) async {
    final req = http.Request('POST', Uri.parse('$_endereco/lotes'))
      ..headers['content-type'] = contentType
      ..bodyBytes = bytes;
    final streamed = await req.send().timeout(_envioTimeout);
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode != 200) {
      throw ServidorException(
          'Erro ao enviar lote: ${res.statusCode} ${res.body}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  Future<LoteResumo?> renomear(int id, String nome) async {
    final res = await _request('PATCH', '/lotes/$id',
        body: jsonEncode({'nome': nome}),
        headers: {'content-type': 'application/json; charset=utf-8'});
    if (res.statusCode == 404) return null;
    return LoteResumo.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  Future<bool> apagar(int id) async {
    final res = await _request('DELETE', '/lotes/$id');
    return res.statusCode == 200;
  }

  // ── Lote detalhe ────────────────────────────────────────────────────────

  Future<LoteDetalhe> buscarLote(int id) async {
    final res = await _get('/lotes/$id');
    return LoteDetalhe.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  Future<LoteDetalhe> reprocessar(int id) async {
    final res = await _request('POST', '/lotes/$id/reprocessar');
    if (res.statusCode >= 400) {
      throw ServidorException('Erro ao reprocessar: ${res.statusCode}');
    }
    return LoteDetalhe.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  Future<bool> apagarFolha(int loteId, int numero) async {
    final res =
        await _request('DELETE', '/lotes/$loteId/folhas/$numero');
    return res.statusCode == 200;
  }

  // ── Decisão humana ──────────────────────────────────────────────────────

  Future<QuestaoInfo> decisaoHumana(
      int loteId, int folhaNum, int questaoNum, String resposta) async {
    final res = await _request(
      'POST',
      '/lotes/$loteId/folhas/$folhaNum/questoes/$questaoNum/decisao',
      body: jsonEncode({'resposta': resposta}),
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    if (res.statusCode >= 400) {
      throw ServidorException('Erro ao salvar decisão: ${res.statusCode}');
    }
    return QuestaoInfo.fromJson(
        jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
  }

  // ── URLs para imagens/PDF ───────────────────────────────────────────────

  String urlImagem(int loteId, int folhaNum, String arquivo,
      {int? largura}) {
    final base = '$_endereco/lotes/$loteId/folhas/$folhaNum/$arquivo';
    if (largura != null) return '$base?largura=$largura';
    return base;
  }

  String urlPdf(int loteId) => '$_endereco/lotes/$loteId/pdf';

  // ── HTTP helpers ─────────────────────────────────────────────────────────

  Future<http.Response> _get(String path) async {
    try {
      final res =
          await http.get(Uri.parse('$_endereco$path')).timeout(_timeout);
      if (res.statusCode >= 400) {
        throw ServidorException('Erro ${res.statusCode}');
      }
      return res;
    } on SocketException {
      _online = false;
      notifyListeners();
      throw const ServidorException('Sem conexão com o servidor.');
    } on TimeoutException {
      throw const ServidorException('Servidor não respondeu a tempo.');
    }
  }

  Future<http.Response> _request(String method, String path,
      {String? body, Map<String, String>? headers}) async {
    try {
      final req = http.Request(method, Uri.parse('$_endereco$path'));
      if (headers != null) req.headers.addAll(headers);
      if (body != null) req.body = body;
      final streamed = await req.send().timeout(_timeout);
      return await http.Response.fromStream(streamed);
    } on SocketException {
      _online = false;
      notifyListeners();
      throw const ServidorException('Sem conexão com o servidor.');
    } on TimeoutException {
      throw const ServidorException('Servidor não respondeu a tempo.');
    }
  }
}
