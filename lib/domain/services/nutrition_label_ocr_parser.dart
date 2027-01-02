import 'dart:convert';

import 'package:sique/domain/models/recipe_models.dart';

/// Parsed nutrition facts extracted from FSSAI (per-100g) or FDA (per-serving) labels.
class ParsedNutritionLabel {
  const ParsedNutritionLabel({
    required this.name,
    required this.servingSizeG,
    required this.caloriesPer100g,
    required this.proteinPer100g,
    required this.carbsPer100g,
    required this.fatPer100g,
    required this.fiberPer100g,
    this.sodiumMgPer100g,
    this.isPerServing = false,
    this.hasSuspiciousValues = false,
  });

  final String name;
  final double servingSizeG;
  final double caloriesPer100g;
  final double proteinPer100g;
  final double carbsPer100g;
  final double fatPer100g;
  final double fiberPer100g;
  final double? sodiumMgPer100g;

  /// True when values were detected as per-serving and scaled to 100g.
  final bool isPerServing;

  /// True when scaled values exceed physiological bounds (> 950 kcal/100g or
  /// macro sum > 105 g/100g), signaling the user should review before saving.
  final bool hasSuspiciousValues;

  BarcodeFoodProduct toBarcodeProduct(String barcode, {DateTime? now}) {
    final micros = sodiumMgPer100g != null
        ? jsonEncode({'sodium_mg': sodiumMgPer100g})
        : null;
    return BarcodeFoodProduct(
      barcode: barcode,
      foodName: name,
      brandName: 'Label OCR',
      servingSizeG: servingSizeG,
      caloriesPer100g: caloriesPer100g,
      proteinPer100g: proteinPer100g,
      carbsPer100g: carbsPer100g,
      fatPer100g: fatPer100g,
      fiberPer100g: fiberPer100g,
      microsJson: micros,
      cachedAt: now ?? DateTime.now(),
    );
  }
}

/// Offline regex parser for FSSAI / FDA Nutrition Facts labels.
class NutritionLabelOcrParser {
  const NutritionLabelOcrParser._();

  static final RegExp _valueUnitToken = RegExp(
    r'(\d+(?:[.,]\d+)?)[ \t]{0,4}(?:(kcal|cal|kj|mg|mcg|µg|g)\b|(%))',
  );
  static final RegExp _bareNumberToken = RegExp(
    r'(\d+(?:[.,]\d+)?)(?![\d]|[.,]\d|[ \t]*%)',
  );

  /// Extracts serving size in grams/ml with safe precedence:
  /// 1. Parenthetical metric `(28g)` / `(240 ml)`
  /// 2. `fl oz` (`* 29.5735`)
  /// 3. `oz` (`* 28.3495`)
  /// 4. Bare `g` / `ml`
  static double _parseServingSizeG(String lower) {
    final lineMatch = RegExp(
      r'serving[ \t]{1,8}size[^\n]{0,60}',
    ).firstMatch(lower);
    if (lineMatch == null) return 100.0;
    final line = lineMatch.group(0)!;

    final parenMetric = RegExp(
      r'\([^\n\)]{0,40}?(\d+(?:[.,]\d+)?)[ \t]{0,4}(?:g|ml)\b[^\n\)]{0,20}\)',
    ).firstMatch(line);
    if (parenMetric != null) {
      final v = double.tryParse(parenMetric.group(1)!.replaceAll(',', '.'));
      if (v != null && v.isFinite) return v;
    }

    final flOz = RegExp(
      r'(\d+(?:[.,]\d+)?)[ \t]{0,4}fl\.?[ \t]{0,3}oz\b',
    ).firstMatch(line);
    if (flOz != null) {
      final v = double.tryParse(flOz.group(1)!.replaceAll(',', '.'));
      if (v != null && v.isFinite) return v * 29.5735;
    }

    final oz = RegExp(r'(\d+(?:[.,]\d+)?)[ \t]{0,4}oz\b').firstMatch(line);
    if (oz != null) {
      final v = double.tryParse(oz.group(1)!.replaceAll(',', '.'));
      if (v != null && v.isFinite) return v * 28.3495;
    }

    final metric = RegExp(
      r'(\d+(?:[.,]\d+)?)[ \t]{0,4}(?:g|ml)\b',
    ).firstMatch(line);
    if (metric != null) {
      final v = double.tryParse(metric.group(1)!.replaceAll(',', '.'));
      if (v != null && v.isFinite) return v;
    }
    return 100.0;
  }

  /// Detects dual-column headers strictly on a single header line so footnotes
  /// mentioning "per serving" do not trigger dual-column parsing.
  /// Returns `0` if `per 100` is column 0, `1` if `per 100` is column 1, or `null`.
  static int? _detectDualColumnPer100Index(String lower) {
    final serveRe = RegExp(r'per\s+serv(?:ing|e)\b');
    for (final line in lower.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final p100 = trimmed.indexOf('per 100');
      final serveMatch = serveRe.firstMatch(trimmed);
      final pServ = serveMatch?.start ?? -1;
      if (p100 >= 0 && pServ >= 0 && p100 != pServ) {
        return p100 < pServ ? 0 : 1;
      }
    }
    return null;
  }

  static List<({double value, String unit})> _rowTokens(
    String lineAfterLabel, {
    bool energyMode = false,
    bool isDualColumn = false,
  }) {
    var scanSlice = lineAfterLabel;
    if (!isDualColumn) {
      final nextWord = RegExp(
        r'\b(?!kcal\b|cal\b|kj\b|mg\b|mcg\b|µg\b|ug\b|g\b|ml\b|oz\b)[a-zA-Z]{2,}',
      ).firstMatch(scanSlice);
      if (nextWord != null) {
        scanSlice = scanSlice.substring(0, nextWord.start);
      }
    }
    final pairs = <({double value, String unit})>[];
    for (final m in _valueUnitToken.allMatches(scanSlice)) {
      final unit = m.group(2) ?? m.group(3)!;
      if (unit == '%') continue; // Ignore %DV tokens.
      final val = double.tryParse(m.group(1)!.replaceAll(',', '.'));
      if (val == null || !val.isFinite) continue;
      pairs.add((value: val, unit: unit));
    }
    if (energyMode) {
      final kcalPairs = pairs
          .where((p) => p.unit == 'kcal' || p.unit == 'cal')
          .toList(growable: false);
      if (kcalPairs.isNotEmpty) return kcalPairs;
      final energyPairs = pairs
          .where((p) => p.unit == 'kj')
          .toList(growable: false);
      if (energyPairs.isNotEmpty) return energyPairs;
      // Do not fall through to macro g/mg tokens on single-line labels like
      // "Calories 200 Protein 10g Carbs 25g Fat 5g".
      if (!isDualColumn) {
        final leadingBare = RegExp(
          r'^\s*(\d+(?:[.,]\d+)?)(?![a-zA-Z%])',
        ).firstMatch(scanSlice);
        if (leadingBare != null) {
          final val = double.tryParse(
            leadingBare.group(1)!.replaceAll(',', '.'),
          );
          if (val != null && val.isFinite) {
            return [(value: val, unit: '')];
          }
        }
      }
      final bare = <({double value, String unit})>[];
      for (final m in _bareNumberToken.allMatches(scanSlice)) {
        final val = double.tryParse(m.group(1)!.replaceAll(',', '.'));
        if (val != null && val.isFinite) {
          bare.add((value: val, unit: ''));
        }
      }
      return bare;
    }
    if (pairs.isNotEmpty) return pairs;

    for (final m in _bareNumberToken.allMatches(scanSlice)) {
      final val = double.tryParse(m.group(1)!.replaceAll(',', '.'));
      if (val != null && val.isFinite) {
        pairs.add((value: val, unit: ''));
      }
    }
    return pairs;
  }

  static ({double value, String unit, String? labelUnit})? _pickColumn(
    String lower,
    RegExp labelPattern,
    int? per100Col, {
    bool energyMode = false,
  }) {
    for (final line in lower.split('\n')) {
      final match = labelPattern.firstMatch(line);
      if (match == null) continue;
      final after = line.substring(match.end);
      final tokens = _rowTokens(
        after,
        energyMode: energyMode,
        isDualColumn: per100Col != null,
      );
      if (tokens.isEmpty) continue;
      final labelUnit = match.groupCount >= 1 ? match.group(1) : null;
      final picked = (per100Col != null && tokens.length >= 2)
          ? tokens[per100Col.clamp(0, tokens.length - 1)]
          : tokens.first;
      return (value: picked.value, unit: picked.unit, labelUnit: labelUnit);
    }
    return null;
  }

  /// Parses raw OCR / pasted label text into normalized per-100g macros.
  static ParsedNutritionLabel? parse(
    String rawText, {
    String fallbackName = 'Scanned Packaged Food',
  }) {
    if (rawText.length > 10000) return null;
    final text = rawText.trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();

    final per100Col = _detectDualColumnPer100Index(lower);
    final isDualColumn = per100Col != null;
    final isPerServing =
        !isDualColumn &&
        !lower.contains('per 100') &&
        (lower.contains('per serving') || lower.contains('serving size'));
    final servingG = _parseServingSizeG(lower);

    const optUnit = r'(?:[ \t]{0,6}\((?:kcal|cal|kj|g|mg|mcg|µg)\))?';

    final energyPattern = RegExp(
      '(?:energy|calories?)(?:[ \\t]{0,6}\\((kcal|cal|kj)\\))?[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?',
    );
    final energyToken = _pickColumn(
      lower,
      energyPattern,
      per100Col,
      energyMode: true,
    );
    final resolvedEnergyUnit =
        (energyToken != null && energyToken.unit.isNotEmpty)
        ? energyToken.unit
        : (energyToken?.labelUnit ?? '');
    final kcal = energyToken == null
        ? null
        : (resolvedEnergyUnit == 'kj'
              ? energyToken.value / 4.184
              : energyToken.value);

    // Inline fallback supports single-line OCR strings such as
    // "Serving Size 0.001g Energy 500 kcal Protein 50g Carbs 10g Fat 20g".
    double? pickNutrient(RegExp inlinePattern, RegExp lineLabel) {
      if (isDualColumn) {
        return _pickColumn(lower, lineLabel, per100Col)?.value;
      }
      final lineResult = _pickColumn(lower, lineLabel, null);
      if (lineResult != null) return lineResult.value;
      final m = inlinePattern.firstMatch(lower);
      if (m == null) return null;
      return double.tryParse(m.group(1)!.replaceAll(',', '.'));
    }

    final protein = pickNutrient(
      RegExp(
        'protein$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?(\\d+(?:[.,]\\d+)?)(?![\\d]|[.,]\\d|[ \\t]*%)[ \\t]{0,4}g?',
      ),
      RegExp('protein$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?'),
    );
    final carbs = pickNutrient(
      RegExp(
        '(?:total[ \\t]{1,8})?carb(?:ohydrate)?s?$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?(\\d+(?:[.,]\\d+)?)(?![\\d]|[.,]\\d|[ \\t]*%)[ \\t]{0,4}g?',
      ),
      RegExp(
        '(?:total[ \\t]{1,8})?carb(?:ohydrate)?s?$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?',
      ),
    );
    // Match explicit "Total Fat" first so Saturated/Trans/Mono/Poly fat never overwrite it.
    final fat =
        pickNutrient(
          RegExp(
            'total[ \\t]{1,8}fat$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?(\\d+(?:[.,]\\d+)?)(?![\\d]|[.,]\\d|[ \\t]*%)[ \\t]{0,4}g?',
          ),
          RegExp(
            'total[ \\t]{1,8}fat$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?',
          ),
        ) ??
        pickNutrient(
          RegExp(
            '(?<!saturated[ \\t])(?<!trans[ \\t])(?<!monounsaturated[ \\t])(?<!polyunsaturated[ \\t])(?<!mono[ \\t])(?<!poly[ \\t])\\bfat$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?(\\d+(?:[.,]\\d+)?)(?![\\d]|[.,]\\d|[ \\t]*%)[ \\t]{0,4}g?',
          ),
          RegExp(
            '(?<!saturated[ \\t])(?<!trans[ \\t])(?<!monounsaturated[ \\t])(?<!polyunsaturated[ \\t])(?<!mono[ \\t])(?<!poly[ \\t])\\bfat$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?',
          ),
        );
    final fiber =
        pickNutrient(
          RegExp(
            '(?:dietary[ \\t]{1,8})?fib(?:er|re)$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?(\\d+(?:[.,]\\d+)?)(?![\\d]|[.,]\\d|[ \\t]*%)[ \\t]{0,4}g?',
          ),
          RegExp(
            '(?:dietary[ \\t]{1,8})?fib(?:er|re)$optUnit[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?',
          ),
        ) ??
        0.0;

    final sodiumPattern = RegExp(
      'sodium(?:[ \\t]{0,6}\\((mg|g)\\))?[ \\t]{0,16}(?:[:\\-][ \\t]{0,16})?',
    );
    final sodiumToken = _pickColumn(lower, sodiumPattern, per100Col);
    double? sodium;
    if (sodiumToken != null) {
      final resolvedSodiumUnit = sodiumToken.unit.isNotEmpty
          ? sodiumToken.unit
          : (sodiumToken.labelUnit ?? '');
      sodium = resolvedSodiumUnit == 'g'
          ? sodiumToken.value * 1000.0
          : sodiumToken.value;
    } else {
      final sodiumMatch = RegExp(
        r'sodium(?:[ \t]{0,6}\((mg|g)\))?[ \t]{0,16}(?:[:\-][ \t]{0,16})?(\d+(?:[.,]\d+)?)(?![\d]|[.,]\d|[ \t]*%)[ \t]{0,4}(mg|g)?',
      ).firstMatch(lower);
      final rawSodium = sodiumMatch != null
          ? double.tryParse(sodiumMatch.group(2)!.replaceAll(',', '.'))
          : null;
      final sodiumUnit = sodiumMatch?.group(3) ?? sodiumMatch?.group(1);
      sodium = rawSodium == null
          ? null
          : (sodiumUnit == 'g' ? rawSodium * 1000.0 : rawSodium);
    }

    if (kcal == null && protein == null && carbs == null && fat == null) {
      return null;
    }

    final safeServingG = servingG.clamp(1.0, 5000.0);
    final factor = isPerServing ? (100.0 / safeServingG) : 1.0;

    final rawScaledP = (protein ?? 0.0) * factor;
    final rawScaledC = (carbs ?? 0.0) * factor;
    final rawScaledF = (fat ?? 0.0) * factor;
    final rawScaledK = kcal != null && kcal.isFinite
        ? kcal * factor
        : rawScaledP * 4.0 + rawScaledC * 4.0 + rawScaledF * 9.0;

    final hasSuspiciousValues =
        rawScaledK > 950.0 || (rawScaledP + rawScaledC + rawScaledF) > 105.0;

    // Retain macro (100g), fiber (100g), and sodium (50,000mg) storage safety
    // clamps; stop silently clamping calories to 1000.0 so suspicious OCR
    // reads remain visible for user verification.
    final p100 = rawScaledP.clamp(0.0, 100.0);
    final c100 = rawScaledC.clamp(0.0, 100.0);
    final f100 = rawScaledF.clamp(0.0, 100.0);
    final k100 = rawScaledK.isFinite && rawScaledK >= 0 ? rawScaledK : 0.0;
    final fiber100 = fiber.isFinite ? (fiber * factor).clamp(0.0, 100.0) : 0.0;
    final sodium100 = sodium != null && sodium.isFinite
        ? (sodium * factor).clamp(0.0, 50000.0)
        : null;

    return ParsedNutritionLabel(
      name: fallbackName,
      servingSizeG: safeServingG,
      caloriesPer100g: k100,
      proteinPer100g: p100,
      carbsPer100g: c100,
      fatPer100g: f100,
      fiberPer100g: fiber100,
      sodiumMgPer100g: sodium100,
      isPerServing: isPerServing,
      hasSuspiciousValues: hasSuspiciousValues,
    );
  }
}
