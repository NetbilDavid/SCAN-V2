/// Rotas HTTP do servidor SCAN-V2.
///
/// Endpoints:
/// ```
///   GET    /saude                                       Health check
///   POST   /lotes                                       Criar lote (JPEG ou ZIP)
///   GET    /lotes                                       Listar/paginar lotes
///   GET    /lotes/:id                                   Detalhe do lote
///   PATCH  /lotes/:id                                   Renomear lote
///   DELETE /lotes/:id                                   Apagar lote
///   DELETE /lotes/:id/folhas/:n                         Apagar folha
///   POST   /reprocessar-todos                           Relê todos os lotes
///   POST   /lotes/:id/reprocessar                       Relê um lote
///   POST   /lotes/:id/folhas/:n/questoes/:q/decisao     Decisão humana
///   GET    /lotes/:id/leituras                          Histórico de leituras
///   GET    /lotes/:id/leituras/:n                       Leitura anterior
///   GET    /lotes/:id/leituras/:n/folhas/:f/:arq        Arquivo de leitura anterior
///   GET    /lotes/:id/pdf                               PDF consolidado
///   GET    /lotes/:id/folhas/:n/:arquivo                Arquivo da folha
/// ```
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../arquivos/miniatura.dart';
import '../lotes/lotes.dart';

const _tipos = {
  'crua': 'image/jpeg',
  'alinhada': 'image/png',
  'alta': 'image/png',
  'leitura': 'image/png',
  'gabarito': 'application/pdf',
};

/// Cria o handler HTTP com todas as rotas da API.
Handler criarRotas(LoteStore store) {
  final app = Router()

    // ── Health check ──────────────────────────────────────────────────────
    ..get('/saude', (Request _) => Response.ok('ok'))

    // ── Lotes CRUD ────────────────────────────────────────────────────────
    ..post('/lotes', (Request req) async {
      final inicioEnvio = DateTime.now();
      try {
        final resumo =
            await store.criarLote(await _corpo(req), inicioEnvio: inicioEnvio);
        return _json(resumo);
      } on FormatException catch (e) {
        return _json({'erro': e.message}, status: 400);
      }
    })

    ..get('/lotes', (Request req) {
      final q = req.url.queryParameters;
      if (q.containsKey('pagina')) {
        return _json(store.paginaDeLotes(
          pagina: int.tryParse(q['pagina']!) ?? 1,
          porPagina: int.tryParse(q['porPagina'] ?? '') ?? 9,
          ordem: q['ordem'] ?? 'recentes',
          busca: q['q'] ?? '',
        ));
      }
      return _json(store.listarLotes(todos: q['todos'] == '1'));
    })

    ..get('/lotes/<id|[0-9]+>', (Request _, String id) {
      final lote = store.lerLote(int.parse(id));
      return lote == null
          ? _json({'erro': 'Lote não encontrado.'}, status: 404)
          : _json(lote);
    })

    ..patch('/lotes/<id|[0-9]+>', (Request req, String id) async {
      Object? dados;
      try {
        dados = jsonDecode(utf8.decode(await _corpo(req)));
      } on FormatException {
        dados = null;
      }
      if (dados is! Map || dados['nome'] is! String) {
        return _json({'erro': 'Mande {"nome": "..."}.'}, status: 400);
      }
      final resumo =
          store.renomearLote(int.parse(id), dados['nome'] as String);
      return resumo == null
          ? _json({'erro': 'Lote não encontrado.'}, status: 404)
          : _json(resumo);
    })

    ..delete('/lotes/<id|[0-9]+>', (Request _, String id) =>
        store.apagarLote(int.parse(id))
            ? _json({'id': int.parse(id), 'apagado': true})
            : _json({'erro': 'Lote não encontrado.'}, status: 404))

    ..delete('/lotes/<id|[0-9]+>/folhas/<n|[0-9]+>',
        (Request _, String id, String n) {
      try {
        final resumo = store.apagarFolha(int.parse(id), int.parse(n));
        return resumo == null
            ? _json({'erro': 'Folha não encontrada.'}, status: 404)
            : _json(resumo);
      } on StateError catch (e) {
        return _json({'erro': e.message}, status: 409);
      }
    })

    // ── Reprocessamento ───────────────────────────────────────────────────
    ..post('/reprocessar-todos',
        (Request _) => _json(store.reprocessarTodos()))

    ..post('/lotes/<id|[0-9]+>/reprocessar', (Request _, String id) {
      try {
        final r = store.reprocessarLote(int.parse(id));
        return r == null
            ? _json({'erro': 'Lote não encontrado.'}, status: 404)
            : _json(r);
      } on StateError catch (e) {
        return _json({'erro': e.message}, status: 409);
      }
    })

    // ── Decisão humana ────────────────────────────────────────────────────
    ..post(
        '/lotes/<id|[0-9]+>/folhas/<n|[0-9]+>/questoes/<q|[0-9]+>/decisao',
        (Request req, String id, String n, String q) async {
      final Map<String, dynamic> dados;
      try {
        dados =
            jsonDecode(await req.readAsString()) as Map<String, dynamic>;
      } catch (_) {
        return _json({'erro': 'Corpo JSON inválido.'}, status: 400);
      }
      final resposta = dados['resposta'];
      if (resposta is! String) {
        return _json({'erro': 'Informe "resposta".'}, status: 400);
      }
      try {
        final r = store.decidirQuestao(
            int.parse(id), int.parse(n), int.parse(q), resposta);
        return r == null
            ? _json({'erro': 'Questão não encontrada.'}, status: 404)
            : _json(r);
      } on FormatException catch (e) {
        return _json({'erro': e.message}, status: 400);
      } on StateError catch (e) {
        return _json({'erro': e.message}, status: 409);
      }
    })

    // ── Histórico de leituras ─────────────────────────────────────────────
    ..get('/lotes/<id|[0-9]+>/leituras', (Request _, String id) =>
        _json(store.leiturasAnteriores(int.parse(id))))

    ..get('/lotes/<id|[0-9]+>/leituras/<n|[0-9]+>',
        (Request _, String id, String n) {
      final l = store.leituraAnterior(int.parse(id), int.parse(n));
      return l == null
          ? _json({'erro': 'Leitura não encontrada.'}, status: 404)
          : _json(l);
    })

    ..get(
        '/lotes/<id|[0-9]+>/leituras/<n|[0-9]+>/folhas/<f|[0-9]+>/<arquivo>',
        (Request _, String id, String n, String f, String arquivo) {
      final arq = store.arquivoDaLeituraAnterior(
          int.parse(id), int.parse(n), int.parse(f), arquivo);
      if (arq == null) return Response.notFound('Arquivo não encontrado.');
      final bytes = arq.readAsBytesSync();
      return Response.ok(bytes,
          headers: {'content-type': _tipoDe(bytes, arquivo)});
    })

    // ── PDF consolidado ───────────────────────────────────────────────────
    ..get('/lotes/<id|[0-9]+>/pdf', (Request _, String id) async {
      final pdf = await store.pdfDoLote(int.parse(id));
      if (pdf == null) {
        return _json(
            {'erro': 'Nenhuma folha lida neste lote.'}, status: 404);
      }
      return Response.ok(pdf, headers: {
        'content-type': 'application/pdf',
        'content-disposition': 'inline; filename="lote_$id.pdf"',
        'cache-control': 'no-store',
      });
    })

    // ── Arquivos de folhas ────────────────────────────────────────────────
    ..get('/lotes/<id|[0-9]+>/folhas/<n|[0-9]+>/<arquivo>',
        (Request req, String id, String n, String arquivo) {
      final f = store.arquivo(int.parse(id), int.parse(n), arquivo);
      if (f == null) return Response.notFound('Arquivo não encontrado.');

      final largura =
          int.tryParse(req.url.queryParameters['largura'] ?? '');
      if (largura != null && arquivo != 'gabarito') {
        final mini = miniatura(f, largura);
        if (mini != null) {
          return Response.ok(mini, headers: {
            'content-type': 'image/jpeg',
            'cache-control': 'max-age=60',
          });
        }
      }

      final bytes = f.readAsBytesSync();
      return Response.ok(bytes, headers: {
        'content-type': _tipoDe(bytes, arquivo),
        'cache-control': 'no-store',
      });
    });

  return const Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(_cors())
      .addHandler(app.call);
}

// ── Helpers ─────────────────────────────────────────────────────────────────

String _tipoDe(Uint8List bytes, String arquivo) {
  if (bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return 'image/jpeg';
  }
  if (bytes.length > 2 && bytes[0] == 0x89 && bytes[1] == 0x50) {
    return 'image/png';
  }
  return _tipos[arquivo]!;
}

Future<Uint8List> _corpo(Request req) async {
  final b = BytesBuilder(copy: false);
  await for (final chunk in req.read()) {
    b.add(chunk);
  }
  return b.takeBytes();
}

Response _json(Object dados, {int status = 200}) => Response(
      status,
      body: jsonEncode(dados),
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'cache-control': 'no-store',
      },
    );

Middleware _cors() {
  const headers = {
    'access-control-allow-origin': '*',
    'access-control-allow-methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
    'access-control-allow-headers': 'content-type',
  };
  return (inner) => (req) async {
        if (req.method == 'OPTIONS') return Response.ok('', headers: headers);
        final res = await inner(req);
        return res.change(headers: headers);
      };
}
