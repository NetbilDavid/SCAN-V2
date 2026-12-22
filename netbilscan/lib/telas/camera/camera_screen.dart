// Tela de câmera — preview com guia, captura batch e revisão.
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../logica/camera/captura_controller.dart';
import '../../logica/lote/envio_service.dart';
import '../../logica/server/server_api.dart';
import '../lote_detalhe_screen.dart';
import '../ui/theme.dart';

class CameraScreen extends StatefulWidget {
  final ServerApi api;

  const CameraScreen({super.key, required this.api});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  final _ctrl = CapturaController();
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ctrl.addListener(_atualizar);
    _ctrl.inicializar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ctrl.removeListener(_atualizar);
    _ctrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      _ctrl.camera?.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _ctrl.inicializar();
    }
  }

  void _atualizar() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cameraFundo,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Preview ou revisão.
            _buildConteudo(),
            // Barra superior.
            _barraSuperior(),
            // Barra inferior.
            _barraInferior(),
          ],
        ),
      ),
    );
  }

  Widget _buildConteudo() {
    switch (_ctrl.estado) {
      case CapturaEstado.inicializando:
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: AppEspaco.lg),
              Text('Inicializando câmera...',
                  style: TextStyle(color: Colors.white70)),
            ],
          ),
        );

      case CapturaEstado.erro:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.camera_alt, size: 48, color: Colors.white38),
              const SizedBox(height: AppEspaco.lg),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: AppEspaco.xl),
                child: Text(
                  _ctrl.erro ?? 'Erro desconhecido',
                  style: const TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: AppEspaco.lg),
              FilledButton(
                onPressed: _ctrl.inicializar,
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        );

      case CapturaEstado.revisando:
        return _revisaoWidget();

      case CapturaEstado.pronto:
      case CapturaEstado.capturando:
        return _previewWidget();
    }
  }

  Widget _previewWidget() {
    final camera = _ctrl.camera;
    if (camera == null || !camera.value.isInitialized) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (_, constraints) {
        return Stack(
          fit: StackFit.expand,
          children: [
            // Preview da câmera centralizado.
            Center(
              child: AspectRatio(
                aspectRatio: 1 / camera.value.aspectRatio,
                child: CameraPreview(camera),
              ),
            ),
            // Guia de enquadramento.
            CustomPaint(
              painter: _GuiaPainter(),
              size: Size(constraints.maxWidth, constraints.maxHeight),
            ),
            // Texto de instrução.
            Positioned(
              top: 80,
              left: 0,
              right: 0,
              child: Text(
                _ctrl.estado == CapturaEstado.capturando
                    ? 'Capturando...'
                    : 'Posicione a folha dentro da moldura',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _revisaoWidget() {
    final foto = _ctrl.fotoAtual;
    if (foto == null) return const SizedBox.shrink();

    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(
          File(foto.caminho),
          fit: BoxFit.contain,
        ),
        // Botões de confirmar/descartar.
        Positioned(
          bottom: 120,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _botaoRevisao(
                icon: Icons.close,
                label: 'Descartar',
                cor: AppColors.erro,
                onTap: _ctrl.descartarFoto,
              ),
              _botaoRevisao(
                icon: Icons.check,
                label: 'Confirmar',
                cor: AppColors.ok,
                onTap: _ctrl.confirmarFoto,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _botaoRevisao({
    required IconData icon,
    required String label,
    required Color cor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cor.withAlpha(40),
              border: Border.all(color: cor, width: 2),
            ),
            child: Icon(icon, color: cor, size: 28),
          ),
          const SizedBox(height: AppEspaco.sm),
          Text(label,
              style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _barraSuperior() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppEspaco.lg,
          vertical: AppEspaco.md,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withAlpha(180),
              Colors.transparent,
            ],
          ),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () => _sair(),
            ),
            const Spacer(),
            if (_ctrl.totalFotos > 0)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppEspaco.md,
                  vertical: AppEspaco.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primaria,
                  borderRadius: BorderRadius.circular(AppRaio.lg),
                ),
                child: Text(
                  '${_ctrl.totalFotos} foto${_ctrl.totalFotos > 1 ? 's' : ''}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            const SizedBox(width: AppEspaco.sm),
            // Toggle lanterna.
            if (_ctrl.estado == CapturaEstado.pronto ||
                _ctrl.estado == CapturaEstado.capturando)
              IconButton(
                icon: Icon(
                  _ctrl.lanterna ? Icons.flash_on : Icons.flash_off,
                  color: _ctrl.lanterna ? AppColors.alerta : Colors.white,
                ),
                onPressed: _ctrl.toggleLanterna,
              ),
          ],
        ),
      ),
    );
  }

  Widget _barraInferior() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.all(AppEspaco.xl),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Colors.black.withAlpha(200),
              Colors.transparent,
            ],
          ),
        ),
        child: _ctrl.estado == CapturaEstado.revisando
            ? const SizedBox.shrink()
            : Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Miniaturas.
                  SizedBox(
                    width: 50,
                    height: 50,
                    child: _ctrl.totalFotos > 0
                        ? _miniaturaBatch()
                        : null,
                  ),
                  // Botão de captura.
                  _botaoCaptura(),
                  // Botão enviar.
                  SizedBox(
                    width: 50,
                    height: 50,
                    child: _ctrl.totalFotos > 0
                        ? _botaoEnviar()
                        : null,
                  ),
                ],
              ),
      ),
    );
  }

  Widget _miniaturaBatch() {
    final ultima = _ctrl.fotos.last;
    return GestureDetector(
      onTap: _mostrarBatch,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRaio.sm),
          border: Border.all(color: Colors.white38),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.file(
          File(ultima.caminho),
          fit: BoxFit.cover,
        ),
      ),
    );
  }

  Widget _botaoCaptura() {
    final capturando = _ctrl.estado == CapturaEstado.capturando;
    return GestureDetector(
      onTap: capturando ? null : _ctrl.capturar,
      child: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
        ),
        child: Container(
          margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: capturando ? Colors.white38 : Colors.white,
          ),
          child: capturando
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child:
                      CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
        ),
      ),
    );
  }

  Widget _botaoEnviar() {
    return GestureDetector(
      onTap: _enviando ? null : _enviarFotos,
      child: Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _enviando ? Colors.white24 : AppColors.primaria,
        ),
        child: _enviando
            ? const Padding(
                padding: EdgeInsets.all(14),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.send, color: Colors.white, size: 22),
      ),
    );
  }

  void _mostrarBatch() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.cameraSuperficie,
      builder: (_) => _BatchSheet(
        fotos: _ctrl.fotos,
        onRemover: (i) {
          _ctrl.removerFoto(i);
          if (_ctrl.totalFotos == 0) Navigator.pop(context);
        },
      ),
    );
  }

  Future<void> _enviarFotos() async {
    if (_ctrl.totalFotos == 0) return;
    setState(() => _enviando = true);

    try {
      final envio = EnvioService(api: widget.api);
      final caminhos = _ctrl.fotos.map((f) => f.caminho).toList();
      final resultado = await envio.enviarCaminhos(caminhos);
      if (!mounted) return;

      await _ctrl.limparCapturas();
      if (!mounted) return;
      setState(() => _enviando = false);

      final loteId = resultado['id'] as int;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => LoteDetalheScreen(
            api: widget.api,
            loteId: loteId,
            loteNome: 'Lote $loteId',
          ),
        ),
      );
    } on ServidorException catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.mensagem)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  Future<void> _sair() async {
    if (_ctrl.totalFotos > 0) {
      final sair = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Descartar fotos?'),
          content: Text(
              '${_ctrl.totalFotos} foto(s) serão descartadas.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.erro,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Descartar'),
            ),
          ],
        ),
      );
      if (sair != true) return;
      await _ctrl.limparCapturas();
    }
    if (!mounted) return;
    Navigator.pop(context);
  }
}

// ── Painter do guia de enquadramento ────────────────────────────────────────

class _GuiaPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Retângulo do guia (proporção A4 ≈ 1:1.414).
    final guiaW = w * 0.85;
    final guiaH = guiaW * 1.414;
    final guiaRect = Rect.fromCenter(
      center: Offset(w / 2, h / 2),
      width: guiaW,
      height: guiaH.clamp(0, h * 0.7),
    );

    // Escurecer fora do guia.
    final fundoPaint = Paint()..color = Colors.black.withAlpha(100);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Rect.fromLTWH(0, 0, w, h)),
        Path()
          ..addRRect(
            RRect.fromRectAndRadius(guiaRect, const Radius.circular(8)),
          ),
      ),
      fundoPaint,
    );

    // Borda do guia.
    final bordaPaint = Paint()
      ..color = Colors.white.withAlpha(180)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(guiaRect, const Radius.circular(8)),
      bordaPaint,
    );

    // Cantos destacados.
    final cantoPaint = Paint()
      ..color = AppColors.primaria
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    const cantoL = 24.0;
    _desenharCanto(canvas, cantoPaint, guiaRect.topLeft, cantoL, 1, 1);
    _desenharCanto(canvas, cantoPaint, guiaRect.topRight, cantoL, -1, 1);
    _desenharCanto(canvas, cantoPaint, guiaRect.bottomLeft, cantoL, 1, -1);
    _desenharCanto(canvas, cantoPaint, guiaRect.bottomRight, cantoL, -1, -1);
  }

  void _desenharCanto(
      Canvas canvas, Paint paint, Offset ponto, double l, int dx, int dy) {
    canvas.drawLine(ponto, ponto + Offset(l * dx, 0), paint);
    canvas.drawLine(ponto, ponto + Offset(0, l * dy), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ── Bottom sheet do batch ───────────────────────────────────────────────────

class _BatchSheet extends StatelessWidget {
  final List<FotoCapturada> fotos;
  final void Function(int) onRemover;

  const _BatchSheet({required this.fotos, required this.onRemover});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.all(AppEspaco.lg),
          child: Row(
            children: [
              Text(
                '${fotos.length} foto${fotos.length > 1 ? 's' : ''} capturada${fotos.length > 1 ? 's' : ''}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.white70),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 120,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding:
                const EdgeInsets.symmetric(horizontal: AppEspaco.lg),
            itemCount: fotos.length,
            itemBuilder: (_, i) => _miniatura(i),
          ),
        ),
        const SizedBox(height: AppEspaco.xl),
      ],
    );
  }

  Widget _miniatura(int i) {
    return Padding(
      padding: const EdgeInsets.only(right: AppEspaco.sm),
      child: Stack(
        children: [
          Container(
            width: 90,
            height: 120,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRaio.sm),
              border: Border.all(color: Colors.white24),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.file(
              File(fotos[i].caminho),
              fit: BoxFit.cover,
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: GestureDetector(
              onTap: () => onRemover(i),
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.erro,
                ),
                child: const Icon(Icons.close,
                    size: 14, color: Colors.white),
              ),
            ),
          ),
          Positioned(
            bottom: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${i + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

