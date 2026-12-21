/// Detecção dos 4 marcadores quadrados (fiduciais) nos cantos da folha A4.
///
/// Os fiduciais são quadrados pretos de 0.8 cm posicionados a 0.7 cm
/// das bordas da folha. São usados para:
/// - Localizar a folha na foto (perspectiva)
/// - Medir o foco da imagem
/// - Validar que a página está alinhada
library;

import 'dart:math' as math;

import 'nativo.dart';
import 'opencv.dart' as cv;

/// Ponto 2D com coordenadas double.
typedef Pt = ({double x, double y});

// ── Constantes de dimensão ──────────────────────────────────────────────────

const _maxMarkerCandidates = 8;
const _minMarkerAreaRatio = 0.00001;
const _maxMarkerAreaRatio = 0.002;
const _minContrastRatio = 1.8;
const _minComboScore = 0.38;
const _maxSizeVariation = 1.2;
const _maxParallelAngleDeg = 20.0;
const _maxEdgeRatioDiff = 0.45;
const _a4Ratio = 297.0 / 210.0;

const _dpi = 150.0;

/// Largura da página alinhada a 150 DPI (~1240 px).
final int pageWidth = (21.0 / 2.54 * _dpi).round();

/// Altura da página alinhada a 150 DPI (~1754 px).
final int pageHeight = (29.7 / 2.54 * _dpi).round();

/// Tamanho do marcador em pixels a 150 DPI (~47.2 px).
const anchorSize = 0.8 / 2.54 * _dpi;

const _anchorInset = 0.7 / 2.54 * _dpi;

/// Coordenadas dos centros dos 4 fiduciais na página padrão (150 DPI).
List<Pt> anchorTargets() {
  const i = _anchorInset;
  final w = pageWidth.toDouble(), h = pageHeight.toDouble();
  return [
    (x: i, y: i),
    (x: w - i, y: i),
    (x: w - i, y: h - i),
    (x: i, y: h - i),
  ];
}

const _dpiHd = 300.0;

/// Largura da página HD a 300 DPI (~2480 px).
final int pageWidthHd = (21.0 / 2.54 * _dpiHd).round();

/// Altura da página HD a 300 DPI (~3508 px).
final int pageHeightHd = (29.7 / 2.54 * _dpiHd).round();

const anchorSizeHd = 0.8 / 2.54 * _dpiHd;
const _anchorInsetHd = 0.7 / 2.54 * _dpiHd;

/// Coordenadas dos centros dos 4 fiduciais na página HD (300 DPI).
List<Pt> anchorTargetsHd() {
  const i = _anchorInsetHd;
  final w = pageWidthHd.toDouble(), h = pageHeightHd.toDouble();
  return [
    (x: i, y: i),
    (x: w - i, y: i),
    (x: w - i, y: h - i),
    (x: i, y: h - i),
  ];
}

// ── Foco ────────────────────────────────────────────────────────────────────

final int _regionTop = (pageHeight * 0.56).toInt();
const _regionMarginX = 40.0;
const _regionMarginBottom = 60.0;
const minFocus = 0.5;
const _referenceAnchorSpan = 385.0;

/// Mede a nitidez (foco) da região do quadro de respostas.
///
/// Calcula a variância do Laplaciano normalizada pela variância de
/// intensidade na região das bolinhas (metade inferior da página).
double focusScore(cv.Mat gray, List<Pt> anchors) {
  final toFrame = _homography(anchorTargets(), anchors);
  if (toFrame == null) return 0;
  final w = pageWidth.toDouble(), h = pageHeight.toDouble();
  final top = _regionTop.toDouble();
  final polygon = [
    _apply(toFrame, (x: _regionMarginX, y: top)),
    _apply(toFrame, (x: w - _regionMarginX, y: top)),
    _apply(toFrame, (x: w - _regionMarginX, y: h - _regionMarginBottom)),
    _apply(toFrame, (x: _regionMarginX, y: h - _regionMarginBottom)),
  ];

  final xs = polygon.map((p) => p.x.truncate()),
      ys = polygon.map((p) => p.y.truncate());
  final x0 = math.max(xs.reduce(math.min), 0);
  final y0 = math.max(ys.reduce(math.min), 0);
  final x1 = math.min(xs.reduce(math.max) + 1, gray.cols);
  final y1 = math.min(ys.reduce(math.max) + 1, gray.rows);
  if (x1 - x0 < 16 || y1 - y0 < 16) return 0;

  final view = recorte(gray, (x: x0, y: y0, width: x1 - x0, height: y1 - y0));
  final crop = view.clone();
  view.dispose();
  final mask = cv.Mat.zeros(crop.rows, crop.cols, cv.MatType.CV_8UC1);

  final pontos = [
    for (final p in polygon)
      cv.Point((p.x - x0).truncate(), (p.y - y0).truncate()),
  ];
  final contorno = cv.VecPoint.fromList(pontos);
  final pts = cv.VecVecPoint.fromVecPoint(contorno);
  for (final p in pontos) {
    p.dispose();
  }
  contorno.dispose();
  final branco = cv.Scalar.all(255);
  cv.fillPoly(mask, pts, branco);
  branco.dispose();
  final eroded = cv.erode(mask, pincel(5, 5));
  try {
    if (cv.countNonZero(eroded) < 256) return 0;
    final lap = cv.laplacian(crop, cv.MatType.CV_64F);
    final (lapMedia, lapStd) = cv.meanStdDev(lap, mask: eroded);
    final (intMedia, intStd) = cv.meanStdDev(crop, mask: eroded);
    lap.dispose();
    final lapVar = lapStd.val1 * lapStd.val1;
    final intVar = intStd.val1 * intStd.val1;
    for (final s in [lapMedia, lapStd, intMedia, intStd]) {
      s.dispose();
    }
    return lapVar / math.max(intVar, 1.0);
  } finally {
    for (final m in [crop, mask, eroded]) {
      m.dispose();
    }
    pts.dispose();
  }
}

/// Foco mínimo aceitável ajustado pela escala dos anchors.
double minimumFocus(List<Pt> anchors) {
  final span = _dist(anchors[0], anchors[1]);
  final scale = math.max(span / _referenceAnchorSpan, 1.0);
  return minFocus / (scale * scale);
}

// ── Detecção dos 4 marcadores ───────────────────────────────────────────────

class _Marker {
  final Pt center;
  final double size;
  final double quality;
  const _Marker(this.center, this.size, this.quality);
}

/// Busca os 4 marcadores quadrados nos cantos da imagem.
///
/// Retorna 4 pontos [TL, TR, BR, BL] ou null se não encontrar
/// uma combinação válida com boa condição de homografia.
List<Pt>? findA4Quad(cv.Mat gray) {
  final candidates = _extractMarkerCandidates(gray);
  if (candidates.length < 4) return null;

  final frameArea = gray.rows * gray.cols.toDouble();
  final groups = <(double score, double area, List<Pt> points)>[];
  final n = candidates.length;
  for (var a = 0; a < n; a++) {
    for (var b = a + 1; b < n; b++) {
      for (var c = b + 1; c < n; c++) {
        for (var d = c + 1; d < n; d++) {
          final group = [candidates[a], candidates[b], candidates[c], candidates[d]];
          final scored = _scoreGroup(group, frameArea);
          if (scored != null) groups.add(scored);
        }
      }
    }
  }
  if (groups.isEmpty) return null;

  groups.sort((p, q) {
    final s = q.$1.compareTo(p.$1);
    return s != 0 ? s : q.$2.compareTo(p.$2);
  });
  for (final g in groups.take(8)) {
    final condition = _homographyCondition(g.$3);
    if (condition.isFinite && condition <= 1e4) return g.$3;
  }
  return null;
}

List<_Marker> _extractMarkerCandidates(cv.Mat gray) {
  final frameArea = gray.rows * gray.cols.toDouble();
  final minimumArea = frameArea * _minMarkerAreaRatio;
  final maximumArea = frameArea * _maxMarkerAreaRatio;

  final denoised = cv.medianBlur(gray, 5);
  final (_, threshold) =
      cv.threshold(denoised, 0, 255, cv.THRESH_BINARY_INV | cv.THRESH_OTSU);
  final mask = cv.morphologyEx(threshold, cv.MORPH_CLOSE, pincel(3, 3));
  final (contours, hierarchy) =
      cv.findContours(mask, cv.RETR_LIST, cv.CHAIN_APPROX_SIMPLE);

  final coarse = <(cv.VecPoint, double area, int w, int h, double aspect)>[];
  for (var i = 0; i < contours.length; i++) {
    final contour = contours[i];
    final area = cv.contourArea(contour);
    if (area < minimumArea || area > maximumArea) continue;
    final rect = caixaDe(contour);
    if (math.min(rect.width, rect.height) < 4) continue;
    final aspect = rect.width / rect.height;
    if (aspect < 0.55 || aspect > 1.8) continue;
    coarse.add((contour, area, rect.width, rect.height, aspect));
  }
  coarse.sort((p, q) => q.$2.compareTo(p.$2));

  final candidates = <_Marker>[];
  for (final (contour, area, w, h, aspect) in coarse.take(80)) {
    final perimeter = cv.arcLength(contour, true);
    if (perimeter <= 0) continue;

    final xy = coordenadas(contour);
    final points = [
      for (var k = 0; k < xy.length; k += 2)
        (x: xy[k].toDouble(), y: xy[k + 1].toDouble()),
    ];
    final hullArea = _polygonArea(_convexHull(points));
    final solidity = hullArea > 0 ? area / hullArea : 0.0;
    final rectangularity = area / math.max(w * h, 1);
    final circularity = 4.0 * math.pi * area / (perimeter * perimeter);

    final poligono = cv.approxPolyDP(contour, 0.04 * perimeter, true);
    final vertexCount = poligono.length;
    poligono.dispose();

    final squareScore = math.exp(-math.log(aspect).abs());
    final vertexScore = vertexCount == 4
        ? 1.0
        : (vertexCount == 5 || vertexCount == 6)
            ? 0.75
            : (vertexCount == 7 || vertexCount == 8)
                ? 0.4
                : 0.15;
    final circularityScore = ((0.98 - circularity) / 0.28).clamp(0.0, 1.0);
    final quality = 0.24 * squareScore +
        0.22 * rectangularity.clamp(0.0, 1.0) +
        0.20 * solidity.clamp(0.0, 1.0) +
        0.27 * vertexScore +
        0.07 * circularityScore;

    final rect = caixaDe(contour);
    final pad = math.max(rect.width, rect.height) ~/ 2;
    final x1 = math.max(0, rect.x - pad);
    final y1 = math.max(0, rect.y - pad);
    final x2 = math.min(gray.cols, rect.x + rect.width + pad);
    final y2 = math.min(gray.rows, rect.y + rect.height + pad);
    if (x2 > x1 && y2 > y1 && rect.width > 0 && rect.height > 0) {
      final roi = recorte(gray, (x: x1, y: y1, width: x2 - x1, height: y2 - y1));
      final inner = recorte(gray, rect);
      final meanOuter = media(roi);
      final meanInner = media(inner);
      roi.dispose();
      inner.dispose();
      if (meanInner > 0 && meanOuter / math.max(meanInner, 1.0) < _minContrastRatio) {
        continue;
      }
    }

    final center = _polygonCentroid(points);
    if (center == null) continue;
    final size = math.sqrt(w * h.toDouble());
    final candidate = _Marker(center, size, quality);
    final dup = candidates.indexWhere(
      (e) => _dist(e.center, center) < 0.45 * math.max(e.size, size),
    );
    if (dup < 0) {
      candidates.add(candidate);
    } else if (quality > candidates[dup].quality) {
      candidates[dup] = candidate;
    }
  }

  for (final m in [denoised, threshold, mask]) {
    m.dispose();
  }
  contours.dispose();
  hierarchy.dispose();

  candidates.sort((p, q) => q.quality.compareTo(p.quality));
  return candidates.take(_maxMarkerCandidates).toList();
}

(double, double, List<Pt>)? _scoreGroup(List<_Marker> group, double frameArea) {
  final ordered = _reorderPoints([for (final m in group) m.center]);
  final v = ordered;
  for (var i = 0; i < 4; i++) {
    for (var j = i + 1; j < 4; j++) {
      if (v[i].x == v[j].x && v[i].y == v[j].y) return null;
    }
  }

  final cross = <double>[];
  for (var i = 0; i < 4; i++) {
    final a = v[i], b = v[(i + 1) % 4], c = v[(i + 2) % 4];
    cross.add((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x));
  }
  if (cross.any((x) => x <= 0) && cross.any((x) => x >= 0)) return null;

  final area = _polygonArea(v);
  final areaRatio = area / frameArea;
  if (areaRatio < 0.03 || areaRatio > 0.95) return null;

  final vectors = <Pt>[];
  final edges = <double>[];
  for (var i = 0; i < 4; i++) {
    final dx = v[(i + 1) % 4].x - v[i].x;
    final dy = v[(i + 1) % 4].y - v[i].y;
    edges.add(math.sqrt(dx * dx + dy * dy));
    vectors.add((x: dx, y: dy));
  }
  final meanWidth = (edges[0] + edges[2]) / 2;
  final meanHeight = (edges[1] + edges[3]) / 2;
  final aspect = meanWidth > 0 ? meanHeight / meanWidth : 0.0;
  if (aspect < 1.05 || aspect > 2.2) return null;

  if (_angleBetween(vectors[0], vectors[2]) > _maxParallelAngleDeg ||
      _angleBetween(vectors[1], vectors[3]) > _maxParallelAngleDeg) {
    return null;
  }

  final ratioW = (edges[0] - edges[2]).abs() / math.max(meanWidth, 1.0);
  final ratioH = (edges[1] - edges[3]).abs() / math.max(meanHeight, 1.0);
  if (ratioW > _maxEdgeRatioDiff || ratioH > _maxEdgeRatioDiff) return null;

  final logs = [for (final m in group) math.log(m.size)];
  final meanLog = logs.reduce((a, b) => a + b) / 4;
  final sizeVariation = math.sqrt(
    logs.map((l) => (l - meanLog) * (l - meanLog)).reduce((a, b) => a + b) / 4,
  );
  if (sizeVariation > _maxSizeVariation) return null;

  final markerQuality = group.map((m) => m.quality).reduce((a, b) => a + b) / 4;
  final aspectQuality = math.exp(-math.log(aspect / _a4Ratio).abs());
  final sizeQuality = math.exp(-0.5 * sizeVariation);
  final score =
      0.38 * markerQuality + 0.24 * aspectQuality + 0.28 * sizeQuality + 0.10 * areaRatio;
  if (score < _minComboScore) return null;
  return (score, area, ordered);
}

// ── Validação de página alinhada ────────────────────────────────────────────

/// Verifica se os 4 fiduciais estão presentes nos cantos da página.
///
/// Retorna uma lista de 4 booleans [TL, TR, BR, BL].
List<bool> quadradosNosCantos(cv.Mat gray) {
  const lado = anchorSize;
  final janela = (lado * 2.6).round();
  return [
    for (final t in anchorTargets())
      () {
        final x0 = (t.x - janela / 2).round().clamp(0, gray.cols - janela);
        final y0 = (t.y - janela / 2).round().clamp(0, gray.rows - janela);
        final roi = gray.region(cv.Rect(x0, y0, janela, janela));
        final w = roi.clone();
        roi.dispose();
        final (_, otsu) =
            cv.threshold(w, 0, 255, cv.THRESH_BINARY_INV | cv.THRESH_OTSU);

        final kernel = cv.getStructuringElement(cv.MORPH_RECT, (5, 5));
        final bin = cv.morphologyEx(otsu, cv.MORPH_OPEN, kernel);
        otsu.dispose();
        kernel.dispose();
        final (cs, hier) =
            cv.findContours(bin, cv.RETR_EXTERNAL, cv.CHAIN_APPROX_SIMPLE);
        var achou = false;
        try {
          final claro = cv.mean(w).val1;
          for (var i = 0; i < cs.length && !achou; i++) {
            final area = cv.contourArea(cs[i]);
            if (area < lado * lado * 0.45 || area > lado * lado * 1.8) continue;
            final r = cv.boundingRect(cs[i]);
            final aspecto = r.width / r.height;
            if (aspecto < 0.6 || aspecto > 1.6) continue;
            if (area / (r.width * r.height) < 0.7) continue;
            final cx = x0 + r.x + r.width / 2, cy = y0 + r.y + r.height / 2;
            if ((cx - t.x).abs() > lado * 0.35 || (cy - t.y).abs() > lado * 0.35) {
              continue;
            }
            final dentro = w.region(r);
            final escuro = cv.mean(dentro).val1 < claro * 0.75;
            dentro.dispose();
            achou = escuro;
          }
        } finally {
          w.dispose();
          bin.dispose();
          cs.dispose();
          hier.dispose();
        }
        return achou;
      }(),
  ];
}

/// Verifica se a imagem já é uma página alinhada (dimensões + fiduciais).
bool paginaJaAlinhada(cv.Mat gray) =>
    gray.cols == pageWidth &&
    gray.rows == pageHeight &&
    quadradosNosCantos(gray).every((ok) => ok);

// ── Geometria auxiliar ──────────────────────────────────────────────────────

double _dist(Pt a, Pt b) =>
    math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

double _polygonArea(List<Pt> p) {
  var s = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    s += a.x * b.y - b.x * a.y;
  }
  return s.abs() / 2;
}

Pt? _polygonCentroid(List<Pt> p) {
  var a = 0.0, cx = 0.0, cy = 0.0;
  for (var i = 0; i < p.length; i++) {
    final p0 = p[i], p1 = p[(i + 1) % p.length];
    final cross = p0.x * p1.y - p1.x * p0.y;
    a += cross;
    cx += (p0.x + p1.x) * cross;
    cy += (p0.y + p1.y) * cross;
  }
  if (a == 0) return null;
  return (x: cx / (3 * a), y: cy / (3 * a));
}

List<Pt> _convexHull(List<Pt> points) {
  if (points.length < 3) return points;
  final p = [...points]
    ..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));
  double cross(Pt o, Pt a, Pt b) =>
      (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
  final lower = <Pt>[];
  for (final q in p) {
    while (lower.length >= 2 && cross(lower[lower.length - 2], lower.last, q) <= 0) {
      lower.removeLast();
    }
    lower.add(q);
  }
  final upper = <Pt>[];
  for (final q in p.reversed) {
    while (upper.length >= 2 && cross(upper[upper.length - 2], upper.last, q) <= 0) {
      upper.removeLast();
    }
    upper.add(q);
  }
  return [
    ...lower.sublist(0, lower.length - 1),
    ...upper.sublist(0, upper.length - 1),
  ];
}

List<Pt> _reorderPoints(List<Pt> p) {
  int argBy(double Function(Pt) f, bool max) {
    var best = 0;
    for (var i = 1; i < p.length; i++) {
      if (max ? f(p[i]) > f(p[best]) : f(p[i]) < f(p[best])) best = i;
    }
    return best;
  }

  double sum(Pt q) => q.x + q.y;
  double diff(Pt q) => q.y - q.x;
  Pt trunc(Pt q) => (x: q.x.truncateToDouble(), y: q.y.truncateToDouble());
  return [
    trunc(p[argBy(sum, false)]),
    trunc(p[argBy(diff, false)]),
    trunc(p[argBy(sum, true)]),
    trunc(p[argBy(diff, true)]),
  ];
}

double _angleBetween(Pt a, Pt b) {
  final na = math.max(math.sqrt(a.x * a.x + a.y * a.y), 1e-6);
  final nb = math.max(math.sqrt(b.x * b.x + b.y * b.y), 1e-6);
  final cos = ((a.x * b.x + a.y * b.y) / (na * nb)).abs().clamp(0.0, 1.0);
  return math.acos(cos) * 180 / math.pi;
}

// ── Homografia ──────────────────────────────────────────────────────────────

double _homographyCondition(List<Pt> points) {
  final (source, sourceT) = _normalizePoints(points);
  const destination = <Pt>[
    (x: 0, y: 0),
    (x: 1, y: 0),
    (x: 1, y: _a4Ratio),
    (x: 0, y: _a4Ratio),
  ];
  final (normDest, destT) = _normalizePoints(destination);
  final hn = _homography(source, normDest);
  if (hn == null || hn.any((x) => !x.isFinite)) return double.infinity;

  final condition = _condition3x3(hn);
  final destInv = _inverse3x3(destT);
  if (destInv == null) return double.infinity;
  final h = _mul3x3(_mul3x3(destInv, hn), sourceT);
  if (h.any((x) => !x.isFinite)) return double.infinity;

  for (var i = 0; i < 4; i++) {
    final p = _apply(h, points[i]);
    if (_dist(p, destination[i]) > 0.35) return double.infinity;
  }
  return condition;
}

(List<Pt>, List<double>) _normalizePoints(List<Pt> points) {
  final cx = points.map((p) => p.x).reduce((a, b) => a + b) / points.length;
  final cy = points.map((p) => p.y).reduce((a, b) => a + b) / points.length;
  final meanDistance =
      points.map((p) => _dist(p, (x: cx, y: cy))).reduce((a, b) => a + b) /
          points.length;
  final s = math.sqrt2 / math.max(meanDistance, 1e-6);
  final t = [s, 0.0, -s * cx, 0.0, s, -s * cy, 0.0, 0.0, 1.0];
  return ([for (final p in points) (x: s * p.x - s * cx, y: s * p.y - s * cy)], t);
}

List<double>? _homography(List<Pt> src, List<Pt> dst) {
  final a = List.generate(8, (_) => List<double>.filled(9, 0));
  for (var i = 0; i < 4; i++) {
    final x = src[i].x, y = src[i].y, u = dst[i].x, v = dst[i].y;
    a[2 * i].setAll(0, [x, y, 1, 0, 0, 0, -u * x, -u * y, u]);
    a[2 * i + 1].setAll(0, [0, 0, 0, x, y, 1, -v * x, -v * y, v]);
  }
  for (var col = 0; col < 8; col++) {
    var pivot = col;
    for (var r = col + 1; r < 8; r++) {
      if (a[r][col].abs() > a[pivot][col].abs()) pivot = r;
    }
    if (a[pivot][col].abs() < 1e-12) return null;
    final tmp = a[col];
    a[col] = a[pivot];
    a[pivot] = tmp;
    for (var r = 0; r < 8; r++) {
      if (r == col) continue;
      final f = a[r][col] / a[col][col];
      for (var c = col; c < 9; c++) {
        a[r][c] -= f * a[col][c];
      }
    }
  }
  return [for (var i = 0; i < 8; i++) a[i][8] / a[i][i], 1.0];
}

Pt _apply(List<double> h, Pt p) {
  final w = h[6] * p.x + h[7] * p.y + h[8];
  return (
    x: (h[0] * p.x + h[1] * p.y + h[2]) / w,
    y: (h[3] * p.x + h[4] * p.y + h[5]) / w,
  );
}

List<double> _mul3x3(List<double> a, List<double> b) => [
      for (var r = 0; r < 3; r++)
        for (var c = 0; c < 3; c++)
          a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c],
    ];

List<double>? _inverse3x3(List<double> m) {
  final det = m[0] * (m[4] * m[8] - m[5] * m[7]) -
      m[1] * (m[3] * m[8] - m[5] * m[6]) +
      m[2] * (m[3] * m[7] - m[4] * m[6]);
  if (det.abs() < 1e-15) return null;
  return [
    (m[4] * m[8] - m[5] * m[7]) / det,
    (m[2] * m[7] - m[1] * m[8]) / det,
    (m[1] * m[5] - m[2] * m[4]) / det,
    (m[5] * m[6] - m[3] * m[8]) / det,
    (m[0] * m[8] - m[2] * m[6]) / det,
    (m[2] * m[3] - m[0] * m[5]) / det,
    (m[3] * m[7] - m[4] * m[6]) / det,
    (m[1] * m[6] - m[0] * m[7]) / det,
    (m[0] * m[4] - m[1] * m[3]) / det,
  ];
}

double _condition3x3(List<double> h) {
  final m = List.generate(
    3,
    (r) => List.generate(3, (c) {
      var s = 0.0;
      for (var k = 0; k < 3; k++) {
        s += h[k * 3 + r] * h[k * 3 + c];
      }
      return s;
    }),
  );
  for (var sweep = 0; sweep < 50; sweep++) {
    var off = 0.0;
    for (var p = 0; p < 3; p++) {
      for (var q = p + 1; q < 3; q++) {
        off += m[p][q] * m[p][q];
      }
    }
    if (off < 1e-24) break;
    for (var p = 0; p < 3; p++) {
      for (var q = p + 1; q < 3; q++) {
        if (m[p][q].abs() < 1e-300) continue;
        final theta = (m[q][q] - m[p][p]) / (2 * m[p][q]);
        final t = theta == 0
            ? 1.0
            : theta.sign / (theta.abs() + math.sqrt(theta * theta + 1));
        final c = 1 / math.sqrt(t * t + 1), s = t * c;
        for (var k = 0; k < 3; k++) {
          final mkp = m[k][p], mkq = m[k][q];
          m[k][p] = c * mkp - s * mkq;
          m[k][q] = s * mkp + c * mkq;
        }
        for (var k = 0; k < 3; k++) {
          final mpk = m[p][k], mqk = m[q][k];
          m[p][k] = c * mpk - s * mqk;
          m[q][k] = s * mpk + c * mqk;
        }
      }
    }
  }
  final eig = [m[0][0], m[1][1], m[2][2]];
  final maxE = eig.reduce(math.max), minE = eig.reduce(math.min);
  if (minE <= 0) return double.infinity;
  return math.sqrt(maxE / minE);
}
