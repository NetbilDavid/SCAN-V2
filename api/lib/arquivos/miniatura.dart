/// Geração de miniaturas para imagens de folhas.
///
/// Redimensiona imagens mantendo proporção, útil para listagem rápida.
/// A implementação completa depende do dartcv4 (feature/api-leitura).
library;

import 'dart:io';
import 'dart:typed_data';

/// Retorna JPEG redimensionado para [largura] pixels (mantém proporção).
///
/// Retorna `null` se a operação falhar ou o codec não estiver disponível.
/// TODO: implementar com dartcv4 na feature/api-leitura.
Uint8List? miniatura(File arquivo, int largura) {
  // Stub — sem dartcv4 carregado não há como redimensionar.
  // A rota devolve a imagem original quando miniatura retorna null.
  return null;
}
