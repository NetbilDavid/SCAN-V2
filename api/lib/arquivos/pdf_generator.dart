/// Geração de PDF com resultados da leitura.
///
/// TODO: implementar na feature/api-pdf.
/// Por enquanto retorna null para não bloquear o pipeline.
library;

import 'dart:typed_data';

import '../leitura/omr_engine.dart';

/// Gera PDF com as respostas lidas.
///
/// Recebe a lista de questões e opcionalmente matérias do cabeçalho.
/// Retorna bytes do PDF ou null se a geração ainda não estiver implementada.
Future<Uint8List?> gerarPdfResultado(
  List<QuestionInfo> questoes, {
  List<Map<String, dynamic>> materias = const [],
}) async {
  // TODO: implementar com package:pdf na feature/api-pdf
  return null;
}
