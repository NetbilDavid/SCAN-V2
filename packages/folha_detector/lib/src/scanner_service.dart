/// Detecção de candidatos a documento (papel) na imagem.
///
/// Usa Canny, Otsu e Otsu invertido para encontrar quadriláteros
/// que possam ser uma folha de papel na foto.
library;

import 'dart:math' as math;

import 'nativo.dart';
import 'opencv.dart' as cv;

/// Ordena 4 pontos no sentido: TL, TR, BR, BL.
List<List<double>> orderPoints(List<List<double>> points) {
  double cx = 0, cy = 0;
  for (final p in points) {
    cx += p[0];
    cy += p[1];
  }
  cx /= 4;
  cy /= 4;

  final indexed = List.generate(4, (i) {
    final angle = math.atan2(points[i][1] - cy, points[i][0] - cx);
    return (angle, i);
  });
  indexed.sort((a, b) => a.$1.compareTo(b.$1));

  final ordered = indexed.map((e) => points[e.$2]).toList();

  int startIdx = 0;
  double minSum = double.infinity;
  for (int i = 0; i < 4; i++) {
    final s = ordered[i][0] + ordered[i][1];
    if (s < minSum) {
      minSum = s;
      startIdx = i;
    }
  }

  final result = <List<double>>[];
  for (int i = 0; i < 4; i++) {
    result.add(ordered[(startIdx + i) % 4]);
  }
  return result;
}

/// Detecta candidatos a documento na imagem.
///
/// Retorna até [limite] quadriláteros ordenados por área (maior primeiro),
/// já com coordenadas na escala original da imagem.
List<List<List<double>>> detectDocumentCandidates(
  cv.Mat image, {
  int limite = 5,
}) {
  final h = image.rows;
  final w = image.cols;
  final scale = math.min(1.0, 1400.0 / math.max(h, w));

  cv.Mat working;
  if (scale < 1.0) {
    working = cv.resize(
      image,
      (0, 0),
      fx: scale,
      fy: scale,
      interpolation: cv.INTER_AREA,
    );
  } else {
    working = image.clone();
  }

  final gray = cv.cvtColor(working, cv.COLOR_BGR2GRAY);
  final blurred = cv.gaussianBlur(gray, (5, 5), 0);
  final edges = cv.canny(blurred, 35, 120);
  final edgesClosed = cv.morphologyEx(edges, cv.MORPH_CLOSE, pincel(5, 5));

  final otsu = cv.threshold(gray, 0, 255, cv.THRESH_BINARY | cv.THRESH_OTSU).$2;
  final otsuInv =
      cv.threshold(gray, 0, 255, cv.THRESH_BINARY_INV | cv.THRESH_OTSU).$2;

  final masks = [edgesClosed, otsu, otsuInv];
  final imageArea = working.rows * working.cols;

  final candidates = <(double, List<List<double>>)>[];

  for (final mask in masks) {
    final (contours, hierarchy) =
        cv.findContours(mask, cv.RETR_LIST, cv.CHAIN_APPROX_SIMPLE);
    for (int i = 0; i < contours.length; i++) {
      final contour = contours[i];
      final area = cv.contourArea(contour);
      if (area < imageArea * 0.12 || area > imageArea * 0.98) continue;
      final perimeter = cv.arcLength(contour, true);

      for (final epsilon in [0.015, 0.02, 0.03, 0.04]) {
        final polygon = cv.approxPolyDP(contour, epsilon * perimeter, true);
        final quadrado = polygon.length == 4 && cv.isContourConvex(polygon);
        if (quadrado) {
          final xy = coordenadas(polygon);
          final pts = <List<double>>[
            for (var j = 0; j < 4; j++)
              [xy[2 * j].toDouble(), xy[2 * j + 1].toDouble()],
          ];
          candidates.add((area, pts));
        }
        polygon.dispose();
        if (quadrado) break;
      }
    }

    contours.dispose();
    hierarchy.dispose();
  }

  for (final m in [working, gray, blurred, edges, edgesClosed, otsu, otsuInv]) {
    m.dispose();
  }

  if (candidates.isEmpty) {
    throw Exception('Não consegui localizar uma folha nessa foto.');
  }

  candidates.sort((a, b) => b.$1.compareTo(a.$1));

  final unicos = <List<List<double>>>[];
  for (final (_, pts) in candidates) {
    final c = orderPoints(pts);
    final repetido = unicos.any((u) {
      for (var i = 0; i < 4; i++) {
        if ((u[i][0] - c[i][0]).abs() + (u[i][1] - c[i][1]).abs() > 8) {
          return false;
        }
      }
      return true;
    });
    if (!repetido) unicos.add(c);
    if (unicos.length >= limite) break;
  }

  return [
    for (final c in unicos)
      [
        for (final p in c) [p[0] / scale, p[1] / scale],
      ],
  ];
}
