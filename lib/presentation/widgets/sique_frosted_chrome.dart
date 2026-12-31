import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Fixed floating frosted chrome container for the Sique Design System.
///
/// Designed strictly for pinned, top-level chrome (e.g. sticky bottom CTA bars,
/// persistent top app bars, floating navigation docks).
///
/// Architecture Rule: NEVER nest [SiqueFrostedChrome] inside scrolling list items,
/// as rasterizing realtime Gaussian blurs across 60-120Hz scrolling leads to frame drops.
class SiqueFrostedChrome extends StatelessWidget {
  const SiqueFrostedChrome({
    super.key,
    required this.child,
    this.sigmaX = 18.0,
    this.sigmaY = 18.0,
    this.backgroundColor,
    this.borderColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    this.showTopBorder = true,
    this.showBottomBorder = false,
    this.borderRadius,
    this.elevation = 0.0,
    this.applyBottomSafeArea = true,
  });

  final Widget child;
  final double sigmaX;
  final double sigmaY;
  final Color? backgroundColor;
  final Color? borderColor;
  final EdgeInsetsGeometry padding;
  final bool showTopBorder;
  final bool showBottomBorder;
  final BorderRadius? borderRadius;
  final double elevation;
  final bool applyBottomSafeArea;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final resolvedBg = backgroundColor ?? sc.dockBackground;
    final resolvedBorder = borderColor ?? sc.dockBorder;
    final effectiveRadius = borderRadius ?? BorderRadius.zero;
    final double effectiveAlpha = ((resolvedBg.a) + (elevation * 0.05)).clamp(
      0.0,
      1.0,
    );
    final effectiveBg = resolvedBg.withValues(alpha: effectiveAlpha);

    final hasUniformBorder = !showTopBorder && !showBottomBorder;

    final highContrast = MediaQuery.highContrastOf(context);
    final effectiveBorderColor = highContrast
        ? sc.textPrimary.withValues(alpha: 0.35)
        : resolvedBorder;
    final effectiveBorderWidth = highContrast ? 1.5 : 1.0;

    final effectiveBorder =
        borderRadius != null && (showTopBorder || showBottomBorder)
        ? Border.all(color: effectiveBorderColor, width: effectiveBorderWidth)
        : Border(
            top: showTopBorder
                ? BorderSide(
                    color: effectiveBorderColor,
                    width: effectiveBorderWidth,
                  )
                : BorderSide.none,
            bottom: showBottomBorder
                ? BorderSide(
                    color: effectiveBorderColor,
                    width: effectiveBorderWidth,
                  )
                : BorderSide.none,
          );

    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: highContrast ? sc.cardElevated : effectiveBg,
        borderRadius: borderRadius != null
            ? effectiveRadius
            : (hasUniformBorder ? effectiveRadius : null),
        border: effectiveBorder,
      ),
      child: applyBottomSafeArea ? SafeArea(top: false, child: child) : child,
    );

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: effectiveRadius,
        child: highContrast
            ? inner
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: sigmaX, sigmaY: sigmaY),
                child: inner,
              ),
      ),
    );
  }
}
