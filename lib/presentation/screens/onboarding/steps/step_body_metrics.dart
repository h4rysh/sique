part of 'onboarding_question_steps.dart';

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
