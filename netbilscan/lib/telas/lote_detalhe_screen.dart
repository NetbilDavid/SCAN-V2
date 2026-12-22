// Tela de detalhe do lote — lista de folhas com status e ações.
import 'dart:async';

import 'package:flutter/material.dart';

import '../logica/server/server_api.dart';
import 'folha_detalhe_screen.dart';
import 'ui/theme.dart';

class LoteDetalheScreen extends StatefulWidget {
  final ServerApi api;
  final int loteId;
  final String loteNome;

  const LoteDetalheScreen({
    super.key,
    required this.api,
    required this.loteId,
    required this.loteNome,
  });

  @override
  State<LoteDetalheScreen> createState() => _LoteDetalheScreenState();
}

class _LoteDetalheScreenState extends State<LoteDetalheScreen> {
  LoteDetalhe? _lote;
  bool _carregando = true;
  String? _erro;
  Timer? _polling;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _polling?.cancel();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final lote = await widget.api.buscarLote(widget.loteId);
      if (!mounted) return;
      setState(() {
        _lote = lote;
        _carregando = false;
      });
      _configurarPolling(lote.processando);
    } on ServidorException catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = e.mensagem;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Erro ao carregar: $e';
        _carregando = false;
      });
    }
  }

  void _configurarPolling(bool processando) {
    _polling?.cancel();
    if (processando) {
      _polling = Timer.periodic(
        const Duration(seconds: 3),
        (_) => _atualizarSilencioso(),
      );
    }
  }

  Future<void> _atualizarSilencioso() async {
    try {
      final lote = await widget.api.buscarLote(widget.loteId);
      if (!mounted) return;
      setState(() => _lote = lote);
      if (!lote.processando) {
        _polling?.cancel();
      }
    } catch (_) {}
  }

  Future<void> _reprocessar() async {
    setState(() => _carregando = true);
    try {
      final lote = await widget.api.reprocessar(widget.loteId);
      if (!mounted) return;
      setState(() {
        _lote = lote;
        _carregando = false;
      });
      _configurarPolling(lote.processando);
    } on ServidorException catch (e) {
      if (!mounted) return;
      setState(() => _carregando = false);
      _snack(e.mensagem);
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_lote?.nome ?? widget.loteNome),
        actions: [
          if (_lote != null && !_lote!.processando)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Reprocessar',
              onPressed: _reprocessar,
            ),
          if (_lote != null)
            PopupMenuButton<String>(
              onSelected: _acaoMenu,
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'pdf',
                  child: ListTile(
                    leading: Icon(Icons.picture_as_pdf),
                    title: Text('Baixar PDF'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'renomear',
                  child: ListTile(
                    leading: Icon(Icons.edit),
                    title: Text('Renomear'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'apagar',
                  child: ListTile(
                    leading: Icon(Icons.delete, color: AppColors.erro),
                    title: Text('Apagar lote',
                        style: TextStyle(color: AppColors.erro)),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  void _acaoMenu(String acao) {
    switch (acao) {
      case 'pdf':
        _abrirPdf();
      case 'renomear':
        _dialogRenomear();
      case 'apagar':
        _dialogApagar();
    }
  }

  Future<void> _abrirPdf() async {
    final url = widget.api.urlPdf(widget.loteId);
    _snack('PDF disponível em: $url');
  }

  Future<void> _dialogRenomear() async {
    final ctrl = TextEditingController(text: _lote?.nome ?? '');
    final nome = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renomear lote'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nome'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (nome == null || nome.trim().isEmpty) return;
    try {
      await widget.api.renomear(widget.loteId, nome.trim());
      await _carregar();
    } on ServidorException catch (e) {
      _snack(e.mensagem);
    }
  }

  Future<void> _dialogApagar() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apagar lote?'),
        content: const Text('Esta ação não pode ser desfeita.'),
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
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;
    try {
      await widget.api.apagar(widget.loteId);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on ServidorException catch (e) {
      _snack(e.mensagem);
    }
  }

  Widget _buildBody() {
    if (_carregando && _lote == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_erro != null && _lote == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline,
                size: 48, color: AppColors.textoFraco),
            const SizedBox(height: AppEspaco.lg),
            Text(_erro!, style: const TextStyle(color: AppColors.textoFraco)),
            const SizedBox(height: AppEspaco.lg),
            FilledButton.icon(
              onPressed: _carregar,
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      );
    }
    final lote = _lote!;
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView(
        padding: const EdgeInsets.all(AppEspaco.lg),
        children: [
          // Resumo do lote.
          _resumoCard(lote),
          const SizedBox(height: AppEspaco.lg),
          // Progresso se processando.
          if (lote.processando) ...[
            LinearProgressIndicator(
              value: lote.total > 0 ? lote.lidas / lote.total : null,
            ),
            const SizedBox(height: AppEspaco.sm),
            Text(
              'Processando... ${lote.lidas}/${lote.total} folhas',
              style: const TextStyle(color: AppColors.textoFraco),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppEspaco.lg),
          ],
          // Título seção folhas.
          Text(
            'Folhas (${lote.folhas.length})',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.texto,
            ),
          ),
          const SizedBox(height: AppEspaco.md),
          // Lista de folhas.
          ...lote.folhas.map((f) => _folhaCard(lote, f)),
          if (lote.folhas.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppEspaco.xxl),
              child: Center(
                child: Text(
                  'Nenhuma folha processada ainda',
                  style: TextStyle(color: AppColors.textoFraco),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _resumoCard(LoteDetalhe lote) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppEspaco.lg),
        child: Row(
          children: [
            Expanded(child: _stat('Total', '${lote.total}', AppColors.texto)),
            Expanded(child: _stat('Lidas', '${lote.lidas}', AppColors.info)),
            Expanded(child: _stat('OK', '${lote.ok}', AppColors.ok)),
            Expanded(child: _stat('Erros', '${lote.erros}', AppColors.erro)),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String valor, Color cor) {
    return Column(
      children: [
        Text(
          valor,
          style: AppFonte.numeros(fontSize: 22, color: cor)
              .copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: AppEspaco.xs),
        Text(label, style: const TextStyle(
          fontSize: 12, color: AppColors.textoFraco)),
      ],
    );
  }

  Widget _folhaCard(LoteDetalhe lote, FolhaInfo folha) {
    final lida = folha.atualizadoEm != null;
    final totalQ = folha.questoes.length;
    final respondidas = folha.questoes
        .where((q) => q.respostaFinal.isNotEmpty)
        .length;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppEspaco.sm),
      child: Card(
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: !lida
                ? AppColors.borda
                : (folha.ok
                    ? AppColors.ok.withAlpha(30)
                    : AppColors.erro.withAlpha(30)),
            child: Icon(
              !lida
                  ? Icons.hourglass_empty
                  : (folha.ok ? Icons.check : Icons.warning),
              color: !lida
                  ? AppColors.textoFraco
                  : (folha.ok ? AppColors.ok : AppColors.erro),
            ),
          ),
          title: Text('Folha ${folha.numero}'),
          subtitle: lida
              ? Text('$respondidas/$totalQ questões • '
                  '${folha.ok ? "OK" : (folha.motivo ?? "Erro")}')
              : const Text('Aguardando processamento'),
          trailing: lida
              ? const Icon(Icons.chevron_right)
              : null,
          onTap: lida
              ? () => _abrirFolha(folha)
              : null,
        ),
      ),
    );
  }

  void _abrirFolha(FolhaInfo folha) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FolhaDetalheScreen(
          api: widget.api,
          loteId: widget.loteId,
          folha: folha,
        ),
      ),
    ).then((_) => _carregar());
  }
}
