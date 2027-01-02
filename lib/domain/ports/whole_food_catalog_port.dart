import 'package:sique/domain/algorithms/whole_food_hint_classifier.dart';
import 'package:sique/domain/models/weekly_challenge_model.dart';

/// Pure Dart read-only port exposing food-catalog & profile-diet lookups
/// required by challenge generation and whole-food hint selection.
abstract interface class WholeFoodCatalogPort {
  /// Loads `portion_units` (`gram_weight >= 10.0`) grouped by `food_id`.
  Map<int, List<PortionUnitOption>> loadPortionUnitsByFood();

  /// Queries verified single-ingredient authoritative foods containing
  /// [nutrientId] (and optional [secondaryNutrientId]). When
  /// [isAdditivePair] is true, sums both nutrient amounts per food.
  List<Map<String, Object?>> queryNutrientRichFoods({
    required int nutrientId,
    int? secondaryNutrientId,
    bool isAdditivePair = false,
  });

  /// Queries verified single-ingredient authoritative high-protein foods.
  List<Map<String, Object?>> queryProteinRichFoods();

  /// Queries foods matching [ids].
  List<Map<String, Object?>> queryFoodsByIds(List<int> ids);

  /// Queries candidate fixing foods for [type] (and [nutrientId] for
  /// [ChallengeType.micronutrientFix]).
  List<Map<String, Object?>> queryFixingFoodCandidates(
    ChallengeType type, {
    int? nutrientId,
  });

  /// Loads persisted diet/allergen/custom-calorie defaults for [userId],
  /// returning `null` if unavailable.
  ({String? dietType, List<String>? rawAllergies, double? customCalories})?
  loadProfileDietContext(String userId);
}
