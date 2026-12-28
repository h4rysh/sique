import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sique/data/local/app_database.dart';
import 'package:sique/data/local/app_database_coaching.dart';
import 'package:sique/domain/algorithms/bmr_tdee_calculator.dart';
import 'package:sique/domain/algorithms/coaching_engine.dart';
import 'package:sique/domain/algorithms/macro_allocation_service.dart';
import 'package:sique/domain/models/macro_program.dart';
import 'package:sique/domain/models/oil_modifier_display.dart';
import 'package:sique/domain/models/user_profile.dart';
import 'package:sique/presentation/providers/app_providers.dart';
import 'package:sique/presentation/providers/ui_query_providers.dart';
import 'package:sique/presentation/screens/scaffold_with_nav_bar.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/onboarding/onboarding_progress_ribbon.dart';
import 'package:sique/presentation/widgets/sique_carousel_depth.dart';
import 'package:sique/presentation/widgets/sique_theme_wipe.dart';

import 'cards/card_06_tdee_blueprint.dart';
import 'cards/card_07_save_strategy.dart';
import 'steps/onboarding_question_steps.dart';

/// 12-Step Swiss/Apple Single-Question Onboarding Flow.
///
/// One decision per screen, pure OLED/alabaster canvas, zero toy charts on
/// question screens, culminating in a pure typographic Editorial Blueprint.
class OnboardingFlowScreen extends ConsumerStatefulWidget {
  const OnboardingFlowScreen({super.key, this.initialStep});

  final int? initialStep;

  @override
  ConsumerState<OnboardingFlowScreen> createState() =>
      _OnboardingFlowScreenState();
}

class _OnboardingFlowScreenState extends ConsumerState<OnboardingFlowScreen> {
  late final PageController _pageController;
  int _currentStep = 0;
  bool _isFinishing = false;
  static const int _totalSteps = 12;

  // Onboarding Profile State
  String _name = 'Athlete';
  bool _isMale = true;
  bool _useImperial = false;
  int _age = 28;
  double _heightCm = 175.0;
  double _currentWeightKg = 75.0;
  double _weightHistoryMax = 80.0;
  String _recentWeightTrend = 'stable';
  String _bodyFatRange = '15 – 19%';
  String _dailyActivity = 'moderate';
  String _liftingExperience = 'beginner';
  String _cardioExperience = 'beginner';
  double? _customTdeeOverride;

  GoalType _goalType = GoalType.fatLoss;
  double _targetWeightKg = 70.0;
  double _ratePct = -0.50;

  String _dietType = 'pure_veg';
  String _staplePreference = 'balanced';
  String _oilDefault = 'standard';
  Set<String> _allergies = const {};
  String _calorieFloorType = 'standard';
  Set<int> _workoutDays = {1, 3, 5};
  String _distributionMode = 'even';
  ProteinPreference _proteinPref = ProteinPreference.high;

  MacroProgramStyle get _programStyle {
    if (_proteinPref == ProteinPreference.extraHigh) {
      return MacroProgramStyle.highProtein;
    }
    if (_dietType == 'keto') {
      return MacroProgramStyle.keto;
    }
    if (_dietType == 'low_carb') {
      return MacroProgramStyle.lowCarb;
    }
    if (_dietType == 'low_fat') {
      return MacroProgramStyle.lowFat;
    }
    return MacroProgramStyle.balanced;
  }

  WeeklyMacroProgram? _generatedProgram;

  WeeklyMacroProgram _computeFallbackProgram() {
    final profile = ref.read(userProfileProvider);
    final baselineTdee = _calculateBaselineTDEE();
    return CoachingEngine.buildWeeklyProgram(
      profile: profile,
      expenditureKcal: baselineTdee,
      style: _programStyle,
      allocationType: _distributionMode == 'shifted'
          ? DayAllocationType.shiftedWorkout
          : DayAllocationType.even,
      workoutDays: _workoutDays,
    );
  }

  WeeklyMacroProgram _ensureProgram() {
    if (_generatedProgram != null) return _generatedProgram!;
    final db = ref.read(databaseProvider);
    final saved = db.getCoachingProgram();
    if (saved != null) {
      _generatedProgram = saved;
      return saved;
    }
    final fallback = _computeFallbackProgram();
    _generatedProgram = fallback;
    return fallback;
  }

  @override
  void initState() {
    super.initState();
    final profile = ref.read(userProfileProvider);
    _name = profile.name.isNotEmpty ? profile.name : 'Athlete';
    _isMale = profile.isMale;
    _age = profile.age >= 18 ? profile.age : 28;
    _heightCm = profile.heightCm > 0 ? profile.heightCm : 175.0;
    _currentWeightKg = profile.currentWeightKg > 0
        ? profile.currentWeightKg
        : 75.0;
    _weightHistoryMax = profile.weightHistoryMax ?? _currentWeightKg;
    _recentWeightTrend = profile.recentWeightTrend;
    _bodyFatRange = profile.bodyFatRange ?? (_isMale ? '15 – 19%' : '22 – 26%');
    _dailyActivity = profile.dailyActivity;
    _liftingExperience = profile.liftingExperience;
    _cardioExperience = profile.cardioExperience;
    // Only preserve explicit custom TDEE override if onboarding was already completed
    // or user has a custom baseline distinct from factory 2350 default.
    final db = ref.read(databaseProvider);
    _useImperial = ref.read(useImperialUnitsProvider);
    final isOnboardingDone =
        db.getSetting('onboarding_completed', 'false').toLowerCase() == 'true';
    _customTdeeOverride =
        (isOnboardingDone && profile.baselineExpenditureKcal > 0)
        ? profile.baselineExpenditureKcal
        : null;

    _goalType = profile.goalType;
    _targetWeightKg = profile.targetWeightKg > 0
        ? profile.targetWeightKg
        : 70.0;
    _ratePct = profile.weeklyRateOfChangePct;

    const validDietTypes = {'pure_veg', 'eggetarian', 'non_veg', 'vegan'};
    _dietType = validDietTypes.contains(profile.dietType)
        ? profile.dietType
        : 'non_veg';
    _allergies = profile.allergies;
    _calorieFloorType = profile.calorieFloorType;
    _distributionMode = profile.distributionMode;
    _proteinPref = profile.proteinPreference;

    // Load persisted step and workout days
    final savedWorkoutDays = db.getSetting('onboarding_workout_days', '');
    if (savedWorkoutDays.isNotEmpty) {
      final parsedDays = savedWorkoutDays
          .split(',')
          .map((s) => int.tryParse(s.trim()))
          .whereType<int>()
          .toSet();
      if (parsedDays.isNotEmpty) {
        _workoutDays = parsedDays;
      }
    }

    final savedStaple = db.getSetting('staple_preference', 'balanced');
    _staplePreference = savedStaple;
    final savedOil = db.getSetting('default_oil_modifier', 'standard');
    _oilDefault = OilModifierDisplay.canonicalSlugFromSetting(savedOil);

    final savedStepStr = db.getSetting('onboarding_step', '0');
    final savedStep = int.tryParse(savedStepStr) ?? 0;
    _currentStep = (widget.initialStep ?? savedStep).clamp(0, _totalSteps - 1);

    if (_currentStep == _totalSteps - 1) {
      _generatedProgram = db.getCoachingProgram();
      if (_generatedProgram == null) {
        _ensureProgram();
      }
    }

    _pageController = PageController(initialPage: _currentStep);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _persistStepProgress(int step) {
    final db = ref.read(databaseProvider);
    db.setSetting('onboarding_step', step.toString());
  }

  void _goToStep(int step, {bool instant = false}) {
    if (step >= 0 && step < _totalSteps) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _currentStep = step);
      _persistStepProgress(step);
      if (instant || MediaQuery.disableAnimationsOf(context)) {
        _pageController.jumpToPage(step);
      } else {
        _pageController.animateToPage(
          step,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  void _revealBlueprint(Offset? origin) {
    AppFeedback.playPair(
      haptic: SiqueHaptic.milestoneBloom,
      sound: SiqueSound.weightSettle,
    );
    final host = SiqueThemeWipeHost.maybeOf(context);
    if (host != null) {
      host.triggerReveal(
        origin: origin,
        edgeTintColor: context.sc.accent,
        duration: const Duration(milliseconds: 440),
        onCommit: () {
          _persistCurrentProfile();
          _goToStep(10, instant: true);
        },
      );
    } else {
      _nextStep();
    }
  }

  void _nextStep() {
    _persistCurrentProfile();
    if (_currentStep < _totalSteps - 1) {
      _goToStep(_currentStep + 1);
    }
  }

  void _previousStep() {
    if (_currentStep > 0) {
      _goToStep(_currentStep - 1);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  double _calculateBaselineTDEE() {
    return BaselineTdeeEstimator.estimate(
      weightKg: _currentWeightKg,
      heightCm: _heightCm,
      age: _age,
      isMale: _isMale,
      dailyActivity: _dailyActivity,
      weeklyWorkoutDays: _workoutDays.length,
      customOverrideKcal: _customTdeeOverride,
    );
  }

  double _calculateBmr() {
    return BmrCalculator.mifflinStJeor(
      weightKg: _currentWeightKg,
      heightCm: _heightCm,
      age: _age,
      isMale: _isMale,
    );
  }

  void _setUseImperial(bool value) {
    setState(() => _useImperial = value);
    ref.read(useImperialUnitsProvider.notifier).setImperial(value);
  }

  void _persistCurrentProfile({bool regenerateProgram = true}) {
    double floorCalories;
    if (_calorieFloorType == 'aggressive') {
      floorCalories = _isMale ? 1300.0 : 1000.0;
    } else {
      floorCalories = _isMale ? 1500.0 : 1200.0;
    }

    final currentProfile = ref.read(userProfileProvider);
    final profileName = _name.isNotEmpty && _name != 'Athlete'
        ? _name
        : (currentProfile.name.isNotEmpty ? currentProfile.name : 'Athlete');

    final updatedProfile = UserProfile(
      id: 'active_user',
      name: profileName,
      currentWeightKg: _currentWeightKg,
      targetWeightKg: _targetWeightKg,
      heightCm: _heightCm,
      age: _age,
      isMale: _isMale,
      goalType: _goalType,
      programMode: ProgramMode.coached,
      weeklyRateOfChangePct: _ratePct,
      proteinPreference: _proteinPref,
      calorieFloor: floorCalories,
      baselineExpenditureKcal: _calculateBaselineTDEE(),
      dietType: _dietType,
      calorieFloorType: _calorieFloorType,
      liftingExperience: _liftingExperience,
      cardioExperience: _cardioExperience,
      bodyFatRange: _bodyFatRange,
      weightHistoryMax: _weightHistoryMax,
      distributionMode: _distributionMode,
      recentWeightTrend: _recentWeightTrend,
      exerciseFrequency: '${_workoutDays.length}',
      dailyActivity: _dailyActivity,
      allergies: _allergies,
    );

    ref
        .read(userProfileProvider.notifier)
        .updateProfile(updatedProfile, regenerateProgram: regenerateProgram);
    final db = ref.read(databaseProvider);
    db.setSetting('onboarding_workout_days', _workoutDays.join(','));
    db.setSetting('dietary_preference', _dietType);
    db.setSetting('staple_preference', _staplePreference);
    db.setSetting(
      'default_oil_modifier',
      OilModifierDisplay.canonicalSlugFromSetting(_oilDefault),
    );
    ref.read(useImperialUnitsProvider.notifier).setImperial(_useImperial);
  }

  void _buildAndActivateProgram() {
    _persistCurrentProfile(regenerateProgram: false);
    final profile = ref.read(userProfileProvider);
    final baselineTdee = _calculateBaselineTDEE();

    final program = CoachingEngine.buildWeeklyProgram(
      profile: profile,
      expenditureKcal: baselineTdee,
      style: _programStyle,
      allocationType: _distributionMode == 'shifted'
          ? DayAllocationType.shiftedWorkout
          : DayAllocationType.even,
      workoutDays: _workoutDays,
    );

    final db = ref.read(databaseProvider);
    ref.read(weeklyMacroProgramProvider.notifier).updateProgram(program);
    db.saveCoachingProgram(program);
    db.setSetting('strategy_program_finalized', 'true');
    ref.read(strategySettingsRevisionProvider.notifier).bump();

    setState(() {
      _generatedProgram = program;
    });

    _nextStep();
  }

  void _finishOnboarding({Offset? origin}) {
    if (_isFinishing) return;
    _isFinishing = true;
    _persistCurrentProfile(regenerateProgram: false);
    final profile = ref.read(userProfileProvider);
    final baselineTdee = _calculateBaselineTDEE();
    final program = CoachingEngine.buildWeeklyProgram(
      profile: profile,
      expenditureKcal: baselineTdee,
      style: _programStyle,
      allocationType: _distributionMode == 'shifted'
          ? DayAllocationType.shiftedWorkout
          : DayAllocationType.even,
      workoutDays: _workoutDays,
    );
    final db = ref.read(databaseProvider);
    db.saveCoachingProgram(program);
    db.setSetting('strategy_program_finalized', 'true');
    db.setSetting('onboarding_completed', 'true');
    db.setSetting('onboarding_step', '0');
    ref.read(weeklyMacroProgramProvider.notifier).updateProgram(program);
    ref.read(expenditureSettingsRevisionProvider.notifier).bump();
    ref.read(strategySettingsRevisionProvider.notifier).bump();
    ref.read(userDataEpochProvider.notifier).bump();
    ref.read(cloudSyncStateProvider.notifier).syncRootState();

    void navigate() {
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const ScaffoldWithNavBar()),
        (route) => false,
      );
    }

    final wipeHost = SiqueThemeWipeHost.maybeOf(context);
    if (wipeHost != null) {
      wipeHost.triggerReveal(
        origin: origin,
        edgeTintColor: context.sc.accent,
        onCommit: navigate,
      );
    } else {
      navigate();
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = 0.25 + 0.75 * (_currentStep / (_totalSteps - 1));
    final tdee = _calculateBaselineTDEE();
    final bmr = _calculateBmr();
    final floorCalories = _calorieFloorType == 'aggressive'
        ? (_isMale ? 1300.0 : 1000.0)
        : (_isMale ? 1500.0 : 1200.0);

    // Compute live macro targets via canonical MacroAllocationService
    final previewProfile = UserProfile(
      id: 'preview',
      name: _name,
      currentWeightKg: _currentWeightKg,
      targetWeightKg: _targetWeightKg,
      heightCm: _heightCm,
      age: _age,
      isMale: _isMale,
      goalType: _goalType,
      programMode: ProgramMode.coached,
      weeklyRateOfChangePct: _ratePct,
      proteinPreference: _proteinPref,
      calorieFloor: floorCalories,
      baselineExpenditureKcal: tdee,
    );
    final targetCals = MacroAllocationService.calculateDailyAverageCalories(
      profile: previewProfile,
      expenditureKcal: tdee,
    );
    final previewMacros = MacroAllocationService.computeDayMacros(
      calories: targetCals,
      weightKg: previewProfile.proteinReferenceWeightKg,
      style: _programStyle,
      proteinPref: _proteinPref,
    );
    final proteinGrams = previewMacros.proteinGrams;
    final fatGrams = previewMacros.fatGrams;
    final carbsGrams = previewMacros.carbsGrams;

    return PopScope(
      canPop: _currentStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _currentStep > 0) {
          _previousStep();
        }
      },
      child: Builder(
        builder: (context) {
          final isLight = Theme.of(context).brightness == Brightness.light;
          final canvasBg = isLight
              ? const Color(0xFFF7F7F9)
              : const Color(0xFF000000);
          return Scaffold(
            backgroundColor: canvasBg,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              leading: IconButton(
                key: const Key('onboarding_back_btn'),
                tooltip: 'Back',
                icon: Icon(
                  Icons.arrow_back_rounded,
                  size: 20,
                  color: context.sc.textPrimary,
                ),
                onPressed: _previousStep,
              ),
              title: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position:
                        Tween<Offset>(
                          begin: const Offset(0, 0.25),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: AppMotion.kowalskiEaseOut,
                          ),
                        ),
                    child: child,
                  ),
                ),
                child: Text(
                  'Step ${_currentStep + 1} of $_totalSteps',
                  key: ValueKey('onboarding_step_$_currentStep'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                    color: context.sc.textSecondary,
                  ),
                ),
              ),
              centerTitle: true,
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(10),
                child: OnboardingProgressRibbon(progress: progress),
              ),
            ),
            body: PageView(
              key: const PageStorageKey('onboarding_pageview'),
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (idx) {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() => _currentStep = idx);
                _persistStepProgress(idx);
              },
              children: [
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 0,
                  child: Step01Goal(
                    selectedGoal: _goalType,
                    onGoalSelected: (goal) {
                      setState(() {
                        _goalType = goal;
                        if (goal == GoalType.maintenance) {
                          _targetWeightKg = _currentWeightKg;
                          _ratePct = 0.0;
                        } else if (goal == GoalType.fatLoss) {
                          _ratePct = -0.50;
                          if (_targetWeightKg >= _currentWeightKg) {
                            _targetWeightKg = (_currentWeightKg - 5.0).clamp(
                              40.0,
                              300.0,
                            );
                          }
                        } else if (goal == GoalType.muscleGain) {
                          _ratePct = 0.25;
                          if (_targetWeightKg <= _currentWeightKg) {
                            _targetWeightKg = (_currentWeightKg + 3.0).clamp(
                              40.0,
                              300.0,
                            );
                          }
                        }
                      });
                    },
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 1,
                  child: Step02Sex(
                    isMale: _isMale,
                    onSexSelected: (val) => setState(() => _isMale = val),
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 2,
                  child: Step03Age(
                    initialAge: _age,
                    onAgeChanged: (val) => setState(() => _age = val),
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 3,
                  child: Step04Height(
                    initialHeightCm: _heightCm,
                    useImperial: _useImperial,
                    onUnitSystemChanged: _setUseImperial,
                    onHeightChanged: (val) => setState(() => _heightCm = val),
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 4,
                  child: Step05CurrentWeight(
                    initialWeightKg: _currentWeightKg,
                    useImperial: _useImperial,
                    onUnitSystemChanged: _setUseImperial,
                    onWeightChanged: (val) => setState(() {
                      _currentWeightKg = val;
                      if (_goalType == GoalType.maintenance) {
                        _targetWeightKg = val;
                      }
                    }),
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 5,
                  child: Step06TargetWeight(
                    goalType: _goalType,
                    currentWeightKg: _currentWeightKg,
                    heightCm: _heightCm,
                    initialTargetWeightKg: _targetWeightKg,
                    useImperial: _useImperial,
                    onUnitSystemChanged: _setUseImperial,
                    onTargetWeightChanged: (val) =>
                        setState(() => _targetWeightKg = val),
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 6,
                  child: Step07Pace(
                    goalType: _goalType,
                    currentWeightKg: _currentWeightKg,
                    targetWeightKg: _targetWeightKg,
                    initialRatePct: _ratePct,
                    onRateChanged: (val) => setState(() => _ratePct = val),
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 7,
                  child: Step08ActivityTraining(
                    initialActivity: _dailyActivity,
                    initialWorkoutDays: _workoutDays,
                    onActivityTrainingChanged:
                        ({required dailyActivity, required workoutDays}) {
                          setState(() {
                            _dailyActivity = dailyActivity;
                            _workoutDays = workoutDays;
                          });
                        },
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 8,
                  child: Step09DietStaples(
                    initialDietType: _dietType,
                    initialStaple: _staplePreference,
                    initialOilDefault: _oilDefault,
                    initialAllergies: _allergies,
                    onChanged:
                        ({
                          required dietType,
                          required staplePreference,
                          required oilDefault,
                          required allergies,
                        }) {
                          setState(() {
                            _dietType = dietType;
                            _staplePreference = staplePreference;
                            _oilDefault = oilDefault;
                            _allergies = allergies;
                          });
                        },
                    onNext: _nextStep,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 9,
                  child: Step10Protein(
                    currentWeightKg: _currentWeightKg,
                    goalType: _goalType,
                    targetWeightKg: _targetWeightKg,
                    proteinPreference: _proteinPref,
                    onProteinSelected: (pref) =>
                        setState(() => _proteinPref = pref),
                    onRevealBlueprint: _revealBlueprint,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 10,
                  child: Card06TdeeBlueprint(
                    isActive: _currentStep == 10,
                    tdeeKcal: tdee,
                    bmrKcal: bmr,
                    targetCalories: targetCals,
                    proteinGrams: proteinGrams,
                    carbsGrams: carbsGrams,
                    fatGrams: fatGrams,
                    initialOverrideKcal: _customTdeeOverride,
                    initialDistributionMode: _distributionMode,
                    workoutDays: _workoutDays,
                    onBlueprintChanged:
                        ({
                          required customTdeeOverride,
                          required distributionMode,
                        }) {
                          setState(() {
                            _customTdeeOverride = customTdeeOverride;
                            _distributionMode = distributionMode;
                          });
                        },
                    onNext: _buildAndActivateProgram,
                  ),
                ),
                SiqueCarouselPageItem(
                  controller: _pageController,
                  index: 11,
                  child: Card07SaveStrategy(
                    program: _ensureProgram(),
                    onFinish: _finishOnboarding,
                    onFinishWithOrigin: (origin) =>
                        _finishOnboarding(origin: origin),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
