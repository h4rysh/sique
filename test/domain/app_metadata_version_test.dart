import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sique/domain/constants/app_metadata.dart';

void main() {
  test('AppMetadata.version stays in sync with pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)(?:\+\d+)?\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml must declare a version.');
    expect(AppMetadata.version, equals('v${match!.group(1)}'));
  });
}
