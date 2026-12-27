import 'package:flutter/material.dart';
import 'package:sique/presentation/theme/app_theme.dart';

/// Smooth continuous coral-glow progress ribbon for the onboarding AppBar.
///
/// Renders a hairline track, a coral gradient fill, and a crisp specular
/// leading tip dot that glides smoothly between steps. Collapses to
/// `Duration.zero` under `MediaQuery.disableAnimationsOf(context)`.
class OnboardingProgressRibbon extends StatelessWidget {
  const OnboardingProgressRibbon({
    super.key,
    required this.progress,
    this.height = 4.0,
  });

  final double progress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final clamped = progress.clamp(0.0, 1.0);

    return Semantics(
      label: 'Onboarding progress ${(clamped * 100).round()} percent',
      child: SizedBox(
        height: height + 6,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: clamped),
          duration: disableAnimations ? Duration.zero : AppMotion.normal,
          curve: Curves.easeOutCubic,
          builder: (context, val, _) {
            return CustomPaint(
              painter: _ProgressRibbonPainter(
                progress: val,
                trackColor: sc.cardElevated,
                accentColor: sc.accent,
                barHeight: height,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ProgressRibbonPainter extends CustomPainter {
  const _ProgressRibbonPainter({
    required this.progress,
    required this.trackColor,
    required this.accentColor,
    required this.barHeight,
  });

  final double progress;
  final Color trackColor;
  final Color accentColor;
  final double barHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final radius = Radius.circular(barHeight / 2);
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, centerY - barHeight / 2, size.width, barHeight),
      radius,
    );
    canvas.drawRRect(trackRect, Paint()..color = trackColor);

    final fillWidth = (size.width * progress).clamp(0.0, size.width);
    if (fillWidth <= 0) return;

    final fillRect = Rect.fromLTWH(
      0,
      centerY - barHeight / 2,
      fillWidth,
      barHeight,
    );
    final fillRRect = RRect.fromRectAndRadius(fillRect, radius);

    // Soft glow halo underneath the coral ribbon tip
    final glowPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.0);
    canvas.drawCircle(Offset(fillWidth, centerY), barHeight * 1.1, glowPaint);

    // Coral gradient fill
    final fillPaint = Paint()
      ..shader = LinearGradient(
        colors: [accentColor.withValues(alpha: 0.7), accentColor],
      ).createShader(fillRect);
    canvas.drawRRect(fillRRect, fillPaint);

    // Specular leading dot
    final tipColor = Color.lerp(accentColor, Colors.white, 0.45) ?? accentColor;
    canvas.drawCircle(
      Offset(
        fillWidth.clamp(barHeight / 2, size.width - barHeight / 2),
        centerY,
      ),
      barHeight * 0.72,
      Paint()..color = tipColor,
    );
  }

  @override
  bool shouldRepaint(_ProgressRibbonPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.accentColor != accentColor;
}
