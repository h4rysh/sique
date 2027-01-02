import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:sique/domain/models/macro_program.dart';

/// Per-day planned vs logged energy breakdown for the current 7-day window.
@immutable
class WeekDayPlanVsLogged {
  const WeekDayPlanVsLogged({
    required this.dayOfWeek,
    required this.dayName,
    required this.dateStr,
    required this.plannedKcal,
    required this.loggedKcal,
    required this.isWorkoutDay,
    required this.isCompletedWildcardBonusDay,
    required this.isCountedCompletedDay,
    required this.wildcardSavedKcal,
  });

  final int dayOfWeek;
  final String dayName;
  final String dateStr;
  final double plannedKcal;
  final double loggedKcal;
  final bool isWorkoutDay;
  final bool isCompletedWildcardBonusDay;
  final bool isCountedCompletedDay;
  final double wildcardSavedKcal;
}

/// Summary of the current week's Planned-vs-Logged progress and whether
/// `Rebalance Week` should appear, strictly excluding completed low-calorie
/// wildcard bonus savings from both the `±250 kcal` trigger and remaining budget.
@immutable
class WeekRebalanceSummary {
  const WeekRebalanceSummary({
    required this.days,
    required this.excludedWildcardSavingsKcal,
    required this.effectiveDeviationKcal,
    required this.effectiveConsumedForEngine,
    required this.completedCountForEngine,
    required this.remainingDaysCount,
    required this.shouldShowRebalancePill,
  });

  final List<WeekDayPlanVsLogged> days;
  final double excludedWildcardSavingsKcal;
  final double effectiveDeviationKcal;
  final double effectiveConsumedForEngine;
  final int completedCountForEngine;
  final int remainingDaysCount;
  final bool shouldShowRebalancePill;
}

/// Pure helper computing Planned-vs-Logged bar data and wildcard-safe weekly
/// rebalance metrics.
class WeekRebalanceHelper {
  const WeekRebalanceHelper._();

  static const double rebalanceTriggerThresholdKcal = 250.0;

  /// Formats [date] as `YYYY-MM-DD`.
  static String formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Returns the Monday `00:00` for the ISO week containing [date].
  static DateTime mondayOfWeek(DateTime date) {
    final truncated = DateTime(date.year, date.month, date.day);
    return truncated.subtract(Duration(days: truncated.weekday - 1));
  }

  /// Builds a deterministic signature for an already-rebalanced week state so
  /// repeated taps cannot compound or re-trigger the rebalance pill until
  /// logged intake or completed days actually change.
  static String buildRebalanceSignature({
    required DateTime weekMonday,
    required int completedDaysCount,
    required double consumedCaloriesSoFar,
    required double excludedWildcardSavingsKcal,
  }) {
    return '${formatDate(weekMonday)}|$completedDaysCount|${consumedCaloriesSoFar.round()}|${excludedWildcardSavingsKcal.round()}';
  }

  /// Computes Planned-vs-Logged metrics and rebalance eligibility for the ISO
  /// week containing [currentDate].
  static WeekRebalanceSummary compute({
    required WeeklyMacroProgram program,
    required DateTime currentDate,
    required Map<String, double> loggedCaloriesByDate,
    required Map<String, bool> dayCompletions,
    required Set<String> completedLowCalWildcardDates,
    String? lastRebalancedSignature,
    double? baselineDailyCalories,
  }) {
    final monday = mondayOfWeek(currentDate);
    final todayIndex = (currentDate.weekday - 1).clamp(0, 6);

    final dayEntries = <WeekDayPlanVsLogged>[];
    var excludedWildcardSavings = 0.0;
    var effectiveConsumedForEngine = 0.0;
    var remainingPlannedKcal = 0.0;
    var completedCountForEngine = 0;

    final orderedDays = [...program.days]
      ..sort((a, b) => a.dayOfWeek.compareTo(b.dayOfWeek));

    // Determine the boundary up to which days are either past or explicitly completed today.
    var lastCompletedPrefixIdx = todayIndex - 1;
    if (todayIndex < 6) {
      final todayStr = formatDate(
        DateTime(monday.year, monday.month, monday.day + todayIndex),
      );
      final todayCompleted =
          dayCompletions[todayStr] == true ||
          completedLowCalWildcardDates.contains(todayStr);
      if (todayCompleted) {
        lastCompletedPrefixIdx = todayIndex;
      }
    }

    for (var i = 0; i < orderedDays.length; i++) {
      final day = orderedDays[i];
      final dateStr = formatDate(
        DateTime(monday.year, monday.month, monday.day + i),
      );
      final loggedKcal = loggedCaloriesByDate[dateStr] ?? 0.0;
      final isExplicitComplete = dayCompletions[dateStr] == true;
      final isWildcardDay =
          completedLowCalWildcardDates.contains(dateStr) &&
          loggedKcal > 0 &&
          loggedKcal < day.calories;
      final wildcardSaved = isWildcardDay ? (day.calories - loggedKcal) : 0.0;

      final isCountedCompleted =
          i <= lastCompletedPrefixIdx &&
          (loggedKcal > 0 || isExplicitComplete || isWildcardDay);

      if (i <= lastCompletedPrefixIdx) {
        completedCountForEngine++;
        if (isCountedCompleted) {
          if (isWildcardDay) {
            excludedWildcardSavings += wildcardSaved;
            effectiveConsumedForEngine += loggedKcal;
          } else {
            effectiveConsumedForEngine += loggedKcal;
          }
        } else {
          // Unlogged past days must not dump phantom savings into remaining days.
          effectiveConsumedForEngine += day.calories;
        }
      } else {
        remainingPlannedKcal += day.calories;
      }

      dayEntries.add(
        WeekDayPlanVsLogged(
          dayOfWeek: day.dayOfWeek,
          dayName: day.dayName,
          dateStr: dateStr,
          plannedKcal: day.calories,
          loggedKcal: loggedKcal,
          isWorkoutDay: day.isWorkoutDay,
          isCompletedWildcardBonusDay: isWildcardDay,
          isCountedCompletedDay: isCountedCompleted,
          wildcardSavedKcal: wildcardSaved,
        ),
      );
    }

    final totalWeeklyBudget =
        (baselineDailyCalories != null &&
            baselineDailyCalories.isFinite &&
            baselineDailyCalories > 0)
        ? baselineDailyCalories * 7.0
        : orderedDays.fold<double>(0.0, (sum, d) => sum + d.calories);
    final effectiveDeviation =
        (effectiveConsumedForEngine +
            excludedWildcardSavings +
            remainingPlannedKcal) -
        totalWeeklyBudget;

    final remainingDays = math.max(0, 7 - completedCountForEngine);
    final hasAnyRealDeviation =
        effectiveDeviation.abs() >= rebalanceTriggerThresholdKcal;
    final currentSig = buildRebalanceSignature(
      weekMonday: monday,
      completedDaysCount: completedCountForEngine,
      consumedCaloriesSoFar: effectiveConsumedForEngine,
      excludedWildcardSavingsKcal: excludedWildcardSavings,
    );
    final alreadyRebalanced =
        lastRebalancedSignature != null &&
        lastRebalancedSignature.isNotEmpty &&
        lastRebalancedSignature == currentSig;

    return WeekRebalanceSummary(
      days: dayEntries,
      excludedWildcardSavingsKcal: excludedWildcardSavings,
      effectiveDeviationKcal: effectiveDeviation,
      effectiveConsumedForEngine: effectiveConsumedForEngine,
      completedCountForEngine: completedCountForEngine,
      remainingDaysCount: remainingDays,
      shouldShowRebalancePill:
          !alreadyRebalanced &&
          completedCountForEngine > 0 &&
          remainingDays >= 1 &&
          hasAnyRealDeviation,
    );
  }
}
