import 'dart:io';

import 'package:banco/banco.dart';
import 'package:api/leitura/cnn_classificador.dart';
import 'package:api/lotes/lotes.dart';
import 'package:api/rotas/rotas.dart';
import 'package:shelf/shelf_io.dart' as io;

Future<void> main(List<String> args) async {
  final porta = int.tryParse(Platform.environment['PORT'] ?? '') ?? 3101;

  Banco? banco;
  try {
    Directory('data').createSync(recursive: true);
    banco = Banco.abrir('data/netbilscan.db');
  } catch (e) {
    stderr.writeln('Banco não abriu (a API segue sem ele): $e');
  }

  // CNN: carrega modelo ONNX se disponível.
  CnnClassificador? cnn;
  final modeloPath = 'data/modelo_bolinha.onnx';
  if (File(modeloPath).existsSync()) {
    cnn = CnnClassificador(modeloPath);
    print(cnn.pronto
        ? 'CNN carregada: $modeloPath'
        : 'CNN: modelo inválido em $modeloPath');
  }

  final store = LoteStore('data/lotes', banco: banco, cnn: cnn)
    ..retomarPendentes();

  final server = await io.serve(
    criarRotas(store),
    InternetAddress.anyIPv4,
    porta,
  );

  print('SCAN-V2 API em http://${server.address.host}:${server.port}');
}
