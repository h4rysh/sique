/// Canonical physiological and storage bounds shared across domain validators
/// and mirrored by `firestore.rules`.
abstract final class PhysiologicalBounds {
  static const double minHeightCm = 80.0;
  static const double maxHeightCm = 260.0;

  /// Strict interactive UI entry minimum weight (kg).
  static const double minWeightKg = 30.0;

  /// Permissive storage/sync minimum weight (kg) matching `firestore.rules`.
  static const double storageMinWeightKg = 20.0;
  static const double maxWeightKg = 350.0;

  static const double minCalories = 400.0;
  static const double maxCalories = 15000.0;
}
