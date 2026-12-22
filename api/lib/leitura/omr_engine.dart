/// Motor OMR (Optical Mark Recognition) do SCAN-V2.
///
/// Pipeline completo:
/// 1. `detectStructure` — detecta grid, bolinhas e posições de questões
/// 2. `readAnswers` — mede preenchimento e decide cada questão
/// 3. `analyzeSheet` — API simplificada que encadeia 1 + 2
///
/// Dimensões de referência (150 DPI):
///   Página A4: 1181 × 1748 px
///   Raio da bolinha no PDF: 8 pt
///   4 blocos × 13 questões × 4 alternativas = 52 questões
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:folha_detector/folha_detector.dart'
    show anchorSize, pageHeight, pageWidth;
import 'package:folha_detector/opencv.dart' as cv;

import 'cnn_classificador.dart';
import 'decisao.dart';
import 'formato.dart';
import 'marcas.dart';
import 'presenca.dart';
import '../grade/ancoras_questoes.dart';
import '../grade/bordas_blocos.dart';
import '../grade/bolinhas_coloridas.dart';

// ── Configuração ─────────────────────────────────────────────────────────────

/// Configuração do motor OMR.
class OMRConfig {
  final double minimumCircularity;
  final int minimumBubbles;
  final int rowsPerBlock;
  final int alternativesPerQuestion;
  final int maxBlocks;
  final int requiredBlocks;

  const OMRConfig({
    this.minimumCircularity = 0.62,
    this.minimumBubbles = 4,
    this.rowsPerBlock = 13,
    this.alternativesPerQuestion = 4,
    this.maxBlocks = 4,
    this.requiredBlocks = 4,
  });
}

const defaultConfig = OMRConfig();

// ── Constantes do grid ───────────────────────────────────────────────────────

/// Proporção largura/altura esperada do grid de questões.
const _proporcaoGrade = 1.5627;

/// Proporção mínima para inferir cabeçalho de matéria.
const _limiteCabecalho = 1.48;

/// Posição vertical esperada da base do grid (150 DPI).
const _baseGrade = 1676;

/// Largura do quadro de referência para escalar offsets do cabeçalho.
const _larguraQuadroRef = 1086.0;

// ── Nomes de matérias ────────────────────────────────────────────────────────

const materiaMat = 'MATEMÁTICA';
const materiaLp = 'LÍNGUA PORTUGUESA';
const materiaCh = 'CIÊNCIAS HUMANAS';
const materiaCn = 'CIÊNCIAS DA NATUREZA';
const materiaLgns = 'LINGUAGENS';

// ── Cores para debug ─────────────────────────────────────────────────────────

const _colors = {
  'white': [245, 245, 245],
  'dark': [35, 35, 35],
};

final _numberRed = cv.Scalar(40, 40, 220, 0);

cv.Scalar _scalar(String name) {
  final c = _colors[name]!;
  return cv.Scalar(c[0].toDouble(), c[1].toDouble(), c[2].toDouble(), 0);
}

// ── Tipos de dados ───────────────────────────────────────────────────────────

typedef Bubble = (double cx, double cy, double radius, double circularity);

class CellInfo {
  int position;
  String label;
  (int, int) center;
  (int, int)? measurementCenter;
  int radius;
  MedidaBolinha? detection;
  double fillPercent;
  int state;

  CellInfo({
    required this.position,
    required this.label,
    required this.center,
    this.measurementCenter,
    required this.radius,
    this.detection,
    this.fillPercent = 0.0,
    this.state = 0,
  });

  Map<String, dynamic> toMap() => {
        'label': label,
        'center': center,
        'radius': radius,
      };
}

class QuestionInfo {
  int number;
  int column;
  int row;
  (int, int, int, int) bounds;
  List<CellInfo> alternatives;
  String status;
  String answer;

  QuestionInfo({
    required this.number,
    required this.column,
    required this.row,
    required this.bounds,
    required this.alternatives,
    this.status = '',
    this.answer = '',
  });
}

class StructureResult {
  final List<QuestionInfo> questions;
  final Map<String, dynamic> matrix;
  final cv.Mat debugImage;

  StructureResult({
    required this.questions,
    required this.matrix,
    required this.debugImage,
  });
}

class ReadResult {
  final List<QuestionInfo> questions;
  final cv.Mat debugImage;

  ReadResult({required this.questions, required this.debugImage});
}

// ── Pré-processamento ────────────────────────────────────────────────────────

cv.Mat _toGray(cv.Mat image) {
  if (image.isEmpty) throw Exception('A imagem alinhada está vazia.');
  if (image.channels == 1) return image.clone();
  if (image.channels == 3) return cv.cvtColor(image, cv.COLOR_BGR2GRAY);
  if (image.channels == 4) return cv.cvtColor(image, cv.COLOR_BGRA2GRAY);
  throw Exception('Formato de imagem alinhada não suportado.');
}

/// Normaliza iluminação: gaussianBlur + divisão + CLAHE.
cv.Mat _normalize(cv.Mat gray) {
  final h = gray.rows, w = gray.cols;
  var ks = (math.min(h, w) * 0.10).round();
  if (ks < 31) ks = 31;
  if (ks % 2 == 0) ks++;

  final illumination = cv.gaussianBlur(gray, (ks, ks), 0);
  final ones = cv.Mat.fromScalar(h, w, gray.type, cv.Scalar.all(1));
  final illMax = cv.max(illumination, ones);
  final corrected = cv.divide(gray, illMax, scale: 220.0);
  illumination.dispose();
  ones.dispose();
  illMax.dispose();

  final clahe = cv.CLAHE.create(2.0, (8, 8));
  final result = clahe.apply(corrected);
  corrected.dispose();
  clahe.dispose();
  return result;
}

// ── Detecção de bolinhas ─────────────────────────────────────────────────────

List<Bubble> _findBubbles(cv.Mat gray, OMRConfig config) {
  final h = gray.rows, w = gray.cols;
  final minDim = math.min(h, w).toDouble();
  final minRadius = math.max(3.0, minDim * 0.0035);
  final maxRadius = minDim * 0.025;
  var blockSize = (minDim * 0.025).round();
  if (blockSize < 15) blockSize = 15;
  if (blockSize % 2 == 0) blockSize++;
  final maxBlock = (math.min(h, w) ~/ 2) * 2 - 1;
  if (blockSize > maxBlock) blockSize = maxBlock;

  final otsu = cv.threshold(
      gray, 0, 255, cv.THRESH_BINARY_INV | cv.THRESH_OTSU);
  final adaptive = cv.adaptiveThreshold(gray, 255,
      cv.ADAPTIVE_THRESH_GAUSSIAN_C, cv.THRESH_BINARY_INV, blockSize, 9);

  final masks = [otsu.$2, adaptive];
  final candidates = <Bubble>[];

  for (final mask in masks) {
    final (contours, hierarquia) =
        cv.findContours(mask, cv.RETR_CCOMP, cv.CHAIN_APPROX_SIMPLE);
    for (int i = 0; i < contours.length; i++) {
      if (i < hierarquia.length && hierarquia[i].val4 != -1) continue;
      final contour = contours[i];
      final perimeter = cv.arcLength(contour, true);
      if (perimeter == 0) continue;
      final area = cv.contourArea(contour);
      final circularity = 4 * math.pi * area / (perimeter * perimeter);
      final enclosing = cv.minEnclosingCircle(contour);
      final radius = enclosing.$2;
      if (radius >= minRadius &&
          radius <= maxRadius &&
          circularity >= config.minimumCircularity) {
        candidates.add((
          enclosing.$1.x.toDouble(),
          enclosing.$1.y.toDouble(),
          radius.toDouble(),
          circularity,
        ));
      }
    }
  }

  for (final m in masks) {
    m.dispose();
  }

  if (candidates.length < config.minimumBubbles) {
    throw Exception(
        'Não encontrei círculos suficientes para formar alternativas.');
  }

  // Remove duplicatas: mantém maior circularidade/raio.
  final mergeDistance = math.max(2.5, minDim * 0.005);
  candidates.sort((a, b) {
    final c = b.$4.compareTo(a.$4);
    if (c != 0) return c;
    return b.$3.compareTo(a.$3);
  });

  final bubbles = <Bubble>[];
  for (final cand in candidates) {
    final isDuplicate = bubbles.any((b) {
      final dx = cand.$1 - b.$1;
      final dy = cand.$2 - b.$2;
      return math.sqrt(dx * dx + dy * dy) <= mergeDistance;
    });
    if (!isDuplicate) bubbles.add(cand);
  }

  return bubbles;
}

// ── Detecção do retângulo do grid ────────────────────────────────────────────

void _apagaCantosDeBaixo(cv.Mat mascara, int w) {
  final lado = (anchorSize * 1.6 * w / pageWidth).round();
  for (final x in [0, w - lado]) {
    cv.rectangle(
      mascara,
      cv.Rect(x, mascara.rows - lado, lado, lado),
      cv.Scalar.all(0),
      thickness: -1,
    );
  }
}

((int, int, int, int), double) _detectTableRectangle(cv.Mat gray) {
  final h = gray.rows, w = gray.cols;
  final lowerStart = h ~/ 2;

  final lowerRoi = gray.region(cv.Rect(0, lowerStart, w, h - lowerStart));
  final lower = lowerRoi.clone();
  lowerRoi.dispose();
  final blurred = cv.gaussianBlur(lower, (5, 5), 0);

  final otsu = cv
      .threshold(blurred, 0, 255, cv.THRESH_BINARY_INV | cv.THRESH_OTSU)
      .$2;
  var blockSize = math.max(15, (math.min(h, w) * 0.025).round());
  if (blockSize.isEven) blockSize++;
  final adaptive = cv.adaptiveThreshold(blurred, 255,
      cv.ADAPTIVE_THRESH_GAUSSIAN_C, cv.THRESH_BINARY_INV, blockSize, 9);
  final binary = cv.bitwiseOR(otsu, adaptive);
  otsu.dispose();
  adaptive.dispose();
  _apagaCantosDeBaixo(binary, w);

  final hLen = math.max(15, w ~/ 12);
  final vLen = math.max(15, lower.rows ~/ 9);
  final hKernel = cv.getStructuringElement(cv.MORPH_RECT, (hLen, 1));
  final vKernel = cv.getStructuringElement(cv.MORPH_RECT, (1, vLen));
  final horizontal = cv.morphologyEx(binary, cv.MORPH_OPEN, hKernel);
  final vertical = cv.morphologyEx(binary, cv.MORPH_OPEN, vKernel);
  final merged = cv.bitwiseOR(horizontal, vertical);

  final dilateKernel = cv.getStructuringElement(cv.MORPH_RECT, (3, 3));
  final dilated = cv.dilate(merged, dilateKernel, iterations: 2);
  final closeKernel = cv.getStructuringElement(cv.MORPH_RECT, (7, 7));
  final lines = cv.morphologyEx(dilated, cv.MORPH_CLOSE, closeKernel);

  final (contours, _) =
      cv.findContours(lines, cv.RETR_EXTERNAL, cv.CHAIN_APPROX_SIMPLE);

  (int area, int x, int y, int bw, int bh)? best;
  var proporcaoGirada = 0.0;

  for (int i = 0; i < contours.length; i++) {
    final rect = cv.boundingRect(contours[i]);
    final bx = rect.x, by = rect.y, bw = rect.width, bh = rect.height;
    final aspect = bw / math.max(bh, 1);
    if (bw < w * 0.35 || bh < lower.rows * 0.12 || aspect < 1.3) continue;
    if (bx <= 1 || bx + bw >= w - 1 || by + bh >= lower.rows - 1) continue;
    final area = bw * bh;
    if (best == null || area > best.$1) {
      best = (area, bx, by + lowerStart, bw, bh);
      final caixa = cv.minAreaRect(contours[i]);
      final tam = caixa.size;
      final lados = [tam.width, tam.height]..sort();
      proporcaoGirada = lados[1] / math.max(lados[0], 1);
      tam.dispose();
      caixa.dispose();
    }
  }

  for (final m in [
    lower, blurred, binary, horizontal, vertical, merged, dilated, lines
  ]) {
    m.dispose();
  }
  for (final k in [hKernel, vKernel, dilateKernel, closeKernel]) {
    k.dispose();
  }

  if (best == null) {
    throw Exception(
        'Não localizei o contorno retangular do quadro do gabarito na metade inferior.');
  }

  final (_, x, y, bw, bh) = best;
  final insetX = math.max(1, (bw * 0.005).round());
  final insetY = math.max(1, (bh * 0.012).round());
  return (
    (
      math.max(0, x + insetX),
      math.max(lowerStart, y + insetY),
      math.min(w - 1, x + bw - insetX),
      math.min(h - 1, y + bh - insetY),
    ),
    proporcaoGirada,
  );
}

// ── Template do PDF ──────────────────────────────────────────────────────────

double _templateBubbleRadius(double tableWidth) {
  const larguraA4 = 595.2756, margin = 36.8504, raioPdf = 8.0;
  return tableWidth * raioPdf / (larguraA4 - 2 * margin);
}

List<double> _templateOptionOffsets(int alternatives) {
  const larguraA4 = 595.2756, margin = 36.8504, numberColumn = 22.0;
  const blockWidth = (larguraA4 - 2 * margin) / 4;
  final altWidth = (blockWidth - numberColumn) / alternatives;
  return List.generate(
    alternatives,
    (k) => (numberColumn + (k + 0.5) * altWidth) / blockWidth,
  );
}

// ── Helpers ──────────────────────────────────────────────────────────────────

double _median(List<double> vals) {
  if (vals.isEmpty) return 0;
  final sorted = List<double>.from(vals)..sort();
  final mid = sorted.length ~/ 2;
  if (sorted.length % 2 == 0) return (sorted[mid - 1] + sorted[mid]) / 2;
  return sorted[mid];
}

List<(int, int)> _rowBounds(
  List<double> centerValues,
  int tableTop,
  int tableBottom,
  double defaultHeight,
) {
  final pitch = centerValues.length > 1
      ? _median(List.generate(centerValues.length - 1,
          (i) => centerValues[i + 1] - centerValues[i]))
      : defaultHeight;

  final bounds = <(int, int)>[];
  for (int i = 0; i < centerValues.length; i++) {
    final upper = i == 0
        ? centerValues[i] - pitch / 2
        : (centerValues[i - 1] + centerValues[i]) / 2;
    final lower = i == centerValues.length - 1
        ? centerValues[i] + pitch / 2
        : (centerValues[i] + centerValues[i + 1]) / 2;
    bounds.add((
      math.max(tableTop, upper.round()),
      math.min(tableBottom, lower.round()),
    ));
  }
  return bounds;
}

String _label(int index) {
  var result = '';
  var idx = index;
  while (idx >= 0) {
    result = String.fromCharCode(idx % 26 + 'A'.codeUnitAt(0)) + result;
    idx = idx ~/ 26 - 1;
  }
  return result;
}

// ── Leitura de cabeçalho ─────────────────────────────────────────────────────

List<Map<String, dynamic>> _lerCabecalho(
  cv.Mat gray,
  (int, int, int, int) tb,
  List<int> linhasPorColuna,
  OMRConfig config,
) {
  final (left, top, right, _) = tb;
  final escala = (right - left) / _larguraQuadroRef;
  final nCol = config.requiredBlocks;
  final colW = (right - left) / nCol;

  (Uint8List, Uint8List, int, int)? faixa(double de, double ate) {
    final y0 = (top + de * escala).round(), y1 = (top + ate * escala).round();
    if (y0 < 0 || y1 > gray.rows || y1 <= y0) return null;
    final roi = gray.region(cv.Rect(left, y0, right - left, y1 - y0));
    final recorte = roi.clone();
    roi.dispose();
    final bin = cv.adaptiveThreshold(recorte, 255,
        cv.ADAPTIVE_THRESH_MEAN_C, cv.THRESH_BINARY_INV, 31, 15);
    final kh =
        cv.getStructuringElement(cv.MORPH_RECT, ((40 * escala).round(), 1));
    final kv = cv.getStructuringElement(
        cv.MORPH_RECT, (1, ((y1 - y0) * 0.7).round()));
    final hor = cv.morphologyEx(bin, cv.MORPH_OPEN, kh);
    final ver = cv.morphologyEx(bin, cv.MORPH_OPEN, kv);
    final semH = cv.subtract(bin, hor);
    final texto = cv.subtract(semH, ver);
    final w = bin.cols, h = bin.rows;
    final bruto =
        Uint8List.fromList([for (final v in bin.data) v > 0 ? 1 : 0]);
    final limpo =
        Uint8List.fromList([for (final v in texto.data) v > 0 ? 1 : 0]);
    for (final m in [recorte, bin, kh, kv, hor, ver, semH, texto]) {
      m.dispose();
    }
    return (bruto, limpo, w, h);
  }

  final mat = faixa(-71, -43), blc = faixa(-34, -10);
  if (mat == null || blc == null) return const [];
  final (md, mt, mw, mh) = mat;
  final (_, bd, bw, bh) = blc;

  final margem = (10 * escala).round();
  bool temBloco(int c) {
    if (linhasPorColuna[c] == 0) return false;
    final x0 = (c * colW).round() + margem,
        x1 = ((c + 1) * colW).round() - margem;
    var tinta = 0;
    for (var y = 0; y < bh; y++) {
      for (var x = x0; x < x1; x++) {
        tinta += bd[y * bw + x];
      }
    }
    return tinta / ((x1 - x0) * bh) > 0.02;
  }

  bool divisoria(int c) {
    final xb = ((c + 1) * colW).round();
    for (var x = math.max(0, xb - 6); x <= math.min(mw - 1, xb + 6); x++) {
      var n = 0;
      for (var y = 0; y < mh; y++) {
        n += md[y * mw + x];
      }
      if (n / mh > 0.8) return true;
    }
    return false;
  }

  final comCab = [for (var c = 0; c < nCol; c++) temBloco(c)];
  final grupos = <List<int>>[];
  for (var c = 0; c < nCol; c++) {
    if (!comCab[c]) continue;
    if (grupos.isNotEmpty && grupos.last.last == c - 1 && !divisoria(c - 1)) {
      grupos.last.add(c);
    } else {
      grupos.add([c]);
    }
  }

  double? larguraTexto(List<int> g) {
    final x0 = (g.first * colW).round() + margem,
        x1 = ((g.last + 1) * colW).round() - margem;
    final tinta = [
      for (var x = x0; x < x1; x++)
        () {
          var n = 0;
          for (var y = 0; y < mh; y++) {
            n += mt[y * mw + x];
          }
          return n >= 2;
        }(),
    ];
    final centro = (x1 - x0) ~/ 2;
    final vao = (14 * escala).round();
    int? ini;
    for (var d = 0; d <= vao && ini == null; d++) {
      if (centro - d >= 0 && tinta[centro - d]) ini = centro - d;
      if (ini == null && centro + d < tinta.length && tinta[centro + d]) {
        ini = centro + d;
      }
    }
    if (ini == null) return null;
    var esq = ini, dir = ini;
    for (var x = ini; x >= 0 && ini - x <= tinta.length; x--) {
      if (tinta[x]) {
        esq = x;
      } else if (esq - x > vao) {
        break;
      }
    }
    for (var x = ini; x < tinta.length; x++) {
      if (tinta[x]) {
        dir = x;
      } else if (x - dir > vao) {
        break;
      }
    }
    return (dir - esq + 1) / escala;
  }

  String? nome(List<int> g) {
    final linhas = [for (final c in g) linhasPorColuna[c]];
    final w = larguraTexto(g);
    if (w == null) return null;
    if (g.length == 1) {
      final n = linhas.first;
      if (w >= 232 && w <= 285 && (n == 5 || n == 8)) return materiaCn;
      if (w >= 185 && w < 232 && n == 8) return materiaCh;
      return null;
    }
    if (g.length != 2) return null;
    if (linhas.every((n) => n == 6)) return materiaLgns;
    if (!(linhas.every((n) => n == 11) || linhas.every((n) => n == 13))) {
      return null;
    }
    if (w >= 110 && w <= 170) return materiaMat;
    if (w >= 195 && w <= 265) return materiaLp;
    return null;
  }

  final saida = <Map<String, dynamic>>[];
  final nomes = <String?>[for (final g in grupos) nome(g)];
  for (var i = 0; i < grupos.length; i++) {
    final n = nomes[i];
    final repetida = n != null && nomes.where((x) => x == n).length > 1;
    for (var k = 0; k < grupos[i].length; k++) {
      saida.add({
        'coluna': grupos[i][k] + 1,
        'materia': repetida ? null : n,
        'bloco': k + 1,
      });
    }
  }
  return saida;
}

// ── Detecção de estrutura ────────────────────────────────────────────────────

/// Detecta a estrutura do gabarito (grid + posições de questões).
StructureResult detectStructure(
  cv.Mat alignedImage, [
  OMRConfig config = defaultConfig,
]) {
  final rawGray = _toGray(alignedImage);
  final gray = _normalize(rawGray);
  rawGray.dispose();
  try {
    return _buildStructure(alignedImage, gray, config);
  } finally {
    gray.dispose();
  }
}

StructureResult _buildStructure(
  cv.Mat alignedImage,
  cv.Mat gray,
  OMRConfig config,
) {
  final bubbles = _findBubbles(gray, config);
  final (quadro, proporcaoQuadro) = _detectTableRectangle(gray);

  final baseNoLugar =
      (quadro.$4 - _baseGrade * gray.rows / pageHeight).abs() <=
          0.4 *
              (quadro.$3 - quadro.$1) /
              _proporcaoGrade /
              config.rowsPerBlock;
  final comCabecalho = proporcaoQuadro < _limiteCabecalho && baseNoLugar;
  final tableBounds = comCabecalho
      ? (
          quadro.$1,
          math.max(quadro.$2,
              quadro.$4 - ((quadro.$3 - quadro.$1) / _proporcaoGrade).round()),
          quadro.$3,
          quadro.$4,
        )
      : quadro;
  final (left, top, right, bottom) = tableBounds;
  final tableWidth = (right - left).toDouble();
  final tableHeight = (bottom - top).toDouble();
  final blockWidth = tableWidth / config.requiredBlocks;
  final rowHeight = tableHeight / config.rowsPerBlock;

  final bubbleRadii = bubbles
      .where(
          (b) => b.$1 >= left && b.$1 <= right && b.$2 >= top && b.$2 <= bottom)
      .map((b) => b.$3)
      .toList();
  final radius = bubbleRadii.isNotEmpty
      ? _median(bubbleRadii)
      : math.min(rowHeight * 0.2, blockWidth * 0.03);
  final raioBolinha = _templateBubbleRadius(tableWidth);

  final optionOffsets = _templateOptionOffsets(config.alternativesPerQuestion);
  final anchorsPerBlock = detectarAncorasQuestoes(
    gray,
    tableBounds,
    blocos: config.requiredBlocks,
    maxLinhas: config.rowsPerBlock,
  );
  final bordas = detectarBordasBlocos(
    gray,
    tableBounds,
    blocos: config.requiredBlocks,
  );

  final expectedCenters = <(int, int)>[];
  final measurementBubblesUsed = <Bubble>{};
  final questions = <QuestionInfo>[];
  final matrixRegions = <Map<String, dynamic>>[];
  final linhasFisicas = List.generate(config.requiredBlocks, (_) => <int>[]);

  for (int bi = 0; bi < config.requiredBlocks; bi++) {
    final blocoLeft = bordas?[bi] ?? (left + bi * blockWidth);
    final blocoWidth =
        (bordas?[bi + 1] ?? (left + (bi + 1) * blockWidth)) - blocoLeft;
    final bLeft = blocoLeft.round();
    final bRight = (blocoLeft + blocoWidth).round();
    final anchors = anchorsPerBlock[bi];
    final rb = _rowBounds(
      anchors.map((anchor) => anchor.y).toList(),
      top,
      bottom,
      rowHeight,
    );

    final regionRows = <Map<String, dynamic>>[];

    for (int ri = 0; ri < anchors.length; ri++) {
      final linhaFisica = anchors[ri].linha;
      linhasFisicas[bi].add(linhaFisica);
      final qNum = comCabecalho
          ? bi * config.rowsPerBlock + linhaFisica + 1
          : questions.length + 1;
      final (rowTop, rowBottom) = rb[ri];
      final centerY = anchors[ri].y.round();

      final expectedXs = [
        for (final offset in optionOffsets) blocoLeft + offset * blocoWidth,
      ];

      final cells = <CellInfo>[];
      for (int pos = 0; pos < optionOffsets.length; pos++) {
        final centerX = expectedXs[pos].round();
        final cellY = centerY;
        final nearby = bubbles
            .where((bubble) {
              return !measurementBubblesUsed.contains(bubble) &&
                  bubble.$1 >= bLeft &&
                  bubble.$1 < bRight &&
                  (bubble.$2 - centerY).abs() <= rowHeight * 0.45 &&
                  (bubble.$1 - centerX).abs() <= radius * 0.9 &&
                  (bubble.$3 - radius).abs() <= radius * 0.2;
            })
            .toList()
          ..sort((a, b) {
            final da =
                math.pow(a.$1 - centerX, 2) + math.pow(a.$2 - centerY, 2);
            final db =
                math.pow(b.$1 - centerX, 2) + math.pow(b.$2 - centerY, 2);
            return da.compareTo(db);
          });
        final measured = nearby.isEmpty ? null : nearby.first;
        if (measured != null) measurementBubblesUsed.add(measured);
        expectedCenters.add((centerX, cellY));
        cells.add(CellInfo(
          position: pos,
          label: _label(pos),
          center: (centerX, cellY),
          measurementCenter: measured == null
              ? null
              : (measured.$1.round(), measured.$2.round()),
          radius: raioBolinha.round(),
        ));
      }

      questions.add(QuestionInfo(
        number: qNum,
        column: bi + 1,
        row: comCabecalho ? linhaFisica + 1 : ri + 1,
        bounds: (bLeft, rowTop, bRight, rowBottom),
        alternatives: cells,
      ));

      regionRows.add({'cells': cells.map((c) => c.toMap()).toList()});
    }

    matrixRegions.add({'rows': regionRows});
  }

  // Conta bolinhas não-associadas.
  final nearestDist = math.max(radius * 1.6, rowHeight * 0.18);
  var naoAssociados = 0;
  for (final b in bubbles) {
    final cx = b.$1.round(), cy = b.$2.round();
    double nearest = double.infinity;
    for (final ec in expectedCenters) {
      final dx = (cx - ec.$1).toDouble();
      final dy = (cy - ec.$2).toDouble();
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < nearest) nearest = d;
    }
    if (nearest > nearestDist) naoAssociados++;
  }

  // Validação.
  final validationIssues = <String>[];
  if (config.requiredBlocks > config.maxBlocks) {
    validationIssues
        .add('A quantidade de blocos obrigatórios excede o máximo configurado.');
  }
  if (optionOffsets.length != config.alternativesPerQuestion) {
    validationIssues.add(
        'Não foi possível calibrar todas as posições horizontais das alternativas.');
  }
  if (questions.isEmpty) {
    validationIssues.add(
        'Nenhuma linha de alternativas foi encontrada dentro do quadro do gabarito.');
  }

  final rowCounts = List.generate(
      config.requiredBlocks, (i) => anchorsPerBlock[i].length);
  final lastUsed = rowCounts.lastIndexWhere((n) => n > 0);
  var countsOk = rowCounts.every((n) => n <= config.rowsPerBlock) &&
      (comCabecalho ||
          List.generate(math.max(lastUsed, 0), (i) => rowCounts[i])
              .every((n) => n == config.rowsPerBlock));
  for (var bi = 0; bi < config.requiredBlocks; bi++) {
    final fis = linhasFisicas[bi];
    for (var i = 0; i < fis.length; i++) {
      if (fis[i] != i) countsOk = false;
    }
  }
  for (var bi = 0; comCabecalho && bi < config.requiredBlocks; bi++) {
    final fis = linhasFisicas[bi];
    if (fis.length > config.rowsPerBlock) countsOk = false;
    if (bi > 0 && fis.isNotEmpty && linhasFisicas[bi - 1].isEmpty) {
      countsOk = false;
    }
  }
  if (!countsOk) {
    validationIssues.add(
        'Linhas detectadas por bloco $rowCounts não formam uma sequência '
        'completa de ${config.rowsPerBlock} por bloco; refaça a captura.');
  }
  for (var bi = 0; bi < config.requiredBlocks; bi++) {
    if (rowCounts[bi] > config.rowsPerBlock) {
      validationIssues.add(
          'Foram encontrados números demais no bloco ${bi + 1}; confira a região da grade.');
    }
  }

  final matrix = {
    'regions': matrixRegions,
    'cabecalho': comCabecalho,
    'materias': comCabecalho && validationIssues.isEmpty
        ? _lerCabecalho(gray, tableBounds, rowCounts, config)
        : const <Map<String, dynamic>>[],
    'unassigned_circle_count': naoAssociados,
    'validation_issues': validationIssues,
    'valid': validationIssues.isEmpty,
  };

  final debug = _gridDebugImage(alignedImage, matrix);
  return StructureResult(
      questions: questions, matrix: matrix, debugImage: debug);
}

// ── Debug images ─────────────────────────────────────────────────────────────

cv.Mat _gridDebugImage(cv.Mat image, Map<String, dynamic> matrix) {
  cv.Mat debug;
  if (image.channels == 1) {
    debug = cv.cvtColor(image, cv.COLOR_GRAY2BGR);
  } else if (image.channels == 4) {
    debug = cv.cvtColor(image, cv.COLOR_BGRA2BGR);
  } else {
    debug = image.clone();
  }

  final h = debug.rows, w = debug.cols;
  final thickness = math.max(2, (math.min(h, w) / 700).round());
  final fontScale = math.max(0.35, math.min(0.7, w / 1900));

  final blocks = matrix['regions'] as List<Map<String, dynamic>>;
  for (final block in blocks) {
    final rows = block['rows'] as List<Map<String, dynamic>>;
    for (final row in rows) {
      final cells = row['cells'] as List<dynamic>;
      for (final cell in cells) {
        final c = cell as Map<String, dynamic>;
        final center = c['center'] as (int, int);
        final r = c['radius'] as int;
        cv.circle(debug, cv.Point(center.$1, center.$2), r, _scalar('white'),
            thickness: thickness);
        final lbl = c['label'] as String;
        final textSize =
            cv.getTextSize(lbl, cv.FONT_HERSHEY_SIMPLEX, fontScale, thickness);
        cv.putText(
          debug,
          lbl,
          cv.Point(center.$1 - textSize.$1.width ~/ 2,
              center.$2 + textSize.$1.height ~/ 2),
          cv.FONT_HERSHEY_SIMPLEX,
          fontScale,
          _scalar('dark'),
          thickness: thickness,
        );
      }
    }
  }
  return debug;
}

// ── Leitura de respostas ─────────────────────────────────────────────────────

/// Lê as respostas de cada questão da estrutura detectada.
ReadResult readAnswers(
  cv.Mat alignedImage,
  StructureResult structure, {
  OMRConfig config = defaultConfig,
  CnnClassificador? cnn,
}) {
  final matrix = structure.matrix;
  if (matrix['valid'] != true) {
    throw Exception(
        'A leitura foi interrompida porque a matriz estrutural é inválida. '
        'Círculos sem associação: ${matrix['unassigned_circle_count']}. '
        '${(matrix['validation_issues'] as List).join(' ')}');
  }
  final gray = _toGray(alignedImage);
  final questions = <QuestionInfo>[];
  for (final sq in structure.questions) {
    final alts = List<CellInfo>.from(sq.alternatives)
      ..sort((a, b) => a.position.compareTo(b.position));
    for (var i = 0; i < alts.length; i++) {
      alts[i].label = _label(i);
      alts[i].state = 0;
    }
    questions.add(QuestionInfo(
      number: sq.number,
      column: sq.column,
      row: sq.row,
      bounds: sq.bounds,
      alternatives: alts,
    ));
  }

  // Mede todas as bolinhas de uma vez.
  final todas = [for (final q in questions) ...q.alternatives];
  final medidas = medirBolinhas(gray, [
    for (final a in todas)
      (
        (a.measurementCenter ?? a.center).$1,
        (a.measurementCenter ?? a.center).$2,
        a.position.clamp(0, 3),
      ),
  ]);
  var i = 0;
  for (final q in questions) {
    final ms = medidas.sublist(i, i + q.alternatives.length);
    i += q.alternatives.length;
    for (var k = 0; k < ms.length; k++) {
      final medida = ms[k];
      if (medida == null) {
        throw StateError(
            'Não foi possível medir a alternativa ${q.alternatives[k].label} '
            'da questão ${q.number}.');
      }
      q.alternatives[k].detection = medida;
      q.alternatives[k].fillPercent = medida.preenchimento * 100;
    }
  }

  // Decide cada questão.
  for (final q in questions) {
    // Detecção de marcas fora da bolinha (risco embaixo/direita) —
    // usa métricas do template matching mesmo com CNN ativa, pois
    // o patch 65×65 não cobre a região externa.
    final fora = letrasComMarcaFora([
      for (final alt in q.alternatives)
        (letra: alt.label, medida: alt.detection)
    ]);

    final marcas = <Marca>[];
    for (final alt in q.alternatives) {
      // CNN: classifica o patch diretamente se disponível e confiante.
      if (cnn != null && cnn.pronto) {
        final centro = alt.measurementCenter ?? alt.center;
        final r = cnn.classificar(gray, centro.$1, centro.$2);
        if (r != null && r.$2 >= cnnConfiancaMinima) {
          switch (r.$1) {
            case ClasseCNN.marcada:
              marcas.add((letra: alt.label, formato: Formato.preenchimento));
            case ClasseCNN.invalida:
              marcas.add((letra: alt.label, formato: Formato.foraDoPadrao));
            case ClasseCNN.vazia:
              // Mesmo vazia pela CNN, verifica marcas externas.
              if (fora.contains(alt.label)) {
                marcas.add(
                    (letra: alt.label, formato: Formato.foraDoPadrao));
              }
          }
          continue;
        }
      }
      // Fallback: thresholds do template matching.
      if (temTinta(alt.detection)) {
        marcas
            .add((letra: alt.label, formato: formatoDaMarca(alt.detection!)));
      } else if (fora.contains(alt.label)) {
        marcas.add((letra: alt.label, formato: Formato.foraDoPadrao));
      }
    }

    final d = decidirQuestao(marcas);
    q.status = d.status;
    q.answer = d.resposta;
    for (final alt in q.alternatives) {
      if (d.letras.contains(alt.label)) alt.state = 1;
    }
  }

  final debug = _answerDebugImage(
    alignedImage,
    questions,
    numeroNoBloco: matrix['cabecalho'] == true,
  );
  gray.dispose();
  return ReadResult(questions: questions, debugImage: debug);
}

cv.Mat _answerDebugImage(
  cv.Mat image,
  List<QuestionInfo> questions, {
  bool numeroNoBloco = false,
}) {
  cv.Mat debug;
  if (image.channels == 1) {
    debug = cv.cvtColor(image, cv.COLOR_GRAY2BGR);
  } else if (image.channels == 4) {
    debug = cv.cvtColor(image, cv.COLOR_BGRA2BGR);
  } else {
    debug = image.clone();
  }

  final h = debug.rows, w = debug.cols;
  final thickness = math.max(2, (math.min(h, w) / 700).round());
  final fontScale = math.max(0.35, math.min(0.7, w / 1900));

  // Desenha números das questões.
  for (final q in questions) {
    if (q.alternatives.length < 2) continue;
    final alts = [...q.alternatives]
      ..sort((a, b) => a.center.$1.compareTo(b.center.$1));
    final (cx, cy) = alts.first.center;
    final pt = (alts.last.center.$1 - cx) / (alts.length - 1) / 28.15;
    if (pt <= 0) continue;

    final lbl = numeroNoBloco ? '${q.row}' : '${q.number}';
    const font = cv.FONT_HERSHEY_DUPLEX;
    final stroke = math.max(1, (1.2 * pt).round());
    final unit = cv.getTextSize(lbl, font, 1.0, stroke).$1.height;
    final scale = 7.9 * pt / math.max(unit, 1);
    final size = cv.getTextSize(lbl, font, scale, stroke).$1;
    final rightX = (cx - 18.0 * pt).round();
    final baseline = (cy + 4.0 * pt).round();

    cv.putText(debug, lbl, cv.Point(rightX - size.width, baseline), font,
        scale, _numberRed,
        thickness: stroke, lineType: cv.LINE_AA);
  }

  // Desenha bolinhas coloridas.
  desenharBolinhasColoridas(
    debug,
    [
      for (final q in questions)
        (
          status: q.status,
          alternatives: [
            for (final alt in q.alternatives)
              (
                x: alt.center.$1,
                y: alt.center.$2,
                radius: alt.radius,
                label: alt.label,
                state: alt.state,
              ),
          ],
        ),
    ],
    thickness: thickness,
    fontScale: fontScale,
  );

  return debug;
}

// ── API simplificada ─────────────────────────────────────────────────────────

/// Resultado completo da análise de uma folha.
class SheetAnalysis {
  final bool valid;
  final List<String> issues;
  final List<QuestionInfo> questions;
  final Uint8List preview;
  final List<Map<String, dynamic>> materias;

  const SheetAnalysis({
    required this.valid,
    required this.issues,
    required this.questions,
    required this.preview,
    this.materias = const [],
  });
}

/// Analisa uma folha alinhada: detecta estrutura + lê respostas.
///
/// Quando [cnn] é fornecido e o modelo está carregado, a classificação
/// das bolinhas usa a CNN com fallback automático para thresholds.
SheetAnalysis analyzeSheet(
  Uint8List imageBytes, {
  bool comPreview = true,
  CnnClassificador? cnn,
}) {
  final image = cv.imdecode(imageBytes, cv.IMREAD_COLOR);
  StructureResult? structure;
  ReadResult? read;
  try {
    if (image.isEmpty) throw Exception('Imagem inválida.');
    structure = detectStructure(image);
    final valid = structure.matrix['valid'] == true;
    final issues =
        (structure.matrix['validation_issues'] as List).cast<String>();
    if (valid) read = readAnswers(image, structure, cnn: cnn);
    return SheetAnalysis(
      valid: valid,
      issues: issues,
      questions: read?.questions ?? const [],
      materias: valid
          ? (structure.matrix['materias'] as List).cast<Map<String, dynamic>>()
          : const [],
      preview: comPreview
          ? Uint8List.fromList(
              cv.imencode('.png', read?.debugImage ?? structure.debugImage).$2)
          : Uint8List(0),
    );
  } finally {
    image.dispose();
    structure?.debugImage.dispose();
    read?.debugImage.dispose();
  }
}

/// Retorna todas as bolinhas detectadas na página (para verificação de orientação).
List<Bubble> bolinhasDaPagina(cv.Mat image,
    [OMRConfig config = defaultConfig]) {
  final cinza = _toGray(image);
  final normalizada = _normalize(cinza);
  cinza.dispose();
  try {
    return _findBubbles(normalizada, config);
  } finally {
    normalizada.dispose();
  }
}
