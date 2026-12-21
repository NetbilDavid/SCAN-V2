/// Detecção de presença de tinta em bolinhas.
///
/// Decide se uma bolinha "tem tinta" (foi marcada pelo aluno)
/// e detecta marcas fora da bolinha (linhas/traços).
library;

import 'marcas.dart';

/// Força mínima (z-score robusto) para considerar que tem tinta.
const forcaMinimaTinta = 2.5;

/// Miolo mínimo absoluto para confirmar tinta.
const mioloMinimoTinta = 0.075;

/// Retorna `true` se a bolinha foi preenchida.
bool temTinta(MedidaBolinha? m) =>
    m != null && m.forca >= forcaMinimaTinta && m.miolo >= mioloMinimoTinta;

/// Limiar de tinta abaixo da bolinha (linha horizontal).
const foraBaixoMinimo = 0.25;

/// Limiar de tinta à direita da bolinha (traço).
const foraDireitaMinimo = 0.15;

/// Detecta letras com marca fora da bolinha (risco embaixo ou à direita).
///
/// Se ≥3 alternativas têm linha embaixo, ignora (é uma linha contínua).
/// Retorna conjunto de letras com marca fora e sem tinta válida.
Set<String> letrasComMarcaFora(
    List<({String letra, MedidaBolinha? medida})> alternativas) {
  final linhaEmbaixo = alternativas
          .where((a) =>
              a.medida != null && a.medida!.foraBaixo >= foraBaixoMinimo)
          .length >=
      3;
  return {
    for (final a in alternativas)
      if (a.medida != null &&
          !temTinta(a.medida) &&
          ((!linhaEmbaixo && a.medida!.foraBaixo >= foraBaixoMinimo) ||
              (a.letra != 'D' && a.medida!.foraDireita >= foraDireitaMinimo)))
        a.letra,
  };
}
