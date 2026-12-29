import 'package:flutter/material.dart';
import 'package:sique/presentation/theme/extensions/sique_colors.dart';
import 'package:sique/presentation/theme/tokens/app_haptics.dart';
import 'package:sique/presentation/theme/tokens/app_motion.dart';
import 'package:sique/presentation/theme/tokens/app_radii.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';

/// Flagship Matte Obsidian tonal card component for the Sique Design System.
///
/// Features:
/// - Deep obsidian surface tones ([AppColors.cardSurface] / [AppColors.cardElevated]).
/// - Hairline border (1px solid [AppColors.cardBorder] or custom [borderColor]/[border]).
/// - Continuous curvature corner radius (default 22dp).
/// - Optional integrated tactile press bounce via [onTap] / [onLongPress].
class SiqueTonalCard extends StatelessWidget {
  const SiqueTonalCard({
    super.key,
    required this.child,
    this.backgroundColor,
    this.borderColor,
    this.border,
    this.borderRadius,
    this.padding = const EdgeInsets.all(24),
    this.margin,
    this.boxShadow,
    this.onTap,
    this.onLongPress,
    this.isElevated = false,
    this.enabled = true,
    this.enableHaptics = true,
    this.haptic,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.scaleDown = 0.972,
    this.animateChanges = false,
  });

  final Widget child;
  final Color? backgroundColor;
  final Color? borderColor;
  final BoxBorder? border;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final List<BoxShadow>? boxShadow;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool isElevated;
  final bool enabled;
  final bool enableHaptics;
  final SiqueHaptic? haptic;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool autofocus;
  final double scaleDown;
  final bool animateChanges;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final effectiveBg =
        backgroundColor ?? (isElevated ? sc.cardElevated : sc.cardSurface);
    final isCustomBg =
        backgroundColor != null &&
        backgroundColor != sc.cardSurface &&
        backgroundColor != sc.cardElevated;
    final isDarkBg = effectiveBg.computeLuminance() < 0.3;
    final effectiveBorder =
        border ??
        (borderColor != null
            ? Border.all(color: borderColor!, width: 1.0)
            : (isLight
                  ? Border.all(color: const Color(0x14000000), width: 1.0)
                  : Border.all(color: sc.cardBorder, width: 0.9)));
    final effectiveRadius = borderRadius ?? AppRadii.cardLarge;

    // Subtle top-lit dimensional gradient for dark anodized surfaces.
    // Light mode renders crisp pure porcelain white without bottom grey tint.
    final surfaceGradient = isCustomBg
        ? (isDarkBg
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.25, 1.0],
                  colors: [
                    Color.lerp(effectiveBg, Colors.white, 0.04) ?? effectiveBg,
                    effectiveBg,
                    effectiveBg,
                  ],
                )
              : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.75, 1.0],
                  colors: [
                    effectiveBg,
                    effectiveBg,
                    Color.lerp(effectiveBg, Colors.black, 0.04) ?? effectiveBg,
                  ],
                ))
        : (isLight
              ? null
              : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.35, 1.0],
                  colors: [
                    Color.lerp(
                          effectiveBg,
                          Colors.white,
                          isElevated ? 0.03 : 0.02,
                        ) ??
                        effectiveBg,
                    effectiveBg,
                    Color.lerp(effectiveBg, Colors.black, 0.05) ?? effectiveBg,
                  ],
                ));

    final effectiveShadows =
        boxShadow ??
        (isLight
            ? [
                // Crisp tight porcelain contact shadow
                const BoxShadow(
                  color: Color(0x0D000000),
                  blurRadius: 3,
                  offset: Offset(0, 1.5),
                ),
                // Whisper-tight lift without muddy gray halo
                const BoxShadow(
                  color: Color(0x0C000000),
                  blurRadius: 8,
                  spreadRadius: -2,
                  offset: Offset(0, 4),
                ),
              ]
            : [
                // Whisper-tight dark contact shadow (Linear / Apple HIG OLED restraint)
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ]);

    final specularTopColor = isCustomBg
        ? (isDarkBg
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.65))
        : sc.specularHighlightTop;

    final cardDecoration = BoxDecoration(
      color: surfaceGradient == null ? effectiveBg : null,
      gradient: surfaceGradient,
      borderRadius: effectiveRadius,
      border: effectiveBorder,
      boxShadow: effectiveShadows,
    );
    final Widget cardInner = (!isLight || isCustomBg)
        ? CustomPaint(
            foregroundPainter: _TopSpecularRimPainter(
              borderRadius: effectiveRadius,
              topColor: specularTopColor,
              bottomColor: sc.specularHighlightBottom,
            ),
            child: Padding(padding: padding, child: child),
          )
        : Padding(padding: padding, child: child);
    final cardContent = animateChanges && !disableAnimations
        ? AnimatedContainer(
            duration: AppMotion.micro,
            curve: AppMotion.easeOut,
            margin: margin,
            decoration: cardDecoration,
            child: cardInner,
          )
        : Container(
            margin: margin,
            decoration: cardDecoration,
            child: cardInner,
          );

    if (onTap != null || onLongPress != null) {
      return SiqueBouncy(
        onTap: onTap,
        onLongPress: onLongPress,
        enabled: enabled,
        enableHaptics: enableHaptics,
        haptic: haptic,
        scaleDown: scaleDown,
        semanticLabel: semanticLabel,
        focusNode: focusNode,
        autofocus: autofocus,
        focusBorderRadius: effectiveRadius,
        child: cardContent,
      );
    }

    return cardContent;
  }
}

/// Paints a crisp 1px top-lit specular rim around the card border so dark and
/// light surfaces read with subtle hardware-like 3D beveling.
class _TopSpecularRimPainter extends CustomPainter {
  const _TopSpecularRimPainter({
    required this.borderRadius,
    required this.topColor,
    required this.bottomColor,
  });

  final BorderRadius borderRadius;
  final Color topColor;
  final Color bottomColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(0.75);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.28, 1.0],
        colors: [
          topColor,
          topColor.withValues(alpha: topColor.a * 0.18),
          bottomColor,
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_TopSpecularRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor;
}
