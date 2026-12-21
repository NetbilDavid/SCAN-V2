/// Helpers nativos sobre o OpenCV — wrappers finos para evitar repetição
/// e garantir dispose correto dos objetos temporários.
library;

import 'dart:typed_data';

import 'opencv.dart' as cv;

/// Bounding box de um contorno.
typedef Caixa = ({int x, int y, int width, int height});

/// Retorna o bounding rect de um contorno como record.
Caixa caixaDe(cv.VecPoint contorno) {
  final r = cv.boundingRect(contorno);
  try {
    return (x: r.x, y: r.y, width: r.width, height: r.height);
  } finally {
    r.dispose();
  }
}

/// Extrai uma região de interesse (ROI) da imagem.
cv.Mat recorte(cv.Mat imagem, Caixa c) {
  final r = cv.Rect(c.x, c.y, c.width, c.height);
  try {
    return imagem.region(r);
  } finally {
    r.dispose();
  }
}

/// Retorna a média de intensidade (canal 1) da imagem.
double media(cv.Mat imagem) {
  final s = cv.mean(imagem);
  try {
    return s.val1;
  } finally {
    s.dispose();
  }
}

/// Retorna o maior valor de pixel da imagem.
double maiorTom(cv.Mat imagem) {
  final vazia = cv.Mat.empty();
  final (_, maior, p1, p2) = cv.minMaxLoc(imagem, mask: vazia);
  p1.dispose();
  p2.dispose();
  vazia.dispose();
  return maior;
}

/// Retorna a área do retângulo rotacionado mínimo do contorno.
double areaGirada(cv.VecPoint contorno) {
  final caixa = cv.minAreaRect(contorno);
  final tamanho = caixa.size;
  try {
    return tamanho.width * tamanho.height;
  } finally {
    tamanho.dispose();
    caixa.dispose();
  }
}

/// Extrai as coordenadas (x, y) de um contorno como Int32List.
Int32List coordenadas(cv.VecPoint contorno) {
  final n = contorno.length;
  if (n == 0) return Int32List(0);
  final m = cv.Mat.fromVec(contorno);
  try {
    final bytes = m.data;
    return Int32List.fromList(bytes.buffer.asInt32List(bytes.offsetInBytes, n * 2));
  } finally {
    m.dispose();
  }
}

/// Retorna um structuring element retangular com cache.
cv.Mat pincel(int largura, int altura) =>
    _pinceis.putIfAbsent(
      (largura, altura),
      () => cv.getStructuringElement(cv.MORPH_RECT, (largura, altura)),
    );

final _pinceis = <(int, int), cv.Mat>{};
