import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:sique/presentation/theme/app_theme.dart';

class _WelcomePillar {
  const _WelcomePillar({
    required this.semanticsLabel,
    required this.eyebrow,
    required this.headlineLines,
    required this.subtitle,
    required this.shaderAsset,
    required this.accent,
    required this.secondary,
  });

  final String semanticsLabel;
  final String eyebrow;
  final List<String> headlineLines;
  final String subtitle;
  final String shaderAsset;
  final Color accent;
  final Color secondary;
}

const List<_WelcomePillar> _pillars = [
  _WelcomePillar(
    semanticsLabel: 'Show ADAPTIVE TARGETS',
    eyebrow: 'ADAPTIVE TARGETS',
    headlineLines: ['Nutrition that', 'learns you'],
    subtitle:
        'Daily targets calibrated from your real weight trends and food logs.',
    shaderAsset: 'shaders/sique_metabolic_core.frag',
    accent: Color(0xFFFF375F),
    secondary: Color(0xFFFF9A8B),
  ),
  _WelcomePillar(
    semanticsLabel: 'Show ADHERENCE-NEUTRAL',
    eyebrow: 'ADHERENCE-NEUTRAL',
    headlineLines: ['Zero streaks.', 'Zero guilt.'],
    subtitle:
        'Miss a day, adjust calmly, and stay on track without red alerts.',
    shaderAsset: 'shaders/sique_calm_horizon.frag',
    accent: Color(0xFF0A84FF),
    secondary: Color(0xFF22D3EE),
  ),
  _WelcomePillar(
    semanticsLabel: 'Show CALORIE SHIFTING',
    eyebrow: 'CALORIE SHIFTING',
    headlineLines: ['Fuel when', 'you train'],
    subtitle: 'Higher carbs on training days, steady precision on rest days.',
    shaderAsset: 'shaders/sique_kinetic_pulse.frag',
    accent: Color(0xFF30D158),
    secondary: Color(0xFF2DD4BF),
  ),
];

/// Full-bleed Motion-Killer GPU shader hero for the Welcome screen.
///
/// Renders three custom Impeller GLSL fragment shaders directly behind
/// editorial word-by-word blur-to-sharp typography, fading cleanly into the
/// pure OLED/alabaster canvas before the headline starts.
///
/// Headless-test and reduced-motion safe: detects `TestWidgetsFlutterBinding`
/// and `MediaQuery.disableAnimationsOf(context)` so infinite shader loops and
/// auto-advance timers never stall `pumpAndSettle()`.
class WelcomeMetabolicHero extends StatefulWidget {
  const WelcomeMetabolicHero({super.key});

  @override
  State<WelcomeMetabolicHero> createState() => _WelcomeMetabolicHeroState();
}

class _WelcomeMetabolicHeroState extends State<WelcomeMetabolicHero>
    with TickerProviderStateMixin {
  late final PageController _pageController;
  late final Ticker _shaderTicker;
  final ValueNotifier<double> _shaderTimeSec = ValueNotifier<double>(0.0);
  late final AnimationController _textReveal;
  final List<ui.FragmentShader?> _cachedShaders = [null, null, null];
  Duration _lastElapsed = Duration.zero;
  double _accumulatedSec = 0.0;

  int _activeIndex = 0;
  Timer? _autoTimer;
  bool _shadersLoaded = false;

  bool get _isTestBinding =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _shaderTicker = createTicker((elapsed) {
      final deltaUs = (elapsed - _lastElapsed).inMicroseconds;
      _lastElapsed = elapsed;
      if (deltaUs > 0 && deltaUs < 500000) {
        _accumulatedSec += deltaUs / 1000000.0;
        _shaderTimeSec.value = _accumulatedSec;
      }
    });
    _textReveal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      value: 1.0,
    );
    _loadShaders();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations || _isTestBinding) {
      if (_shaderTicker.isActive) {
        _shaderTicker.stop();
      }
      _lastElapsed = Duration.zero;
      _textReveal.value = 1.0;
      _autoTimer?.cancel();
      _autoTimer = null;
    } else {
      if (!_shaderTicker.isActive) {
        _lastElapsed = Duration.zero;
        _shaderTicker.start();
      }
      if (!_shadersLoaded) {
        _textReveal.forward(from: 0.0);
        _shadersLoaded = true;
      }
      _scheduleAutoAdvance();
    }
  }

  Future<void> _loadShaders() async {
    for (var i = 0; i < _pillars.length; i++) {
      try {
        final program = await ui.FragmentProgram.fromAsset(
          _pillars[i].shaderAsset,
        );
        if (!mounted) return;
        _cachedShaders[i]?.dispose();
        setState(() {
          _cachedShaders[i] = program.fragmentShader();
        });
      } catch (_) {
        // Fallback CustomPainter handles test/unsupported environments.
      }
    }
  }

  void _scheduleAutoAdvance() {
    _autoTimer?.cancel();
    if (_isTestBinding || !mounted) return;
    _autoTimer = Timer.periodic(const Duration(milliseconds: 6500), (_) {
      if (!mounted || !_pageController.hasClients) return;
      if (MediaQuery.disableAnimationsOf(context)) return;
      final next = (_activeIndex + 1) % _pillars.length;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 520),
        curve: AppMotion.kowalskiEaseOut,
      );
    });
  }

  void _jumpTo(int index) {
    AppHaptics.selectionClick();
    setState(() => _activeIndex = index);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (_pageController.hasClients) {
      if (disableAnimations || _isTestBinding) {
        _pageController.jumpToPage(index);
      } else {
        _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 420),
          curve: AppMotion.kowalskiEaseOut,
        );
      }
    }
    if (!disableAnimations && !_isTestBinding) {
      _textReveal.forward(from: 0.0);
      _scheduleAutoAdvance();
    } else {
      _textReveal.value = 1.0;
    }
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _pageController.dispose();
    _shaderTicker.dispose();
    _shaderTimeSec.dispose();
    for (final s in _cachedShaders) {
      s?.dispose();
    }
    _textReveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          controller: _pageController,
          itemCount: _pillars.length,
          physics: const BouncingScrollPhysics(),
          onPageChanged: (index) {
            if (_activeIndex == index) return;
            setState(() => _activeIndex = index);
            if (!disableAnimations && !_isTestBinding) {
              _textReveal.forward(from: 0.0);
              _scheduleAutoAdvance();
            } else {
              _textReveal.value = 1.0;
            }
          },
          itemBuilder: (context, index) {
            final pillar = _pillars[index];
            final cachedShader = _cachedShaders[index];
            return Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _shaderTimeSec,
                    builder: (context, elapsedSec, _) {
                      final t = disableAnimations || _isTestBinding
                          ? 4.4 + index * 0.6
                          : elapsedSec + 4.4 + index * 0.6;
                      return CustomPaint(
                        painter: _ShaderStagePainter(
                          shader: cachedShader,
                          time: t,
                          isLight: isLight,
                          dpr: dpr,
                          accent: pillar.accent,
                          secondary: pillar.secondary,
                          variantIndex: index,
                        ),
                      );
                    },
                  ),
                ),
                // Editorial typography zone cleanly below shader fade
                Positioned(
                  left: 28,
                  right: 28,
                  top: 72,
                  bottom: 62,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(
                        width: MediaQuery.sizeOf(context).width - 56,
                        child: _EditorialCopy(
                          pillar: pillar,
                          reveal: _textReveal,
                          instant: disableAnimations || _isTestBinding,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        // Minimalist 3-pill indicator row with >=48dp touch targets
        Positioned(
          left: 0,
          right: 0,
          bottom: 6,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_pillars.length, (i) {
              final selected = i == _activeIndex;
              final activeColor = _pillars[i].accent;
              return Semantics(
                button: true,
                selected: selected,
                label: _pillars[i].semanticsLabel,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _jumpTo(i),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(
                      child: AnimatedContainer(
                        duration: disableAnimations
                            ? Duration.zero
                            : AppMotion.fast,
                        curve: AppMotion.kowalskiEaseOut,
                        width: selected ? 26 : 7,
                        height: 6,
                        decoration: BoxDecoration(
                          color: selected
                              ? activeColor
                              : context.sc.textTertiary.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _EditorialCopy extends StatefulWidget {
  const _EditorialCopy({
    required this.pillar,
    required this.reveal,
    required this.instant,
  });

  final _WelcomePillar pillar;
  final Animation<double> reveal;
  final bool instant;

  @override
  State<_EditorialCopy> createState() => _EditorialCopyState();
}

class _EditorialCopyState extends State<_EditorialCopy> {
  List<CurvedAnimation> _wordAnims = const [];
  late CurvedAnimation _subAnim;

  List<String> get _words => widget.pillar.headlineLines
      .expand((line) => line.split(' '))
      .toList(growable: false);

  void _initAnimations() {
    for (final anim in _wordAnims) {
      anim.dispose();
    }
    final wordCount = _words.length;
    _wordAnims = List.generate(wordCount, (index) {
      final start = (index * 0.085).clamp(0.0, 0.5);
      final end = (start + 0.45).clamp(0.0, 1.0);
      return CurvedAnimation(
        parent: widget.reveal,
        curve: Interval(start, end, curve: AppMotion.kowalskiEaseOut),
      );
    });
    _subAnim = CurvedAnimation(
      parent: widget.reveal,
      curve: const Interval(0.34, 0.86, curve: AppMotion.kowalskiEaseOut),
    );
  }

  @override
  void initState() {
    super.initState();
    _initAnimations();
  }

  @override
  void didUpdateWidget(covariant _EditorialCopy oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reveal != widget.reveal ||
        oldWidget.pillar != widget.pillar) {
      _subAnim.dispose();
      _initAnimations();
    }
  }

  @override
  void dispose() {
    for (final anim in _wordAnims) {
      anim.dispose();
    }
    _subAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = _words;
    final firstLineCount = widget.pillar.headlineLines.first.split(' ').length;

    Widget buildWord(String word, int index) {
      final anim = _wordAnims[index];
      final textWidget = Text(
        word,
        style: TextStyle(
          fontSize: 36,
          fontWeight: FontWeight.w300,
          height: 1.10,
          letterSpacing: -1.1,
          color: context.sc.textPrimary,
        ),
      );

      if (widget.instant) {
        return textWidget;
      }

      return AnimatedBuilder(
        animation: anim,
        builder: (context, child) {
          final eased = anim.value;
          final blur = (1.0 - eased) * 10.0;
          Widget content = child!;
          if (blur > 0.25) {
            content = ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: content,
            );
          }
          return Transform.translate(
            offset: Offset(0, (1.0 - eased) * 12.0),
            child: content,
          );
        },
        child: FadeTransition(opacity: anim, child: textWidget),
      );
    }

    final subtitleWidget = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Text(
        widget.pillar.subtitle,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          height: 1.42,
          color: context.sc.textSecondary,
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 9,
          children: List.generate(
            firstLineCount,
            (i) => buildWord(words[i], i),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 9,
          children: List.generate(
            words.length - firstLineCount,
            (i) => buildWord(words[firstLineCount + i], firstLineCount + i),
          ),
        ),
        const SizedBox(height: 14),
        if (widget.instant)
          subtitleWidget
        else
          AnimatedBuilder(
            animation: _subAnim,
            builder: (context, child) {
              return Transform.translate(
                offset: Offset(0, (1.0 - _subAnim.value) * 8.0),
                child: child,
              );
            },
            child: FadeTransition(opacity: _subAnim, child: subtitleWidget),
          ),
      ],
    );
  }
}

class _ShaderStagePainter extends CustomPainter {
  const _ShaderStagePainter({
    required this.shader,
    required this.time,
    required this.isLight,
    required this.dpr,
    required this.accent,
    required this.secondary,
    required this.variantIndex,
  });

  final ui.FragmentShader? shader;
  final double time;
  final bool isLight;
  final double dpr;
  final Color accent;
  final Color secondary;
  final int variantIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final cached = shader;
    if (cached != null) {
      cached.setFloat(0, size.width);
      cached.setFloat(1, size.height);
      cached.setFloat(2, time);
      cached.setFloat(3, isLight ? 1.0 : 0.0);
      cached.setFloat(4, dpr);
      canvas.drawRect(Offset.zero & size, Paint()..shader = cached);
      return;
    }

    // Crisp deterministic fallback when shaders are unavailable (e.g., unit tests).
    final bg = isLight ? const Color(0xFFF7F7F9) : const Color(0xFF000000);
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);

    final center = Offset(size.width / 2, size.height * 0.34);
    final radius = size.width * 0.34;
    final glow = Paint()
      ..shader = ui.Gradient.radial(
        center,
        radius * 1.45,
        [
          accent.withValues(alpha: isLight ? 0.22 : 0.34),
          secondary.withValues(alpha: isLight ? 0.10 : 0.14),
          bg.withValues(alpha: 0.0),
        ],
        const [0.0, 0.55, 1.0],
      );
    canvas.drawCircle(center, radius * 1.45, glow);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = accent.withValues(alpha: isLight ? 0.72 : 0.9);
    if (variantIndex == 0) {
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: radius * 1.5,
          height: radius * 0.68,
        ),
        ringPaint,
      );
    } else if (variantIndex == 1) {
      final horizonGlow = Paint()
        ..shader = ui.Gradient.radial(
          Offset(center.dx, center.dy + radius * 0.15),
          radius * 1.25,
          [
            secondary.withValues(alpha: isLight ? 0.16 : 0.24),
            accent.withValues(alpha: isLight ? 0.10 : 0.16),
            bg.withValues(alpha: 0.0),
          ],
          const [0.0, 0.52, 1.0],
        );
      canvas.drawCircle(
        Offset(center.dx, center.dy + radius * 0.15),
        radius * 1.25,
        horizonGlow,
      );
      final arcPath = Path()
        ..moveTo(size.width * 0.14, center.dy + radius * 0.22)
        ..quadraticBezierTo(
          center.dx,
          center.dy - radius * 0.18,
          size.width * 0.86,
          center.dy + radius * 0.22,
        );
      canvas.drawPath(arcPath, ringPaint);
    } else {
      for (final scale in [0.55, 0.9, 1.25]) {
        canvas.drawOval(
          Rect.fromCenter(
            center: center,
            width: radius * scale * 1.15,
            height: radius * scale * 0.65,
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = accent.withValues(alpha: (1.35 - scale) * 0.55),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ShaderStagePainter oldDelegate) {
    return oldDelegate.shader != shader ||
        oldDelegate.time != time ||
        oldDelegate.isLight != isLight ||
        oldDelegate.dpr != dpr ||
        oldDelegate.variantIndex != variantIndex;
  }
}
