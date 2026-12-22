// Classificador CNN para bolinhas de gabarito via ONNX.
//
// Carrega um modelo ONNX treinado (3 classes: VAZIA, MARCADA, INVALIDA)
// e classifica patches 65×65 em grayscale extraídos da imagem alinhada.
//
// Quando o arquivo ONNX não existe ou é inválido, [pronto] é `false` e
// todas as chamadas retornam `null` — o pipeline cai no fallback por
// thresholds (template matching).
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:dartcv4/dnn.dart' as dnn;
import 'package:folha_detector/opencv.dart' as cv;

/// Tamanho do patch de entrada (deve coincidir com o treinamento).
const _patchSize = 65;
const _metade = _patchSize ~/ 2;

/// Confiança mínima da CNN para aceitar o resultado.
///
/// Abaixo desse limiar o pipeline cai no fallback por thresholds.
const cnnConfiancaMinima = 0.80;

/// Classes de saída da CNN (mesma ordem do treinamento em modelo.py).
enum ClasseCNN { vazia, marcada, invalida }

/// Classificador CNN para patches de bolinhas.
///
/// O modelo espera:
///   Entrada: `patch` — tensor [batch, 1, 65, 65], float32, normalizado [0, 1]
///   Saída:   `logits` — tensor [batch, 3] (VAZIA, MARCADA, INVALIDA)
class CnnClassificador {
  dnn.Net? _net;

  /// `true` quando o modelo foi carregado com sucesso.
  bool get pronto => _net != null;

  /// Cria o classificador a partir do caminho do arquivo ONNX.
  ///
  /// Se o arquivo não existe ou é inválido, [pronto] fica `false`.
  CnnClassificador(String caminhoOnnx) {
    if (!File(caminhoOnnx).existsSync()) return;
    final net = dnn.Net.fromOnnx(caminhoOnnx);
    if (net.isEmpty) {
      net.dispose();
      return;
    }
    _net = net;
  }

  /// Classifica o patch 65×65 centrado em ([cx], [cy]).
  ///
  /// [gray] deve ser a imagem alinhada em grayscale (CV_8UC1).
  /// Retorna `(classe, confiança)` ou `null` se o classificador não está
  /// pronto ou o patch ultrapassa os limites da imagem.
  (ClasseCNN, double)? classificar(cv.Mat gray, int cx, int cy) {
    final net = _net;
    if (net == null) return null;

    if (cx - _metade < 0 ||
        cy - _metade < 0 ||
        cx + _metade >= gray.cols ||
        cy + _metade >= gray.rows) {
      return null;
    }

    // Extrai ROI 65×65.
    final roi = gray.region(
      cv.Rect(cx - _metade, cy - _metade, _patchSize, _patchSize),
    );
    final patch = roi.clone();
    roi.dispose();

    // Cria blob [1, 1, 65, 65] normalizado [0, 1].
    final blob = dnn.blobFromImage(
      patch,
      scalefactor: 1.0 / 255.0,
      size: (_patchSize, _patchSize),
      mean: cv.Scalar.all(0),
      swapRB: false,
      crop: false,
    );
    patch.dispose();

    // Forward pass.
    net.setInput(blob, name: 'patch');
    final output = net.forward(outputName: 'logits');
    blob.dispose();

    // Lê logits [1, 3] e aplica softmax.
    final logits = <double>[
      for (var i = 0; i < 3; i++) output.at<double>(0, i),
    ];
    output.dispose();

    final probs = _softmax(logits);
    var maxIdx = 0;
    for (var i = 1; i < probs.length; i++) {
      if (probs[i] > probs[maxIdx]) maxIdx = i;
    }

    return (ClasseCNN.values[maxIdx], probs[maxIdx]);
  }

  /// Libera os recursos do modelo.
  void dispose() {
    _net?.dispose();
    _net = null;
  }

  static List<double> _softmax(List<double> logits) {
    final maxVal = logits.reduce(math.max);
    final exps = [for (final l in logits) math.exp(l - maxVal)];
    final soma = exps.reduce((a, b) => a + b);
    return [for (final e in exps) e / soma];
  }
}
