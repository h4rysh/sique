/// Metrics mined from local logs to identify habit vulnerabilities.
class MinedDeficitMetrics {
  const MinedDeficitMetrics({
    required this.totalLoggedDays,
    required this.proteinHitDays,
    required this.avgFiberG,
    required this.produceDays,
    required this.weighInDays,
    required this.avgHydrationMl,
  });

  final int totalLoggedDays;
  final int proteinHitDays;
  final double avgFiberG;
  final int produceDays;
  final int weighInDays;
  final int avgHydrationMl;
}

/// Full-spectrum deficit metrics mined across all 6 local tables.
class MinedDeficitMetricsV2 extends MinedDeficitMetrics {
  const MinedDeficitMetricsV2({
    required super.totalLoggedDays,
    required super.proteinHitDays,
    required super.avgFiberG,
    required super.produceDays,
    required super.weighInDays,
    required super.avgHydrationMl,
    required this.avgDailyProteinG,
    required this.workoutDays,
    required this.extendedFastCount,
    required this.lateNightSnackDays,
    required this.daysSinceLastMeasurement,
    required this.adaptiveWaterTargetMl,
    this.worstNutrientId,
    this.worstNutrientName,
    this.worstNutrientUnit,
    this.worstNutrientRda,
    this.worstNutrientDailyAvg,
    this.worstNutrientDeficitRatio,
  });

  final double avgDailyProteinG;
  final int workoutDays;
  final int extendedFastCount;
  final int lateNightSnackDays;
  final int daysSinceLastMeasurement;
  final int adaptiveWaterTargetMl;
  final int? worstNutrientId;
  final String? worstNutrientName;
  final String? worstNutrientUnit;
  final double? worstNutrientRda;
  final double? worstNutrientDailyAvg;
  final double? worstNutrientDeficitRatio;
}
