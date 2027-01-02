part of 'backup_codec.dart';

/// Secondary Wave 4/5/6 record mappers for [BackupCodec].
class _BackupSecondaryMappers {
  const _BackupSecondaryMappers._();

  static BodyMeasurementEntry bodyMeasurementFromMap(Map<String, dynamic> m) =>
      BodyMeasurementEntry(
        id: BackupCodec._asRequiredString(m['id'], 'bodyMeasurement.id'),
        userId: m['user_id'] is String
            ? m['user_id'] as String
            : 'default_user',
        date:
            DateTime.tryParse(m['date']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        waistCm: BackupCodec._clampOptionalFinite(
          BackupCodec._asNum(m['waist_cm']),
          30.0,
          250.0,
        ),
        hipsCm: BackupCodec._clampOptionalFinite(
          BackupCodec._asNum(m['hips_cm']),
          40.0,
          250.0,
        ),
        chestCm: BackupCodec._clampOptionalFinite(
          BackupCodec._asNum(m['chest_cm']),
          40.0,
          250.0,
        ),
        neckCm: BackupCodec._clampOptionalFinite(
          BackupCodec._asNum(m['neck_cm']),
          20.0,
          80.0,
        ),
        bicepsCm: BackupCodec._clampOptionalFinite(
          BackupCodec._asNum(m['biceps_cm']),
          15.0,
          100.0,
        ),
        thighCm: BackupCodec._clampOptionalFinite(
          BackupCodec._asNum(m['thigh_cm']),
          25.0,
          150.0,
        ),
        bodyFatPct: BackupCodec._clampOptionalFinite(
          BackupCodec._asNum(m['body_fat_pct']),
          2.0,
          70.0,
        ),
        source: m['source'] is String ? m['source'] as String : 'manual',
        notes: m['notes'] is String ? m['notes'] as String : null,
        loggedAt:
            DateTime.tryParse(m['logged_at']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );

  static Map<String, dynamic> foodToMap(FoodItem f) => {
    'id': f.id,
    'uuid': f.uuid,
    'name': f.name,
    'category': f.category,
    'region': f.region,
    'caloriesPer100g': f.caloriesPer100g,
    'proteinPer100g': f.proteinPer100g,
    'carbsPer100g': f.carbsPer100g,
    'fatPer100g': f.fatPer100g,
    'fiberPer100g': f.fiberPer100g,
    'iconSvg': f.iconSvg,
    'source': f.source,
    'aliases': f.aliases,
    'isVerified': f.isVerified,
    'diet_tags': f.dietTags,
    'allergen_tags': f.allergenTags,
    'tags_verified': f.tagsVerified,
    'is_single_ingredient': f.isSingleIngredient,
  };

  static FoodItem foodFromMap(Map<String, dynamic> m) {
    final rawName = m['name'] is String ? m['name'] as String : 'Custom Food';
    final rawId = BackupCodec._asNum(m['id']);
    if (rawId == null || !rawId.isFinite) {
      throw const FormatException('Invalid or missing "food.id" field.');
    }
    final foodId = rawId.toInt();
    final rawUuid = m['uuid'] is String ? (m['uuid'] as String).trim() : '';
    final safeUuid = rawUuid.isEmpty
        ? 'custom_$foodId'
        : (rawUuid.length > 200 ? rawUuid.substring(0, 200) : rawUuid);
    return FoodItem(
      id: foodId,
      uuid: safeUuid,
      name: rawName.length > 200 ? rawName.substring(0, 200) : rawName,
      category: m['category'] is String ? m['category'] as String : 'Custom',
      region: m['region'] is String ? m['region'] as String : 'Custom',
      caloriesPer100g: BackupCodec._clampFinite(
        BackupCodec._asNum(m['caloriesPer100g']),
        0.0,
        1000.0,
      ),
      proteinPer100g: BackupCodec._clampFinite(
        BackupCodec._asNum(m['proteinPer100g']),
        0.0,
        100.0,
      ),
      carbsPer100g: BackupCodec._clampFinite(
        BackupCodec._asNum(m['carbsPer100g']),
        0.0,
        100.0,
      ),
      fatPer100g: BackupCodec._clampFinite(
        BackupCodec._asNum(m['fatPer100g']),
        0.0,
        100.0,
      ),
      fiberPer100g: BackupCodec._clampFinite(
        BackupCodec._asNum(m['fiberPer100g']),
        0.0,
        100.0,
      ),
      iconSvg: m['iconSvg'] is String ? m['iconSvg'] as String : 'i1.svg',
      source: m['source'] is String ? m['source'] as String : 'Custom',
      aliases: m['aliases'] is String ? m['aliases'] as String : '',
      isVerified: m['isVerified'] is bool ? m['isVerified'] as bool : false,
      dietTags: m['diet_tags'] is String ? m['diet_tags'] as String : null,
      allergenTags: m['allergen_tags'] is String
          ? m['allergen_tags'] as String
          : null,
      tagsVerified: 0,
      isSingleIngredient:
          (BackupCodec._asNum(m['is_single_ingredient'])?.toInt() ?? 0) == 1
          ? 1
          : 0,
    );
  }

  static WaterLog waterLogFromMap(Map<String, dynamic> m) {
    final rawDate = BackupCodec._asRequiredString(m['date'], 'waterLog.date');
    if (!BackupCodec._isValidIsoDate(rawDate)) {
      throw FormatException('Invalid waterLog.date: $rawDate');
    }
    return WaterLog(
      userId: m['user_id'] is String ? m['user_id'] as String : 'default_user',
      date: rawDate,
      amountMl: BackupCodec._clampFinite(
        BackupCodec._asNum(m['amount_ml']),
        0.0,
        20000.0,
      ).round(),
      loggedAt:
          DateTime.tryParse(m['logged_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      syncUuid:
          m['sync_uuid'] is String && (m['sync_uuid'] as String).isNotEmpty
          ? m['sync_uuid'] as String
          : null,
      updatedAt: m['updated_at'] != null
          ? DateTime.tryParse(m['updated_at'].toString())
          : null,
    );
  }

  static Map<String, dynamic> fastingSessionToMap(FastingSession f) => {
    'id': f.id,
    'user_id': f.userId,
    'protocol': f.protocol.name,
    'start_time': f.startTime.toIso8601String(),
    'target_end_time': f.targetEndTime.toIso8601String(),
    'actual_end_time': f.actualEndTime?.toIso8601String(),
    'state': f.state,
    'notes': f.notes,
  };

  static FastingSession fastingSessionFromMap(Map<String, dynamic> m) =>
      FastingSession(
        id: BackupCodec._asRequiredString(m['id'], 'fastingSession.id'),
        userId: m['user_id'] is String
            ? m['user_id'] as String
            : 'default_user',
        protocol: FastingProtocol.fromString(
          m['protocol'] is String ? m['protocol'] as String : 'p16_8',
        ),
        startTime:
            DateTime.tryParse(m['start_time']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        targetEndTime:
            DateTime.tryParse(m['target_end_time']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        actualEndTime: m['actual_end_time'] != null
            ? DateTime.tryParse(m['actual_end_time'].toString())
            : null,
        state: m['state'] is String ? m['state'] as String : 'completed',
        notes: m['notes'] is String ? m['notes'] as String : null,
      );

  static Map<String, dynamic> recipeToMap(CustomRecipe r) => {
    'id': r.id,
    'user_id': r.userId,
    'name': r.name,
    'servings': r.safeServings,
    'total_weight_g': r.totalWeightG,
    'cooked_weight_g': r.cookedWeightG,
    'prep_instructions': r.prepInstructions,
    'source_url': r.sourceUrl,
    'created_at': r.createdAt.toIso8601String(),
    'updated_at': r.updatedAt.toIso8601String(),
    'ingredients': r.ingredients
        .map(
          (i) => {
            'id': i.id,
            'recipe_id': i.recipeId,
            'food_id': i.foodId,
            'food_name': i.foodName,
            'serving_quantity': i.servingQuantity,
            'unit_name': i.unitName,
            'gram_weight': i.gramWeight,
            'calories': i.calories,
            'protein': i.protein,
            'carbs': i.carbs,
            'fat': i.fat,
            'fiber': i.fiber,
          },
        )
        .toList(),
  };

  static CustomRecipe recipeFromMap(Map<String, dynamic> m) {
    final recipeId = BackupCodec._asRequiredString(m['id'], 'recipe.id');
    final rawName = BackupCodec._asRequiredString(m['name'], 'recipe.name');
    final rawIngredients = (m['ingredients'] is List)
        ? (m['ingredients'] as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .take(BackupCodec.maxRecipeIngredients)
        : const <Map<String, dynamic>>[];
    return CustomRecipe(
      id: recipeId,
      userId: m['user_id'] is String ? m['user_id'] as String : 'default_user',
      name: rawName.length > 200 ? rawName.substring(0, 200) : rawName,
      servings: BackupCodec._clampFinite(
        BackupCodec._asNum(m['servings']),
        1.0,
        100.0,
        fallback: 1.0,
      ).round(),
      totalWeightG: BackupCodec._clampOptionalFinite(
        BackupCodec._asNum(m['total_weight_g']),
        0.1,
        50000.0,
      ),
      cookedWeightG: BackupCodec._clampOptionalFinite(
        BackupCodec._asNum(m['cooked_weight_g']),
        0.1,
        50000.0,
      ),
      prepInstructions: m['prep_instructions'] is String
          ? m['prep_instructions'] as String
          : null,
      sourceUrl: BackupCodec._sanitizeHttpUrl(m['source_url']),
      createdAt:
          DateTime.tryParse(m['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt:
          DateTime.tryParse(m['updated_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      ingredients: rawIngredients
          .where(
            (i) =>
                i['id'] is String &&
                i['food_name'] is String &&
                i['unit_name'] is String &&
                i['food_id'] is num,
          )
          .map(
            (i) => RecipeIngredient(
              id: i['id'] as String,
              recipeId: i['recipe_id'] is String
                  ? i['recipe_id'] as String
                  : recipeId,
              foodId: (BackupCodec._asNum(i['food_id']) ?? 0).toInt(),
              foodName: (i['food_name'] as String).length > 200
                  ? (i['food_name'] as String).substring(0, 200)
                  : i['food_name'] as String,
              servingQuantity: BackupCodec._clampFinite(
                BackupCodec._asNum(i['serving_quantity']),
                0.01,
                500.0,
                fallback: 1.0,
              ),
              unitName: i['unit_name'] as String,
              gramWeight: BackupCodec._clampFinite(
                BackupCodec._asNum(i['gram_weight']),
                0.1,
                20000.0,
                fallback: 100.0,
              ),
              calories: BackupCodec._clampFinite(
                BackupCodec._asNum(i['calories']),
                0.0,
                20000.0,
              ),
              protein: BackupCodec._clampFinite(
                BackupCodec._asNum(i['protein']),
                0.0,
                2000.0,
              ),
              carbs: BackupCodec._clampFinite(
                BackupCodec._asNum(i['carbs']),
                0.0,
                3000.0,
              ),
              fat: BackupCodec._clampFinite(
                BackupCodec._asNum(i['fat']),
                0.0,
                2000.0,
              ),
              fiber: BackupCodec._clampFinite(
                BackupCodec._asNum(i['fiber']),
                0.0,
                500.0,
              ),
            ),
          )
          .toList(),
    );
  }

  static Map<String, dynamic> repeatItemToMap(RepeatItemRecord r) => {
    'id': r.id,
    'user_id': r.userId,
    'food_id': r.foodId,
    'food_name': r.foodName,
    'meal_type': r.mealType,
    'hour': r.hour,
    'serving_quantity': r.servingQuantity,
    'unit_name': r.unitName,
    'gram_weight': r.gramWeight,
    'calories': r.calories,
    'protein': r.protein,
    'carbs': r.carbs,
    'fat': r.fat,
    'fiber': r.fiber,
    'active_days_mask': r.activeDaysMask,
    'is_active': r.isActive,
    'last_logged_date': r.lastLoggedDate,
    'created_at': r.createdAt,
  };

  static RepeatItemRecord repeatItemFromMap(Map<String, dynamic> m) {
    final foodName = BackupCodec._asRequiredString(
      m['food_name'],
      'repeatItem.food_name',
    );
    return RepeatItemRecord(
      id: BackupCodec._asRequiredString(m['id'], 'repeatItem.id'),
      userId: m['user_id'] is String ? m['user_id'] as String : 'default_user',
      foodId: (BackupCodec._asNum(m['food_id']) ?? 0).toInt(),
      foodName: foodName.length > 200 ? foodName.substring(0, 200) : foodName,
      mealType: m['meal_type'] is String ? m['meal_type'] as String : 'lunch',
      hour: BackupCodec._clampFinite(
        BackupCodec._asNum(m['hour']),
        0.0,
        23.0,
        fallback: 12.0,
      ).round(),
      servingQuantity: BackupCodec._clampFinite(
        BackupCodec._asNum(m['serving_quantity']),
        0.01,
        500.0,
        fallback: 1.0,
      ),
      unitName: m['unit_name'] is String ? m['unit_name'] as String : 'serving',
      gramWeight: BackupCodec._clampFinite(
        BackupCodec._asNum(m['gram_weight']),
        0.1,
        20000.0,
        fallback: 100.0,
      ),
      calories: BackupCodec._clampFinite(
        BackupCodec._asNum(m['calories']),
        0.0,
        20000.0,
      ),
      protein: BackupCodec._clampFinite(
        BackupCodec._asNum(m['protein']),
        0.0,
        2000.0,
      ),
      carbs: BackupCodec._clampFinite(
        BackupCodec._asNum(m['carbs']),
        0.0,
        3000.0,
      ),
      fat: BackupCodec._clampFinite(BackupCodec._asNum(m['fat']), 0.0, 2000.0),
      fiber: BackupCodec._clampFinite(
        BackupCodec._asNum(m['fiber']),
        0.0,
        500.0,
      ),
      activeDaysMask:
          BackupCodec._asNum(m['active_days_mask'])?.toInt().clamp(0, 127) ??
          127,
      isActive: m['is_active'] is bool ? m['is_active'] as bool : true,
      lastLoggedDate:
          (m['last_logged_date'] is String &&
              BackupCodec._isValidIsoDate(m['last_logged_date']))
          ? m['last_logged_date'] as String
          : null,
      createdAt:
          (m['created_at'] is String &&
              (m['created_at'] as String).trim().isNotEmpty &&
              (m['created_at'] as String).length <= 64 &&
              DateTime.tryParse(m['created_at'] as String) != null)
          ? m['created_at'] as String
          : DateTime.now().toUtc().toIso8601String(),
    );
  }
}

/// Structured container for validated backup contents across all user data tables.
class DecodedBackup {
  const DecodedBackup({
    required this.schemaVersion,
    this.exportedAt,
    this.profile,
    required this.weightLogs,
    required this.foodLogs,
    this.workoutSessions = const [],
    this.expenditureHistory = const [],
    this.coachingCheckIns = const [],
    this.dayCompletions = const {},
    this.appSettings = const {},
    this.bodyMeasurements = const [],
    this.weeklyChallenges = const [],
    this.waterLogs = const [],
    this.fastingSessions = const [],
    this.customRecipes = const [],
    this.repeatItems = const [],
    this.dayNotes = const {},
    this.microGoals = const {},
    this.dailyBiometrics = const [],
    this.customFoods = const [],
  });

  final int schemaVersion;
  final String? exportedAt;
  final UserProfile? profile;
  final List<ScaleWeightEntry> weightLogs;
  final List<FoodLogEntry> foodLogs;
  final List<WorkoutSession> workoutSessions;
  final List<ExpenditureRecord> expenditureHistory;
  final List<CoachingCheckIn> coachingCheckIns;
  final Map<String, bool> dayCompletions;
  final Map<String, String> appSettings;
  final List<BodyMeasurementEntry> bodyMeasurements;
  final List<WeeklyChallengeModel> weeklyChallenges;
  final List<WaterLog> waterLogs;
  final List<FastingSession> fastingSessions;
  final List<CustomRecipe> customRecipes;
  final List<RepeatItemRecord> repeatItems;
  final Map<String, String> dayNotes;
  final Map<int, double> microGoals;
  final List<DailyBiometricsEntry> dailyBiometrics;
  final List<FoodItem> customFoods;
}
