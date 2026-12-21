/// Detecção e retificação da folha de gabarito.
///
/// Pipeline principal:
/// 1. Tenta detectar pela borda do papel (candidatos de documento)
/// 2. Fallback: busca direto pelos 4 marcadores quadrados
/// 3. Para cada caminho, localiza os fiduciais nos cantos
/// 4. Determina orientação (qual lado é o de baixo)
/// 5. Retifica com homografia para página plana
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'nativo.dart';
import 'opencv.dart' as cv;

import 'scanner_service.dart' show detectDocumentCandidates, orderPoints;
import 'anchor_detector.dart'
    show
        Pt,
        anchorTargets,
        anchorTargetsHd,
        findA4Quad,
        pageWidth,
        pageHeight,
        pageWidthHd,
        pageHeightHd;

/// Resultado da detecção: contém os 4 cantos do papel e opcionalmente
/// os 4 centros dos fiduciais.
class SheetDetection {
  final List<Pt> paper;
  final List<Pt>? anchors;
  const SheetDetection(this.paper, this.anchors);
}

// ── Constantes ──────────────────────────────────────────────────────────────

const _miniW = 600;
const _miniH = 848;

const _windowW = 0.17;
const _windowH = 0.12;
const _minAnchorArea = 100.0;
const _maxAnchorArea = 2200.0;

const _minAnchorsFound = 3;
const _borderMargin = 3.0;
const _paperDetectWidth = 360;

// ── API pública ─────────────────────────────────────────────────────────────

/// Detecta a folha de gabarito na imagem grayscale.
///
/// Retorna null se não encontrar papel nem marcadores.
SheetDetection? detectSheet(cv.Mat gray) {
  final byPaper = _detectByPaper(gray);
  if (byPaper?.anchors != null) return byPaper;

  final achados = findA4Quad(gray);
  if (achados == null) return byPaper;

  final anchors = _corrigeQuadradoFora(gray, achados, null, null) ?? achados;
  return SheetDetection(_paperFromAnchors(anchors), anchors);
}

/// Detecta se a imagem já é uma página alinhada (sem perspectiva).
SheetDetection? detectAlignedPage(cv.Mat gray) {
  final d = _detectWithPaper(gray, _cantosDaImagem(gray), true);
  final anchors = d?.anchors;
  if (anchors == null) return null;
  final limite = gray.cols * 0.08;
  for (final c in _cantosDaImagem(gray)) {
    final perto = anchors.any(
      (p) =>
          math.sqrt(math.pow(p.x - c.x, 2) + math.pow(p.y - c.y, 2)) < limite,
    );
    if (!perto) return null;
  }
  return d;
}

/// Refina as bordas do papel por análise de gradiente perpendicular.
List<Pt> refinarPapel(cv.Mat gray, List<Pt> paper) {
  if (paper.length != 4) return paper;
  final borrada = cv.gaussianBlur(gray, (5, 5), 0);
  final img = Uint8List.fromList(borrada.data);
  final w = borrada.cols, h = borrada.rows;
  borrada.dispose();

  final cx = paper.fold(0.0, (s, p) => s + p.x) / 4;
  final cy = paper.fold(0.0, (s, p) => s + p.y) / 4;
  final retas = <(double, double, double)?>[
    for (var i = 0; i < 4; i++)
      _retaDaBorda(img, w, h, paper[i], paper[(i + 1) % 4], cx, cy),
  ];
  final diag = math.sqrt(
    math.pow(paper[2].x - paper[0].x, 2) + math.pow(paper[2].y - paper[0].y, 2),
  );
  final folga = math.max(8.0, diag * 0.03);
  return [
    for (var i = 0; i < 4; i++)
      () {
        final a = retas[(i + 3) % 4], b = retas[i];
        if (a == null || b == null) return paper[i];
        final c = _cruzamento(a, b);
        if (c == null) return paper[i];
        final d = math.sqrt(
          math.pow(c.x - paper[i].x, 2) + math.pow(c.y - paper[i].y, 2),
        );
        return d <= folga ? c : paper[i];
      }(),
  ];
}

/// Retifica para página padrão 150 DPI (1240×1754).
cv.Mat rectifySheet(cv.Mat image, SheetDetection d) {
  final from = d.anchors ?? d.paper;
  final to = d.anchors != null
      ? anchorTargets()
      : _miniCornersFor(pageWidth, pageHeight);
  final src = cv.VecPoint2f.fromList([
    for (final p in from) cv.Point2f(p.x, p.y),
  ]);
  final dst = cv.VecPoint2f.fromList([
    for (final p in to) cv.Point2f(p.x, p.y),
  ]);
  final m = cv.getPerspectiveTransform2f(src, dst);
  final page = cv.warpPerspective(
    image,
    m,
    (pageWidth, pageHeight),
    flags: cv.INTER_CUBIC,
    borderMode: cv.BORDER_REPLICATE,
  );
  m.dispose();
  src.dispose();
  dst.dispose();
  return page;
}

/// Retifica para página HD 300 DPI (2480×3508).
cv.Mat rectifySheetHd(cv.Mat image, SheetDetection d) {
  final from = d.anchors ?? d.paper;
  final to = d.anchors != null
      ? anchorTargetsHd()
      : _miniCornersFor(pageWidthHd, pageHeightHd);
  final src = cv.VecPoint2f.fromList([
    for (final p in from) cv.Point2f(p.x, p.y),
  ]);
  final dst = cv.VecPoint2f.fromList([
    for (final p in to) cv.Point2f(p.x, p.y),
  ]);
  final m = cv.getPerspectiveTransform2f(src, dst);
  final page = cv.warpPerspective(
    image,
    m,
    (pageWidthHd, pageHeightHd),
    flags: cv.INTER_CUBIC,
    borderMode: cv.BORDER_REPLICATE,
  );
  m.dispose();
  src.dispose();
  dst.dispose();
  return page;
}

/// Pontos de referência para cálculo de foco.
List<Pt> focusReference(SheetDetection d) {
  if (d.anchors != null) return d.anchors!;
  final toFrame =
      _homography(_miniCornersFor(pageWidth, pageHeight), d.paper);
  if (toFrame == null) return d.paper;
  return [for (final t in anchorTargets()) _apply(toFrame, t)];
}

/// Escala uma detecção por um fator.
SheetDetection scaleDetection(SheetDetection d, double factor) =>
    SheetDetection(
      [for (final p in d.paper) (x: p.x * factor, y: p.y * factor)],
      d.anchors == null
          ? null
          : [for (final p in d.anchors!) (x: p.x * factor, y: p.y * factor)],
    );

// ── Detecção por papel ──────────────────────────────────────────────────────

SheetDetection? _detectByPaper(cv.Mat gray) {
  SheetDetection? semQuadrados;
  for (final (paper, onBorder) in _findPapers(gray)) {
    final d = _detectWithPaper(gray, paper, onBorder);
    if (d == null) continue;
    if (d.anchors != null) {
      return SheetDetection(refinarPapel(gray, d.paper), d.anchors);
    }
    semQuadrados ??= d;
  }
  return semQuadrados;
}

SheetDetection? _detectWithPaper(
    cv.Mat gray, List<Pt> paper, bool onBorder) {
  final toMini = _homography(paper, _miniCorners);
  final fromMini = _homography(_miniCorners, paper);
  if (toMini == null || fromMini == null) return null;
  final mini = _warp(gray, paper, _miniW, _miniH);
  try {
    final found = <Pt?>[
      for (var corner = 0; corner < 4; corner++)
        () {
          final p = _anchorNearPoint(
            gray,
            paper[corner],
            paper[(corner + 1) % 4],
            paper[(corner + 3) % 4],
          );
          return p != null ? _apply(toMini, p) : _anchorNearCorner(mini, corner);
        }(),
    ];
    if (found.whereType<Pt>().length < _minAnchorsFound) return null;

    final missing = found.indexWhere((p) => p == null);
    if (missing >= 0) {
      final a = found[(missing + 1) % 4]!,
          b = found[(missing + 2) % 4]!,
          c = found[(missing + 3) % 4]!;
      final guessMini = (x: a.x + c.x - b.x, y: a.y + c.y - b.y);
      final guess = _apply(fromMini, guessMini);
      final inImage = _anchorNearPoint(
        gray,
        guess,
        _apply(fromMini, a),
        _apply(fromMini, c),
      );
      if (inImage != null) {
        found[missing] = _apply(toMini, inImage);
      } else if (_naBeira(
        gray,
        guess,
        _apply(fromMini, a),
        _apply(fromMini, c),
      )) {
        found[missing] = guessMini;
      }
    }

    if (onBorder && found.any((p) => p == null)) return null;

    if (found.every((p) => p != null)) {
      final noFoto = [for (final p in found) _apply(fromMini, p!)];
      final corrigido = _corrigeQuadradoFora(gray, noFoto, toMini, fromMini);
      if (corrigido != null) {
        for (var i = 0; i < 4; i++) {
          found[i] = _apply(toMini, corrigido[i]);
        }
      }
    }

    double dist(Pt a, Pt b) =>
        math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
    final largura = dist(paper[0], paper[1]) + dist(paper[3], paper[2]);
    final altura = dist(paper[0], paper[3]) + dist(paper[1], paper[2]);
    final k = _bottomSide(
      mini,
      altura > largura * 1.2
          ? false
          : (largura > altura * 1.2 ? true : null),
    );
    final paperUp = _rotate(paper, k);
    final anchorsMini = _rotate(found, k);
    final anchors = anchorsMini.every((p) => p != null)
        ? [for (final p in anchorsMini) _apply(fromMini, p!)]
        : null;
    return SheetDetection(paperUp, anchors);
  } finally {
    mini.dispose();
  }
}

final _miniCorners = <Pt>[
  (x: 0, y: 0),
  (x: _miniW - 1.0, y: 0),
  (x: _miniW - 1.0, y: _miniH - 1.0),
  (x: 0, y: _miniH - 1.0),
];

List<(List<Pt>, bool)> _findPapers(cv.Mat gray) {
  final scale =
      gray.cols > _paperDetectWidth ? _paperDetectWidth / gray.cols : 1.0;
  final small = scale < 1
      ? cv.resize(gray, (0, 0),
          fx: scale, fy: scale, interpolation: cv.INTER_AREA)
      : gray.clone();
  final bgr = cv.cvtColor(small, cv.COLOR_GRAY2BGR);
  List<List<List<double>>> candidates;
  try {
    candidates = detectDocumentCandidates(bgr, limite: 3);
  } catch (_) {
    candidates = const [];
  } finally {
    small.dispose();
    bgr.dispose();
  }
  final w = gray.cols - 1.0, h = gray.rows - 1.0;
  return [
    ..._paperCandidates(candidates, scale, w, h),
    (_cantosDaImagem(gray), true),
  ];
}

List<Pt> _paperFromAnchors(List<Pt> anchors) {
  final toFrame = _homography(anchorTargets(), anchors);
  if (toFrame == null) return anchors;
  return [
    for (final c in _miniCornersFor(pageWidth, pageHeight))
      _apply(toFrame, c),
  ];
}

List<Pt> _cantosDaImagem(cv.Mat gray) {
  final w = gray.cols - 1.0, h = gray.rows - 1.0;
  return [
    (x: 0.0, y: 0.0),
    (x: w, y: 0.0),
    (x: w, y: h),
    (x: 0.0, y: h),
  ];
}

List<(List<Pt>, bool)> _paperCandidates(
    List<List<List<double>>> candidates, double scale, double w, double h) {
  return [
    for (final corners in candidates)
      () {
        final pts = [
          for (final c in orderPoints(corners))
            (x: c[0] / scale, y: c[1] / scale),
        ];
        final onBorder = pts.any(
          (p) =>
              p.x < _borderMargin ||
              p.y < _borderMargin ||
              p.x > w - _borderMargin ||
              p.y > h - _borderMargin,
        );
        return (pts, onBorder);
      }(),
  ];
}

// ── Busca de âncora perto de um canto ───────────────────────────────────────

Pt? _anchorNearCorner(cv.Mat mini, int corner) {
  final ww = (_miniW * _windowW).round(), wh = (_miniH * _windowH).round();
  final x0 = (corner == 1 || corner == 2) ? _miniW - ww : 0;
  final y0 = (corner == 2 || corner == 3) ? _miniH - wh : 0;
  final view = recorte(mini, (x: x0, y: y0, width: ww, height: wh));
  final window = view.clone();
  view.dispose();
  final (_, binary) = cv.threshold(
    window,
    0,
    255,
    cv.THRESH_BINARY_INV | cv.THRESH_OTSU,
  );
  final (contours, hierarchy) = cv.findContours(
    binary,
    cv.RETR_EXTERNAL,
    cv.CHAIN_APPROX_SIMPLE,
  );
  final cornerPt = (
    x: (corner == 1 || corner == 2) ? ww.toDouble() : 0.0,
    y: (corner == 2 || corner == 3) ? wh.toDouble() : 0.0,
  );

  Pt? best;
  var bestDist = double.infinity;
  try {
    for (var i = 0; i < contours.length; i++) {
      final c = contours[i];
      final area = cv.contourArea(c);
      if (area < _minAnchorArea || area > _maxAnchorArea) continue;
      final r = caixaDe(c);
      final aspect = r.width / r.height;
      if (aspect < 0.5 || aspect > 2.0) continue;
      if (area / (r.width * r.height) < 0.6) continue;
      if (!_formaDeQuadrado(c, area)) continue;

      final direita = corner == 1 || corner == 2,
          baixo = corner == 2 || corner == 3;
      if ((r.x <= 0 && direita) ||
          (r.x + r.width >= ww && !direita) ||
          (r.y <= 0 && baixo) ||
          (r.y + r.height >= wh && !baixo)) {
        continue;
      }
      final colado = (r.x <= 0 && !direita) ||
          (r.x + r.width >= ww && direita) ||
          (r.y <= 0 && !baixo) ||
          (r.y + r.height >= wh && baixo);
      if (colado && (aspect < 0.6 || aspect > 1.6)) continue;
      final center = (x: r.x + r.width / 2, y: r.y + r.height / 2);
      if (!_isDark(window, r)) continue;
      final d = math.sqrt(
        math.pow(center.x - cornerPt.x, 2) +
            math.pow(center.y - cornerPt.y, 2),
      );
      if (d < bestDist) {
        bestDist = d;
        best = center;
      }
    }
  } finally {
    window.dispose();
    binary.dispose();
    contours.dispose();
    hierarchy.dispose();
  }
  return best == null ? null : (x: best.x + x0, y: best.y + y0);
}

// ── Busca de âncora perto de um ponto ───────────────────────────────────────

Pt? _anchorNearPoint(cv.Mat gray, Pt guess, Pt a, Pt c) {
  final side = (math.sqrt(
              math.pow(guess.x - a.x, 2) + math.pow(guess.y - a.y, 2)) +
          math.sqrt(
              math.pow(guess.x - c.x, 2) + math.pow(guess.y - c.y, 2))) /
      2;
  final expected = side * 0.042;
  final half = math.max(14, (expected * 2.5).round());
  final x0 = math.max(0, guess.x.round() - half),
      y0 = math.max(0, guess.y.round() - half);
  final x1 = math.min(gray.cols, guess.x.round() + half),
      y1 = math.min(gray.rows, guess.y.round() + half);
  if (x1 - x0 < 8 || y1 - y0 < 8) return null;
  final view = recorte(gray, (x: x0, y: y0, width: x1 - x0, height: y1 - y0));
  final window = view.clone();
  view.dispose();

  final papel = maiorTom(window);

  final (t1, otsu) =
      cv.threshold(window, 0, 255, cv.THRESH_BINARY | cv.THRESH_OTSU);
  otsu.dispose();
  final escuros = [for (final v in window.data) if (v < t1) v];
  final t2 = escuros.length > 50 ? _otsu(escuros) : null;
  Pt? best;
  try {
    for (final limiar in [t1, if (t2 != null && t2 < t1 - 10) t2]) {
      best = _quadradoNaJanela(
          window, limiar, x0, y0, x1, y1, gray, guess, expected, papel);
      if (best != null) break;
    }
  } finally {
    window.dispose();
  }
  return best;
}

// ── Correção de quadrado fora de posição ────────────────────────────────────

List<Pt>? _corrigeQuadradoFora(
    cv.Mat gray, List<Pt> pts, List<double>? toNorm, List<double>? fromNorm) {
  double dist(Pt a, Pt b) =>
      math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
  final norm =
      toNorm == null ? pts : [for (final p in pts) _apply(toNorm, p)];
  Pt guessNorm(int i) {
    final a = norm[(i + 1) % 4], b = norm[(i + 2) % 4], c = norm[(i + 3) % 4];
    return (x: a.x + c.x - b.x, y: a.y + c.y - b.y);
  }

  final lado = [
    for (var i = 0; i < 4; i++) dist(norm[i], norm[(i + 1) % 4]),
  ].reduce((a, b) => a + b) / 4;
  if (dist(norm[0], guessNorm(0)) < lado * 0.06) return null;
  int? melhor;
  Pt? melhorPt;
  var melhorRazao = 0.15;
  for (var i = 0; i < 4; i++) {
    final guess =
        fromNorm == null ? guessNorm(i) : _apply(fromNorm, guessNorm(i));
    final desvio = dist(pts[i], guess);
    if (desvio <= 0) continue;
    final achado =
        _anchorNearPoint(gray, guess, pts[(i + 1) % 4], pts[(i + 3) % 4]);
    if (achado == null) continue;
    final razao = dist(achado, guess) / desvio;
    if (razao < melhorRazao) {
      melhorRazao = razao;
      melhor = i;
      melhorPt = achado;
    }
  }
  if (melhor == null) return null;
  return [for (var i = 0; i < 4; i++) i == melhor ? melhorPt! : pts[i]];
}

bool _naBeira(cv.Mat gray, Pt guess, Pt a, Pt c) {
  final side = (math.sqrt(
              math.pow(guess.x - a.x, 2) + math.pow(guess.y - a.y, 2)) +
          math.sqrt(
              math.pow(guess.x - c.x, 2) + math.pow(guess.y - c.y, 2))) /
      2;
  final m = side * 0.042 * 0.5;
  return guess.x < m ||
      guess.y < m ||
      guess.x > gray.cols - 1 - m ||
      guess.y > gray.rows - 1 - m;
}

// ── Helpers internos ────────────────────────────────────────────────────────

bool _formaDeQuadrado(cv.VecPoint contorno, double area) {
  final r = areaGirada(contorno);
  return r > 0 && area / r >= 0.85;
}

double _otsu(List<int> valores) {
  final hist = List<int>.filled(256, 0);
  for (final v in valores) {
    hist[v]++;
  }
  final total = valores.length;
  var soma = 0.0;
  for (var i = 0; i < 256; i++) {
    soma += i * hist[i];
  }
  var somaB = 0.0, pesoB = 0, melhor = 0.0, limiar = 0.0;
  for (var i = 0; i < 256; i++) {
    pesoB += hist[i];
    if (pesoB == 0) continue;
    final pesoF = total - pesoB;
    if (pesoF == 0) break;
    somaB += i * hist[i];
    final mB = somaB / pesoB, mF = (soma - somaB) / pesoF;
    final entre = pesoB * pesoF * (mB - mF) * (mB - mF);
    if (entre > melhor) {
      melhor = entre;
      limiar = i.toDouble();
    }
  }
  return limiar;
}

Pt? _quadradoNaJanela(
    cv.Mat window,
    double limiar,
    int x0,
    int y0,
    int x1,
    int y1,
    cv.Mat gray,
    Pt guess,
    double expected,
    double papel) {
  final (_, limiarizado) =
      cv.threshold(window, limiar, 255, cv.THRESH_BINARY_INV);

  final binary = cv.morphologyEx(limiarizado, cv.MORPH_OPEN, pincel(5, 5));
  limiarizado.dispose();
  final (contours, hierarchy) = cv.findContours(
    binary,
    cv.RETR_EXTERNAL,
    cv.CHAIN_APPROX_SIMPLE,
  );
  Pt? best;
  var bestDist = double.infinity;
  try {
    for (var i = 0; i < contours.length; i++) {
      final area = cv.contourArea(contours[i]);
      final e2 = expected * expected;
      final r = caixaDe(contours[i]);
      final cortado = x0 + r.x <= 0 ||
          y0 + r.y <= 0 ||
          x0 + r.x + r.width >= gray.cols ||
          y0 + r.y + r.height >= gray.rows;

      if (area < e2 * (cortado ? 0.1 : 0.25) || area > e2 * 3) continue;
      final aspect = r.width / r.height;
      if (!cortado && (aspect < 0.4 || aspect > 2.5)) continue;
      if (area / (r.width * r.height) < 0.55) continue;
      if (!cortado && !_formaDeQuadrado(contours[i], area)) continue;

      final naEsq = x0 + r.x <= 0, naDir = x0 + r.x + r.width >= gray.cols;
      final emCima = y0 + r.y <= 0,
          embaixo = y0 + r.y + r.height >= gray.rows;
      if ((r.x <= 0 && !naEsq) || (r.x + r.width >= x1 - x0 && !naDir)) {
        continue;
      }
      if ((r.y <= 0 && !emCima) || (r.y + r.height >= y1 - y0 && !embaixo)) {
        continue;
      }
      final dentro = recorte(window, r);
      final escuro = media(dentro) < papel * 0.6;
      dentro.dispose();
      if (!escuro) continue;

      final lado = math.max(r.width, r.height).toDouble();
      var cx = x0 + r.x + r.width / 2, cy = y0 + r.y + r.height / 2;
      if (naDir) cx = x0 + r.x + lado / 2;
      if (naEsq) cx = x0 + r.x + r.width - lado / 2;
      if (embaixo) cy = y0 + r.y + lado / 2;
      if (emCima) cy = y0 + r.y + r.height - lado / 2;
      final d = math.sqrt(
        math.pow(cx - guess.x, 2) + math.pow(cy - guess.y, 2),
      );
      if (d < bestDist) {
        bestDist = d;
        best = (x: cx, y: cy);
      }
    }
  } finally {
    binary.dispose();
    contours.dispose();
    hierarchy.dispose();
  }
  return best;
}

bool _isDark(cv.Mat window, Caixa r) {
  final inner = recorte(window, r);
  final insideMean = media(inner);
  inner.dispose();
  final paper = media(window);
  return insideMean < paper * 0.7;
}

int _bottomSide(cv.Mat mini, bool? deitado) {
  final edges = cv.canny(mini, 50, 150);
  int count(int x, int y, int w, int h) {
    final r = recorte(edges, (x: x, y: y, width: w, height: h));
    final n = cv.countNonZero(r);
    r.dispose();
    return n;
  }

  final hw = _miniW ~/ 2, hh = _miniH ~/ 2;
  final sides = [
    count(0, hh, _miniW, _miniH - hh),
    count(0, 0, hw, _miniH),
    count(0, 0, _miniW, hh),
    count(hw, 0, _miniW - hw, _miniH),
  ];
  edges.dispose();
  final opcoes = switch (deitado) {
    true => [1, 3],
    false => [0, 2],
    null => [0, 1, 2, 3],
  };
  return opcoes.reduce((a, b) => sides[b] > sides[a] ? b : a);
}

List<T> _rotate<T>(List<T> c, int k) => [
      for (var i = 0; i < 4; i++) c[(i + k) % 4],
    ];

cv.Mat _warp(cv.Mat image, List<Pt> corners, int w, int h) {
  final src = cv.VecPoint2f.fromList([
    for (final p in corners) cv.Point2f(p.x, p.y),
  ]);
  final dst = cv.VecPoint2f.fromList([
    for (final p in _miniCornersFor(w, h)) cv.Point2f(p.x, p.y),
  ]);
  final m = cv.getPerspectiveTransform2f(src, dst);
  final out = cv.warpPerspective(image, m, (w, h));
  m.dispose();
  src.dispose();
  dst.dispose();
  return out;
}

List<Pt> _miniCornersFor(int w, int h) => [
      (x: 0, y: 0),
      (x: w - 1.0, y: 0),
      (x: w - 1.0, y: h - 1.0),
      (x: 0, y: h - 1.0),
    ];

// ── Refinamento de borda ────────────────────────────────────────────────────

(double, double, double)? _retaDaBorda(
    Uint8List img, int w, int h, Pt p, Pt q, double cx, double cy) {
  final dx = q.x - p.x, dy = q.y - p.y;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < 20) return null;
  final ux = dx / len, uy = dy / len;
  var nx = -uy, ny = ux;
  final mx = (p.x + q.x) / 2, my = (p.y + q.y) / 2;
  if ((cx - mx) * nx + (cy - my) * ny > 0) {
    nx = -nx;
    ny = -ny;
  }
  final raio = math.max(8, (len * 0.02).round());
  double v(double x, double y) {
    final xi = x.round(), yi = y.round();
    if (xi < 0 || yi < 0 || xi >= w || yi >= h) return double.nan;
    return img[yi * w + xi].toDouble();
  }

  final pontos = <(double, double)>[];
  const amostras = 40;
  for (var k = 0; k <= amostras; k++) {
    final t = 0.15 + 0.70 * k / amostras;
    final bx = p.x + dx * t, by = p.y + dy * t;
    final perfil = [
      for (var s = -raio - 1; s <= raio + 1; s++) v(bx + nx * s, by + ny * s),
    ];
    if (perfil.any((e) => e.isNaN)) continue;
    var melhor = 0.0, onde = -1;
    for (var j = 1; j < perfil.length - 1; j++) {
      final g = (perfil[j - 1] - perfil[j + 1]).abs();
      if (g > melhor) {
        melhor = g;
        onde = j;
      }
    }
    if (onde < 1 || melhor < 8) continue;
    var off = 0.0;
    if (onde >= 2 && onde <= perfil.length - 3) {
      final g0 = (perfil[onde - 2] - perfil[onde]).abs();
      final g2 = (perfil[onde] - perfil[onde + 2]).abs();
      final den = g0 - 2 * melhor + g2;
      if (den.abs() > 1e-6) off = (0.5 * (g0 - g2) / den).clamp(-0.5, 0.5);
    }
    final s = onde - raio - 1 + off;
    pontos.add((bx + nx * s, by + ny * s));
  }
  if (pontos.length < 12) return null;
  var reta = _ajustarReta(pontos);
  if (reta == null) return null;
  for (var volta = 0; volta < 2; volta++) {
    final (a, b, c) = reta!;
    final bons = [
      for (final pt in pontos) if ((a * pt.$1 + b * pt.$2 - c).abs() <= 2.0) pt,
    ];
    if (bons.length < 12 || bons.length < pontos.length * 0.5) return null;
    reta = _ajustarReta(bons);
    if (reta == null) return null;
  }
  return reta;
}

(double, double, double)? _ajustarReta(List<(double, double)> pts) {
  final n = pts.length.toDouble();
  final mx = pts.fold(0.0, (s, p) => s + p.$1) / n;
  final my = pts.fold(0.0, (s, p) => s + p.$2) / n;
  var sxx = 0.0, syy = 0.0, sxy = 0.0;
  for (final (x, y) in pts) {
    sxx += (x - mx) * (x - mx);
    syy += (y - my) * (y - my);
    sxy += (x - mx) * (y - my);
  }
  final ang = 0.5 * math.atan2(2 * sxy, sxx - syy);
  final a = -math.sin(ang), b = math.cos(ang);
  if (a.isNaN || b.isNaN) return null;
  return (a, b, a * mx + b * my);
}

Pt? _cruzamento((double, double, double) r1, (double, double, double) r2) {
  final (a1, b1, c1) = r1;
  final (a2, b2, c2) = r2;
  final det = a1 * b2 - a2 * b1;
  if (det.abs() < 1e-6) return null;
  return (x: (c1 * b2 - c2 * b1) / det, y: (a1 * c2 - a2 * c1) / det);
}

// ── Homografia ──────────────────────────────────────────────────────────────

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
