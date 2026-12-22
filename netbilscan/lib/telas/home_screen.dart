// Tela inicial — dashboard com ações de captura e atividade recente.
import 'package:flutter/material.dart';

import '../logica/server/server_api.dart';
import 'ui/theme.dart';

class HomeScreen extends StatelessWidget {
  final ServerApi api;
  const HomeScreen({super.key, required this.api});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('NetbilScan'),
        actions: [
          ListenableBuilder(
            listenable: api,
            builder: (_, __) => Padding(
              padding: const EdgeInsets.only(right: AppEspaco.lg),
              child: Chip(
                avatar: Icon(
                  api.online ? Icons.cloud_done : Icons.cloud_off,
                  size: 18,
                  color: api.online ? AppColors.ok : AppColors.erro,
                ),
                label: Text(api.online ? 'Online' : 'Offline'),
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
                onTap: () {
                  // TODO: feature/mobile-camera
                },
                child: const Padding(
                  padding: EdgeInsets.all(AppEspaco.xl),
                  child: Column(
                    children: [
                      Icon(Icons.camera_alt, size: 48, color: AppColors.primaria),
                      SizedBox(height: AppEspaco.md),
                      Text(
                        'Capturar gabarito',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppColors.texto,
                        ),
                      ),
                      SizedBox(height: AppEspaco.xs),
                      Text(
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
              onPressed: () {
                // TODO: feature/mobile-camera — importar imagens
              },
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
            const Expanded(
              child: Center(
                child: Text(
                  'Nenhum lote enviado ainda',
                  style: TextStyle(color: AppColors.textoFraco),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
