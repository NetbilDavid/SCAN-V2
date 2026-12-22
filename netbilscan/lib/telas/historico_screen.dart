// Tela de histórico — lista todos os lotes do servidor.
import 'package:flutter/material.dart';

import '../logica/server/server_api.dart';
import 'lote_detalhe_screen.dart';
import 'ui/theme.dart';

class HistoricoScreen extends StatefulWidget {
  final ServerApi api;
  const HistoricoScreen({super.key, required this.api});

  @override
  State<HistoricoScreen> createState() => _HistoricoScreenState();
}

class _HistoricoScreenState extends State<HistoricoScreen> {
  List<LoteResumo>? _lotes;
  bool _carregando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final lotes = await widget.api.listarLotes();
      if (!mounted) return;
      setState(() {
        _lotes = lotes;
        _carregando = false;
      });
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Histórico')),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_carregando) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_erro != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48, color: AppColors.textoFraco),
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
    if (_lotes == null || _lotes!.isEmpty) {
      return const Center(
        child: Text(
          'Nenhum lote encontrado',
          style: TextStyle(color: AppColors.textoFraco),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView.separated(
        padding: const EdgeInsets.all(AppEspaco.lg),
        itemCount: _lotes!.length,
        separatorBuilder: (_, __) => const SizedBox(height: AppEspaco.sm),
        itemBuilder: (_, i) => _loteCard(_lotes![i]),
      ),
    );
  }

  Widget _loteCard(LoteResumo lote) {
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
        subtitle: Text('${lote.lidas}/${lote.total} folhas lidas'),
        trailing: lote.processando
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(
                '${lote.ok} ok',
                style: const TextStyle(
                  color: AppColors.ok,
                  fontWeight: FontWeight.w600,
                ),
              ),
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
          ).then((_) => _carregar());
        },
      ),
    );
  }
}
