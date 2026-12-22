// Tela de configurações — endereço do servidor.
import 'package:flutter/material.dart';

import '../logica/server/server_api.dart';
import 'ui/theme.dart';

class ConfiguracoesScreen extends StatefulWidget {
  final ServerApi api;
  const ConfiguracoesScreen({super.key, required this.api});

  @override
  State<ConfiguracoesScreen> createState() => _ConfiguracoesScreenState();
}

class _ConfiguracoesScreenState extends State<ConfiguracoesScreen> {
  late final TextEditingController _enderecoCtrl;

  @override
  void initState() {
    super.initState();
    _enderecoCtrl = TextEditingController(text: widget.api.endereco);
  }

  @override
  void dispose() {
    _enderecoCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        padding: const EdgeInsets.all(AppEspaco.lg),
        children: [
          const Text(
            'Servidor',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.texto,
            ),
          ),
          const SizedBox(height: AppEspaco.md),
          // Status.
          ListenableBuilder(
            listenable: widget.api,
            builder: (_, __) => Card(
              child: ListTile(
                leading: Icon(
                  widget.api.online ? Icons.cloud_done : Icons.cloud_off,
                  color: widget.api.online ? AppColors.ok : AppColors.erro,
                ),
                title: Text(widget.api.online ? 'Conectado' : 'Desconectado'),
                subtitle: Text(widget.api.endereco),
                trailing: IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: () => widget.api.verificar(),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppEspaco.lg),
          // Endereço.
          TextField(
            controller: _enderecoCtrl,
            decoration: const InputDecoration(
              labelText: 'Endereço do servidor',
              hintText: 'http://192.168.15.42:3101',
            ),
            keyboardType: TextInputType.url,
            onSubmitted: (v) => widget.api.setEndereco(v),
          ),
          const SizedBox(height: AppEspaco.md),
          FilledButton(
            onPressed: () => widget.api.setEndereco(_enderecoCtrl.text),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
  }
}
