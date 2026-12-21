/// Contrato de saída JSON de cada questão lida.
///
/// Define a estrutura JSON padronizada para comunicação entre
/// o motor OMR e os consumidores (API, banco, viewer).
library;

import 'omr_engine.dart';

/// Valida e retorna o status legível de uma questão.
String statusResultado(QuestionInfo q) => switch (q.status) {
      'MARCADA' => 'MARCADA',
      'EM BRANCO' => 'EM BRANCO',
      'INVÁLIDA' => 'INVÁLIDA',
      _ => throw StateError('Status de questão desconhecido: ${q.status}'),
    };

/// Serializa uma questão para o formato JSON da API.
///
/// ```json
/// {
///   "numero": 3,
///   "status": "MARCADA",
///   "resposta": "B",
///   "alternativas": {"A": 2, "B": 94, "C": 1, "D": 0},
///   "bolinhas": {
///     "A": {"centro": [312, 540], "raio": 15},
///     ...
///   }
/// }
/// ```
Map<String, dynamic> questaoJson(QuestionInfo q) => {
      'numero': q.number,
      'status': statusResultado(q),
      'resposta': q.answer,
      'alternativas': {
        for (final a in q.alternatives) a.label: a.fillPercent.round()
      },
      'bolinhas': {
        for (final a in q.alternatives)
          a.label: {
            'centro': [a.center.$1, a.center.$2],
            'raio': a.radius,
          },
      },
    };
