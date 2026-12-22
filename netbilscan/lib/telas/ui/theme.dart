// Tema visual do NetbilScan — Material Design 3, paleta laranja, tema claro.
import 'package:flutter/material.dart';

// ── Cores ────────────────────────────────────────────────────────────────────

abstract final class AppColors {
  static const primaria = Color(0xFFEA580C);
  static const primariaEscura = Color(0xFFC2410C);

  static const fundo = Color(0xFFF4F6FA);
  static const superficie = Colors.white;

  static const texto = Color(0xFF0F1B33);
  static const textoFraco = Color(0xFF5B6880);
  static const borda = Color(0xFFE1E6EE);

  static const ok = Color(0xFF16A34A);
  static const erro = Color(0xFFDC2626);
  static const alerta = Color(0xFFD97706);
  static const info = Color(0xFF0EA5C6);

  // Câmera (dark).
  static const cameraFundo = Color(0xFF0B0E14);
  static const cameraSuperficie = Color(0xFF151A23);
}

// ── Espaçamentos ─────────────────────────────────────────────────────────────

abstract final class AppEspaco {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

// ── Raios ────────────────────────────────────────────────────────────────────

abstract final class AppRaio {
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 10;
}

// ── Fontes ───────────────────────────────────────────────────────────────────

abstract final class AppFonte {
  static TextStyle numeros({double? fontSize, Color? color}) => TextStyle(
        fontFamily: 'Cascadia Mono',
        fontFamilyFallback: const ['Consolas', 'monospace'],
        fontSize: fontSize ?? 14,
        color: color ?? AppColors.texto,
      );
}

// ── Tema ─────────────────────────────────────────────────────────────────────

ThemeData temaClaro() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: AppColors.primaria,
    brightness: Brightness.light,
    surface: AppColors.superficie,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.fundo,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.superficie,
      foregroundColor: AppColors.texto,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
    cardTheme: CardThemeData(
      color: AppColors.superficie,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRaio.lg),
        side: const BorderSide(color: AppColors.borda),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primaria,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRaio.md),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.texto,
        side: const BorderSide(color: AppColors.borda),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRaio.md),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.superficie,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRaio.md),
        borderSide: const BorderSide(color: AppColors.borda),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRaio.md),
        borderSide: const BorderSide(color: AppColors.borda),
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: AppEspaco.lg, vertical: AppEspaco.md),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.superficie,
      indicatorColor: AppColors.primaria.withAlpha(30),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.primaria);
        }
        return const TextStyle(fontSize: 12, color: AppColors.textoFraco);
      }),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRaio.md)),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.borda, space: 1),
  );
}
