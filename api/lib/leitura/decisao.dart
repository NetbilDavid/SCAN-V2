/// Regra de decisão para classificar uma questão.
///
/// - 0 marcas → EM BRANCO
/// - 1 marca com formato preenchimento → MARCADA
/// - Qualquer outro caso → INVÁLIDA
library;

import 'formato.dart';

/// Marca detectada: letra + formato.
typedef Marca = ({String letra, Formato formato});

/// Resultado da decisão: status, resposta legível e letras envolvidas.
({String status, String resposta, List<String> letras}) decidirQuestao(
    List<Marca> marcas) {
  if (marcas.isEmpty) {
    return (status: 'EM BRANCO', resposta: '—', letras: const []);
  }
  final letras = [for (final m in marcas) m.letra];
  final valida =
      marcas.length == 1 && marcas.single.formato == Formato.preenchimento;
  return (
    status: valida ? 'MARCADA' : 'INVÁLIDA',
    resposta: letras.join(', '),
    letras: letras,
  );
}
