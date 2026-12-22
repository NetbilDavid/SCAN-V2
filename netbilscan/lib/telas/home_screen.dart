// Tela inicial — dashboard com ações de captura e atividade recente.
import 'package:flutter/material.dart';

import '../logica/lote/envio_service.dart';
import '../logica/server/server_api.dart';
import 'camera/camera_screen.dart';
import 'lote_detalhe_screen.dart';
import 'ui/theme.dart';

class HomeScreen extends StatefulWidget {
  final ServerApi api;
  const HomeScreen({super.key, required this.api});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final EnvioService _envio;
  List<LoteResumo>? _recentes;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _envio = EnvioService(api: widget.api);
    _carregarRecentes();
  }

  Future<void> _carregarRecentes() async {
    try {
      final lotes = await widget.api.listarLotes();
      if (!mounted) return;
      setState(() => _recentes = lotes.take(5).toList());
    } catch (_) {}
  }

  void _abrirCamera() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CameraScreen(api: widget.api),
      ),
    ).then((_) => _carregarRecentes());
  }

  Future<void> _importarImagens() async {
    final imagens = await _envio.selecionarImagens();
    if (imagens == null) return;
    await _enviar(() => _envio.enviarImagens(imagens));
  }

  Future<void> _enviar(
      Future<Map<String, dynamic>> Function() acao) async {
    setState(() => _enviando = true);
    try {
      final resultado = await acao();
      if (!mounted) return;
      setState(() => _enviando = false);
      await _carregarRecentes();
      final loteId = resultado['id'] as int;
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LoteDetalheScreen(
            api: widget.api,
            loteId: loteId,
            loteNome: 'Lote $loteId',
          ),
        ),
      ).then((_) => _carregarRecentes());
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('NetbilScan'),
        actions: [
          ListenableBuilder(
            listenable: widget.api,
            builder: (_, __) => Padding(
              padding: const EdgeInsets.only(right: AppEspaco.lg),
              child: Chip(
                avatar: Icon(
                  widget.api.online ? Icons.cloud_done : Icons.cloud_off,
                  size: 18,
                  color: widget.api.online ? AppColors.ok : AppColors.erro,
                ),
                label: Text(widget.api.online ? 'Online' : 'Offline'),
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(AppEspaco.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cartão de captura.
            Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRaio.lg),
                onTap: _enviando ? null : _abrirCamera,
                child: Padding(
                  padding: const EdgeInsets.all(AppEspaco.xl),
                  child: Column(
                    children: [
                      if (_enviando)
                        const SizedBox(
                          width: 48,
                          height: 48,
                          child: CircularProgressIndicator(),
                        )
                      else
                        const Icon(Icons.camera_alt,
                            size: 48, color: AppColors.primaria),
                      const SizedBox(height: AppEspaco.md),
                      Text(
                        _enviando ? 'Enviando...' : 'Capturar gabarito',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppColors.texto,
                        ),
                      ),
                      const SizedBox(height: AppEspaco.xs),
                      const Text(
                        'Fotografe folhas de gabarito para leitura automática',
                        style: TextStyle(color: AppColors.textoFraco),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppEspaco.lg),
            // Importar imagens.
            OutlinedButton.icon(
              onPressed: _enviando ? null : _importarImagens,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Importar imagens'),
            ),
            const SizedBox(height: AppEspaco.xxl),
            // Atividade recente.
            const Text(
              'Atividade recente',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.texto,
              ),
            ),
            const SizedBox(height: AppEspaco.md),
            Expanded(child: _listaRecente()),
          ],
        ),
      ),
    );
  }

  Widget _listaRecente() {
    if (_recentes == null || _recentes!.isEmpty) {
      return const Center(
        child: Text(
          'Nenhum lote enviado ainda',
          style: TextStyle(color: AppColors.textoFraco),
        ),
      );
    }
    return ListView.separated(
      itemCount: _recentes!.length,
      separatorBuilder: (_, __) => const SizedBox(height: AppEspaco.sm),
      itemBuilder: (_, i) {
        final lote = _recentes![i];
        return Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: lote.processando
                  ? AppColors.alerta.withAlpha(30)
                  : (lote.erros > 0
                      ? AppColors.erro.withAlpha(30)
                      : AppColors.ok.withAlpha(30)),
              child: Icon(
                lote.processando
                    ? Icons.hourglass_top
                    : (lote.erros > 0 ? Icons.warning : Icons.check),
                color: lote.processando
                    ? AppColors.alerta
                    : (lote.erros > 0 ? AppColors.erro : AppColors.ok),
              ),
            ),
            title: Text(lote.nome),
            subtitle: Text('${lote.lidas}/${lote.total} folhas'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => LoteDetalheScreen(
                    api: widget.api,
                    loteId: lote.id,
                    loteNome: lote.nome,
                  ),
                ),
              ).then((_) => _carregarRecentes());
            },
          ),
        );
      },
    );
  }
}
