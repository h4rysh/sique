import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Automated repository invariant checks guarding cleanroom IP, R8/ProGuard
/// manifest parity, analyzer suppression discipline, and domain boundaries.
void main() {
  group('Repository Invariants', () {
    test('cleanroom IP scan finds zero competitor names in active sources', () {
      const bannedTerms = <String>[
        'MacroFactor',
        'MacroSans',
        'MyFitnessPal',
        'Cronometer',
        'Carbon Diet',
        'RP Diet',
        'Apple Fitness',
      ];
      final pattern = RegExp(
        r'\b(?:' + bannedTerms.map(RegExp.escape).join('|') + r')\b',
        caseSensitive: false,
      );

      final scanRoots = <String>['lib', 'android/app/src', 'docs'];
      final singleFiles = <String>['firestore.rules'];
      final violations = <String>[];

      void checkFile(File file) {
        final normalized = file.path.replaceAll('\\', '/');
        if (normalized.startsWith('docs/archive/') ||
            normalized.contains('/docs/archive/')) {
          return;
        }
        final ext = normalized.contains('.')
            ? normalized.substring(normalized.lastIndexOf('.')).toLowerCase()
            : '';
        const textExts = {
          '.dart',
          '.kt',
          '.java',
          '.xml',
          '.md',
          '.rules',
          '.txt',
          '.frag',
          '.pro',
          '.gradle',
          '.kts',
        };
        if (ext.isNotEmpty && !textExts.contains(ext)) return;

        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final match = pattern.firstMatch(lines[i]);
          if (match != null) {
            violations.add('$normalized:${i + 1}: matched "${match.group(0)}"');
          }
        }
      }

      for (final root in scanRoots) {
        final dir = Directory(root);
        if (!dir.existsSync()) continue;
        for (final entity in dir.listSync(recursive: true)) {
          if (entity is File) checkFile(entity);
        }
      }
      for (final path in singleFiles) {
        final file = File(path);
        if (file.existsSync()) checkFile(file);
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Found banned competitor/proprietary references:\n'
            '${violations.join('\n')}',
      );
    });

    test('AndroidManifest app components are covered by proguard-rules.pro', () {
      final gradleText = File(
        'android/app/build.gradle.kts',
      ).readAsStringSync();
      final nsMatch = RegExp(
        r'namespace\s*=\s*"([^"]+)"',
      ).firstMatch(gradleText);
      expect(
        nsMatch,
        isNotNull,
        reason: 'Could not parse namespace from android/app/build.gradle.kts',
      );
      final appNamespace = nsMatch!.group(1)!;

      final manifestText = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      final componentPattern = RegExp(
        r'<(activity|receiver|service)\b[^>]*android:name="([^"]+)"',
        multiLine: true,
      );

      final appComponents = <String>{};
      for (final match in componentPattern.allMatches(manifestText)) {
        final rawName = match.group(2)!;
        final resolved = rawName.startsWith('.')
            ? '$appNamespace$rawName'
            : rawName;
        if (resolved.startsWith('$appNamespace.')) {
          appComponents.add(resolved);
        }
      }

      // Guard against silent regex regressions matching zero components.
      expect(
        appComponents.length,
        greaterThanOrEqualTo(4),
        reason:
            'Expected >=4 app components (MainActivity + 3 widget receivers), '
            'found: $appComponents',
      );

      final proguardText = File(
        'android/app/proguard-rules.pro',
      ).readAsStringSync();
      final hasAppWidgetSuperclassKeep = proguardText.contains(
        '-keep class $appNamespace.** extends android.appwidget.AppWidgetProvider',
      );
      final hasNotificationsKeep = proguardText.contains(
        '-keep class com.dexterous.flutterlocalnotifications.**',
      );

      expect(
        hasNotificationsKeep,
        isTrue,
        reason:
            'proguard-rules.pro must keep com.dexterous.flutterlocalnotifications.**',
      );

      final uncovered = <String>[];
      for (final component in appComponents) {
        final explicitlyKept = proguardText.contains('-keep class $component');
        final coveredByWidgetRule =
            hasAppWidgetSuperclassKeep && component.endsWith('WidgetProvider');
        if (!explicitlyKept && !coveredByWidgetRule) {
          uncovered.add(component);
        }
      }

      expect(
        uncovered,
        isEmpty,
        reason:
            'App components missing R8/ProGuard keep coverage:\n'
            '${uncovered.join('\n')}',
      );
    });

    test('lib/ contains zero unapproved analyzer ignore suppressions', () {
      const approvedFiles = <String>{};
      final ignorePattern = RegExp(r'//\s*ignore(?:_for_file)?:');
      final violations = <String>[];

      final libDir = Directory('lib');
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalized = entity.path.replaceAll('\\', '/');
        if (approvedFiles.contains(normalized)) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (ignorePattern.hasMatch(lines[i])) {
            violations.add('$normalized:${i + 1}: ${lines[i].trim()}');
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Unapproved analyzer suppressions in lib/:\n'
            '${violations.join('\n')}',
      );
    });

    test('lib/domain/ respects import boundary firewall', () {
      // Exact 11 legacy files tracked under AUD-101. Shrink to 6 in Wave 4.
      const allowlist = <String>{
        'lib/domain/algorithms/challenge_generation_service.dart',
        'lib/domain/algorithms/challenge_history_analyzer.dart',
        'lib/domain/algorithms/challenge_template_instantiator.dart',
        'lib/domain/algorithms/week_rebalance_helper.dart',
        'lib/domain/algorithms/whole_food_hint_classifier.dart',
        'lib/domain/algorithms/whole_food_hint_service.dart',
        'lib/domain/models/all_data_snapshot.dart',
        'lib/domain/models/body_measurement_entry.dart',
        'lib/domain/models/lifestyle_models.dart',
        'lib/domain/models/weekly_challenge_model.dart',
        'lib/domain/models/notification_preferences.dart',
      };

      const forbiddenPrefixes = <String>[
        'package:sique/data/',
        'package:sique/presentation/',
        'package:sqlite3/',
        'package:firebase_',
        'package:cloud_firestore/',
        'package:flutter/material.dart',
      ];

      final importPattern = RegExp(r'''^\s*import\s+['"]([^'"]+)['"]''');
      final violations = <String>[];

      final domainDir = Directory('lib/domain');
      for (final entity in domainDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalized = entity.path.replaceAll('\\', '/');
        if (allowlist.contains(normalized)) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final match = importPattern.firstMatch(lines[i]);
          if (match == null) continue;
          final uri = match.group(1)!;
          if (forbiddenPrefixes.any(uri.startsWith)) {
            violations.add('$normalized:${i + 1}: forbidden import "$uri"');
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'New domain-layer boundary violations found:\n'
            '${violations.join('\n')}',
      );
    });
  });
}
