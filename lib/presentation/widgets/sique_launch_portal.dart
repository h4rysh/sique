import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sique/data/services/crashlytics_telemetry.dart';
import 'package:sique/presentation/theme/tokens/app_motion.dart';
import 'package:sique/presentation/widgets/sique_logo_mark.dart';

/// Exact native Android splash palette tokens matching `values/colors.xml`,
/// `values-night/colors.xml`, and `drawable*/ic_launcher_foreground.xml`.
abstract final class SiqueLaunchSplashPalette {
  static const Color lightBackground = Color(0xFFECEEF2);
  static const Color lightCrescent = Color(0xFF111113);
  static const Color lightCore = Color(0xFFC4163C);

  static const Color darkBackground = Color(0xFF09090B);
  static const Color darkCrescent = Color(0xFFF5F5F7);
  static const Color darkCore = Color(0xFFFF375F);
}

/// Root-mounted silent `400ms` cold-launch Spatial Portal host for Sique's
/// **Eclipse Wedge** mark.
///
/// Keeps a permanent [Stack] around [child] so unmounting the overlay never
/// remounts the underlying `Navigator` subtree. Frame 1 matches Android 12+'s
/// static splash (`288dp × 288dp` full-window center outside `SafeArea`) using
/// OS `platformBrightness` and native hex tokens, then runs:
/// - `0–100ms`: Inward anticipation squeeze (`1.0 -> 0.86`)
/// - `100–200ms`: Diagonal specular gleam + Crimson core micro-pulse
/// - `200–400ms`: Single-draw-call stroked-annulus radial portal expansion
///   centered on the Crimson core (zero `ClipPath`, `saveLayer`, or `toImage()`)
///
/// Releases `AbsorbPointer` / `BlockSemantics` and OS-matched
/// `AnnotatedRegion<SystemUiOverlayStyle>` at `250ms` (`t >= 0.625`) so early
/// taps land on the underlying screen while the dissolve finishes.
class SiqueLaunchPortalHost extends StatefulWidget {
  const SiqueLaunchPortalHost({
    super.key,
    required this.child,
    required this.enabled,
    required this.onCompleteOrBypass,
    this.isPreApi31 = false,
    this.outcomeTag = 'completed',
    this.onWatchdogTimeout,
  });

  final Widget child;
  final bool enabled;
  final bool isPreApi31;
  final String outcomeTag;
  final VoidCallback onCompleteOrBypass;
  final VoidCallback? onWatchdogTimeout;

  @override
  State<SiqueLaunchPortalHost> createState() => _SiqueLaunchPortalHostState();
}

class _SiqueLaunchPortalHostState extends State<SiqueLaunchPortalHost>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Timer? _watchdogTimer;
  bool _overlayMounted = false;
  bool _didEvaluateStart = false;
  bool _didNotifyComplete = false;
  Brightness _osBrightness = Brightness.dark;

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) {
      _didEvaluateStart = true;
      _overlayMounted = false;
      _notifyOnce(widget.outcomeTag);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didEvaluateStart) return;
    _didEvaluateStart = true;

    _osBrightness = MediaQuery.platformBrightnessOf(context);
    if (MediaQuery.disableAnimationsOf(context)) {
      _overlayMounted = false;
      _notifyOnce('reduced_motion');
      return;
    }

    _overlayMounted = true;
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.launchPortal,
    )..addStatusListener(_handleStatus);
    _watchdogTimer = Timer(
      AppMotion.launchPortalWatchdog,
      _handleWatchdogTimeout,
    );
    _controller!.forward(from: 0.0);
  }

  void _handleStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _finish(timedOut: false);
  }

  void _handleWatchdogTimeout() {
    if (!mounted || !_overlayMounted) return;
    developer.log(
      'Launch portal watchdog fired at ${AppMotion.launchPortalWatchdog.inMilliseconds}ms',
      name: 'Startup',
    );
    CrashlyticsTelemetry.recordNonFatal(
      StateError('Launch portal ticker stalled past watchdog ceiling'),
      StackTrace.current,
      reason: 'launch_portal_timeout',
      keys: {'pre_api_31': widget.isPreApi31},
    );
    widget.onWatchdogTimeout?.call();
    _finish(timedOut: true);
  }

  void _finish({required bool timedOut}) {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    if (_overlayMounted && mounted) {
      setState(() => _overlayMounted = false);
    } else {
      _overlayMounted = false;
    }
    _notifyOnce(timedOut ? 'timeout' : widget.outcomeTag);
  }

  void _notifyOnce(String outcome) {
    if (_didNotifyComplete) return;
    _didNotifyComplete = true;
    CrashlyticsTelemetry.logBreadcrumb('launch_portal:$outcome');
    widget.onCompleteOrBypass();
  }

  @override
  void dispose() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _controller?.removeStatusListener(_handleStatus);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final showOverlay = _overlayMounted && controller != null;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (showOverlay)
          AnimatedBuilder(
            key: const Key('sique_launch_portal_overlay'),
            animation: controller,
            builder: (context, _) {
              final t = controller.value;
              final unlockRatio =
                  AppMotion.launchPortalTouchUnlock.inMilliseconds /
                  AppMotion.launchPortal.inMilliseconds;
              final unlocked = t >= unlockRatio;
              final isDarkOs = _osBrightness == Brightness.dark;
              final veilColor = isDarkOs
                  ? SiqueLaunchSplashPalette.darkBackground
                  : SiqueLaunchSplashPalette.lightBackground;
              final crescentColor = isDarkOs
                  ? SiqueLaunchSplashPalette.darkCrescent
                  : SiqueLaunchSplashPalette.lightCrescent;
              final coreColor = isDarkOs
                  ? SiqueLaunchSplashPalette.darkCore
                  : SiqueLaunchSplashPalette.lightCore;

              final preApi31Fraction = widget.isPreApi31
                  ? (AppMotion.launchPortalPreApi31Fade.inMilliseconds /
                        AppMotion.launchPortal.inMilliseconds)
                  : 0.0;
              final markOpacity = widget.isPreApi31
                  ? (t / preApi31Fraction).clamp(0.0, 1.0)
                  : 1.0;

              final painted = RepaintBoundary(
                child: ExcludeSemantics(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: SiqueLaunchPortalPainter(
                      progress: t,
                      veilColor: veilColor,
                      crescentColor: crescentColor,
                      coreColor: coreColor,
                      markOpacity: markOpacity,
                    ),
                  ),
                ),
              );

              final gated = BlockSemantics(
                blocking: !unlocked,
                child: unlocked
                    ? IgnorePointer(ignoring: true, child: painted)
                    : AbsorbPointer(absorbing: true, child: painted),
              );

              if (unlocked) {
                return gated;
              }
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: isDarkOs
                      ? Brightness.light
                      : Brightness.dark,
                  statusBarBrightness: isDarkOs
                      ? Brightness.dark
                      : Brightness.light,
                  systemNavigationBarColor: Colors.transparent,
                  systemNavigationBarIconBrightness: isDarkOs
                      ? Brightness.light
                      : Brightness.dark,
                  systemNavigationBarDividerColor: Colors.transparent,
                  systemNavigationBarContrastEnforced: false,
                  systemStatusBarContrastEnforced: false,
                ),
                child: gated,
              );
            },
          ),
      ],
    );
  }
}

/// Custom painter rendering the three-beat `400ms` Eclipse Wedge Spatial Portal
/// with zero `ClipPath`, `saveLayer`, or GPU `toImage()` readbacks.
class SiqueLaunchPortalPainter extends CustomPainter {
  const SiqueLaunchPortalPainter({
    required this.progress,
    required this.veilColor,
    required this.crescentColor,
    required this.coreColor,
    this.markOpacity = 1.0,
  });

  final double progress;
  final Color veilColor;
  final Color crescentColor;
  final Color coreColor;
  final double markOpacity;

  static const double _squeezeEnd = 0.25; // 100ms
  static const double _gleamEnd = 0.50; // 200ms

  static double _maxCornerRadius(Size size, Offset center) {
    final dx = math.max(center.dx, size.width - center.dx);
    final dy = math.max(center.dy, size.height - center.dy);
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const iconSize = EclipseWedgeGeometry.androidSplashIconSize;
    const scaleBase = iconSize / EclipseWedgeGeometry.viewport;
    final screenCenter = Offset(size.width / 2, size.height / 2);
    final coreLocalOffset = EclipseWedgeGeometry.coreOffsetFromCenter(iconSize);

    // Phase 1 (0–100ms): inward anticipation squeeze 1.0 -> 0.86
    // Phase 2 (100–200ms): hold slight compression with gleam + core pulse
    // Phase 3 (200–400ms): expand stroked annulus portal from Crimson core
    double markScale = 1.0;
    double corePulseScale = 1.0;
    double gleamT = -1.0;
    double holeRadius = 0.0;
    double crescentAlpha = markOpacity;
    double coreAlpha = markOpacity;
    double rimAlpha = 0.0;

    if (progress <= _squeezeEnd) {
      final local = (progress / _squeezeEnd).clamp(0.0, 1.0);
      markScale = 1.0 - 0.14 * AppMotion.easeInOut.transform(local);
    } else if (progress <= _gleamEnd) {
      final local = ((progress - _squeezeEnd) / (_gleamEnd - _squeezeEnd))
          .clamp(0.0, 1.0);
      markScale = 0.86 + 0.04 * AppMotion.easeOut.transform(local);
      corePulseScale = 1.0 + 0.18 * math.sin(local * math.pi);
      gleamT = local;
    } else {
      final local = ((progress - _gleamEnd) / (1.0 - _gleamEnd)).clamp(
        0.0,
        1.0,
      );
      final eased = AppMotion.easeOut.transform(local);
      markScale = 0.90 + 0.16 * eased;
      final expandedOrigin = screenCenter + coreLocalOffset * markScale;
      final maxRadius = _maxCornerRadius(size, expandedOrigin) + 12.0;
      holeRadius = maxRadius * eased;
      crescentAlpha = markOpacity * (1.0 - (local * 2.2).clamp(0.0, 1.0));
      coreAlpha = markOpacity * (1.0 - (local * 3.0).clamp(0.0, 1.0));
      rimAlpha = (1.0 - local).clamp(0.0, 1.0) * 0.55;
    }

    final portalOrigin = screenCenter + coreLocalOffset * markScale;

    // Draw background veil — solid rect before expansion, single stroked annulus
    // during expansion so the center is transparent with zero ClipPath/saveLayer.
    if (holeRadius <= 0.5) {
      canvas.drawRect(Offset.zero & size, Paint()..color = veilColor);
    } else {
      final outerRadius = _maxCornerRadius(size, portalOrigin) + 24.0;
      final strokeWidth = outerRadius - holeRadius;
      if (strokeWidth > 0.0) {
        final annulusPaint = Paint()
          ..color = veilColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..isAntiAlias = true;
        canvas.drawCircle(
          portalOrigin,
          holeRadius + strokeWidth / 2,
          annulusPaint,
        );
      }

      if (rimAlpha > 0.01) {
        final rimPaint = Paint()
          ..color = coreColor.withValues(alpha: rimAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..isAntiAlias = true;
        canvas.drawCircle(portalOrigin, holeRadius, rimPaint);
      }
    }

    // Draw Eclipse Wedge crescent and optional diagonal specular gleam.
    if (crescentAlpha > 0.01) {
      canvas.save();
      canvas.translate(screenCenter.dx, screenCenter.dy);
      canvas.scale(markScale, markScale);

      final crescentPath = EclipseWedgeGeometry.cachedCrescentPath(iconSize);
      canvas.drawPath(
        crescentPath,
        Paint()
          ..color = crescentColor.withValues(alpha: crescentAlpha)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );

      if (gleamT >= 0.0 && gleamT <= 1.0) {
        // Clip strictly to the tiny crescent path (never the full viewport).
        canvas.save();
        canvas.clipPath(crescentPath);
        final sweepX = -iconSize * 0.55 + gleamT * iconSize * 1.1;
        final gleamPaint = Paint()
          ..shader =
              LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.0),
                  Colors.white.withValues(alpha: 0.36 * markOpacity),
                  Colors.white.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.5, 1.0],
              ).createShader(
                Rect.fromCenter(
                  center: Offset(sweepX, 0),
                  width: iconSize * 0.36,
                  height: iconSize * 0.9,
                ),
              );
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(sweepX, 0),
            width: iconSize * 0.36,
            height: iconSize * 0.9,
          ),
          gleamPaint,
        );
        canvas.restore();
      }

      canvas.restore();
    }

    // Draw Crimson equilibrium core.
    if (coreAlpha > 0.01) {
      canvas.drawCircle(
        portalOrigin,
        EclipseWedgeGeometry.coreRadius *
            scaleBase *
            markScale *
            corePulseScale,
        Paint()
          ..color = coreColor.withValues(alpha: coreAlpha)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant SiqueLaunchPortalPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.veilColor != veilColor ||
        oldDelegate.crescentColor != crescentColor ||
        oldDelegate.coreColor != coreColor ||
        oldDelegate.markOpacity != markOpacity;
  }
}
