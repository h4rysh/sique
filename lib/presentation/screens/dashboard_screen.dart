import 'package:flutter/material.dart';
import 'package:sique/presentation/widgets/sique_snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../domain/models/food_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/dashboard_checkin_banner.dart';
import '../widgets/dashboard_weekly_challenges_card.dart';
import '../widgets/expenditure_card.dart';
import '../widgets/macro_gauge_ring.dart';
import '../widgets/profile_avatar_button.dart';
import '../widgets/strategy/metabolic_analytics_sheet.dart';
import '../widgets/weight_trend_card.dart';
import 'account_profile_screen.dart';
import 'food_search_screen.dart';
import 'weight_log_modal.dart';
import 'package:sique/presentation/widgets/sique_bouncy.dart';
import 'package:sique/presentation/widgets/sique_entrance.dart';
import 'package:sique/presentation/widgets/sique_celebration.dart';
import 'package:sique/presentation/widgets/sique_container_route.dart';
import 'package:sique/presentation/widgets/sique_frosted_chrome.dart';
import 'package:sique/presentation/widgets/sique_motion_primitives.dart';
import 'package:sique/presentation/widgets/sique_pull_to_sync.dart';
import 'package:sique/presentation/widgets/sique_rolling_digits.dart';
import 'package:sique/presentation/widgets/sique_tonal_card.dart';

/// Authentic Sique Dashboard Screen (Insights & Analytics Hub).
/// Displays Focus Tile (Macro Gauge Ring), Adaptive Expenditure,
/// Smoothed Weight Trend V2, and Energy Balance cards.
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({
    super.key,
    this.onNavigateToStrategy,
    this.onNavigateToFoodLog,
  });

  final VoidCallback? onNavigateToStrategy;
  final VoidCallback? onNavigateToFoodLog;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  late final AnimationController _collapseController = AnimationController(
    vsync: this,
    value: 0.0,
  );
  late final Animation<double> _collapseOpacity = Tween<double>(
    begin: 1.0,
    end: 0.72,
  ).animate(_collapseController);
  late final Animation<double> _collapseScale = Tween<double>(
    begin: 1.0,
    end: 0.92,
  ).animate(_collapseController);
  final ValueNotifier<bool> _showStickyPill = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _scrollController.dispose();
    _collapseController.dispose();
    _showStickyPill.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    AppHaptics.lightImpact();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _scrollController.jumpTo(0);
    } else {
      _scrollController.animateTo(
        0,
        duration: AppMotion.normal,
        curve: AppMotion.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final sc = context.sc;
    final now = ref.watch(clockProvider)();
    final selectedDateStr = ref.watch(selectedDateProvider);
    final selectedDate = DateTime.tryParse(selectedDateStr) ?? now;
    final selectedDateWithTime = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
      now.hour,
      now.minute,
      now.second,
    );

    final dailyNutrition = ref.watch(dailyNutritionSummaryProvider);
    final macroTarget = ref.watch(dailyMacroTargetProvider);
    final expenditureState = ref.watch(expenditureStateProvider);
    final expenditureSeries = ref.watch(expenditureHistorySeriesProvider);
    final weightSeries = ref.watch(weightTrendSeriesProvider);
    final latestTrendPoint = ref.watch(latestTrendWeightProvider);
    final profile = ref.watch(userProfileProvider);
    final useLbs = ref.watch(useImperialUnitsProvider);
    final currentUser = ref.watch(currentUserProvider);
    final syncState = ref.watch(healthConnectSyncProvider);

    final energyBalanceKcal =
        (dailyNutrition.calories - expenditureState.expenditureKcal).round();

    return Scaffold(
      backgroundColor: sc.background,
      body: SafeArea(
        child: SiquePullToSync(
          onRefresh: () async {
            final currentSync = ref.read(healthConnectSyncProvider);
            final isAuthenticated = ref
                .read(authNotifierProvider)
                .user
                .isAuthenticated;
            final cloudFuture = isAuthenticated
                ? ref
                      .read(cloudSyncStateProvider.notifier)
                      .syncNow()
                      .timeout(
                        const Duration(seconds: 6),
                        onTimeout: () => false,
                      )
                : null;
            if (!currentSync.hasPermissions) {
              ref.read(weightLogsProvider.notifier).refresh();
              ref.read(foodLogsRevisionProvider.notifier).bump();
              if (cloudFuture != null) {
                await cloudFuture;
              } else {
                await Future<void>.delayed(const Duration(milliseconds: 220));
              }
              return;
            }
            final lastSync = currentSync.lastSyncedAt;
            final days = lastSync == null
                ? 14
                : (now.difference(lastSync).inDays + 2).clamp(3, 14);
            final healthFuture = ref
                .read(healthConnectSyncProvider.notifier)
                .syncNow(trailingDays: days)
                .timeout(const Duration(seconds: 6), onTimeout: () => false);
            await Future.wait<bool>([
              healthFuture,
              if (cloudFuture != null) cloudFuture,
            ]);
            if (!context.mounted) return;
            final after = ref.read(healthConnectSyncProvider);
            if (after.errorMessage != null) {
              showSiqueSnackBar(context, after.errorMessage!, aboveDock: true);
            }
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.metrics.axis == Axis.vertical) {
                final pixels = notification.metrics.pixels;
                final t = (pixels / 60.0).clamp(0.0, 1.0);
                if ((_collapseController.value - t).abs() > 0.01) {
                  _collapseController.value = t;
                }
                final shouldShow = pixels > 180.0;
                if (_showStickyPill.value != shouldShow) {
                  _showStickyPill.value = shouldShow;
                }
              }
              return false;
            },
            child: Stack(
              children: [
                CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    // 1. Crisp Matte Obsidian SliverAppBar with scroll-linked title compression
                    SliverAppBar(
                      backgroundColor: sc.background,
                      surfaceTintColor: Colors.transparent,
                      elevation: 0,
                      scrolledUnderElevation: 0,
                      automaticallyImplyLeading: false,
                      titleSpacing: 16.0,
                      toolbarHeight:
                          (74.0 * MediaQuery.textScalerOf(context).scale(1.0))
                              .clamp(74.0, 118.0),
                      title: FadeTransition(
                        opacity: MediaQuery.disableAnimationsOf(context)
                            ? const AlwaysStoppedAnimation<double>(1.0)
                            : _collapseOpacity,
                        child: ScaleTransition(
                          scale: MediaQuery.disableAnimationsOf(context)
                              ? const AlwaysStoppedAnimation<double>(1.0)
                              : _collapseScale,
                          alignment: Alignment.centerLeft,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      DateFormat(
                                        'EEE, MMM d',
                                      ).format(selectedDate),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: sc.textSecondary,
                                        letterSpacing: 0.2,
                                      ),
                                    ),
                                    if (syncState.isSyncing ||
                                        syncState.hasPermissions) ...[
                                      const SizedBox(width: 6),
                                      Tooltip(
                                        message: syncState.isSyncing
                                            ? 'Health Connect syncing'
                                            : 'Health Connect synced',
                                        child: syncState.isSyncing
                                            ? SiquePulseDot(
                                                size: 6,
                                                color: sc.accentStrong,
                                              )
                                            : Container(
                                                width: 6,
                                                height: 6,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: sc.accent,
                                                ),
                                              ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 1),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Dashboard',
                                  style: TextStyle(
                                    fontSize: 30,
                                    fontWeight: FontWeight.w700,
                                    color: sc.textPrimary,
                                    letterSpacing: -0.7,
                                    height: 1.05,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      actions: [
                        const DashboardCheckInHeaderPill(),
                        Padding(
                          padding: const EdgeInsets.only(right: 12.0),
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(
                              child: Builder(
                                builder: (avatarCtx) => ProfileAvatarButton(
                                  key: const Key(
                                    'dashboard_profile_avatar_btn',
                                  ),
                                  user: currentUser,
                                  size: 36,
                                  onTap: () {
                                    Navigator.of(context).push(
                                      SiqueContainerRoute<void>(
                                        sourceRect: SiqueContainerRoute.rectOf(
                                          avatarCtx,
                                        ),
                                        sourceBorderRadius:
                                            BorderRadius.circular(24),
                                        sourceColor: sc.cardElevated,
                                        builder: (_) =>
                                            const AccountProfileScreen(),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // 2. Dashboard Body Cards
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          const DashboardCheckInBanner(),
                          // A. Nutrition Focus Tile: Macro Gauge Ring (Calories + P/F/C breakdown)
                          SiqueEntrance(
                            index: 0,
                            child: MacroGaugeRing(
                              consumed: dailyNutrition,
                              targets: macroTarget,
                              scopeKey:
                                  '${ref.watch(selectedDateProvider)}_${ref.watch(userDataEpochProvider)}',
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Primary CTA (+ Log Food) — Weight & Quick Add live in the center '+' FAB
                          SiqueEntrance(
                            index: 1,
                            child: _buildActionPill(
                              context: context,
                              sc: sc,
                              icon: Icons.add_rounded,
                              label: 'Log Food',
                              isPrimary: true,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  FoodSearchScreen.route(
                                    mealType: MealType.forHour(now.hour),
                                    initialLoggedAt: selectedDateWithTime,
                                  ),
                                );
                              },
                            ),
                          ),
                          AnimatedSize(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : AppMotion.inlineSize,
                            curve: AppMotion.easeOut,
                            child:
                                (macroTarget.calories > 0 &&
                                        dailyNutrition.calories >=
                                            macroTarget.calories * 0.80) ||
                                    (macroTarget.proteinGrams > 0 &&
                                        dailyNutrition.protein >=
                                            macroTarget.proteinGrams * 0.80)
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 14),
                                    child: SiqueEndOfDayWrapCard(
                                      consumedCalories: dailyNutrition.calories,
                                      targetCalories: macroTarget.calories,
                                      consumedProtein: dailyNutrition.protein,
                                      targetProtein: macroTarget.proteinGrams,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          const SizedBox(height: 20),

                          // B. Adaptive Energy Expenditure + Weight Trend 2-Column Bento Row
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final textScale = MediaQuery.textScalerOf(
                                context,
                              ).scale(1.0);
                              final stackCards =
                                  textScale >= 1.5 ||
                                  constraints.maxWidth < 360;

                              final expenditureCard = Builder(
                                builder: (cardCtx) => DynamicExpenditureCard(
                                  expenditureState: expenditureState,
                                  historySeries: expenditureSeries,
                                  compact: true,
                                  onTap: () => Navigator.of(context).push(
                                    MetabolicAnalyticsSheet.route(
                                      sourceRect: SiqueContainerRoute.rectOf(
                                        cardCtx,
                                      ),
                                      sourceBorderRadius: AppRadii.cardLarge,
                                      sourceColor: sc.cardSurface,
                                    ),
                                  ),
                                ),
                              );
                              final db = ref.watch(databaseProvider);
                              final epoch = ref.watch(userDataEpochProvider);
                              final goalKey =
                                  'goal_milestone_celebrated_${profile.goalType.name}_${profile.targetWeightKg.toStringAsFixed(1)}';
                              final goalMilestoneCelebrated =
                                  db.settingsDao.getSetting(
                                    goalKey,
                                    'false',
                                    userId: db.currentUserId,
                                  ) ==
                                  'true';
                              final weightCard = Builder(
                                builder: (cardCtx) => WeightTrendCard(
                                  key: ValueKey(
                                    'weight_card_${epoch}_$goalKey',
                                  ),
                                  latestTrendPoint: latestTrendPoint,
                                  trendSeries: weightSeries,
                                  targetWeightKg: profile.targetWeightKg,
                                  weeklyRatePct: profile.weeklyRateOfChangePct,
                                  useLbs: useLbs,
                                  compact: true,
                                  goalMilestoneCelebrated:
                                      goalMilestoneCelebrated,
                                  onGoalMilestoneReached: () {
                                    AppSounds.milestone();
                                    db.settingsDao.setSetting(
                                      goalKey,
                                      'true',
                                      userId: db.currentUserId,
                                    );
                                  },
                                  onLogWeightTap: () =>
                                      WeightLogModal.show(context),
                                  onAnalyticsTap: () =>
                                      Navigator.of(context).push(
                                        MetabolicAnalyticsSheet.route(
                                          sourceRect:
                                              SiqueContainerRoute.rectOf(
                                                cardCtx,
                                              ),
                                          sourceBorderRadius:
                                              AppRadii.cardLarge,
                                          sourceColor: sc.cardSurface,
                                        ),
                                      ),
                                ),
                              );

                              if (stackCards) {
                                return Column(
                                  children: [
                                    SiqueEntrance(
                                      index: 2,
                                      child: expenditureCard,
                                    ),
                                    const SizedBox(height: 14),
                                    SiqueEntrance(index: 3, child: weightCard),
                                  ],
                                );
                              }

                              return SiqueEntrance(
                                index: 2,
                                child: IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 168,
                                          ),
                                          child: expenditureCard,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 168,
                                          ),
                                          child: weightCard,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 20),

                          // C. Compact Weekly Challenges Strip (taps to Strategy)
                          SiqueEntrance(
                            index: 3,
                            child: DashboardWeeklyChallengesCard(
                              onTap: widget.onNavigateToStrategy,
                            ),
                          ),
                          const SizedBox(height: 20),

                          // D. Energy Balance Tile
                          SiqueEntrance(
                            index: 4,
                            child: _buildEnergyBalanceCard(
                              sc,
                              energyBalanceKcal,
                              hasLoggedFood: dailyNutrition.calories > 0,
                            ),
                          ),
                          const SizedBox(height: 110),
                        ]),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  top: 8,
                  left: 16,
                  right: 16,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _showStickyPill,
                    builder: (context, visible, _) {
                      final disableAnimations = MediaQuery.disableAnimationsOf(
                        context,
                      );
                      final remainingKcal =
                          (macroTarget.calories - dailyNutrition.calories)
                              .round();
                      final remLabel = remainingKcal >= 0
                          ? '$remainingKcal left'
                          : '${remainingKcal.abs()} over';
                      return ExcludeSemantics(
                        excluding: !visible,
                        child: IgnorePointer(
                          ignoring: !visible,
                          child: AnimatedSlide(
                            offset: visible
                                ? Offset.zero
                                : const Offset(0, -1.2),
                            duration: disableAnimations
                                ? Duration.zero
                                : AppMotion.fast,
                            curve: AppMotion.easeOut,
                            child: AnimatedOpacity(
                              opacity: visible ? 1.0 : 0.0,
                              duration: disableAnimations
                                  ? Duration.zero
                                  : AppMotion.micro,
                              child: Center(
                                child: Semantics(
                                  button: true,
                                  label:
                                      '$remLabel, ${dailyNutrition.protein.round()} grams protein, ${dailyNutrition.carbs.round()} grams carbs, ${dailyNutrition.fat.round()} grams fat. Tap to scroll to top.',
                                  onTap: _scrollToTop,
                                  child: GestureDetector(
                                    key: const Key(
                                      'dashboard_sticky_macro_pill',
                                    ),
                                    onTap: _scrollToTop,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 48,
                                      ),
                                      child: Center(
                                        widthFactor: 1.0,
                                        heightFactor: 1.0,
                                        child: SiqueFrostedChrome(
                                          borderRadius: BorderRadius.circular(
                                            AppRadii.pill,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  remLabel,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: sc.textPrimary,
                                                    fontFeatures: const [
                                                      FontFeature.tabularFigures(),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                _StickyMacroDot(
                                                  color: sc.protein,
                                                  label:
                                                      '${dailyNutrition.protein.round()}P',
                                                ),
                                                const SizedBox(width: 8),
                                                _StickyMacroDot(
                                                  color: sc.carbs,
                                                  label:
                                                      '${dailyNutrition.carbs.round()}C',
                                                ),
                                                const SizedBox(width: 8),
                                                _StickyMacroDot(
                                                  color: sc.fat,
                                                  label:
                                                      '${dailyNutrition.fat.round()}F',
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionPill({
    required BuildContext context,
    required SiqueColors sc,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isPrimary = false,
  }) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bgColor = isPrimary
        ? (isLight ? sc.cardSurface : sc.cardElevated)
        : sc.cardElevated;
    final fgColor = sc.textPrimary;

    return SiqueBouncy(
      scaleDown: 0.97,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 16),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(
            color: isPrimary && !isLight
                ? sc.specularHighlightTop
                : sc.cardBorder,
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: sc.cardShadow,
              blurRadius: isLight ? 6 : 2,
              offset: Offset(0, isLight ? 2 : 1),
            ),
          ],
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isPrimary)
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: sc.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: sc.onAccent, size: 15),
                )
              else
                Icon(icon, color: sc.textSecondary, size: 18),
              const SizedBox(width: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEnergyBalanceCard(
    SiqueColors sc,
    int energyBalanceKcal, {
    required bool hasLoggedFood,
  }) {
    final bool isBalanced = energyBalanceKcal == 0;
    final bool isDeficit = energyBalanceKcal < 0;
    final absBalance = energyBalanceKcal.abs();
    final Color badgeColor = !hasLoggedFood
        ? sc.textSecondary
        : (isBalanced ? sc.textSecondary : sc.activeBlueText);
    final String badgeText;
    if (!hasLoggedFood) {
      badgeText = 'UNLOGGED';
    } else if (isBalanced) {
      badgeText = 'BALANCED';
    } else if (isDeficit) {
      badgeText = 'DEFICIT';
    } else {
      badgeText = 'SURPLUS';
    }

    return SiqueTonalCard(
      onTap: !hasLoggedFood ? widget.onNavigateToFoodLog : null,
      padding: const EdgeInsets.all(18),
      borderRadius: AppRadii.cardLarge,
      backgroundColor: sc.cardSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Energy Balance',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: sc.textSecondary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 3.5,
                ),
                decoration: BoxDecoration(
                  color: !hasLoggedFood || isBalanced
                      ? sc.cardElevated
                      : sc.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SiqueRollingDigits(
                    text: !hasLoggedFood
                        ? '0'
                        : '${isBalanced ? '' : (isDeficit ? '-' : '+')}$absBalance',
                    numericValue: !hasLoggedFood
                        ? 0.0
                        : energyBalanceKcal.toDouble(),
                    replayOnVisit: true,
                    style: AppTypography.numericLarge.copyWith(
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                      color: sc.textPrimary,
                      letterSpacing: -0.8,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'kcal',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: sc.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (!hasLoggedFood) ...[
            const SizedBox(height: 4),
            Text(
              'Tap to log food',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: sc.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StickyMacroDot extends StatelessWidget {
  const _StickyMacroDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: context.sc.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
