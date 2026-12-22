// Contrato de saída JSON de cada questão lida.
//
// Define a estrutura JSON padronizada para comunicação entre
// o motor OMR e os consumidores (API, banco, viewer).
library;

import 'formato.dart';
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
///     "A": {"cx": 312, "cy": 540, "raio": 15, "forca": 5.2, "miolo": 0.31, "formato": "preenchimento"},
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
            'cx': a.center.$1,
            'cy': a.center.$2,
            'raio': a.radius,
            if (a.detection != null) ...{
              'forca': double.parse(a.detection!.forca.toStringAsFixed(3)),
              'miolo': double.parse(a.detection!.miolo.toStringAsFixed(4)),
              'formato': formatoDaMarca(a.detection!).name,
            },
          },
      },
    };
