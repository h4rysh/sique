import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:sique/domain/algorithms/goal_eta_calculator.dart';
import 'package:sique/domain/models/oil_modifier_display.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/domain/validation/domain_validator.dart';
import 'package:sique/presentation/screens/onboarding/steps/onboarding_step_scaffold.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';
import 'package:sique/presentation/widgets/sique_sheet_helper.dart';
import 'package:sique/presentation/widgets/sique_weight_ruler.dart';
import 'package:sique/presentation/widgets/strategy/strategy_preferences_sheet.dart';
import 'package:sique/utils/unit_formatter.dart';

// ============================================================================
// Step 1 — Primary Goal (Single question + crisp auto-advance on tap)
// ============================================================================
class Step01Goal extends StatefulWidget {
  const Step01Goal({
    super.key,
    required this.selectedGoal,
    required this.onGoalSelected,
    required this.onNext,
  });

  final GoalType selectedGoal;
  final ValueChanged<GoalType> onGoalSelected;
  final VoidCallback onNext;

  @override
  State<Step01Goal> createState() => _Step01GoalState();
}

class _Step01GoalState extends State<Step01Goal> {
  Timer? _autoAdvance;

  @override
  void dispose() {
    _autoAdvance?.cancel();
    super.dispose();
  }

  void _select(GoalType goal) {
    widget.onGoalSelected(goal);
    _autoAdvance?.cancel();
    _autoAdvance = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      widget.onNext();
    });
  }

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    return OnboardingStepScaffold(
      title: 'What is your primary goal?',
      subtitle: 'Sets your calorie, macro, and pacing targets.',
      ctaLabel: 'Continue',
      ctaKey: const Key('onboarding_card_1_continue_btn'),
      onContinue: () {
        _autoAdvance?.cancel();
        widget.onNext();
      },
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OnboardingChoiceTile(
              title: 'Fat Loss',
              subtitle: 'Burn fat steadily while keeping lean muscle.',
              leading: Icon(
                Icons.local_fire_department_rounded,
                size: 22,
                color: widget.selectedGoal == GoalType.fatLoss
                    ? sc.calories
                    : sc.textSecondary,
              ),
              accentColor: sc.calories,
              isSelected: widget.selectedGoal == GoalType.fatLoss,
              onTap: () => _select(GoalType.fatLoss),
            ),
            const SizedBox(height: 12),
            OnboardingChoiceTile(
              title: 'Maintenance',
              subtitle: 'Hold your weight and fuel daily performance.',
              leading: Icon(
                Icons.balance_rounded,
                size: 22,
                color: widget.selectedGoal == GoalType.maintenance
                    ? sc.expenditure
                    : sc.textSecondary,
              ),
              accentColor: sc.expenditure,
              isSelected: widget.selectedGoal == GoalType.maintenance,
              onTap: () => _select(GoalType.maintenance),
            ),
            const SizedBox(height: 12),
            OnboardingChoiceTile(
              title: 'Muscle Gain',
              subtitle: 'Build lean mass with a controlled surplus.',
              leading: Icon(
                Icons.fitness_center_rounded,
                size: 22,
                color: widget.selectedGoal == GoalType.muscleGain
                    ? sc.trendWeight
                    : sc.textSecondary,
              ),
              accentColor: sc.trendWeight,
              isSelected: widget.selectedGoal == GoalType.muscleGain,
              onTap: () => _select(GoalType.muscleGain),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Step 2 — Biological Sex (Single question + auto-advance)
// ============================================================================
class Step02Sex extends StatefulWidget {
  const Step02Sex({
    super.key,
    required this.isMale,
    required this.onSexSelected,
    required this.onNext,
  });

  final bool isMale;
  final ValueChanged<bool> onSexSelected;
  final VoidCallback onNext;

  @override
  State<Step02Sex> createState() => _Step02SexState();
}

class _Step02SexState extends State<Step02Sex> {
  Timer? _autoAdvance;

  @override
  void dispose() {
    _autoAdvance?.cancel();
    super.dispose();
  }

  void _select(bool isMale) {
    widget.onSexSelected(isMale);
    _autoAdvance?.cancel();
    _autoAdvance = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      widget.onNext();
    });
  }

  @override
  Widget build(BuildContext context) {
    return OnboardingStepScaffold(
      title: 'Which sex should we calibrate for?',
      subtitle: 'Used only for resting metabolic rate equations.',
      ctaLabel: 'Continue',
      onContinue: () {
        _autoAdvance?.cancel();
        widget.onNext();
      },
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OnboardingChoiceTile(
              title: 'Male',
              leading: Icon(
                Icons.male_rounded,
                size: 24,
                color: widget.isMale
                    ? context.sc.accent
                    : context.sc.textSecondary,
              ),
              isSelected: widget.isMale,
              onTap: () => _select(true),
            ),
            const SizedBox(height: 12),
            OnboardingChoiceTile(
              title: 'Female',
              leading: Icon(
                Icons.female_rounded,
                size: 24,
                color: !widget.isMale
                    ? context.sc.accent
                    : context.sc.textSecondary,
              ),
              isSelected: !widget.isMale,
              onTap: () => _select(false),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Step 3 — Age / Date of Birth (Giant 64sp tabular readout + 18+ lock)
// ============================================================================
class Step03Age extends StatefulWidget {
  const Step03Age({
    super.key,
    required this.initialAge,
    required this.onAgeChanged,
    required this.onNext,
  });

  final int initialAge;
  final ValueChanged<int> onAgeChanged;
  final VoidCallback onNext;

  @override
  State<Step03Age> createState() => _Step03AgeState();
}

class _Step03AgeState extends State<Step03Age> {
  late int _age;
  late DateTime _birthDate;

  @override
  void initState() {
    super.initState();
    _age = widget.initialAge.clamp(12, 100);
    final now = clock.now();
    _birthDate = DateTime(now.year - _age, now.month, now.day);
  }

  void _setAge(int next) {
    final clamped = next.clamp(12, 100);
    final now = clock.now();
    setState(() {
      _age = clamped;
      _birthDate = DateTime(now.year - clamped, _birthDate.month, 15);
    });
    widget.onAgeChanged(clamped);
  }

  Future<void> _pickDate() async {
    final now = clock.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate,
      firstDate: DateTime(now.year - 100),
      lastDate: DateTime(now.year - 12),
    );
    if (picked == null || !mounted) return;
    int age = now.year - picked.year;
    if (now.month < picked.month ||
        (now.month == picked.month && now.day < picked.day)) {
      age--;
    }
    setState(() {
      _birthDate = picked;
      _age = age.clamp(12, 100);
    });
    widget.onAgeChanged(_age);
  }

  @override
  Widget build(BuildContext context) {
    final isUnderage = _age < 18;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final pillBg = isLight ? const Color(0xFFECECF1) : const Color(0xFF141418);

    Widget buildStepper(IconData icon, VoidCallback onTap, String label) {
      return Semantics(
        button: true,
        label: label,
        child: SiqueBouncy(
          haptic: SiqueHaptic.selection,
          onTap: onTap,
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: pillBg, shape: BoxShape.circle),
            child: Icon(icon, size: 22, color: context.sc.textPrimary),
          ),
        ),
      );
    }

    return OnboardingStepScaffold(
      title: 'How old are you?',
      subtitle: 'Sique requires users to be 18 or older.',
      ctaLabel: isUnderage ? 'Age 18+ Required' : 'Continue',
      canContinue: !isUnderage,
      onContinue: widget.onNext,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                buildStepper(
                  Icons.remove_rounded,
                  () => _setAge(_age - 1),
                  'Decrease age',
                ),
                const SizedBox(width: 28),
                Column(
                  children: [
                    Text(
                      '$_age',
                      key: const Key('step_03_age_display'),
                      style: TextStyle(
                        fontSize: 68,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -2.4,
                        height: 1.0,
                        color: isUnderage
                            ? context.sc.errorText
                            : context.sc.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'years old',
                      style: TextStyle(
                        fontSize: 14,
                        color: context.sc.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 28),
                buildStepper(
                  Icons.add_rounded,
                  () => _setAge(_age + 1),
                  'Increase age',
                ),
              ],
            ),
            const SizedBox(height: 28),
            TextButton.icon(
              onPressed: _pickDate,
              icon: Icon(
                Icons.calendar_today_rounded,
                size: 16,
                color: context.sc.textSecondary,
              ),
              label: Text(
                DateFormat('dd MMM yyyy').format(_birthDate),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: context.sc.textSecondary,
                ),
              ),
            ),
            if (isUnderage) ...[
              const SizedBox(height: 18),
              Container(
                key: const Key('step_03_age_guardrail_banner'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: context.sc.errorText.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'Age 18+ Required',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: context.sc.errorText,
                  ),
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
// Step 4 — Height (Giant 56sp readout + cm/ft·in + SiqueWeightRuler)
// ============================================================================
class Step04Height extends StatefulWidget {
  const Step04Height({
    super.key,
    required this.initialHeightCm,
    required this.onHeightChanged,
    required this.onNext,
    this.useImperial = false,
    this.onUnitSystemChanged,
  });

  final double initialHeightCm;
  final ValueChanged<double> onHeightChanged;
  final VoidCallback onNext;
  final bool useImperial;
  final ValueChanged<bool>? onUnitSystemChanged;

  @override
  State<Step04Height> createState() => _Step04HeightState();
}

class _Step04HeightState extends State<Step04Height> {
  late double _heightCm;
  late bool _useImperial;
  late TextEditingController _ftController;
  late TextEditingController _inController;

  @override
  void initState() {
    super.initState();
    _heightCm = widget.initialHeightCm.clamp(120.0, 230.0);
    _useImperial = widget.useImperial;
    final totalInches = _heightCm / 2.54;
    final ft = (totalInches / 12).floor();
    final inches = (totalInches - ft * 12).round();
    _ftController = TextEditingController(text: '$ft');
    _inController = TextEditingController(text: '$inches');
  }

  @override
  void didUpdateWidget(covariant Step04Height oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.useImperial != oldWidget.useImperial &&
        widget.useImperial != _useImperial) {
      _useImperial = widget.useImperial;
      if (_useImperial) {
        final totalInches = _heightCm / 2.54;
        final ft = (totalInches / 12).floor();
        final inches = (totalInches - ft * 12).round().clamp(0, 11);
        _ftController.text = '$ft';
        _inController.text = '$inches';
      }
    }
  }

  @override
  void dispose() {
    _ftController.dispose();
    _inController.dispose();
    super.dispose();
  }

  void _updateFromImperial() {
    final ft = int.tryParse(_ftController.text) ?? 5;
    final inches = int.tryParse(_inController.text) ?? 9;
    final cm = ((ft * 12 + inches) * 2.54).clamp(120.0, 230.0);
    setState(() => _heightCm = cm);
    widget.onHeightChanged(cm);
  }

  @override
  Widget build(BuildContext context) {
    final totalInches = _heightCm / 2.54;
    final ft = (totalInches / 12).floor();
    final inches = (totalInches - ft * 12).round().clamp(0, 11);

    return OnboardingStepScaffold(
      title: 'How tall are you?',
      subtitle: 'Helps calculate your resting energy burn accurately.',
      ctaLabel: 'Continue',
      onContinue: widget.onNext,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OnboardingUnitToggle(
              firstKey: const Key('step_04_unit_toggle_cm'),
              secondKey: const Key('step_04_unit_toggle_ft'),
              firstLabel: 'cm',
              secondLabel: 'ft / in',
              isFirstSelected: !_useImperial,
              onSelectFirst: () {
                setState(() => _useImperial = false);
                widget.onUnitSystemChanged?.call(false);
              },
              onSelectSecond: () {
                _ftController.text = '$ft';
                _inController.text = '$inches';
                setState(() => _useImperial = true);
                widget.onUnitSystemChanged?.call(true);
              },
            ),
            const SizedBox(height: 36),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  _useImperial ? "$ft'$inches\"" : _heightCm.round().toString(),
                  style: TextStyle(
                    fontSize: 64,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -2.2,
                    height: 1.0,
                    color: context.sc.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (!_useImperial) ...[
                  const SizedBox(width: 8),
                  Text(
                    'cm',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                      color: context.sc.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 32),
            if (!_useImperial)
              SiqueWeightRuler(
                value: _heightCm.roundToDouble(),
                minValue: 120.0,
                maxValue: 230.0,
                unitLabel: 'cm',
                stepSize: 1.0,
                tickSpacing: 14.0,
                fadeColor: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFFF7F7F9)
                    : const Color(0xFF000000),
                onChanged: (val) {
                  final rounded = val.roundToDouble().clamp(120.0, 230.0);
                  setState(() => _heightCm = rounded);
                  widget.onHeightChanged(rounded);
                },
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 88,
                    child: TextField(
                      key: const Key('step_04_feet_input'),
                      controller: _ftController,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(1),
                      ],
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: context.sc.textPrimary,
                      ),
                      decoration: const InputDecoration(labelText: 'Feet'),
                      onChanged: (_) => _updateFromImperial(),
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 88,
                    child: TextField(
                      key: const Key('step_04_inches_input'),
                      controller: _inController,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: context.sc.textPrimary,
                      ),
                      decoration: const InputDecoration(labelText: 'Inches'),
                      onChanged: (_) => _updateFromImperial(),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Step 5 — Current Weight (Giant 64sp readout + kg/lb + SiqueWeightRuler)
// ============================================================================
class Step05CurrentWeight extends StatefulWidget {
  const Step05CurrentWeight({
    super.key,
    required this.initialWeightKg,
    required this.onWeightChanged,
    required this.onNext,
    this.useImperial = false,
    this.onUnitSystemChanged,
  });

  final double initialWeightKg;
  final ValueChanged<double> onWeightChanged;
  final VoidCallback onNext;
  final bool useImperial;
  final ValueChanged<bool>? onUnitSystemChanged;

  @override
  State<Step05CurrentWeight> createState() => _Step05CurrentWeightState();
}

class _Step05CurrentWeightState extends State<Step05CurrentWeight> {
  late double _weightKg;
  late bool _useLbs;

  @override
  void initState() {
    super.initState();
    _useLbs = widget.useImperial;
    _weightKg = widget.initialWeightKg.clamp(
      DomainValidator.minWeightKg,
      DomainValidator.maxWeightKg,
    );
  }

  @override
  void didUpdateWidget(covariant Step05CurrentWeight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.useImperial != oldWidget.useImperial &&
        widget.useImperial != _useLbs) {
      _useLbs = widget.useImperial;
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayVal = _useLbs ? UnitFormatter.kgToLbs(_weightKg) : _weightKg;
    final minVal = _useLbs ? 66.0 : DomainValidator.minWeightKg;
    final maxVal = _useLbs ? 771.6 : DomainValidator.maxWeightKg;

    return OnboardingStepScaffold(
      title: 'What is your current weight?',
      subtitle: 'Starting point for your adaptive trend.',
      ctaLabel: 'Continue',
      onContinue: widget.onNext,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OnboardingUnitToggle(
              firstKey: const Key('step_05_unit_toggle_kg'),
              secondKey: const Key('step_05_unit_toggle_lb'),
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
            const SizedBox(height: 36),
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
                    color: context.sc.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _useLbs ? 'lb' : 'kg',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w500,
                    color: context.sc.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 32),
            SiqueWeightRuler(
              value: displayVal.clamp(minVal, maxVal),
              minValue: minVal,
              maxValue: maxVal,
              unitLabel: _useLbs ? 'lb' : 'kg',
              fadeColor: Theme.of(context).brightness == Brightness.light
                  ? const Color(0xFFF7F7F9)
                  : const Color(0xFF000000),
              onChanged: (val) {
                final kg = _useLbs ? val / 2.20462 : val;
                final clamped = kg.clamp(
                  DomainValidator.minWeightKg,
                  DomainValidator.maxWeightKg,
                );
                setState(() => _weightKg = clamped);
                widget.onWeightChanged(clamped);
              },
            ),
          ],
        ),
      ),
    );
  }
}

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

// ============================================================================
// Step 8 — Activity & Training (Zero equalizer box, crisp 4x2 grid)
// ============================================================================
class Step08ActivityTraining extends StatefulWidget {
  const Step08ActivityTraining({
    super.key,
    required this.initialActivity,
    required this.initialWorkoutDays,
    required this.onActivityTrainingChanged,
    required this.onNext,
  });

  final String initialActivity;
  final Set<int> initialWorkoutDays;
  final void Function({
    required String dailyActivity,
    required Set<int> workoutDays,
  })
  onActivityTrainingChanged;
  final VoidCallback onNext;

  @override
  State<Step08ActivityTraining> createState() => _Step08ActivityTrainingState();
}

class _Step08ActivityTrainingState extends State<Step08ActivityTraining> {
  late String _activity;
  late Set<int> _workoutDays;

  @override
  void initState() {
    super.initState();
    _activity = widget.initialActivity;
    _workoutDays = Set<int>.from(widget.initialWorkoutDays);
  }

  void _notify() {
    widget.onActivityTrainingChanged(
      dailyActivity: _activity,
      workoutDays: Set<int>.from(_workoutDays),
    );
  }

  void _setFreq(int count) {
    final next = switch (count) {
      0 => <int>{},
      1 => {1},
      2 => {1, 4},
      3 => {1, 3, 5},
      4 => {1, 2, 4, 5},
      5 => {1, 2, 3, 5, 6},
      6 => {1, 2, 3, 4, 5, 6},
      _ => {1, 2, 3, 4, 5, 6, 7},
    };
    setState(() => _workoutDays = next);
    _notify();
  }

  @override
  Widget build(BuildContext context) {
    final options = [
      ('sedentary', 'Sedentary', 'Desk work, minimal steps'),
      ('light', 'Lightly Active', '5,000–7,000 steps / day'),
      ('moderate', 'Moderately Active', '8,000–12,000 steps / day'),
      ('very_active', 'Very Active', 'Physical job, >12,000 steps'),
    ];
    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final disable = MediaQuery.disableAnimationsOf(context);

    return OnboardingStepScaffold(
      title: 'How active are your days?',
      subtitle: 'Sets your starting daily expenditure baseline.',
      ctaLabel: 'Continue',
      scrollBody: true,
      onContinue: widget.onNext,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (slug, title, sub) in options) ...[
            OnboardingChoiceTile(
              title: title,
              subtitle: sub,
              compact: true,
              isSelected: _activity == slug,
              onTap: () {
                setState(() => _activity = slug);
                _notify();
              },
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Training days / week',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: context.sc.textPrimary,
                ),
              ),
              Text(
                '${_workoutDays.length} days',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: context.sc.accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final rowStart in [0, 4]) ...[
            Row(
              children: List.generate(4, (i) {
                final count = rowStart + i;
                final selected = _workoutDays.length == count;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i < 3 ? 8 : 0),
                    child: Semantics(
                      button: true,
                      selected: selected,
                      label: count == 1
                          ? '1 training day per week'
                          : '$count training days per week',
                      child: SiqueBouncy(
                        haptic: SiqueHaptic.selection,
                        onTap: () => _setFreq(count),
                        child: AnimatedContainer(
                          duration: disable ? Duration.zero : AppMotion.fast,
                          curve: AppMotion.kowalskiEaseOut,
                          height: 48,
                          decoration: BoxDecoration(
                            color: selected
                                ? context.sc.accent
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? context.sc.accent
                                  : context.sc.cardBorder,
                              width: selected ? 0 : 0.9,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '$count',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: selected
                                  ? Colors.white
                                  : context.sc.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
            if (rowStart == 0) const SizedBox(height: 8),
          ],
          AnimatedSize(
            duration: disable ? Duration.zero : AppMotion.normal,
            curve: AppMotion.kowalskiEaseOut,
            child: _workoutDays.isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Row(
                      children: List.generate(7, (i) {
                        final day = i + 1;
                        final active = _workoutDays.contains(day);
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: i < 6 ? 6 : 0),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                AppHaptics.selectionClick();
                                setState(() {
                                  if (active) {
                                    _workoutDays.remove(day);
                                  } else {
                                    _workoutDays.add(day);
                                  }
                                });
                                _notify();
                              },
                              child: AnimatedContainer(
                                duration: disable
                                    ? Duration.zero
                                    : AppMotion.fast,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: active
                                      ? context.sc.accent.withValues(
                                          alpha: 0.16,
                                        )
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: active
                                        ? context.sc.accent
                                        : context.sc.cardBorder,
                                    width: active ? 1.1 : 0.8,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  dayNames[i],
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: active
                                        ? context.sc.accent
                                        : context.sc.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// Step 9 — Diet & Staples (with subtle "Cooking oil & allergies" sheet)
// ============================================================================
class Step09DietStaples extends StatefulWidget {
  const Step09DietStaples({
    super.key,
    required this.initialDietType,
    required this.initialStaple,
    required this.initialOilDefault,
    required this.initialAllergies,
    required this.onChanged,
    required this.onNext,
  });

  final String initialDietType;
  final String initialStaple;
  final String initialOilDefault;
  final Set<String> initialAllergies;
  final void Function({
    required String dietType,
    required String staplePreference,
    required String oilDefault,
    required Set<String> allergies,
  })
  onChanged;
  final VoidCallback onNext;

  @override
  State<Step09DietStaples> createState() => _Step09DietStaplesState();
}

class _Step09DietStaplesState extends State<Step09DietStaples> {
  late String _dietType;
  late String _staple;
  late String _oilDefault;
  late Set<String> _allergies;

  @override
  void initState() {
    super.initState();
    _dietType = widget.initialDietType == 'standard'
        ? 'non_veg'
        : widget.initialDietType;
    _staple = widget.initialStaple;
    _oilDefault = OilModifierDisplay.canonicalSlugFromSetting(
      widget.initialOilDefault,
    );
    _allergies = Set<String>.from(widget.initialAllergies);
  }

  void _notify() {
    widget.onChanged(
      dietType: _dietType,
      staplePreference: _staple,
      oilDefault: _oilDefault,
      allergies: Set<String>.from(_allergies),
    );
  }

  Future<void> _openOilAllergySheet() async {
    await showSiqueSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isVegan = _dietType == 'vegan';
          final oils = [
            (
              'standard',
              isVegan ? 'Standard (1 tbsp oil)' : 'Standard (1 tbsp ghee/oil)',
              'Home-cooked meals (~120 kcal)',
            ),
            ('low', 'Light (1 tsp)', 'Air-fried or spray (~40 kcal)'),
            (
              'extra',
              'Heavy (2 tbsp)',
              'Rich curries & restaurants (~240 kcal)',
            ),
          ];
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cooking oil & allergies',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: ctx.sc.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Default cooking oil',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ctx.sc.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final (slug, title, sub) in oils) ...[
                    OnboardingChoiceTile(
                      title: title,
                      subtitle: sub,
                      compact: true,
                      isSelected: _oilDefault == slug,
                      onTap: () {
                        setState(() => _oilDefault = slug);
                        setSheetState(() {});
                        _notify();
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'Allergies & exclusions',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ctx.sc.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  AllergyFilterChips(
                    selectedAllergies: _allergies,
                    onChanged: (next) {
                      setState(() => _allergies = next);
                      setSheetState(() {});
                      _notify();
                    },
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
    final diets = [
      ('pure_veg', 'Pure Veg', Icons.eco_rounded),
      ('eggetarian', 'Eggetarian', Icons.egg_alt_rounded),
      ('non_veg', 'Non-Veg', Icons.restaurant_rounded),
      ('vegan', 'Vegan', Icons.spa_rounded),
    ];
    final staples = [
      ('balanced', 'Balanced', Icons.balance_rounded),
      ('roti', 'Roti Primary', Icons.bakery_dining_rounded),
      ('rice', 'Rice Primary', Icons.rice_bowl_rounded),
      ('millet', 'Millets', Icons.grass_rounded),
      ('poha_upma', 'Poha / Upma', Icons.breakfast_dining_rounded),
    ];

    final oilLabel = switch (_oilDefault) {
      'low' => 'Light oil',
      'extra' => 'Heavy oil',
      _ => 'Standard oil',
    };
    final allergySuffix = _allergies.isEmpty
        ? ''
        : ' · ${_allergies.length} excluded';

    return OnboardingStepScaffold(
      title: 'How do you usually eat?',
      subtitle: 'Tailors your Indian food suggestions and defaults.',
      ctaLabel: 'Continue',
      scrollBody: true,
      onContinue: widget.onNext,
      footerExtra: TextButton.icon(
        key: const Key('onboarding_oil_allergies_btn'),
        onPressed: _openOilAllergySheet,
        icon: Icon(
          Icons.tune_rounded,
          size: 16,
          color: context.sc.textSecondary,
        ),
        label: Text(
          'Adjust oil & allergies ($oilLabel$allergySuffix)',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: context.sc.textSecondary,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Diet pattern',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.sc.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.8,
            children: [
              for (final (slug, label, icon) in diets)
                OnboardingChoiceTile(
                  title: label,
                  compact: true,
                  leading: Icon(
                    icon,
                    size: 18,
                    color: _dietType == slug
                        ? context.sc.accent
                        : context.sc.textSecondary,
                  ),
                  isSelected: _dietType == slug,
                  onTap: () {
                    setState(() => _dietType = slug);
                    _notify();
                  },
                ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            'Primary staple',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.sc.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          for (final (slug, label, icon) in staples) ...[
            OnboardingChoiceTile(
              title: label,
              compact: true,
              leading: Icon(
                icon,
                size: 18,
                color: _staple == slug
                    ? context.sc.accent
                    : context.sc.textSecondary,
              ),
              isSelected: _staple == slug,
              onTap: () {
                setState(() => _staple = slug);
                _notify();
              },
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// Step 10 — Protein Target (Triggers coral circular reveal into Blueprint)
// ============================================================================
class Step10Protein extends StatelessWidget {
  const Step10Protein({
    super.key,
    required this.currentWeightKg,
    required this.proteinPreference,
    required this.onProteinSelected,
    required this.onRevealBlueprint,
    this.goalType = GoalType.maintenance,
    this.targetWeightKg,
  });

  final double currentWeightKg;
  final GoalType goalType;
  final double? targetWeightKg;
  final ProteinPreference proteinPreference;
  final ValueChanged<ProteinPreference> onProteinSelected;
  final ValueChanged<Offset?> onRevealBlueprint;

  @override
  Widget build(BuildContext context) {
    final refWeightKg = UserProfile.resolveProteinReferenceWeightKg(
      goalType: goalType,
      currentWeightKg: currentWeightKg,
      targetWeightKg: targetWeightKg ?? currentWeightKg,
    );
    final isUsingGoalWeight =
        goalType == GoalType.fatLoss &&
        targetWeightKg != null &&
        targetWeightKg! < currentWeightKg;
    final options = [
      (
        ProteinPreference.moderate,
        'Moderate',
        '1.4 g/kg · Balanced daily health',
      ),
      (
        ProteinPreference.high,
        'High (Recommended)',
        '1.8 g/kg · Muscle retention & recovery',
      ),
      (
        ProteinPreference.extraHigh,
        'Extra High',
        '2.2 g/kg · High-satiety cut',
      ),
    ];

    return OnboardingStepScaffold(
      title: 'Pick your protein target',
      subtitle: isUsingGoalWeight
          ? 'Calculated for your ${refWeightKg.round()} kg goal weight so targets stay realistic.'
          : 'Higher protein preserves lean mass during a deficit.',
      ctaLabel: 'Reveal your blueprint',
      ctaKey: const Key('onboarding_card_5_continue_btn'),
      onContinue: () => onRevealBlueprint(null),
      onContinueWithOrigin: onRevealBlueprint,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (pref, label, desc) in options) ...[
              OnboardingChoiceTile(
                title:
                    '$label · ${(refWeightKg * pref.gramsPerKg).round()}g/day',
                subtitle: desc,
                accentColor: context.sc.protein,
                isSelected: proteinPreference == pref,
                onTap: () => onProteinSelected(pref),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}
