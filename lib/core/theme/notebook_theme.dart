import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';

class NotebookTheme {
  const NotebookTheme._();

  @visibleForTesting
  static bool useGoogleFonts = true;

  static const double radiusSm = 8;
  static const double radiusMd = 14;
  static const double radiusLg = 20;

  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 16;
  static const double spaceLg = 24;
  static const double spaceXl = 32;

  static TextStyle handwritten({
    double fontSize = 24,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? height,
  }) {
    if (!useGoogleFonts) {
      return TextStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        height: height,
      );
    }
    return GoogleFonts.patrickHand(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
    );
  }

  static TextStyle mono({
    double fontSize = 15,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double letterSpacing = 1.5,
  }) {
    if (!useGoogleFonts) {
      return TextStyle(
        fontFamily: 'monospace',
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        letterSpacing: letterSpacing,
      );
    }
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
    );
  }

  static ThemeData light() => _build(Brightness.light, NotebookColors.light);

  static ThemeData dark() => _build(Brightness.dark, NotebookColors.dark);

  static ThemeData _build(Brightness brightness, NotebookColors colors) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: colors.accentBlue,
      brightness: brightness,
      surface: colors.paper,
    ).copyWith(
      primary: colors.accentBlue,
      secondary: colors.accentCoral,
      tertiary: colors.accentGreen,
      surface: colors.paper,
      surfaceContainerHighest: colors.paperAlt,
      onSurface: colors.ink,
      onSurfaceVariant: colors.inkMuted,
      outline: colors.borderSketch,
    );

    final baseText = brightness == Brightness.light
        ? ThemeData.light().textTheme
        : ThemeData.dark().textTheme;
    final bodyTextTheme = (useGoogleFonts
            ? GoogleFonts.nunitoTextTheme(baseText)
            : baseText)
        .apply(
      bodyColor: colors.ink,
      displayColor: colors.ink,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: colors.paper,
      extensions: [colors],
      textTheme: bodyTextTheme.copyWith(
        displaySmall: handwritten(
          fontSize: 34,
          color: colors.ink,
          height: 1.1,
        ),
        headlineMedium: handwritten(
          fontSize: 28,
          color: colors.ink,
          height: 1.15,
        ),
        headlineSmall: handwritten(
          fontSize: 23,
          color: colors.ink,
          height: 1.2,
        ),
        titleLarge: bodyTextTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: colors.ink,
        ),
        titleMedium: bodyTextTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: colors.ink,
        ),
        bodyLarge: bodyTextTheme.bodyLarge?.copyWith(
          color: colors.ink,
          height: 1.4,
        ),
        bodyMedium: bodyTextTheme.bodyMedium?.copyWith(
          color: colors.inkMuted,
          height: 1.4,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.paper,
        foregroundColor: colors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: handwritten(fontSize: 26, color: colors.ink),
      ),
      cardTheme: CardThemeData(
        color: colors.paperCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: BorderSide(color: colors.borderSketch, width: 1.6),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.paperCard,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: colors.borderSketch, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: colors.borderSketch.withValues(alpha: 0.6), width: 1.4),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: BorderSide(color: colors.accentBlue, width: 2),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.paperAlt,
        selectedColor: colors.accentBlue.withValues(alpha: 0.16),
        side: BorderSide(color: colors.borderSketch.withValues(alpha: 0.5)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        labelStyle: TextStyle(color: colors.ink, fontWeight: FontWeight.w600),
      ),
      dividerTheme: DividerThemeData(
        color: colors.ruledLine,
        thickness: 1.2,
      ),
    );
  }
}
