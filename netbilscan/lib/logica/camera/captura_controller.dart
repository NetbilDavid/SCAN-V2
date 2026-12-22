// Controller da câmera — gerencia lifecycle, captura e batch.
import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

enum CapturaEstado {
  inicializando,
  pronto,
  capturando,
  revisando,
  erro,
}

class FotoCapturada {
  final String caminho;
  final DateTime momento;

  FotoCapturada({required this.caminho, required this.momento});
}

class CapturaController extends ChangeNotifier {
  CameraController? _camera;
  CameraController? get camera => _camera;

  CapturaEstado _estado = CapturaEstado.inicializando;
  CapturaEstado get estado => _estado;

  String? _erro;
  String? get erro => _erro;

  bool _lanterna = false;
  bool get lanterna => _lanterna;

  final List<FotoCapturada> _fotos = [];
  List<FotoCapturada> get fotos => List.unmodifiable(_fotos);
  int get totalFotos => _fotos.length;

  FotoCapturada? _fotoAtual;
  FotoCapturada? get fotoAtual => _fotoAtual;

  Future<void> inicializar() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        _estado = CapturaEstado.erro;
        _erro = 'Nenhuma câmera encontrada.';
        notifyListeners();
        return;
      }

      // Preferir câmera traseira.
      final traseira = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      _camera = CameraController(
        traseira,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await _camera!.initialize();
      _estado = CapturaEstado.pronto;
      notifyListeners();
    } catch (e) {
      _estado = CapturaEstado.erro;
      _erro = 'Erro ao inicializar câmera: $e';
      notifyListeners();
    }
  }

  Future<void> capturar() async {
    if (_camera == null || _estado != CapturaEstado.pronto) return;

    _estado = CapturaEstado.capturando;
    notifyListeners();

    try {
      final xfile = await _camera!.takePicture();

      // Mover para diretório temporário com nome sequencial.
      final dir = await getTemporaryDirectory();
      final pastaCaptura = Directory(p.join(dir.path, 'scan_capturas'));
      if (!pastaCaptura.existsSync()) {
        pastaCaptura.createSync(recursive: true);
      }

      final numero = (_fotos.length + 1).toString().padLeft(3, '0');
      final destino = p.join(pastaCaptura.path, 'folha_$numero.jpg');
      await File(xfile.path).copy(destino);

      final foto = FotoCapturada(
        caminho: destino,
        momento: DateTime.now(),
      );
      _fotos.add(foto);
      _fotoAtual = foto;
      _estado = CapturaEstado.revisando;
      notifyListeners();
    } catch (e) {
      _estado = CapturaEstado.pronto;
      _erro = 'Erro ao capturar: $e';
      notifyListeners();
    }
  }

  void confirmarFoto() {
    _fotoAtual = null;
    _estado = CapturaEstado.pronto;
    notifyListeners();
  }

  void descartarFoto() {
    if (_fotoAtual != null) {
      final caminho = _fotoAtual!.caminho;
      _fotos.removeWhere((f) => f.caminho == caminho);
      try {
        File(caminho).deleteSync();
      } catch (_) {}
      _fotoAtual = null;
    }
    _estado = CapturaEstado.pronto;
    notifyListeners();
  }

  void removerFoto(int indice) {
    if (indice < 0 || indice >= _fotos.length) return;
    final foto = _fotos.removeAt(indice);
    try {
      File(foto.caminho).deleteSync();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> toggleLanterna() async {
    if (_camera == null) return;
    try {
      _lanterna = !_lanterna;
      await _camera!.setFlashMode(
        _lanterna ? FlashMode.torch : FlashMode.off,
      );
      notifyListeners();
    } catch (_) {
      _lanterna = false;
    }
  }

  Future<void> limparCapturas() async {
    for (final foto in _fotos) {
      try {
        File(foto.caminho).deleteSync();
      } catch (_) {}
    }
    _fotos.clear();
    _fotoAtual = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }
}
