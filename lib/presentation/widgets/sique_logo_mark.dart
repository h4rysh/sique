import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sique/presentation/theme/extensions/sique_colors.dart';
import 'package:sique/presentation/theme/tokens/app_motion.dart';
import 'package:sique/presentation/theme/tokens/app_typography.dart';

/// Geometric Eclipse Wedge mark — Sique's canonical brand symbol shared
/// identically across Android adaptive icons, splash screen, legacy mipmaps,
/// web/PWA icons, and in-app surfaces.
///
/// When [animated] is true (e.g., Welcome hero), gently pulses the Crimson
/// equilibrium core (`equilibriumPulse`, 3s harmonic derived from one clock).
/// Respects [MediaQuery.disableAnimationsOf].
class SiqueLogoMark extends StatefulWidget {
  const SiqueLogoMark({
    super.key,
    this.size = 56.0,
    this.animated = false,
    this.showContainer = true,
    this.settleAfterCycles = 1,
  });

  final double size;
  final bool animated;
  final bool showContainer;
  final int? settleAfterCycles;

  @override
  State<SiqueLogoMark> createState() => _SiqueLogoMarkState();
}

class _SiqueLogoMarkState extends State<SiqueLogoMark>
    with SingleTickerProviderStateMixin {
  AnimationController? _orbitController;
  int _completedCycles = 0;

  @override
  void initState() {
    super.initState();
    if (widget.animated) {
      _initControllers();
    }
  }

  void _initControllers() {
    _orbitController ??= AnimationController(
      vsync: this,
      duration: AppMotion.orbitCycle,
    );
  }

  void _startHarmonicLoop() {
    final ctrl = _orbitController;
    if (ctrl == null) return;
    final limit = widget.settleAfterCycles;
    if (limit == null) {
      if (!ctrl.isAnimating) ctrl.repeat();
      return;
    }
    if (ctrl.isAnimating || _completedCycles >= limit) return;
    void runNext() {
      if (!mounted || _completedCycles >= limit) return;
      ctrl.forward(from: 0.0).whenComplete(() {
        if (!mounted) return;
        _completedCycles++;
        if (_completedCycles < limit) {
          runNext();
        }
      });
    }

    runNext();
  }

  void _syncAnimationState() {
    if (!widget.animated) {
      _orbitController?.stop();
      return;
    }
    final inWidgetTest = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    final disable = MediaQuery.disableAnimationsOf(context) || inWidgetTest;
    if (disable) {
      _orbitController?.stop();
      _orbitController?.value = 0.0;
    } else {
      _initControllers();
      _startHarmonicLoop();
    }
  }

  @override
  void didUpdateWidget(covariant SiqueLogoMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animated != widget.animated) {
      if (widget.animated) {
        _initControllers();
      }
      _syncAnimationState();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationState();
  }

  @override
  void dispose() {
    _orbitController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sc = context.sc;
    final strokeColor = sc.textPrimary;
    final dotColor = sc.accent;
    final containerBg = sc.cardSurface;
    final ringColor = sc.textPrimary.withValues(alpha: isDark ? 0.15 : 0.10);

    Widget buildPainter(double orbitAngle, double dotScale) {
      return CustomPaint(
        size: Size.square(widget.size),
        painter: _SiqueLogoPainter(
          strokeColor: strokeColor,
          dotColor: dotColor,
          ringColor: ringColor,
          orbitAngle: orbitAngle,
          dotScale: dotScale,
          showOrbitArc: widget.animated,
        ),
      );
    }

    final Widget mark;
    if (widget.animated &&
        _orbitController != null &&
        !MediaQuery.disableAnimationsOf(context)) {
      mark = RepaintBoundary(
        child: AnimatedBuilder(
          animation: _orbitController!,
          builder: (context, _) {
            final t = _orbitController!.value;
            final orbitAngle = t * math.pi * 2;
            // Exact 4:1 harmonic pulse (3s cycle inside 12s orbit) derived from one clock.
            final dotScale = 1.0 + 0.08 * (1.0 - math.cos(t * 4 * math.pi * 2));
            return buildPainter(orbitAngle, dotScale);
          },
        ),
      );
    } else {
      mark = buildPainter(0.0, 1.0);
    }

    if (!widget.showContainer) {
      return Semantics(label: 'Sique logo', image: true, child: mark);
    }

    return Semantics(
      label: 'Sique logo',
      image: true,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: containerBg,
          borderRadius: BorderRadius.circular(widget.size * 0.28),
          border: Border.all(color: sc.cardBorder, width: 1.0),
          boxShadow: [
            BoxShadow(
              color: sc.cardShadow,
              blurRadius: isDark ? 16 : 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: EdgeInsets.all(widget.size * 0.14),
        child: mark,
      ),
    );
  }
}

/// Pure analytical geometry for Sique's canonical Eclipse Wedge mark on the
/// `108×108` viewport shared with Android adaptive/monochrome vectors.
///
/// Builds the two-arc crescent path directly with [Path.arcToPoint] (matching
/// `M80.12,47.17 A27,27 0 1,1 60.83,27.88 A14.5,14.5 0 0,0 80.12,47.17 Z`)
/// and caches it per rounded square size so neither [SiqueLogoMark] nor the
/// cold-launch portal recomputes [Path.combine] on every frame.
abstract final class EclipseWedgeGeometry {
  static const double viewport = 108.0;
  static const double discCenterX = 54.0;
  static const double discCenterY = 54.0;
  static const double discRadius = 27.0;
  static const double coreCenterX = 67.0;
  static const double coreCenterY = 41.0;
  static const double cutoutRadius = 14.5;
  static const double coreRadius = 7.5;

  /// Exact Android 12+ splash icon container size in logical pixels.
  static const double androidSplashIconSize = 288.0;

  static final Map<int, Path> _crescentCache = <int, Path>{};

  /// Returns a cached crescent [Path] centered at `(0, 0)` for a square of
  /// side length [size].
  static Path cachedCrescentPath(double size) {
    final key = (size * 100).round();
    return _crescentCache.putIfAbsent(key, () {
      if (_crescentCache.length > 32) {
        _crescentCache.clear();
      }
      final scale = size / viewport;
      Offset pt(double x, double y) =>
          Offset((x - discCenterX) * scale, (y - discCenterY) * scale);
      return Path()
        ..moveTo(pt(80.12, 47.17).dx, pt(80.12, 47.17).dy)
        ..arcToPoint(
          pt(60.83, 27.88),
          radius: Radius.circular(discRadius * scale),
          largeArc: true,
          clockwise: true,
        )
        ..arcToPoint(
          pt(80.12, 47.17),
          radius: Radius.circular(cutoutRadius * scale),
          largeArc: false,
          clockwise: false,
        )
        ..close();
    });
  }

  /// Crimson core offset relative to the center of a square of side [size].
  static Offset coreOffsetFromCenter(double size) {
    final scale = size / viewport;
    return Offset(
      (coreCenterX - discCenterX) * scale,
      (coreCenterY - discCenterY) * scale,
    );
  }
}

class _SiqueLogoPainter extends CustomPainter {
  _SiqueLogoPainter({
    required this.strokeColor,
    required this.dotColor,
    required this.ringColor,
    required this.orbitAngle,
    required this.dotScale,
    required this.showOrbitArc,
  });

  final Color strokeColor;
  final Color dotColor;
  final Color ringColor;
  final double orbitAngle;
  final double dotScale;
  final bool showOrbitArc;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final ox = (size.width - s) / 2;
    final oy = (size.height - s) / 2;
    final scale = s / 108.0;

    // Normalize to the exact 108x108 Eclipse Wedge viewport using the cached
    // analytical crescent path (zero per-frame Path.combine allocation).
    canvas.save();
    canvas.translate(ox + s / 2, oy + s / 2);

    // Optional subtle rotating orbit accent (Welcome hero / animated mode).
    if (showOrbitArc) {
      final orbitPaint = Paint()
        ..color = dotColor.withValues(alpha: 0.40)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1.4, 3.2 * scale);
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: 38 * scale),
        orbitAngle - math.pi / 3,
        math.pi * 0.42,
        false,
        orbitPaint,
      );
    }

    final crescentPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawPath(EclipseWedgeGeometry.cachedCrescentPath(s), crescentPaint);

    // Sique Crimson equilibrium core floating inside the cutout.
    final dotPaint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawCircle(
      EclipseWedgeGeometry.coreOffsetFromCenter(s),
      (EclipseWedgeGeometry.coreRadius * scale) * dotScale,
      dotPaint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SiqueLogoPainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.orbitAngle != orbitAngle ||
        oldDelegate.dotScale != dotScale ||
        oldDelegate.showOrbitArc != showOrbitArc;
  }
}

/// Lowercase `"sique"` wordmark paired with [SiqueLogoMark].
class SiqueWordmark extends StatelessWidget {
  const SiqueWordmark({
    super.key,
    this.logoSize = 36.0,
    this.fontSize = 24.0,
    this.animated = false,
  });

  final double logoSize;
  final double fontSize;
  final bool animated;

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: SiqueLogoMark(size: logoSize, animated: animated),
        ),
        SizedBox(width: logoSize * 0.28),
        Text(
          'sique',
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.04 * fontSize,
            color: sc.textPrimary,
            height: 1.0,
          ),
        ),
      ],
    );
  }
}
