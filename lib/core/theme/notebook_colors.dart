import 'package:flutter/material.dart';

/// Semantic color tokens for The Notebook Club's paper-and-ink design system.
@immutable
class NotebookColors extends ThemeExtension<NotebookColors> {
  const NotebookColors({
    required this.paper,
    required this.paperCard,
    required this.paperAlt,
    required this.ink,
    required this.inkMuted,
    required this.ruledLine,
    required this.marginRed,
    required this.accentBlue,
    required this.accentCoral,
    required this.accentGreen,
    required this.accentAmber,
    required this.accentPurple,
    required this.borderSketch,
    required this.paperShadow,
  });

  final Color paper;
  final Color paperCard;
  final Color paperAlt;
  final Color ink;
  final Color inkMuted;
  final Color ruledLine;
  final Color marginRed;
  final Color accentBlue;
  final Color accentCoral;
  final Color accentGreen;
  final Color accentAmber;
  final Color accentPurple;
  final Color borderSketch;
  final Color paperShadow;

  static const light = NotebookColors(
    paper: Color(0xFFFBF7EE),
    paperCard: Color(0xFFFFFDF8),
    paperAlt: Color(0xFFF1E9D8),
    ink: Color(0xFF1F2937),
    inkMuted: Color(0xFF5D6675),
    ruledLine: Color(0xFFD5E3EF),
    marginRed: Color(0xFFE27D7A),
    accentBlue: Color(0xFF2855B8),
    accentCoral: Color(0xFFD64933),
    accentGreen: Color(0xFF2C7A58),
    accentAmber: Color(0xFFD88424),
    accentPurple: Color(0xFF6B4C9A),
    borderSketch: Color(0xFF333C4D),
    paperShadow: Color(0x22262E3D),
  );

  static const dark = NotebookColors(
    paper: Color(0xFF161920),
    paperCard: Color(0xFF202531),
    paperAlt: Color(0xFF282F3E),
    ink: Color(0xFFF4EFE4),
    inkMuted: Color(0xFFA7B0BE),
    ruledLine: Color(0xFF2B3445),
    marginRed: Color(0xFF9E4B4E),
    accentBlue: Color(0xFF74A0FF),
    accentCoral: Color(0xFFF27B6A),
    accentGreen: Color(0xFF58B98D),
    accentAmber: Color(0xFFF2A65A),
    accentPurple: Color(0xFFA58AD1),
    borderSketch: Color(0xFF4F596E),
    paperShadow: Color(0x55000000),
  );

  @override
  NotebookColors copyWith({
    Color? paper,
    Color? paperCard,
    Color? paperAlt,
    Color? ink,
    Color? inkMuted,
    Color? ruledLine,
    Color? marginRed,
    Color? accentBlue,
    Color? accentCoral,
    Color? accentGreen,
    Color? accentAmber,
    Color? accentPurple,
    Color? borderSketch,
    Color? paperShadow,
  }) {
    return NotebookColors(
      paper: paper ?? this.paper,
      paperCard: paperCard ?? this.paperCard,
      paperAlt: paperAlt ?? this.paperAlt,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      ruledLine: ruledLine ?? this.ruledLine,
      marginRed: marginRed ?? this.marginRed,
      accentBlue: accentBlue ?? this.accentBlue,
      accentCoral: accentCoral ?? this.accentCoral,
      accentGreen: accentGreen ?? this.accentGreen,
      accentAmber: accentAmber ?? this.accentAmber,
      accentPurple: accentPurple ?? this.accentPurple,
      borderSketch: borderSketch ?? this.borderSketch,
      paperShadow: paperShadow ?? this.paperShadow,
    );
  }

  @override
  NotebookColors lerp(ThemeExtension<NotebookColors>? other, double t) {
    if (other is! NotebookColors) return this;
    return NotebookColors(
      paper: Color.lerp(paper, other.paper, t)!,
      paperCard: Color.lerp(paperCard, other.paperCard, t)!,
      paperAlt: Color.lerp(paperAlt, other.paperAlt, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      ruledLine: Color.lerp(ruledLine, other.ruledLine, t)!,
      marginRed: Color.lerp(marginRed, other.marginRed, t)!,
      accentBlue: Color.lerp(accentBlue, other.accentBlue, t)!,
      accentCoral: Color.lerp(accentCoral, other.accentCoral, t)!,
      accentGreen: Color.lerp(accentGreen, other.accentGreen, t)!,
      accentAmber: Color.lerp(accentAmber, other.accentAmber, t)!,
      accentPurple: Color.lerp(accentPurple, other.accentPurple, t)!,
      borderSketch: Color.lerp(borderSketch, other.borderSketch, t)!,
      paperShadow: Color.lerp(paperShadow, other.paperShadow, t)!,
    );
  }
}

extension NotebookThemeContext on BuildContext {
  NotebookColors get notebookColors =>
      Theme.of(this).extension<NotebookColors>() ?? NotebookColors.light;
}
