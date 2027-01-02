# Sique Project Rules

Flutter/Dart Android app. If opened from the parent wrapper folder, run all Flutter, Dart, Firebase, and git commands inside `app/`.

## Stack & Verified Versions
- Flutter `3.47.2` / Dart `>=3.12.0 <4.0.0`, `flutter_riverpod ^3.5.0`, `sqlite3 ^3.9.4` (schema `currentVersion = 12` in `lib/data/local/database_migrations.dart`), Firebase Auth + Cloud Firestore (`firestore.rules`).

## Verification Commands
- Format: `dart format --output=none --set-exit-if-changed lib test`
- Analyze: `flutter analyze --fatal-infos` (`strict-casts` + `strict-raw-types` in `analysis_options.yaml`)
- Tests (CI parity): `flutter test --coverage --exclude-tags golden_macos`
- Firestore rules: `npx -y firebase-tools@16.0.1 emulators:exec --only firestore --project demo-sique-test "npm --prefix firestore_rules_tests test"`
- Android smoke build: `flutter build apk --debug` (Gradle auto-populates gitignored `android/app/src/debug/google-services.json` when `android/app/google-services.json` is absent)

## Architecture Boundaries
- `lib/domain/`: Business logic (`ExpenditureKalmanV5`, `WeightTrendV2`, `CoachingEngine`) and models. No SQLite, Firebase, or UI widget imports (existing models use `package:flutter/foundation.dart`; avoid new UI widget dependencies).
- `lib/data/`: SQLite v12 WAL + FTS5 DAOs, `database_migrations.dart`, Health Connect sync, AES-GCM backup, and optional owner-scoped `FirestoreUserRepository`.
- `lib/presentation/`: Riverpod 3 providers, dual-theme tokens (`Matte Obsidian` dark / `Crisp Ceramic` light), and Spatial OS motion/feedback widgets.
- `android/`: Native Kotlin `SiqueSoundEngine.kt`, `SiqueHapticEngine.kt`, and `SiqueMacroWidgetProvider.kt`.

## Product & Cleanroom Constraints
- **Original IP only**: Never include competitor product names, abbreviations, or derivative copy in code, comments, docs, or commits.
- **Adherence-neutral UX**: Never add punitive red calorie-overage warnings, guilt messaging, or negative streak shaming.
- **Android ergonomics & a11y**: Maintain `>=48dp` touch targets, WCAG AA contrast in both themes, `MediaQuery.disableAnimationsOf(context)` reduced-motion parity, and `2.0x` text scaling without overflow.

## Non-Obvious Traps
- `lib/data/local/database_migrations.dart` (`currentVersion = 12`) is the SQLite schema source of truth; never downgrade `PRAGMA user_version` or mutate past migrations.
- `golden_macos` tests are excluded on Linux CI; regenerate goldens intentionally and keep `test/presentation/goldens/failures/` untracked.
- Trust `pubspec.yaml`, `.github/workflows/ci.yml`, and source files over prose docs if versions ever diverge.

## Protected Paths
- Never commit secrets or personal data: `android/app/google-services.json`, `key.properties`, `*.jks`, `*.keystore`, `exports/`, `personal_data/`, `*.sique.json`, `*.sique.enc`.
- Never ship changes to `firestore.rules` without passing the Firestore emulator rules test suite.
- Do not add `// ignore` analyzer suppressions in `lib/` without explicit approval.
