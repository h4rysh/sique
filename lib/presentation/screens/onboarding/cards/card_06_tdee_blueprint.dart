import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sique/domain/legal/legal_copy.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_step_scaffold.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/animated_primitives.dart';
import 'package:sique/presentation/widgets/sique_sheet_grabber.dart';
import 'package:sique/presentation/widgets/sique_sheet_helper.dart';

/// Step 11 — Pure Typographic Editorial Blueprint Reveal.
///
/// Zero gauges, zero rings, zero gradient card boxes. Leads with a giant
/// tabular calorie hero, crisp 8px segmented P/C/F proportion bar, unboxed
/// 3-column macro row, quiet BMR/Burn metadata, and a "Fine-tune burn &
/// shifting" modal sheet keeping the reveal moment calm and legible.
class Card06TdeeBlueprint extends StatefulWidget {
  const Card06TdeeBlueprint({
    super.key,
    required this.tdeeKcal,
    required this.bmrKcal,
    required this.targetCalories,
    required this.proteinGrams,
    required this.carbsGrams,
    required this.fatGrams,
    required this.initialOverrideKcal,
    required this.initialDistributionMode,
    required this.workoutDays,
    required this.onBlueprintChanged,
    required this.onNext,
    this.isActive = true,
  });

  final double tdeeKcal;
  final double bmrKcal;
  final double targetCalories;
  final double proteinGrams;
  final double carbsGrams;
  final double fatGrams;
  final double? initialOverrideKcal;
  final String initialDistributionMode;
  final Set<int> workoutDays;
  final void Function({
    required double? customTdeeOverride,
    required String distributionMode,
  })
  onBlueprintChanged;
  final VoidCallback onNext;
  final bool isActive;

  @override
  State<Card06TdeeBlueprint> createState() => _Card06TdeeBlueprintState();
}

class _Card06TdeeBlueprintState extends State<Card06TdeeBlueprint> {
  late bool _hasOverride;
  late TextEditingController _overrideController;
  late String _distributionMode;
  bool _disclaimerAcknowledged = false;
  late final TapGestureRecognizer _disclaimerRecognizer;
  String? _overrideError;

  // Calibration ritual (real devices only, skippable on tap)
  bool _calibrating = false;
  int _calibrationBeat = 0;
  Timer? _beat1;
  Timer? _beat2;
  Timer? _beatDone;
  bool _didStartRitual = false;

  bool get _isTestBinding =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  @override
  void initState() {
    super.initState();
    _hasOverride = widget.initialOverrideKcal != null;
    _overrideController = TextEditingController(
      text: widget.initialOverrideKcal?.round().toString() ?? '',
    );
    _distributionMode = widget.initialDistributionMode;
    _disclaimerRecognizer = TapGestureRecognizer()
      ..onTap = () {
        AppHaptics.selectionClick();
        _openMedicalDisclaimerSheet(context);
      };
  }

  void _openMedicalDisclaimerSheet(BuildContext context) {
    final sc = context.sc;
    showSiqueSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (sheetCtx) => Container(
        key: const Key('onboarding_disclaimer_sheet'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.80,
        ),
        decoration: BoxDecoration(
          color: sc.cardSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: sc.cardBorder, width: 0.8),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SiqueSheetGrabber(margin: EdgeInsets.only(bottom: 12)),
                Text(
                  LegalCopy.onboardingNoticeTitle,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: sc.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  LegalCopy.onboardingNoticeSubtitle,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: sc.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: Text(
                      LegalCopy.onboardingDisclaimerBody,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: sc.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: sc.buttonBackground,
                    foregroundColor: sc.buttonText,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Got it',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStartRitual();
  }

  @override
  void didUpdateWidget(covariant Card06TdeeBlueprint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _maybeStartRitual();
    }
  }

  void _maybeStartRitual() {
    if (_didStartRitual || !widget.isActive) return;
    _didStartRitual = true;
    if (_isTestBinding || MediaQuery.disableAnimationsOf(context)) return;

    setState(() {
      _calibrating = true;
      _calibrationBeat = 0;
    });
    _beat1 = Timer(const Duration(milliseconds: 360), () {
      if (!mounted) return;
      setState(() => _calibrationBeat = 1);
    });
    _beat2 = Timer(const Duration(milliseconds: 720), () {
      if (!mounted) return;
      setState(() => _calibrationBeat = 2);
    });
    _beatDone = Timer(const Duration(milliseconds: 1100), () {
      if (!mounted) return;
      setState(() => _calibrating = false);
    });
  }

  void _skipRitual() {
    _beat1?.cancel();
    _beat2?.cancel();
    _beatDone?.cancel();
    if (_calibrating) {
      setState(() => _calibrating = false);
    }
  }

  @override
  void dispose() {
    _beat1?.cancel();
    _beat2?.cancel();
    _beatDone?.cancel();
    _disclaimerRecognizer.dispose();
    _overrideController.dispose();
    super.dispose();
  }

  double get _effectiveTdee {
    if (_hasOverride) {
      final parsed = double.tryParse(
        _overrideController.text.replaceAll(',', '.'),
      );
      if (parsed != null && parsed >= 800 && parsed <= 6000) return parsed;
    }
    return widget.tdeeKcal;
  }

  void _notify() {
    final parsed = _hasOverride
        ? double.tryParse(_overrideController.text.replaceAll(',', '.'))
        : null;
    final validOverride = (parsed != null && parsed >= 800 && parsed <= 6000)
        ? parsed
        : null;
    widget.onBlueprintChanged(
      customTdeeOverride: validOverride,
      distributionMode: _distributionMode,
    );
  }

  Future<void> _openFineTuneSheet() async {
    await showSiqueSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                24,
                20,
                24,
                24 + MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Fine-tune targets',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: ctx.sc.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Known Burn Override',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: ctx.sc.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Use your own known daily burn.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: ctx.sc.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        key: const Key('step_13_override_toggle'),
                        value: _hasOverride,
                        onChanged: (val) {
                          AppHaptics.selectionClick();
                          setState(() {
                            _hasOverride = val;
                            _overrideError = null;
                          });
                          setSheetState(() {});
                          _notify();
                        },
                      ),
                    ],
                  ),
                  if (_hasOverride) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('step_13_override_input'),
                      controller: _overrideController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        LengthLimitingTextInputFormatter(6),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Daily Burn (kcal/day)',
                        hintText: widget.tdeeKcal.round().toString(),
                        errorText: _overrideError,
                      ),
                      onChanged: (raw) {
                        final parsed = double.tryParse(
                          raw.replaceAll(',', '.'),
                        );
                        setState(() {
                          if (raw.trim().isEmpty) {
                            _overrideError = null;
                          } else if (parsed == null ||
                              parsed < 800 ||
                              parsed > 6000) {
                            _overrideError =
                                'Must be between 800 and 6,000 kcal/day';
                          } else {
                            _overrideError = null;
                          }
                        });
                        setSheetState(() {});
                        _notify();
                      },
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    'Calorie Distribution',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ctx.sc.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OnboardingChoiceTile(
                    title: 'Even Daily',
                    subtitle: 'Same targets every day',
                    compact: true,
                    isSelected: _distributionMode == 'even',
                    onTap: () {
                      setState(() => _distributionMode = 'even');
                      setSheetState(() {});
                      _notify();
                    },
                  ),
                  const SizedBox(height: 8),
                  OnboardingChoiceTile(
                    key: const Key('step_21_mode_shifted'),
                    title: 'Training Shifted',
                    subtitle: 'More carbs on training days',
                    compact: true,
                    isSelected: _distributionMode == 'shifted',
                    onTap: () {
                      setState(() => _distributionMode = 'shifted');
                      setSheetState(() {});
                      _notify();
                    },
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_calibrating) {
      const phrases = [
        'Estimating resting burn…',
        'Balancing protein & energy…',
        'Building your blueprint…',
      ];
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _skipRitual,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  phrases[_calibrationBeat.clamp(0, 2)],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.4,
                    color: context.sc.textPrimary,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Tap to skip',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.sc.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final sc = context.sc;
    final pKcal = widget.proteinGrams * 4.0;
    final cKcal = widget.carbsGrams * 4.0;
    final fKcal = widget.fatGrams * 9.0;
    final totalMacroKcal = (pKcal + cKcal + fKcal).clamp(1.0, 100000.0);
    final pFlex = ((pKcal / totalMacroKcal) * 100).round().clamp(5, 80);
    final fFlex = ((fKcal / totalMacroKcal) * 100).round().clamp(5, 80);
    final cFlex = (100 - pFlex - fFlex).clamp(5, 90);

    final disclaimerRow = GestureDetector(
      key: const Key('step_23_checkbox'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        AppHaptics.selectionClick();
        setState(() => _disclaimerAcknowledged = !_disclaimerAcknowledged);
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.fast,
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: _disclaimerAcknowledged ? sc.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _disclaimerAcknowledged ? sc.accent : sc.cardBorder,
                  width: 1.4,
                ),
              ),
              child: _disclaimerAcknowledged
                  ? Icon(Icons.check_rounded, size: 15, color: sc.onAccent)
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: 'I have read, understood, and agree to the ',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: sc.textSecondary,
                  ),
                  children: [
                    TextSpan(
                      text: 'Health & Medical Disclaimer',
                      style: TextStyle(
                        color: sc.accent,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationColor: sc.accent,
                      ),
                      recognizer: _disclaimerRecognizer,
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return OnboardingStepScaffold(
      title: 'Your daily target',
      subtitle: 'Calibrated from your profile and weekly pace.',
      ctaLabel: _disclaimerAcknowledged
          ? 'Save & continue'
          : 'Acknowledge disclaimer to proceed',
      ctaKey: const Key('onboarding_card_6_continue_btn'),
      canContinue: _disclaimerAcknowledged,
      footerExtra: disclaimerRow,
      onContinue: widget.onNext,
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Giant editorial calorie hero (zero rings, zero boxes)
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  AnimatedCountText(
                    value: widget.targetCalories,
                    initialValue: widget.targetCalories * 0.72,
                    formatter: (v) => v.round().toString(),
                    style: TextStyle(
                      fontSize: 64,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -2.4,
                      height: 1.0,
                      color: sc.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'kcal / day',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      color: sc.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              // Crisp 8px horizontal segmented P/C/F bar
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: 8,
                  width: double.infinity,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: pFlex,
                        child: ColoredBox(color: sc.protein),
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        flex: cFlex,
                        child: ColoredBox(color: sc.carbs),
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        flex: fFlex,
                        child: ColoredBox(color: sc.fat),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),

              // Unboxed 3-column typographic macro row
              Row(
                children: [
                  _MacroColumn(
                    label: 'Protein',
                    grams: widget.proteinGrams.round(),
                    color: sc.protein,
                  ),
                  _MacroColumn(
                    label: 'Carbs',
                    grams: widget.carbsGrams.round(),
                    color: sc.carbs,
                  ),
                  _MacroColumn(
                    label: 'Fat',
                    grams: widget.fatGrams.round(),
                    color: sc.fat,
                  ),
                ],
              ),
              const SizedBox(height: 30),

              Divider(color: sc.cardBorder.withValues(alpha: 0.7), height: 1),
              const SizedBox(height: 18),

              // Quiet BMR & Daily Burn metadata
              Text(
                'Resting burn ${widget.bmrKcal.round()} kcal  ·  Daily burn ${_effectiveTdee.round()} kcal',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: sc.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 18),

              // Sleek secondary sheet trigger
              OutlinedButton.icon(
                key: const Key('blueprint_fine_tune_btn'),
                onPressed: _openFineTuneSheet,
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: sc.cardBorder, width: 0.9),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                ),
                icon: Icon(
                  Icons.tune_rounded,
                  size: 16,
                  color: sc.textSecondary,
                ),
                label: Text(
                  'Fine-tune burn & shifting',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: sc.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MacroColumn extends StatelessWidget {
  const _MacroColumn({
    required this.label,
    required this.grams,
    required this.color,
  });

  final String label;
  final int grams;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: context.sc.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${grams}g',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.6,
              color: context.sc.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
