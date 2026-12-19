import 'package:material_ui/material_ui.dart';

/// Brand colours from the prototype: emerald binding, gold accent.
class RattilColors {
  static const emerald = Color(0xFF0E5A47);
  static const emeraldDark = Color(0xFF093F32);
  static const gold = Color(0xFFD4A62A);
}

class RattilTheme {
  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: RattilColors.emerald,
      brightness: brightness,
    ).copyWith(
      primary: brightness == Brightness.light
          ? RattilColors.emerald
          : RattilColors.gold,
      secondary: RattilColors.gold,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      appBarTheme: const AppBarTheme(
        backgroundColor: RattilColors.emerald,
        foregroundColor: Colors.white,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    );
  }
}
