// Tela de detalhe da folha — imagem alinhada + lista de questões.
import 'package:flutter/material.dart';

import '../logica/server/server_api.dart';
import 'ui/theme.dart';

class FolhaDetalheScreen extends StatefulWidget {
  final ServerApi api;
  final int loteId;
  final FolhaInfo folha;

  const FolhaDetalheScreen({
    super.key,
    required this.api,
    required this.loteId,
    required this.folha,
  });

  @override
  State<FolhaDetalheScreen> createState() => _FolhaDetalheScreenState();
}

class _FolhaDetalheScreenState extends State<FolhaDetalheScreen> {
  late FolhaInfo _folha;
  String _imagemAtual = 'alinhada';

  @override
  void initState() {
    super.initState();
    _folha = widget.folha;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Folha ${_folha.numero}'),
        actions: [
          // Alternar entre imagens disponíveis.
          PopupMenuButton<String>(
            icon: const Icon(Icons.image),
            tooltip: 'Tipo de imagem',
            onSelected: (v) => setState(() => _imagemAtual = v),
            itemBuilder: (_) => [
              _menuImagem('crua', 'Original'),
              _menuImagem('alinhada', 'Alinhada'),
              _menuImagem('leitura', 'Leitura (debug)'),
            ],
          ),
        ],
      ),
      body: ListView(
        children: [
          // Imagem da folha.
          _imagemWidget(),
          const Divider(),
          // Status geral.
          _statusBanner(),
          const Divider(),
          // Lista de questões.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppEspaco.lg),
            child: Text(
              'Questões (${_folha.questoes.length})',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.texto,
              ),
            ),
          ),
          const SizedBox(height: AppEspaco.sm),
          ..._folha.questoes.map(_questaoTile),
          const SizedBox(height: AppEspaco.xxl),
        ],
      ),
    );
  }

  PopupMenuItem<String> _menuImagem(String valor, String label) {
    return PopupMenuItem(
      value: valor,
      child: Row(
        children: [
          if (_imagemAtual == valor)
            const Icon(Icons.check, size: 18, color: AppColors.primaria)
          else
            const SizedBox(width: 18),
          const SizedBox(width: AppEspaco.sm),
          Text(label),
        ],
      ),
    );
  }

  Widget _imagemWidget() {
    final url = widget.api.urlImagem(
      widget.loteId,
      _folha.numero,
      _imagemAtual,
      largura: 800,
    );
    return Container(
      color: Colors.black,
      constraints: const BoxConstraints(maxHeight: 400),
      child: Image.network(
        url,
        fit: BoxFit.contain,
        loadingBuilder: (_, child, progress) {
          if (progress == null) return child;
          return const SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator()),
          );
        },
        errorBuilder: (_, __, ___) => const SizedBox(
          height: 200,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.broken_image, color: Colors.white54, size: 48),
                SizedBox(height: AppEspaco.sm),
                Text('Imagem indisponível',
                    style: TextStyle(color: Colors.white54)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusBanner() {
    final cor = _folha.ok ? AppColors.ok : AppColors.erro;
    final icon = _folha.ok ? Icons.check_circle : Icons.error;
    final texto = _folha.ok
        ? 'Leitura OK'
        : (_folha.motivo ?? 'Erro na leitura');

    return Container(
      padding: const EdgeInsets.all(AppEspaco.lg),
      color: cor.withAlpha(15),
      child: Row(
        children: [
          Icon(icon, color: cor),
          const SizedBox(width: AppEspaco.md),
          Expanded(
            child: Text(
              texto,
              style: TextStyle(
                color: cor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (_folha.materias.isNotEmpty)
            Text(
              _folha.materias.join(', '),
              style: const TextStyle(
                fontSize: 12, color: AppColors.textoFraco),
            ),
        ],
      ),
    );
  }

  Widget _questaoTile(QuestaoInfo q) {
    final temDecisao = q.decisaoHumana != null;
    final resposta = q.respostaFinal;
    final invalida = q.status.contains('INVÁLIDA') ||
        q.status.contains('INVALIDA');
    final branca = q.status.contains('BRANCO') || resposta.isEmpty;

    Color corStatus;
    IconData iconStatus;
    if (temDecisao) {
      corStatus = AppColors.info;
      iconStatus = Icons.person;
    } else if (invalida) {
      corStatus = AppColors.erro;
      iconStatus = Icons.warning;
    } else if (branca) {
      corStatus = AppColors.textoFraco;
      iconStatus = Icons.remove_circle_outline;
    } else {
      corStatus = AppColors.ok;
      iconStatus = Icons.check_circle_outline;
    }

    return ListTile(
      dense: true,
      leading: SizedBox(
        width: 36,
        child: Text(
          '${q.numero}',
          style: AppFonte.numeros(fontSize: 16, color: AppColors.textoFraco),
          textAlign: TextAlign.center,
        ),
      ),
      title: Row(
        children: [
          // Bolinhas de alternativas.
          ..._alternativasChips(q),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(iconStatus, size: 18, color: corStatus),
          const SizedBox(width: AppEspaco.xs),
          SizedBox(
            width: 24,
            child: Text(
              resposta.isEmpty ? '—' : resposta,
              style: AppFonte.numeros(fontSize: 16, color: corStatus)
                  .copyWith(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
      onTap: () => _dialogDecisao(q),
    );
  }

  List<Widget> _alternativasChips(QuestaoInfo q) {
    final letras = q.alternativas.keys.toList()..sort();
    if (letras.isEmpty) return [];

    return letras.map((letra) {
      final valor = q.alternativas[letra] ?? 0;
      final marcada = letra == q.respostaFinal;
      final forte = valor > 0.5;

      return Padding(
        padding: const EdgeInsets.only(right: 3),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: marcada
                ? AppColors.primaria
                : (forte
                    ? AppColors.primaria.withAlpha(40)
                    : Colors.transparent),
            border: Border.all(
              color: forte
                  ? AppColors.primaria.withAlpha(100)
                  : AppColors.borda,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            letra,
            style: TextStyle(
              fontSize: 11,
              fontWeight: marcada ? FontWeight.bold : FontWeight.normal,
              color: marcada ? Colors.white : AppColors.texto,
            ),
          ),
        ),
      );
    }).toList();
  }

  Future<void> _dialogDecisao(QuestaoInfo q) async {
    final letras = q.alternativas.keys.toList()..sort();
    if (letras.isEmpty) return;

    final opcoes = ['', ...letras]; // '' = limpar decisão
    final escolha = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Questão ${q.numero} — Decisão manual'),
        children: opcoes.map((letra) {
          final selecionada = letra == q.decisaoHumana;
          return SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, letra),
            child: Row(
              children: [
                if (selecionada)
                  const Icon(Icons.check, size: 18, color: AppColors.primaria)
                else
                  const SizedBox(width: 18),
                const SizedBox(width: AppEspaco.md),
                Text(
                  letra.isEmpty ? 'Limpar decisão manual' : 'Resposta: $letra',
                  style: TextStyle(
                    fontWeight:
                        selecionada ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
    if (escolha == null) return;

    try {
      final atualizada = await widget.api.decisaoHumana(
        widget.loteId,
        _folha.numero,
        q.numero,
        escolha,
      );
      if (!mounted) return;
      setState(() {
        final idx = _folha.questoes.indexWhere((x) => x.numero == q.numero);
        if (idx >= 0) {
          final lista = List<QuestaoInfo>.from(_folha.questoes);
          lista[idx] = atualizada;
          _folha = FolhaInfo(
            numero: _folha.numero,
            ok: _folha.ok,
            motivo: _folha.motivo,
            questoes: lista,
            materias: _folha.materias,
            atualizadoEm: _folha.atualizadoEm,
          );
        }
      });
    } on ServidorException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.mensagem)));
    }
  }
}
