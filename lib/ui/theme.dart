// Colores y estilo de PodCarp: los mismos de CarpioTV (oscuro con acento rojo).

import 'package:material_ui/material_ui.dart';

const accent = Color(0xFFE53935);
const bgDark = Color(0xFF0E0F13);
const surfaceDark = Color(0xFF1C1F27);

/// Tema oscuro «PodCarp» (como CarpioTV).
ThemeData podcarpDark() {
  final scheme = const ColorScheme.dark(
    primary: accent,
    onPrimary: Colors.white,
    primaryContainer: accent,
    onPrimaryContainer: Colors.white,
    secondary: Color(0xFFE6E6E6),
    onSecondary: Color(0xFF111111),
    tertiary: Colors.white,
    surface: surfaceDark,
    surfaceContainerLowest: bgDark,
    surfaceContainerLow: Color(0xFF16181E),
    surfaceContainer: surfaceDark,
    surfaceContainerHigh: surfaceDark,
    surfaceContainerHighest: Color(0xFF262A33),
    outline: Color(0xFF787C86),
  );
  return _base(scheme).copyWith(scaffoldBackgroundColor: bgDark);
}

/// Tema claro con el mismo rojo.
ThemeData podcarpLight() => _base(ColorScheme.fromSeed(seedColor: accent, primary: accent));

/// Tema a partir de un esquema (Material You usa los colores del fondo de pantalla).
ThemeData fromScheme(ColorScheme s) => _base(s);

ThemeData _base(ColorScheme s) => ThemeData(
      colorScheme: s,
      useMaterial3: true,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        // Paso suave entre pantallas (como en CarpioTV 1.36).
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      }),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: s.primary.withValues(alpha: 0.25),
        labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, color: s.onSurface)),
      ),
      chipTheme: ChipThemeData(side: BorderSide(color: s.outline.withValues(alpha: 0.4))),
      // Línea roja de 3 bajo la barra superior (como CarpioTV), y la barra no cambia de color al desplazar.
      appBarTheme: AppBarTheme(
        shape: Border(bottom: BorderSide(color: s.primary, width: 3)),
        scrolledUnderElevation: 0,
      ),
      // Separadores y línea bajo pestañas discretos (no blancos).
      dividerTheme: DividerThemeData(color: s.outline.withValues(alpha: 0.25), thickness: 1),
      tabBarTheme: TabBarThemeData(
        indicatorColor: s.primary,
        labelColor: s.primary,
        dividerColor: Colors.transparent, // ya está la línea roja de la barra
      ),
    );
