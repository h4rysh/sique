import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;
import 'package:sique/data/local/dao/barcode_dao.dart';
import 'package:sique/domain/constants/app_metadata.dart';
import 'package:sique/domain/models/recipe_models.dart';

/// Offline-first barcode product lookup service backed by local SQLite
/// `barcode_cache` and lazy OpenFoodFacts API v2 network fallback.
class OpenFoodFactsService {
  OpenFoodFactsService({required this._barcodeDao, http.Client? client})
    : _client = client ?? http.Client();

  final BarcodeDao _barcodeDao;
  final http.Client _client;

  static const Duration _requestTimeout = Duration(seconds: 5);
  static const Duration _cacheTtl = Duration(days: 30);
  static const int _maxResponseBytes = 512 * 1024;
  static const int _maxRedirects = 2;
  static const Set<int> _redirectStatuses = {301, 302, 303, 307, 308};
  static const String _allowedHost = 'world.openfoodfacts.org';
  static const String _userAgent =
      'SiqueNutrition/${AppMetadata.version} (https://sique.app)';

  void close() {
    _client.close();
  }

  Future<void> _drainStream(http.StreamedResponse response) async {
    try {
      await response.stream
          .listen((_) {})
          .cancel()
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {
      // Best-effort cleanup on aborted/redirected response streams.
    }
  }

  Future<void> _safeCancel(StreamSubscription<List<int>>? sub) async {
    if (sub == null) return;
    try {
      await sub.cancel().timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {
      // Best-effort cleanup on aborted/timed-out response streams.
    }
  }

  bool _isAllowedRedirectTarget(Uri nextUri) {
    if (nextUri.scheme != 'https') return false;
    if (nextUri.userInfo.isNotEmpty) return false;
    if (nextUri.hasPort && nextUri.port != 443) return false;
    if (nextUri.host.toLowerCase() != _allowedHost) return false;
    if (!nextUri.path.startsWith('/api/')) return false;
    if (nextUri.fragment.isNotEmpty) return false;
    return true;
  }

  /// Resolves a scanned barcode string. Checks SQLite `barcode_cache` first;
  /// if missing or stale and device is online, queries OpenFoodFacts v2, caches locally,
  /// and returns the normalized product. Never throws on network loss.
  Future<BarcodeFoodProduct?> lookupBarcode(String rawBarcode) async {
    final normalized = _normalizeBarcode(rawBarcode);
    if (normalized == null) return null;

    // 1. Offline cache hit (within TTL)
    final cached = _barcodeDao.getByBarcode(normalized);
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) <= _cacheTtl) {
      return cached;
    }

    // 2. Lazy network fetch with strict total deadline & bounded safe redirects
    try {
      final deadline = Stopwatch()..start();
      var currentUri = Uri.https(
        _allowedHost,
        '/api/v2/product/$normalized.json',
        {'fields': 'product_name,brands,serving_quantity,nutriments'},
      );
      http.StreamedResponse? streamed;

      for (var hop = 0; hop <= _maxRedirects; hop++) {
        final remaining = _requestTimeout - deadline.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException('OpenFoodFacts request deadline exceeded');
        }
        final request = http.Request('GET', currentUri)
          ..followRedirects = false
          ..headers['User-Agent'] = _userAgent
          ..headers['Accept'] = 'application/json';
        final response = await _client.send(request).timeout(remaining);

        if (_redirectStatuses.contains(response.statusCode)) {
          final location = response.headers['location'];
          await _drainStream(response);
          if (hop >= _maxRedirects || location == null || location.isEmpty) {
            return cached;
          }
          final nextUri = currentUri.resolve(location);
          if (!_isAllowedRedirectTarget(nextUri)) {
            return cached;
          }
          currentUri = nextUri;
          continue;
        }

        streamed = response;
        break;
      }

      if (streamed == null) return cached;

      if (streamed.statusCode != 200) {
        await _drainStream(streamed);
        return cached;
      }
      final contentLength = streamed.contentLength;
      if (contentLength != null && contentLength > _maxResponseBytes) {
        await _drainStream(streamed);
        return cached;
      }

      final bytes = <int>[];
      final remainingStreamTime = _requestTimeout - deadline.elapsed;
      if (remainingStreamTime <= Duration.zero) {
        await _drainStream(streamed);
        return cached;
      }
      final streamCompleter = Completer<List<int>?>();
      StreamSubscription<List<int>>? sub;
      Timer? deadlineTimer;
      sub = streamed.stream.listen(
        (chunk) {
          if (bytes.length + chunk.length > _maxResponseBytes) {
            deadlineTimer?.cancel();
            unawaited(_safeCancel(sub));
            if (!streamCompleter.isCompleted) {
              streamCompleter.complete(null);
            }
            return;
          }
          bytes.addAll(chunk);
        },
        onError: (Object error, StackTrace stackTrace) {
          deadlineTimer?.cancel();
          if (!streamCompleter.isCompleted) {
            streamCompleter.completeError(error, stackTrace);
          }
        },
        onDone: () {
          deadlineTimer?.cancel();
          if (!streamCompleter.isCompleted) {
            streamCompleter.complete(bytes);
          }
        },
        cancelOnError: true,
      );
      deadlineTimer = Timer(remainingStreamTime, () {
        unawaited(_safeCancel(sub));
        if (!streamCompleter.isCompleted) {
          streamCompleter.completeError(
            TimeoutException('OpenFoodFacts response body deadline exceeded'),
          );
        }
      });
      final bodyBytes = await streamCompleter.future;
      if (bodyBytes == null) return cached;

      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is! Map<String, dynamic>) return cached;
      if (decoded['status'] != 1) return null;

      final productMap = decoded['product'];
      if (productMap is! Map<String, dynamic>) return cached;

      final rawName = (productMap['product_name'] as String?)?.trim() ?? '';
      if (rawName.isEmpty) return null;
      final safeName = rawName.length > 160
          ? rawName.substring(0, 160)
          : rawName;

      final rawBrand = (productMap['brands'] as String?)?.trim();
      final safeBrand = rawBrand != null && rawBrand.isNotEmpty
          ? (rawBrand.length > 120 ? rawBrand.substring(0, 120) : rawBrand)
          : null;
      final nutriments = productMap['nutriments'];
      if (nutriments is! Map<String, dynamic>) return null;

      final rawProtein = _readNum(nutriments, 'proteins_100g');
      final rawCarbs = _readNum(nutriments, 'carbohydrates_100g');
      final rawFat = _readNum(nutriments, 'fat_100g');
      final protein = rawProtein ?? 0.0;
      final carbs = rawCarbs ?? 0.0;
      final fat = rawFat ?? 0.0;
      final fiber = _readNum(nutriments, 'fiber_100g') ?? 0.0;
      final energyKj = _readNum(nutriments, 'energy-kj_100g');
      final rawKcal100g = _readNum(nutriments, 'energy-kcal_100g');
      final rawKcal = _readNum(nutriments, 'energy-kcal');
      final hasExplicitZeroMacro =
          (rawProtein == 0.0 || rawCarbs == 0.0 || rawFat == 0.0) &&
          protein == 0.0 &&
          carbs == 0.0 &&
          fat == 0.0;
      final explicitZeroKcal =
          rawKcal100g == 0.0 || (rawKcal == 0.0 && hasExplicitZeroMacro);
      final kcal =
          rawKcal100g ??
          (rawKcal == 0.0 && hasExplicitZeroMacro ? 0.0 : null) ??
          (energyKj != null && energyKj > 0 ? energyKj / 4.184 : null) ??
          ((protein * 4.0) + (carbs * 4.0) + (fat * 9.0));
      if (!explicitZeroKcal &&
          kcal <= 0 &&
          protein <= 0 &&
          carbs <= 0 &&
          fat <= 0) {
        return null;
      }

      final servingG = _parseServingGrams(productMap['serving_quantity']);
      if (!kcal.isFinite ||
          !protein.isFinite ||
          !carbs.isFinite ||
          !fat.isFinite ||
          !fiber.isFinite ||
          !servingG.isFinite ||
          kcal < 0 ||
          kcal > 1000 ||
          protein < 0 ||
          protein > 100 ||
          carbs < 0 ||
          carbs > 100 ||
          fat < 0 ||
          fat > 100 ||
          fiber < 0 ||
          fiber > 100 ||
          servingG <= 0 ||
          servingG > 5000) {
        return null;
      }

      final product = BarcodeFoodProduct(
        barcode: normalized,
        foodName: safeName,
        brandName: safeBrand,
        servingSizeG: servingG,
        caloriesPer100g: kcal,
        proteinPer100g: protein,
        carbsPer100g: carbs,
        fatPer100g: fat,
        fiberPer100g: fiber,
        cachedAt: DateTime.now(),
      );

      _barcodeDao.upsertProduct(product);
      return product;
    } on TimeoutException catch (e) {
      developer.log(
        'OpenFoodFacts lookup timed out',
        name: 'OpenFoodFactsService',
        error: e,
      );
      return cached;
    } catch (e, st) {
      developer.log(
        'OpenFoodFacts lookup failed (offline or invalid payload)',
        name: 'OpenFoodFactsService',
        error: e,
        stackTrace: st,
      );
      return cached;
    }
  }

  String? _normalizeBarcode(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (trimmed.length < 4 || trimmed.length > 32) return null;
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(trimmed)) return null;
    return trimmed;
  }

  double? _readNum(Map<String, dynamic> map, String key) {
    final val = map[key];
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val);
    return null;
  }

  double _parseServingGrams(Object? raw) {
    if (raw is num && raw.isFinite && raw > 0) return raw.toDouble();
    if (raw is String) {
      final match = RegExp(r'(\d+(?:[.,]\d+)?)').firstMatch(raw);
      if (match != null) {
        final parsed = double.tryParse(match.group(1)!.replaceAll(',', '.'));
        if (parsed != null && parsed.isFinite && parsed > 0) return parsed;
      }
    }
    return 100.0;
  }
}
