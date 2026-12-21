/// Desenho de bolinhas coloridas na imagem de debug.
///
/// Verde = MARCADA, Roxo = INVÁLIDA, Azul = EM BRANCO.
library;

import 'package:folha_detector/opencv.dart' as cv;

/// Dados de uma alternativa para desenho.
typedef AlternativaMarcada = ({
  int x,
  int y,
  int radius,
  String label,
  int state,
});

/// Dados de uma questão para desenho.
typedef QuestaoMarcada = ({
  String status,
  List<AlternativaMarcada> alternatives,
});

const _cores = {
  'green': [60, 200, 60],
  'purple': [200, 60, 160],
  'blue': [220, 140, 20],
  'white': [245, 245, 245],
  'dark': [35, 35, 35],
};

cv.Scalar _scalar(String nome) {
  final cor = _cores[nome]!;
  return cv.Scalar(cor[0].toDouble(), cor[1].toDouble(), cor[2].toDouble(), 0);
}

/// Desenha bolinhas coloridas sobre [image] para cada questão.
void desenharBolinhasColoridas(
  cv.Mat image,
  List<QuestaoMarcada> questions, {
  required int thickness,
  required double fontScale,
}) {
  for (final q in questions) {
    final corContorno = switch (q.status) {
      'MARCADA' => 'green',
      'INVÁLIDA' => 'purple',
      _ => 'blue',
    };
    final emBranco = q.status == 'EM BRANCO';

    for (final alt in q.alternatives) {
      final cor = emBranco || alt.state == 1 ? corContorno : 'white';
      cv.circle(
        image,
        cv.Point(alt.x, alt.y),
        alt.radius,
        _scalar(cor),
        thickness: thickness,
      );
      final textSize = cv.getTextSize(
        alt.label,
        cv.FONT_HERSHEY_SIMPLEX,
        fontScale,
        thickness,
      );
      cv.putText(
        image,
        alt.label,
        cv.Point(
          alt.x - textSize.$1.width ~/ 2,
          alt.y + textSize.$1.height ~/ 2,
        ),
        cv.FONT_HERSHEY_SIMPLEX,
        fontScale,
        _scalar('dark'),
        thickness: thickness,
      );
    }
  }
}
