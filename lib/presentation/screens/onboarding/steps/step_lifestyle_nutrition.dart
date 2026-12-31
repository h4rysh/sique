part of 'onboarding_question_steps.dart';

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
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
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
                                ? context.sc.buttonBackground
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? context.sc.buttonBackground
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
                                  ? context.sc.buttonText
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
                    child: Wrap(
                      spacing: 0,
                      runSpacing: 4,
                      children: List.generate(7, (i) {
                        final day = i + 1;
                        final active = _workoutDays.contains(day);
                        return Semantics(
                          button: true,
                          selected: active,
                          excludeSemantics: true,
                          label: dayNames[i],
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
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              child: Center(
                                widthFactor: 1.0,
                                heightFactor: 1.0,
                                child: AnimatedContainer(
                                  duration: disable
                                      ? Duration.zero
                                      : AppMotion.fast,
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 38,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? context.sc.buttonBackground
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: active
                                          ? context.sc.buttonBackground
                                          : context.sc.cardBorder,
                                      width: active ? 0 : 0.8,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    dayNames[i],
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: active
                                          ? context.sc.buttonText
                                          : context.sc.textSecondary,
                                    ),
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
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final tileWidth = (constraints.maxWidth - 10) / 2;
              final singleColumn = textScale > 1.3 || tileWidth < 180;

              Widget buildDietTile((String, String, IconData) entry) {
                final (slug, label, icon) = entry;
                return OnboardingChoiceTile(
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
                );
              }

              if (singleColumn) {
                return Column(
                  children: [
                    for (var i = 0; i < diets.length; i++) ...[
                      buildDietTile(diets[i]),
                      if (i < diets.length - 1) const SizedBox(height: 10),
                    ],
                  ],
                );
              }

              return Column(
                children: [
                  for (var row = 0; row < diets.length; row += 2) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: buildDietTile(diets[row])),
                        const SizedBox(width: 10),
                        Expanded(
                          child: row + 1 < diets.length
                              ? buildDietTile(diets[row + 1])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                    if (row + 2 < diets.length) const SizedBox(height: 10),
                  ],
                ],
              );
            },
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
