/// Detecção das bordas verticais que separam os blocos do gabarito.
///
/// Projeta verticalmente os pixels escuros na metade inferior da página
/// e identifica as linhas que dividem os blocos de questões.
library;

import 'dart:math' as math;
import 'package:folha_detector/opencv.dart' as cv;

/// Limiar de cinza para considerar pixel como tinta.
const _tinta = 160;

/// Fração mínima da altura com tinta para candidata.
const _fracaoDaAltura = 0.6;

/// Fração da largura do bloco usada como janela de busca.
const _janelaBusca = 0.06;

/// Espessura máxima da borda (fração da largura do bloco).
const _espessuraMaxima = 0.04;

/// Desvio máximo permitido entre largura real e uniforme.
const _desvioMaximo = 0.1;

/// Detecta as bordas verticais dos [blocos] dentro de [bounds].
///
/// Retorna lista com `blocos + 1` posições x (bordas esquerda de cada
/// bloco + borda direita do último), ou `null` se não for possível.
List<double>? detectarBordasBlocos(
  cv.Mat gray,
  (int, int, int, int) bounds, {
  required int blocos,
}) {
  final (left, top, right, bottom) = bounds;
  final yIni = math.max(0, top);
  final yFim = math.min(bottom, gray.rows);
  final altura = yFim - yIni;
  if (altura < 10 || right <= left) return null;

  final larguraUniforme = (right - left) / blocos;
  final janela = larguraUniforme * _janelaBusca;
  final xIni = math.max(0, (left - janela).floor());
  final xFim = math.min(gray.cols, (right + janela).ceil());

  // Projeção vertical: conta pixels escuros por coluna.
  final minimoEscuro = (altura * _fracaoDaAltura).round();
  final escuros = List<int>.filled(gray.cols, 0);
  for (var x = xIni; x < xFim; x++) {
    var n = 0;
    for (var y = yIni; y < yFim; y++) {
      if (gray.data[y * gray.cols + x] < _tinta) n++;
    }
    escuros[x] = n;
  }

  // Encontra candidatas: runs contínuos de colunas escuras.
  final candidatas = <double>[];
  var x = xIni;
  while (x < xFim) {
    if (escuros[x] < minimoEscuro) {
      x++;
      continue;
    }
    final inicio = x;
    var soma = 0.0;
    var peso = 0;
    while (x < xFim && escuros[x] >= minimoEscuro) {
      soma += x * escuros[x];
      peso += escuros[x];
      x++;
    }
    if (x - inicio <= larguraUniforme * _espessuraMaxima) {
      candidatas.add(soma / peso);
    }
  }

  // Associa cada borda esperada à candidata mais próxima.
  final bordas = <double>[];
  for (var k = 0; k <= blocos; k++) {
    final esperado = left + k * larguraUniforme;
    double? melhor;
    for (final c in candidatas) {
      if ((c - esperado).abs() > janela) continue;
      if (melhor == null || (c - esperado).abs() < (melhor - esperado).abs()) {
        melhor = c;
      }
    }
    if (melhor == null) {
      if (k > 0 && k < blocos) return null;
      melhor = k == 0 ? left.toDouble() : right.toDouble();
    }
    if (bordas.isNotEmpty && melhor <= bordas.last) return null;
    bordas.add(melhor);
  }

  // Valida que todos os blocos têm largura razoável.
  for (var k = 0; k < blocos; k++) {
    final largura = bordas[k + 1] - bordas[k];
    if ((largura - larguraUniforme).abs() > larguraUniforme * _desvioMaximo) {
      return null;
    }
  }
  return bordas;
}
