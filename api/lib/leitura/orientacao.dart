/// Detecção de orientação da folha alinhada.
///
/// Verifica se a folha está correta, invertida (180°) ou deitada,
/// analisando a distribuição vertical das bolinhas detectadas.
library;

import 'dart:typed_data';

import 'package:folha_detector/opencv.dart' as cv;

import 'omr_engine.dart';

/// Orientação detectada da folha.
enum Orientacao { correta, invertida, deitada, naoVerificada }

/// Verifica a orientação da folha alinhada.
///
/// Se a maioria das bolinhas está na metade superior → invertida.
/// Se a folha é mais larga que alta → deitada.
Orientacao verificarOrientacao(Uint8List alinhada) {
  final imagem = cv.imdecode(alinhada, cv.IMREAD_COLOR);
  try {
    if (imagem.isEmpty) return Orientacao.naoVerificada;
    if (imagem.cols > imagem.rows) return Orientacao.deitada;

    final List<Bubble> bolinhas;
    try {
      bolinhas = bolinhasDaPagina(imagem);
    } on Exception {
      return Orientacao.naoVerificada;
    }

    final raios = [for (final b in bolinhas) b.$3]..sort();
    final raio = raios[raios.length ~/ 2];
    final porAltura = [...bolinhas]..sort((a, b) => a.$2.compareTo(b.$2));

    // Agrupa bolinhas em linhas horizontais.
    final linhas = <List<Bubble>>[];
    for (final b in porAltura) {
      if (linhas.isNotEmpty && b.$2 - linhas.last.last.$2 <= raio) {
        linhas.last.add(b);
      } else {
        linhas.add([b]);
      }
    }

    final maior = linhas.fold<int>(0, (m, l) => l.length > m ? l.length : m);
    if (maior < 2) return Orientacao.naoVerificada;

    // Conta bolinhas em linhas significativas acima e abaixo do meio.
    var embaixo = 0, emCima = 0;
    for (final linha in linhas.where((l) => l.length * 2 > maior)) {
      final altura = linha.fold<double>(0, (s, b) => s + b.$2) / linha.length;
      if (altura > imagem.rows / 2) {
        embaixo += linha.length;
      } else {
        emCima += linha.length;
      }
    }
    if (emCima > embaixo * 2) return Orientacao.invertida;
    if (embaixo > emCima * 2) return Orientacao.correta;
    return Orientacao.naoVerificada;
  } finally {
    imagem.dispose();
  }
}
