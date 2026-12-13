import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_notebook_club/core/services/feedback_service.dart';
import 'package:the_notebook_club/core/theme/notebook_colors.dart';
import 'package:the_notebook_club/core/theme/notebook_theme.dart';

/// Helper checking both system accessibility and user in-app preference.
bool shouldReduceMotion(BuildContext context, WidgetRef ref) {
  final systemReduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final appReduced = ref.watch(settingsProvider.select((s) => s.reducedMotion));
  return systemReduced || appReduced;
}

/// Ruled notebook paper background with subtle horizontal blue lines and
/// a classic red vertical margin line on wider screens.
class RuledPaperBackground extends StatelessWidget {
  const RuledPaperBackground({
    super.key,
    required this.child,
    this.showMargin = true,
    this.lineSpacing = 32,
  });

  final Widget child;
  final bool showMargin;
  final double lineSpacing;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return DecoratedBox(
      decoration: BoxDecoration(color: colors.paper),
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _RuledPaperPainter(
            lineColor: colors.ruledLine.withValues(alpha: 0.55),
            marginColor: colors.marginRed.withValues(alpha: 0.45),
            showMargin: showMargin,
            lineSpacing: lineSpacing,
          ),
          child: child,
        ),
      ),
    );
  }
}

class _RuledPaperPainter extends CustomPainter {
  _RuledPaperPainter({
    required this.lineColor,
    required this.marginColor,
    required this.showMargin,
    required this.lineSpacing,
  });

  final Color lineColor;
  final Color marginColor;
  final bool showMargin;
  final double lineSpacing;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.0;

    for (double y = lineSpacing; y < size.height; y += lineSpacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }

    if (showMargin && size.width > 520) {
      final marginPaint = Paint()
        ..color = marginColor
        ..strokeWidth = 1.5;
      const marginX = 56.0;
      canvas.drawLine(
        const Offset(marginX, 0),
        Offset(marginX, size.height),
        marginPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RuledPaperPainter oldDelegate) {
    return oldDelegate.lineColor != lineColor ||
        oldDelegate.marginColor != marginColor ||
        oldDelegate.showMargin != showMargin ||
        oldDelegate.lineSpacing != lineSpacing;
  }
}

/// Paper-sheet card with sketch ink border and crisp offset shadow.
class SketchCard extends StatelessWidget {
  const SketchCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.backgroundColor,
    this.borderColor,
    this.onTap,
    this.radius = NotebookTheme.radiusMd,
    this.elevationOffset = 3,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final VoidCallback? onTap;
  final double radius;
  final double elevationOffset;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final bg = backgroundColor ?? colors.paperCard;
    final border = borderColor ?? colors.borderSketch;

    final box = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border, width: 1.7),
        boxShadow: [
          BoxShadow(
            color: colors.paperShadow,
            offset: Offset(elevationOffset, elevationOffset),
            blurRadius: 0,
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        child: onTap != null
            ? InkWell(
                borderRadius: BorderRadius.circular(radius - 1),
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              )
            : Padding(padding: padding, child: child),
      ),
    );
    return box;
  }
}

/// Hand-inked primary/secondary CTA button.
class InkButton extends ConsumerWidget {
  const InkButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color,
    this.outlined = false,
    this.loading = false,
    this.expanded = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;
  final bool outlined;
  final bool loading;
  final bool expanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notebookColors;
    final accent = color ?? colors.accentBlue;

    final content = Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: outlined ? accent : Colors.white,
            ),
          )
        else if (icon != null)
          Icon(icon, size: 19),
        if (loading || icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
        ),
      ],
    );

    void handleTap() {
      ref.read(feedbackServiceProvider).playTap();
      onPressed?.call();
    }

    final style = outlined
        ? OutlinedButton.styleFrom(
            foregroundColor: accent,
            side: BorderSide(color: accent, width: 1.8),
            backgroundColor: colors.paperCard,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(NotebookTheme.radiusMd),
            ),
          )
        : FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(NotebookTheme.radiusMd),
              side: BorderSide(color: colors.borderSketch, width: 1.5),
            ),
          );

    final button = outlined
        ? OutlinedButton(
            onPressed: (loading || onPressed == null) ? null : handleTap,
            style: style,
            child: content,
          )
        : FilledButton(
            onPressed: (loading || onPressed == null) ? null : handleTap,
            style: style,
            child: content,
          );

    return expanded ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Stamp / sticker pill badge.
class NotebookBadge extends StatelessWidget {
  const NotebookBadge({
    super.key,
    required this.label,
    this.color,
    this.icon,
  });

  final String label;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final tint = color ?? colors.accentBlue;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tint.withValues(alpha: 0.7), width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: tint),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tint,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AvatarPreset {
  const AvatarPreset(this.id, this.label, this.icon, this.color);

  final String id;
  final String label;
  final IconData icon;
  final Color color;

  static const List<AvatarPreset> all = [
    AvatarPreset('pen', 'Fountain Pen', Icons.edit_rounded, Color(0xFF2855B8)),
    AvatarPreset('plane', 'Paper Plane', Icons.send_rounded, Color(0xFFD64933)),
    AvatarPreset('owl', 'Night Owl', Icons.auto_stories_rounded, Color(0xFF6B4C9A)),
    AvatarPreset('compass', 'Explorer', Icons.explore_rounded, Color(0xFF2C7A58)),
    AvatarPreset('bulb', 'Bright Spark', Icons.lightbulb_rounded, Color(0xFFD88424)),
    AvatarPreset('rocket', 'Doodle Rocket', Icons.rocket_launch_rounded, Color(0xFF0077B6)),
    AvatarPreset('music', 'Chalk Tune', Icons.music_note_rounded, Color(0xFFC9184A)),
    AvatarPreset('crown', 'Class Captain', Icons.workspace_premium_rounded, Color(0xFFB07D16)),
  ];

  static AvatarPreset byId(String? id) {
    return all.firstWhere(
      (a) => a.id == id,
      orElse: () => all.first,
    );
  }
}

class NotebookAvatar extends StatelessWidget {
  const NotebookAvatar({
    super.key,
    required this.avatarId,
    this.avatarUrl,
    this.size = 44,
    this.online,
  });

  final String? avatarId;
  final String? avatarUrl;
  final double size;
  final bool? online;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final preset = AvatarPreset.byId(avatarId);

    Widget avatarCircle = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: preset.color.withValues(alpha: 0.16),
        border: Border.all(color: colors.borderSketch, width: 1.6),
      ),
      clipBehavior: Clip.antiAlias,
      child: (avatarUrl != null && avatarUrl!.isNotEmpty)
          ? Image.network(
              avatarUrl!,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Icon(
                preset.icon,
                color: preset.color,
                size: size * 0.54,
              ),
            )
          : Icon(
              preset.icon,
              color: preset.color,
              size: size * 0.54,
            ),
    );

    if (online == null) return avatarCircle;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatarCircle,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: size * 0.28,
            height: size * 0.28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: online! ? colors.accentGreen : colors.inkMuted,
              border: Border.all(color: colors.paperCard, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

/// Hand-drawn style section heading with highlighter underline.
class NotebookSectionHeader extends StatelessWidget {
  const NotebookSectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.accentColor,
  });

  final String title;
  final Widget? trailing;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    final accent = accentColor ?? colors.accentAmber;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: NotebookTheme.handwritten(
                  fontSize: 25,
                  color: colors.ink,
                ),
              ),
              Container(
                width: 48,
                height: 4,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class LoadingNotebook extends StatelessWidget {
  const LoadingNotebook({super.key, this.message = 'Opening notebook...'});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: colors.accentBlue),
            const SizedBox(height: 14),
            Text(
              message,
              style: NotebookTheme.handwritten(fontSize: 21, color: colors.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyNotebookState extends StatelessWidget {
  const EmptyNotebookState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.notebookColors;
    return SketchCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: colors.inkMuted),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: NotebookTheme.handwritten(fontSize: 22, color: colors.ink),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (action != null) ...[
            const SizedBox(height: 14),
            action!,
          ],
        ],
      ),
    );
  }
}
