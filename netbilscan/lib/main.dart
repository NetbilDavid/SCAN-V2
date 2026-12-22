import 'package:flutter/material.dart';

import 'logica/server/server_api.dart';
import 'telas/splash_screen.dart';
import 'telas/ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ServerApi();
  runApp(NetbilScanApp(api: api));
}

class NetbilScanApp extends StatelessWidget {
  final ServerApi api;
  const NetbilScanApp({super.key, required this.api});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NetbilScan',
      theme: temaClaro(),
      debugShowCheckedModeBanner: false,
      home: SplashScreen(api: api),
    );
  }
}
