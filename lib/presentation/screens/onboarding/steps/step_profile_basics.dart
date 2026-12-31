part of 'onboarding_question_steps.dart';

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
