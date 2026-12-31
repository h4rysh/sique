part of 'onboarding_question_steps.dart';

// ============================================================================
// Step 6 — Target Weight (Giant 64sp readout + delta + SiqueWeightRuler)
// ============================================================================
class Step06TargetWeight extends StatefulWidget {
  const Step06TargetWeight({
    super.key,
    required this.goalType,
    required this.currentWeightKg,
    required this.heightCm,
    required this.initialTargetWeightKg,
    required this.onTargetWeightChanged,
    required this.onNext,
    this.useImperial = false,
    this.onUnitSystemChanged,
  });

  final GoalType goalType;
  final double currentWeightKg;
  final double heightCm;
  final double initialTargetWeightKg;
  final ValueChanged<double> onTargetWeightChanged;
  final VoidCallback onNext;
  final bool useImperial;
  final ValueChanged<bool>? onUnitSystemChanged;

  @override
  State<Step06TargetWeight> createState() => _Step06TargetWeightState();
}

class _Step06TargetWeightState extends State<Step06TargetWeight> {
  late double _targetWeightKg;
  late bool _useLbs;

  @override
  void initState() {
    super.initState();
    _useLbs = widget.useImperial;
    _targetWeightKg = widget.goalType == GoalType.maintenance
        ? widget.currentWeightKg
        : widget.initialTargetWeightKg.clamp(
            DomainValidator.minWeightKg,
            DomainValidator.maxWeightKg,
          );
  }

  @override
  void didUpdateWidget(covariant Step06TargetWeight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.useImperial != oldWidget.useImperial &&
        widget.useImperial != _useLbs) {
      _useLbs = widget.useImperial;
    }
    if (widget.goalType != oldWidget.goalType) {
      _targetWeightKg = widget.goalType == GoalType.maintenance
          ? widget.currentWeightKg
          : widget.initialTargetWeightKg.clamp(
              DomainValidator.minWeightKg,
              DomainValidator.maxWeightKg,
            );
    }
  }

  bool get _isUnderweight =>
      widget.goalType == GoalType.fatLoss &&
      DomainValidator.isUnderweightBmi(_targetWeightKg, widget.heightCm);

  bool get _isWrongDirection =>
      (widget.goalType == GoalType.fatLoss &&
          _targetWeightKg > widget.currentWeightKg) ||
      (widget.goalType == GoalType.muscleGain &&
          _targetWeightKg < widget.currentWeightKg);

  @override
  Widget build(BuildContext context) {
    final isMaintenance = widget.goalType == GoalType.maintenance;
    final displayVal = _useLbs
        ? UnitFormatter.kgToLbs(_targetWeightKg)
        : _targetWeightKg;
    final minVal = _useLbs ? 66.0 : DomainValidator.minWeightKg;
    final maxVal = _useLbs ? 771.6 : DomainValidator.maxWeightKg;
    final unit = _useLbs ? 'lb' : 'kg';
    final deltaKg = _targetWeightKg - widget.currentWeightKg;
    final deltaDisplay = _useLbs ? UnitFormatter.kgToLbs(deltaKg) : deltaKg;
    final canContinue =
        isMaintenance || (!_isUnderweight && !_isWrongDirection);

    return OnboardingStepScaffold(
      title: isMaintenance ? 'Holding steady' : 'What is your target weight?',
      subtitle: isMaintenance
          ? 'Your targets will keep you right around your current weight.'
          : 'Slide to pick a realistic milestone.',
      ctaLabel: 'Continue',
      canContinue: canContinue,
      onContinue: widget.onNext,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OnboardingUnitToggle(
              firstKey: const Key('step_06_unit_toggle_kg'),
              secondKey: const Key('step_06_unit_toggle_lb'),
              firstLabel: 'kg',
              secondLabel: 'lb',
              isFirstSelected: !_useLbs,
              onSelectFirst: () {
                setState(() => _useLbs = false);
                widget.onUnitSystemChanged?.call(false);
              },
              onSelectSecond: () {
                setState(() => _useLbs = true);
                widget.onUnitSystemChanged?.call(true);
              },
            ),
            const SizedBox(height: 28),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  displayVal.toStringAsFixed(1),
                  style: TextStyle(
                    fontSize: 64,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -2.2,
                    height: 1.0,
                    color: canContinue
                        ? context.sc.textPrimary
                        : context.sc.errorText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  unit,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w500,
                    color: context.sc.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              isMaintenance
                  ? 'Equilibrium · 0.0 $unit change'
                  : '${deltaDisplay >= 0 ? '+' : ''}${deltaDisplay.toStringAsFixed(1)} $unit from current',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: context.sc.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (!isMaintenance) ...[
              const SizedBox(height: 32),
              SiqueWeightRuler(
                value: displayVal.clamp(minVal, maxVal),
                minValue: minVal,
                maxValue: maxVal,
                unitLabel: unit,
                fadeColor: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFFF7F7F9)
                    : const Color(0xFF000000),
                onChanged: (val) {
                  final kg = _useLbs ? UnitFormatter.lbsToKg(val) : val;
                  final clamped = kg.clamp(
                    DomainValidator.minWeightKg,
                    DomainValidator.maxWeightKg,
                  );
                  setState(() => _targetWeightKg = clamped);
                  widget.onTargetWeightChanged(clamped);
                },
              ),
            ],
            if (_isUnderweight) ...[
              const SizedBox(height: 20),
              Container(
                key: const Key('step_15_bmi_guardrail_banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: context.sc.errorText.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Text(
                      'Target falls in the clinical underweight range (< 18.5).',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: context.sc.errorText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () {
                        final safe =
                            DomainValidator.minSafeWeightKg(
                              widget.heightCm,
                            ).clamp(
                              DomainValidator.minWeightKg,
                              DomainValidator.maxWeightKg,
                            );
                        setState(() => _targetWeightKg = safe);
                        widget.onTargetWeightChanged(safe);
                      },
                      child: Text(
                        'Set to safe minimum (${UnitFormatter.formatWeight(DomainValidator.minSafeWeightKg(widget.heightCm), useLbs: _useLbs)})',
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (_isWrongDirection) ...[
              const SizedBox(height: 20),
              Text(
                widget.goalType == GoalType.fatLoss
                    ? 'Target weight must be lower than current weight for fat loss.'
                    : 'Target weight must be higher than current weight for muscle gain.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: context.sc.errorText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Step 7 — Weekly Pace (Giant 52sp tabular rate + 1-line ETA, zero chart)
// ============================================================================
class Step07Pace extends StatefulWidget {
  const Step07Pace({
    super.key,
    required this.goalType,
    required this.currentWeightKg,
    required this.targetWeightKg,
    required this.initialRatePct,
    required this.onRateChanged,
    required this.onNext,
  });

  final GoalType goalType;
  final double currentWeightKg;
  final double targetWeightKg;
  final double initialRatePct;
  final ValueChanged<double> onRateChanged;
  final VoidCallback onNext;

  @override
  State<Step07Pace> createState() => _Step07PaceState();
}

class _Step07PaceState extends State<Step07Pace> {
  late double _ratePct;

  @override
  void initState() {
    super.initState();
    _ratePct = widget.goalType == GoalType.maintenance
        ? 0.0
        : widget.initialRatePct;
  }

  @override
  void didUpdateWidget(covariant Step07Pace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.goalType != oldWidget.goalType) {
      _ratePct = widget.goalType == GoalType.maintenance
          ? 0.0
          : (widget.goalType == GoalType.fatLoss ? -0.50 : 0.25);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMaintenance = widget.goalType == GoalType.maintenance;
    final isFatLoss = widget.goalType == GoalType.fatLoss;
    final accent = isFatLoss
        ? context.sc.calories
        : (isMaintenance ? context.sc.expenditure : context.sc.trendWeight);

    final estimate = isMaintenance
        ? null
        : GoalEtaCalculator.estimateLinear(
            currentWeightKg: widget.currentWeightKg,
            targetWeightKg: widget.targetWeightKg,
            weeklyRatePct: _ratePct,
            now: clock.now(),
            atGoalThresholdKg: 0.01,
            minWeeklyKgDelta: 0.01,
            maxWeeks: 520,
          );

    final etaText = (estimate?.estimatedDate != null && estimate?.weeks != null)
        ? '~${estimate!.dailyKcalDelta} kcal/day ${isFatLoss ? 'deficit' : 'surplus'} · ${DateFormat('MMM yyyy').format(estimate.estimatedDate!)} (~${estimate.weeks} wks)'
        : 'Steady daily equilibrium';

    final presets = isFatLoss
        ? [('Steady', -0.25), ('Recommended', -0.50), ('Focused', -0.75)]
        : [('Steady', 0.15), ('Recommended', 0.25), ('Focused', 0.40)];

    return OnboardingStepScaffold(
      title: isMaintenance ? 'Steady equilibrium' : 'Choose your weekly pace',
      subtitle: isMaintenance
          ? 'Zero deficit or surplus — fuel performance consistently.'
          : 'You can adjust this anytime after setup.',
      ctaLabel: 'Continue',
      onContinue: widget.onNext,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isMaintenance
                  ? '0.00%'
                  : '${_ratePct > 0 ? '+' : ''}${_ratePct.toStringAsFixed(2)}%',
              style: TextStyle(
                fontSize: 60,
                fontWeight: FontWeight.w600,
                letterSpacing: -2.0,
                height: 1.0,
                color: accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'bodyweight per week',
              style: TextStyle(fontSize: 14, color: context.sc.textSecondary),
            ),
            const SizedBox(height: 14),
            Text(
              etaText,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: context.sc.textPrimary.withValues(alpha: 0.86),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (!isMaintenance) ...[
              const SizedBox(height: 36),
              Row(
                children: List.generate(presets.length, (i) {
                  final (label, val) = presets[i];
                  final selected = (_ratePct - val).abs() < 0.02;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: i < 2 ? 8 : 0),
                      child: SiqueBouncy(
                        haptic: SiqueHaptic.selection,
                        onTap: () {
                          setState(() => _ratePct = val);
                          widget.onRateChanged(val);
                        },
                        child: AnimatedContainer(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : AppMotion.fast,
                          curve: AppMotion.kowalskiEaseOut,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: selected
                                ? accent.withValues(alpha: 0.14)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? accent : context.sc.cardBorder,
                              width: selected ? 1.2 : 0.8,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: selected
                                  ? accent
                                  : context.sc.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 24),
              Slider(
                key: const Key('step_16_rate_slider'),
                value: _ratePct.clamp(
                  isFatLoss ? -1.50 : 0.10,
                  isFatLoss ? -0.20 : 0.80,
                ),
                min: isFatLoss ? -1.50 : 0.10,
                max: isFatLoss ? -0.20 : 0.80,
                divisions: isFatLoss ? 26 : 14,
                activeColor: accent,
                inactiveColor: context.sc.cardBorder,
                onChanged: (val) {
                  final oldStep = (_ratePct / 0.05).round();
                  final newStep = (val / 0.05).round();
                  if (oldStep != newStep) AppHaptics.selectionClick();
                  setState(() => _ratePct = val);
                  widget.onRateChanged(val);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
