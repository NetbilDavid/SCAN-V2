// Tela de splash — logo + carregamento inicial.
import 'package:flutter/material.dart';

import '../logica/server/server_api.dart';
import 'app_shell.dart';
import 'ui/theme.dart';

class SplashScreen extends StatefulWidget {
  final ServerApi api;
  const SplashScreen({super.key, required this.api});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    await Future.wait([
      widget.api.carregar(),
      Future.delayed(const Duration(milliseconds: 1200)),
    ]);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, __, ___) => AppShell(api: widget.api),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.superficie,
      body: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.document_scanner, size: 72, color: AppColors.primaria),
            SizedBox(height: AppEspaco.xl),
            Text(
              'NetbilScan',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: AppColors.texto,
              ),
            ),
            SizedBox(height: AppEspaco.xxl),
            SizedBox(
              width: 160,
              child: LinearProgressIndicator(),
            ),
          ],
        ),
      ),
    );
  }
}
