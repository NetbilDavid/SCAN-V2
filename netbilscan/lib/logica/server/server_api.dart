// Cliente HTTP para a API SCAN-V2.
//
// Endpoints:
//   GET  /saude       → health check
//   GET  /lotes       → listar lotes
//   POST /lotes       → enviar lote (ZIP ou JPEG)
//   PATCH /lotes/:id  → renomear
//   DELETE /lotes/:id → apagar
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
        criadoEm: json['criadoEm'] as String,
        total: json['total'] as int? ?? 0,
        lidas: json['lidas'] as int? ?? 0,
        ok: json['ok'] as int? ?? 0,
        erros: json['erros'] as int? ?? 0,
        processando: json['processando'] as bool? ?? false,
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
