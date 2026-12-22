// Shell de navegação do app — NavigationBar inferior com 3 abas.
import 'dart:async';

import 'package:flutter/material.dart';

import '../logica/server/server_api.dart';
import 'home_screen.dart';
import 'historico_screen.dart';
import 'configuracoes_screen.dart';

class AppShell extends StatefulWidget {
  final ServerApi api;
  const AppShell({super.key, required this.api});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _indice = 0;
  Timer? _polling;

  @override
  void initState() {
    super.initState();
    // Polling de saúde a cada 15s.
    _polling = Timer.periodic(
      const Duration(seconds: 15),
      (_) => widget.api.verificar(),
    );
  }

  @override
  void dispose() {
    _polling?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final telas = [
      HomeScreen(api: widget.api),
      HistoricoScreen(api: widget.api),
      ConfiguracoesScreen(api: widget.api),
    ];

    return Scaffold(
      body: IndexedStack(index: _indice, children: telas),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _indice,
        onDestinationSelected: (i) => setState(() => _indice = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'Histórico',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Configurações',
          ),
        ],
      ),
    );
  }
}
