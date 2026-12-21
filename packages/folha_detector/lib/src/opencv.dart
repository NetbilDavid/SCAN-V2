/// Re-exporta os módulos do OpenCV necessários para o pacote.
///
/// Essa camada de abstração permite trocar a implementação do OpenCV
/// (dartcv4 na API, opencv_dart no mobile) sem alterar o código do pacote.
library;

export 'package:dartcv4/calib3d.dart';
export 'package:dartcv4/core.dart';
export 'package:dartcv4/imgcodecs.dart';
export 'package:dartcv4/imgproc.dart';
export 'package:dartcv4/photo.dart';
export 'package:dartcv4/src/g/constants.g.dart';
