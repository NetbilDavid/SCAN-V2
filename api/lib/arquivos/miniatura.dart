/// Geração de miniaturas para imagens de folhas.
///
/// Redimensiona imagens mantendo proporção, útil para listagem rápida.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:folha_detector/opencv.dart' as cv;

/// Retorna JPEG redimensionado para [largura] pixels (mantém proporção).
///
/// Retorna `null` se a imagem não puder ser lida ou decodificada.
Uint8List? miniatura(File arquivo, int largura) {
  final bytes = arquivo.readAsBytesSync();
  final img = cv.imdecode(bytes, cv.IMREAD_COLOR);
  if (img.isEmpty) {
    img.dispose();
    return null;
  }
  if (img.cols <= largura) {
    img.dispose();
    return null; // Já é menor — devolve original na rota.
  }
  final altura = (largura * img.rows / img.cols).round();
  final reduzida =
      cv.resize(img, (largura, altura), interpolation: cv.INTER_AREA);
  img.dispose();
  try {
    return Uint8List.fromList(cv.imencode('.jpg', reduzida).$2);
  } finally {
    reduzida.dispose();
  }
}
