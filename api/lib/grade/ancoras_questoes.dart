/// Detecção das âncoras (números impressos) de cada questão.
///
/// Para cada bloco, projeta verticalmente a faixa esquerda onde ficam
/// os números impressos e identifica bandas de tinta que correspondem
/// às linhas de questões. Interpola linhas faltantes dentro de um gap
/// tolerável.
library;

import 'dart:math' as math;
import 'package:folha_detector/opencv.dart' as cv;

/// Par (linha lógica no bloco, coordenada y central).
typedef AncoraQuestao = ({int linha, double y});

/// Tolerância de fase para filtrar candidatas espúrias.
const _toleranciaFase = 0.25;

/// Folga para interpolação de linhas faltantes.
const _folgaVao = 0.25;

/// Detecta âncoras de questões em cada bloco do gabarito.
///
/// Retorna uma lista com [blocos] sublistas de [AncoraQuestao].
List<List<AncoraQuestao>> detectarAncorasQuestoes(
  cv.Mat gray,
  (int, int, int, int) bounds, {
  required int blocos,
  required int maxLinhas,
}) {
  final (left, top, right, bottom) = bounds;
  final blockWidth = (right - left) / blocos;
  final rowPitch = (bottom - top) / maxLinhas;
  final porBloco = <List<({double y, int ink})>>[];

  for (var block = 0; block < blocos; block++) {
    final blockLeft = left + block * blockWidth;
    final x0 = (blockLeft + blockWidth * 0.025)
        .round()
        .clamp(0, gray.cols - 1)
        .toInt();
    final x1 = (blockLeft + blockWidth * 0.19)
        .round()
        .clamp(x0 + 1, gray.cols)
        .toInt();
    final yIni = math.max(0, top);
    final yFim = math.min(bottom, gray.rows);

    // Projeção vertical filtrando traços longos (linhas de grade).
    final maxTraco = rowPitch * 0.65;
    final projection = List<int>.filled(gray.rows, 0);
    for (var x = x0; x < x1; x++) {
      var y = yIni;
      while (y < yFim) {
        if (gray.data[y * gray.cols + x] >= 160) {
          y++;
          continue;
        }
        final inicio = y;
        while (y < yFim && gray.data[y * gray.cols + x] < 160) {
          y++;
        }
        if (y - inicio <= maxTraco) {
          for (var k = inicio; k < y; k++) {
            projection[k]++;
          }
        }
      }
    }

    // Extrai bandas contíguas de tinta.
    final minInk = math.max(2, ((x1 - x0) * 0.012).round());
    final bands = <(int, int)>[];
    int? start;
    var lastInk = -1;
    for (var y = yIni; y < yFim; y++) {
      if (projection[y] >= minInk) {
        start ??= y;
        lastInk = y;
      } else if (start != null && y - lastInk > 2) {
        bands.add((start, lastInk));
        start = null;
      }
    }
    if (start != null) bands.add((start, lastInk));

    // Calcula centro ponderado de cada banda.
    final candidates = <({double y, int ink})>[];
    for (final (from, to) in bands) {
      final height = to - from + 1;
      if (height < 3 || height > maxTraco) continue;
      var weightedY = 0.0;
      var totalInk = 0;
      for (var y = from; y <= to; y++) {
        weightedY += y * projection[y];
        totalInk += projection[y];
      }
      if (totalInk < 6) continue;
      candidates.add((y: weightedY / totalInk, ink: totalInk));
    }

    porBloco.add(candidates);
  }

  // Fase típica: posição relativa dentro do pitch.
  double fase(double y) {
    final pos = (y - top) / rowPitch;
    return pos - pos.floor();
  }

  final fases = [
    for (final cs in porBloco)
      for (final c in cs) fase(c.y),
  ]..sort();
  final faseTipica = fases.isEmpty ? 0.5 : fases[fases.length ~/ 2];

  final resultado = <List<AncoraQuestao>>[];
  for (var block = 0; block < blocos; block++) {
    // Filtra candidatas com fase próxima da típica.
    final candidates = [
      for (final c in porBloco[block])
        if (_distanciaCircular(fase(c.y), faseTipica) <= _toleranciaFase) c,
    ]..sort((a, b) => a.y.compareTo(b.y));

    // Remove duplicatas dentro do mesmo pitch.
    final anchors = <double>[];
    var inkUltima = 0;
    for (final c in candidates) {
      if (anchors.isNotEmpty && c.y - anchors.last < rowPitch * 0.48) {
        if (c.ink <= inkUltima) continue;
        anchors.removeLast();
      }
      anchors.add(c.y);
      inkUltima = c.ink;
    }

    // Interpola linhas faltantes.
    final completas = <double>[];
    for (var i = 0; i < anchors.length; i++) {
      if (i > 0) {
        final vao = anchors[i] - anchors[i - 1];
        final faltam = (vao / rowPitch).round() - 1;
        if (faltam > 0 &&
            (vao - (faltam + 1) * rowPitch).abs() <= rowPitch * _folgaVao) {
          for (var k = 1; k <= faltam; k++) {
            completas.add(anchors[i - 1] + vao * k / (faltam + 1));
          }
        }
      }
      completas.add(anchors[i]);
    }

    // Converte para AncoraQuestao com linha lógica.
    resultado.add([
      for (final y in completas)
        (
          linha: ((y - top) / rowPitch - faseTipica + 0.5)
              .floor()
              .clamp(0, maxLinhas - 1),
          y: y,
        ),
    ]);
  }

  return resultado;
}

double _distanciaCircular(double a, double b) {
  final d = (a - b).abs();
  return math.min(d, 1 - d);
}
