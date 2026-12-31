# Sique v5.8.0 Hardening Waves (Waves 0–4) — Master Design Specification

* **Author:** `h4rysh`
* **Date:** `2026-12-31`
* **Target Release:** `v5.8.0+66`
* **Baseline Verified Against:** `app/` `main` @ `679e10e` (`v5.7.0+65`)
* **Intake Source:** [audit_triage_brief.md](file:///Users/harrish/.gemini/antigravity/brain/7a5547f4-afdb-42d1-bebf-e674a0893956/audit_triage_brief.md)
* **Review Status:** Passed **2 full review rounds**: 3 Goldfish auditors (`egm-design`, `egm-codebase-details`, `egm-implementation-readiness`) + 4 adversarial red-team subagents (`Sync & SQLite v12`, `Security & Rules`, `Flutter/OCR/HC`, `CI/R8/Shader`). All Critical, High, and Major breakage scenarios resolved below.

---

## Overview

This design specifies the implementation contracts, schema migrations, security rules, test plans, and verification gates for **all 48 verified audit items** (`29 Fix Now` + `19 Fix Later`) across **5 sequential PRs** targeting `v5.8.0+66`.

### Locked Decisions
1. **Scope:** Waves 0–4 together (all 48 `Fix Now` + `Fix Later` items) so Wave 1's SQLite v12 schema and Wave 0's CI guardrails account for Wave 4 up front.
2. **Offline Sync Conflict Policy (`AUD-028`, `AUD-031`, `AUD-032`):** Dirty-outbox wins on pull-before-push (clock-skew safe) via an additive SQLite v12 `pending_dirty_entities` table with a **monotonic integer `revision`** (and `revision` on `pending_dirty_days`). Upgrading SQLite v11 → v12 preserves 100% of existing local user data.
3. **Firestore Rules Policy (`AUD-001`–`AUD-003`, `AUD-005`–`AUD-006`, `AUD-030`):** Single-fleet / latest-APK-only assumption — tighten `firestore.rules` strictly to `v5.8.0` payloads immediately without legacy `v5.7.0` key exceptions. Every rules edit is gated by the Firebase emulator rules test suite.
4. **PR & Release Cadence:** 5 sequential PRs merged to `main` (`Wave 0` → `Wave 1` → `Wave 2` → `Wave 3` → `Wave 4`), followed by one consolidated `v5.8.0+66` release tag and live Android emulator QA pass.

### Wave Summary Matrix

| Wave | PR | Item Count | Included Audit IDs | Primary Risk | Verification Gate |
| :--- | :-: | :-: | :--- | :--- | :--- |
| **Wave 0** | #1 | **7** | `AUD-059`, `AUD-080`, `AUD-081`, `AUD-088`, `AUD-104`, `AUD-105`, `AUD-106` | CI build break / R8 config | `flutter test`, R8 CI smoke build, repo invariants test |
| **Wave 1** | #2 | **17** | `AUD-001`, `AUD-002`, `AUD-003`, `AUD-005`, `AUD-006`, `AUD-010`, `AUD-011`, `AUD-013`, `AUD-016`, `AUD-028`, `AUD-029`, `AUD-030`, `AUD-031`, `AUD-032`, `AUD-037`, `AUD-052`, `AUD-054` | SQLite v12 migration, auth teardown race, strict rules CEL/nullability | v11→v12 migration test, sync/auth race tests, Firestore emulator rules suite |
| **Wave 2** | #3 | **14** | `AUD-038`, `AUD-044`, `AUD-046`, `AUD-047`, `AUD-058`, `AUD-060`, `AUD-061`, `AUD-062`, `AUD-063`, `AUD-071`, `AUD-072`, `AUD-073`, `AUD-075`, `AUD-078` | Native channel lifecycle, Health Connect legacy double-count, OCR parsing | Unit/integration tests for OCR, Kalman, HC upsert, notifications, OFF; Kotlin build |
| **Wave 3** | #4 | **6** | `AUD-066`, `AUD-067`, `AUD-083`, `AUD-091`, `AUD-092`, `AUD-096` | `360dp` + `2.0x` layout & contrast regressions | `360dp` + `2.0x` widget tests, `>=48dp` hit-target assertions, shader compile |
| **Wave 4** | #5 | **4** | `AUD-009`, `AUD-018`, `AUD-019`, `AUD-101` (Part A) | Isolate DB handle contention on catalog upgrade | `BackupCrypto` tests, `Isolate.run` upgrade test, domain firewall tightened |
| **Total** | **5 PRs** | **48** | **29 `Fix Now` + 19 `Fix Later`** | — | Consolidated `v5.8.0+66` emulator QA |

### Non-Goals / Protected Out-of-Scope
* **34 Rejected & 26 Deferred items** from [audit_triage_brief.md](file:///Users/harrish/.gemini/antigravity/brain/7a5547f4-afdb-42d1-bebf-e674a0893956/audit_triage_brief.md) remain untouched.
* Preserve Sique's Crimson palette (`#FF375F` dark / `#C4163C` light) across Flutter and Android widgets (`AUD-065`, `AUD-086` rejected).
* Preserve OLED `#000000` backdrop on `WelcomeScreen` and its 3 GLSL shaders (`AUD-068` rejected).
* Preserve `BackupCrypto` v2 envelope and `password.trim()` Android auto-space protection (`AUD-007` rejected).
* Do NOT rewrite existing SQLite tables to add foreign keys (`AUD-015` rejected).
* Do NOT split 25 large files solely for a line ceiling (`AUD-103` rejected).
* Do NOT enable `strict-inference: true` or `discarded_futures` under `--fatal-infos` (`AUD-107` rejected).
* Do NOT delete the 5 legacy onboarding files (2,935 lines) until their 8 dependent test suites are ported (`AUD-102` deferred).
* Do NOT refactor the 6 SQL-coupled challenge/rebalance files inside `lib/domain/algorithms/` (`AUD-101` Part B deferred).

---

## Wave 0 — CI, Release, ProGuard & Cleanroom Guardrails (PR #1 · 7 items)

### W0.1 R8 Release Smoke Build in CI (`AUD-104`)
* **File:** `.github/workflows/ci.yml` (`android-smoke-build` job)
* **Design:** Keep `flutter build apk --debug` and add a release R8 smoke step verifying shrinking and keep rules on every PR without production secrets:
  1. Do **not** manually copy `google-services.json.example` to `android/app/google-services.json` — `android/app/build.gradle.kts:20-21,40-43` copies the template into `android/app/src/release/google-services.json` when `allowDummyReleaseConfig=true` and `android/app/google-services.json` is absent. *(Note: `validateReleaseGoogleServices()` returns early at `L49-50` when `allowDummyReleaseConfig=true`, so this tests the R8 build + copy path, not placeholder-rejection.)*
  2. Generate an ephemeral throwaway keystore (`keytool` is available via Temurin Java 21 at `ci.yml:108-112`):
     ```bash
     keytool -genkeypair -noprompt \
       -keystore /tmp/ci-smoke.keystore \
       -alias ci-smoke \
       -keyalg RSA -keysize 2048 -validity 1 \
       -storepass ci-smoke-only -keypass ci-smoke-only \
       -dname "CN=SiqueCI"
     ```
  3. Build arm64 release APK (`build.gradle.kts:81-84,128-130` supports absolute `KEYSTORE_PATH`):
     ```bash
     KEYSTORE_PATH=/tmp/ci-smoke.keystore \
     KEYSTORE_PASSWORD=ci-smoke-only \
     KEY_ALIAS=ci-smoke \
     KEY_PASSWORD=ci-smoke-only \
     ORG_GRADLE_PROJECT_allowDummyReleaseConfig=true \
     flutter build apk --release --target-platform android-arm64
     ```
  4. In an `if: always()` cleanup step, delete `/tmp/ci-smoke.keystore`, `android/app/src/release/google-services.json` (never touching any local `android/app/google-services.json`), and `build/app/outputs/flutter-apk/*.apk`. Never upload CI-signed APKs as artifacts.

### W0.2 Release Pipeline Hardening (`AUD-105`)
* **File:** `.github/workflows/release.yml`
* **Changes:**
  1. Add top-level `permissions:\n  contents: read` (leaving `build-and-release` job-level `permissions:\n  contents: write` intact).
  2. Replace the fragile `Extract Tag Version` step (`release.yml:133-141`) with a single validated `Verify Tag Matches pubspec.yaml & AppMetadata` step using Python/strict regex (handles quotes, whitespace, CRLF, duplicate lines):
     * Require exactly one match for `^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+\s*$` in `pubspec.yaml`.
     * Verify `lib/domain/constants/app_metadata.dart:4` matches `v<major.minor.patch>`.
     * Compare `os.environ["GITHUB_REF_NAME"] == f"v{semver}"` in Python; print a static error message without echoing raw unescaped `$GITHUB_REF_NAME` inside a `::error::` workflow command (prevents `%0A`/`%0D`/`%25` injection).
     * Write `tag=v<semver>` to `"$GITHUB_OUTPUT"` (quoted).
  3. Leave `--dart-define=GOOGLE_SERVER_CLIENT_ID="$GOOGLE_SERVER_CLIENT_ID"` untouched (verified no-op).

### W0.3 CI Line-Coverage Ratchet (`AUD-106`)
* **File:** `.github/workflows/ci.yml` (`Summarize Line Coverage` step, `L62-64`)
* **Design:**
  * Explicitly `sys.exit(1)` if `coverage/lcov.info` is missing or `lf == 0` (fixes silent pass).
  * Compute `pct = (lh / lf * 100.0)` and fail with exit code 1 if `pct < FLOOR`. Set `FLOOR` to `measured_baseline - 1.0` captured from the Wave 0 CI run.
  * **Dead-code PR exception:** Document that verified dead-code deletion PRs (e.g., future `AUD-102` cleanup) may update `FLOOR` in the same PR with justification when removing well-covered unused code mathematically reduces `lh / lf`.

### W0.4 ProGuard Superclass & Plugin Keep Rules (`AUD-059`)
* **File:** `android/app/proguard-rules.pro`
* **Changes:**
  * Replace stale `# Sique v5.0.0 — R8 / ProGuard Keep Rules` header with `# Sique — R8 / ProGuard Keep Rules`.
  * Replace single-widget keep rule with superclass rule + explicit store/plugin/Gson rules + generic `Signature` attributes required by Gson `TypeToken` under R8 `fullMode` (`flutter_local_notifications: ^23.2.0`; R8 merges multiple `-keepattributes` lines safely):
    ```proguard
    -keep class com.h4rysh.sique.MainActivity { *; }
    -keep class com.h4rysh.sique.** extends android.appwidget.AppWidgetProvider { *; }
    -keep class com.h4rysh.sique.SiqueWidgetStateStore { *; }

    # Local Notifications & Gson TypeToken (required under R8 fullMode)
    -keepattributes Signature, *Annotation*, InnerClasses, EnclosingMethod
    -keep class com.dexterous.flutterlocalnotifications.** { *; }
    -keep class com.google.gson.reflect.TypeToken { *; }
    -keep class * extends com.google.gson.reflect.TypeToken
    ```

### W0.5 Cleanroom IP Purge (`AUD-080`, `AUD-081`, `AUD-088`)
* **Ordering:** Commit `W0.5` before or together with `W0.6` so `repo_invariants_test.dart` passes on landing.
* Remove competitor/third-party names from:
  * `lib/presentation/providers/recipes_providers.dart:52`
  * `lib/presentation/widgets/food/quick_add_macros_sheet.dart:12`
  * `lib/presentation/widgets/food/recipe_builder_sheet.dart:15`
  * `docs/FONT_VERIFICATION.md:13,26,46` *(both proprietary competitor & dropped font names purged)*
  * `lib/presentation/screens/onboarding/onboarding_flow_screen.dart:23`
  * `lib/presentation/screens/onboarding/steps/onboarding_step_scaffold.dart:5`
  * `lib/presentation/widgets/sique_tonal_card.dart:141`
  * `lib/presentation/widgets/weekly_challenge_card.dart:43`
  * `lib/data/services/health_connect_sync_adapter.dart:14` (remove stale third-party workout app reference)
* Replace with neutral Sique Spatial OS / Matte Obsidian / nutrition-tracking terminology.

### W0.6 Automated Repo Invariants Fitness Test
* **New file:** `test/architecture/repo_invariants_test.dart`
* Runs inside `flutter test` (<1 second, pure Dart `dart:io`) enforcing 4 rules:
  1. **Cleanroom IP scanner:** Word-boundary case-insensitive regex scan across `lib/`, `android/app/src/`, `firestore.rules`, and `docs/` (**excluding `docs/archive/**` and `test/`**) using one `const` list of banned competitor terms (all proprietary font references also purged from `docs/FONT_VERIFICATION.md`).
  2. **Manifest-to-ProGuard parity:** Parses `android/app/src/main/AndroidManifest.xml` for `<activity>`, `<receiver>`, `<service>`, normalizing leading-dot shorthand (e.g. `.MainActivity` at `L32`, `.SiqueMacroWidgetProvider` at `L83`, `.SiqueCompactRingWidgetProvider` at `L95`, `.SiqueQuickActionsWidgetProvider` at `L107`) by prepending the app namespace (`com.h4rysh.sique`, parsed from `android/app/build.gradle.kts:98`). **Assert matched app component count >= 4 (1 activity + 3 receivers)** so the test can never pass vacuously, and verify each is covered by an explicit `-keep` rule or `extends android.appwidget.AppWidgetProvider`.
  3. **Analyzer suppression gate:** Fails on any `// ignore:` or `// ignore_for_file:` in `lib/` outside an explicit reviewed allowlist (empty by default; audit any pre-existing ignores during Wave 0 implementation and allowlist only approved ones).
  4. **Domain import firewall:** Scans `lib/domain/**` and fails on imports of `package:sique/data/`, `package:sique/presentation/`, `package:sqlite3/`, `package:firebase_`, `package:cloud_firestore/`, or `package:flutter/material.dart` outside this exact 11-file allowlist (shrunk to the 6 `algorithms/` files in Wave 4):
     * `lib/domain/algorithms/challenge_generation_service.dart`
     * `lib/domain/algorithms/challenge_history_analyzer.dart`
     * `lib/domain/algorithms/challenge_template_instantiator.dart`
     * `lib/domain/algorithms/week_rebalance_helper.dart`
     * `lib/domain/algorithms/whole_food_hint_classifier.dart`
     * `lib/domain/algorithms/whole_food_hint_service.dart`
     * `lib/domain/models/all_data_snapshot.dart` *(removed in Wave 4)*
     * `lib/domain/models/body_measurement_entry.dart` *(removed in Wave 4)*
     * `lib/domain/models/lifestyle_models.dart` *(removed in Wave 4)*
     * `lib/domain/models/weekly_challenge_model.dart` *(removed in Wave 4)*
     * `lib/domain/models/notification_preferences.dart` *(removed in Wave 4)*

---

## Wave 1 — Offline Data Safety, SQLite v12 Sync Outbox, Cloud Sync & Strict Firestore Rules (PR #2 · 17 items)

### W1.1 SQLite v12 Additive Migration (`AUD-028`, `AUD-031`)
* **Files:** `lib/data/local/database_schema.dart`, `lib/data/local/database_migrations.dart`, `lib/data/local/app_database.dart`, `lib/data/local/app_database_schema_bootstrap.dart`, `lib/data/local/dao/profile_dao.dart`
* **Schema Change:** Bump `DatabaseMigrations.currentVersion` from `11` to `12`. Keep v1–v11 migrations immutable.
  1. Add `pending_dirty_entities`:
     ```sql
     CREATE TABLE IF NOT EXISTS pending_dirty_entities (
       user_id TEXT NOT NULL,
       entity_type TEXT NOT NULL,
       entity_id TEXT NOT NULL,
       revision INTEGER NOT NULL DEFAULT 1,
       updated_at TEXT NOT NULL,
       PRIMARY KEY (user_id, entity_type, entity_id)
     );
     ```
  2. **Add `revision INTEGER NOT NULL DEFAULT 1` to `pending_dirty_days`** (`database_schema.dart:468-475` currently has no `revision` column) via `ALTER TABLE pending_dirty_days ADD COLUMN revision INTEGER NOT NULL DEFAULT 1;` in `_applyVersion12` (guarded by column check) AND in `createPendingDirtyDaysTable` for fresh DBs.
  * Both tables increment `revision` monotonically on conflict:
    ```sql
    INSERT INTO pending_dirty_entities (user_id, entity_type, entity_id, revision, updated_at)
    VALUES (?, ?, ?, 1, ?)
    ON CONFLICT (user_id, entity_type, entity_id)
    DO UPDATE SET
      revision = pending_dirty_entities.revision + 1,
      updated_at = excluded.updated_at;
    ```
* **Include `pending_dirty_entities` in all 3 tenant lifecycle sites:**
  1. `DatabaseSchema.allCreateStatements` + `DatabaseMigrations._applyVersion12(CommonDatabase db)`.
  2. `lib/data/local/app_database_schema_bootstrap.dart:11-30,78-84`: In `_migrateDefaultUserDataToImpl`, do **NOT** rely on `UPDATE OR IGNORE` for `pending_dirty_entities` or `pending_dirty_days` (which silently drops dirty flags on PK collision and orphans `'default_user'` rows). Explicitly merge with:
     ```sql
     INSERT INTO pending_dirty_entities (user_id, entity_type, entity_id, revision, updated_at)
     SELECT ?, entity_type, entity_id, revision, updated_at
     FROM pending_dirty_entities WHERE user_id = 'default_user'
     ON CONFLICT (user_id, entity_type, entity_id)
     DO UPDATE SET revision = MAX(pending_dirty_entities.revision, excluded.revision) + 1,
                   updated_at = excluded.updated_at;
     DELETE FROM pending_dirty_entities WHERE user_id = 'default_user';
     ```
     (Same merge-and-delete pattern for `pending_dirty_days`.)
  3. **`ProfileDao.clearUserData` (`lib/data/local/dao/profile_dao.dart:369-370`)** and **`ProfileDao.clearAllData` (`lib/data/local/dao/profile_dao.dart:433-434`)** (prevents zombie dirty flags after sign-out/re-login).
* **Canonical `SyncEntityType` Constants** (`lib/data/local/sync_entity_types.dart`):
  * Root singletons (`entity_id = 'singleton'`): `'root_profile'`, `'root_settings'`, `'root_program'`, `'root_onboarding'`.
  * Daily bucket fields (`entity_id = YYYY-MM-DD`): `'day_note'`, `'day_steps'`, `'day_fasting'`, `'day_workouts'` (while `pending_dirty_days` covers `day_complete` using its new `revision` column).
  * Subcollection records: `'weight_log'` (`YYYY-MM-DD`), `'body_measurement'` (`id`), `'check_in'` (`id`), `'weekly_challenge'` (`id`), `'custom_recipe'` (`id`), `'custom_food'` (canonical `FirestoreUserRepository.customFoodDocId(food)`), `'repeat_item'` (`id`), `'micro_goal'` (`nutrientId.toString()`).

### W1.2 Dirty-Outbox Lifecycle & Pull-Before-Push Protection (`AUD-028`, `AUD-031`)
* **Files:** `lib/data/repositories/firestore_user_hydrator.dart`, `lib/data/repositories/firestore_user_repository.dart`, `lib/data/repositories/backup_export_repository.dart`, `lib/presentation/providers/cloud_sync_providers.dart`, mutating DAOs listed below.
* **Where `markEntityDirty` is called:** Synchronously inside each mutating SQLite DAO method (inside the same DB write/transaction, forwarding the explicit `userId` parameter — never defaulting to `'default_user'` when an explicit `uid` was passed), clearing any matching `pending_sync_deletes` tombstone on re-insert/upsert:
  * `profile_dao.dart`: profile saves → `root_profile`, program saves → `root_program`.
  * `settings_dao.dart`: restorable setting writes → `root_settings`; `onboarding_completed` → `root_onboarding`.
  * `diary_tools_dao.dart`: `saveDayNote` → `day_note` (`date`).
  * `biometrics_dao.dart`: step writes → `day_steps` (`date`).
  * `fasting_dao.dart`: fasting session mutations → `day_fasting` (`date`).
  * `workout_dao.dart`: workout mutations → `day_workouts` (`date`).
  * `weight_dao.dart`: weight log writes → `weight_log` (`date`).
  * `body_measurements_dao.dart`: measurement upserts → `body_measurement` (`id`).
  * `app_database.dart` / coaching DAO: check-in saves → `check_in` (`id`).
  * `challenges_dao.dart`: challenge saves → `weekly_challenge` (`id`).
  * `recipes_dao.dart`: recipe saves → `custom_recipe` (`id`).
  * `food_dao.dart`: custom food (`id < 0`) saves → `custom_food` (`FirestoreUserRepository.customFoodDocId(food)`); `restoreFoodLog` → ensure `food_logs` dirty/sync path is preserved.
  * `water_dao.dart`: `logWater` (preserves `sync_uuid`).
  * `expenditure_dao.dart`: `setDayComplete` → `pending_dirty_days` (incrementing `revision`).
  * `diary_tools_dao.dart` / repeat items DAO: repeat item saves → `repeat_item` (`id`).
  * `micro_goals` DAO: micro goal saves → `micro_goal` (`nutrientId.toString()`).
* **Backup Restore Contract (`backup_export_repository.dart:185-417`):** Inside `restoreBackupIntoDatabase` (same transaction, explicit `uid`), clear `pending_sync_deletes` for restored entities (so offline deletes do not suppress freshly restored rows or replay against Firestore), and explicitly verify every restored entity is marked dirty under `uid` before `COMMIT`.
* **Canonical `custom_food` Doc ID Unification:** Reuse `FirestoreUserRepository.customFoodDocId(food)` everywhere (`markEntityDirty`, `pending_sync_deletes`, `FirestoreUserHydrator`, and Firestore doc path). In `FirestoreUserHydrator._hydrateCustomFoods` (`firestore_user_hydrator.dart:262-286,318-334`):
  * Compute `docId = FirestoreUserRepository.customFoodDocId(cf)` **before** any local negative-ID collision remapping (fixes missing minus-sign `'custom_-5'` vs `'custom_5'`).
  * Check both `deletedCustomFoodIds` and `dirtyCustomFoodIds` against `docId`.
  * Preserve `cf.uuid` when non-empty and avoid minting a new `custom_cloud_*` doc ID for a food that already had a valid canonical ID.
* **Pull respects dirty + deleted flags:** `FirestoreUserHydrator.applyCloudSnapshotToDatabase` loads `pendingDeletes`, `dirtyDays`, and `dirtyEntities` once at transaction start:
  * Root doc (`_hydrateRootData`): skip updating `profile` if `root_profile` dirty; skip `settings` if `root_settings` dirty; skip `activeProgram` if `root_program` dirty; skip `onboardingCompleted` if `root_onboarding` dirty.
  * **Legacy `day_note:*` guard (`firestore_user_hydrator.dart:324-340,381-391`):** Before applying any `day_note:YYYY-MM-DD` entry from `rootData['settings']`, skip it if `('day_note', dateKey)` is dirty (independently of `root_settings`).
  * Daily logs (`_hydrateDailyLogs`): skip `dayNote` (including `null` cloud wipes at `firestore_user_hydrator.dart:587-592`) if `day_note` dirty; skip `steps`/`stepSource` if `day_steps` dirty; skip `fastingSessions` if `day_fasting` dirty; skip `workouts` if `day_workouts` dirty.
  * Subcollections: skip overwriting any row present in `pendingDeletes` OR `dirtyEntities`.
  * **Delete beats dirty:** If an entity appears in `pending_sync_deletes`, the delete tombstone wins and skips hydration until the delete push succeeds.
* **Revision-safe clear after push (edit-during-push protection):**
  * Snapshot `{entityType, entityId -> revision}` (and `{date -> revision}` from `pending_dirty_days`) immediately **before** the Firestore write/push starts.
  * After push succeeds, clear only rows where `revision <= snapshotRevision`.
  * **Partial root clearing rule (`firestore_user_repository.dart:187-194`):** `buildRootDocumentMap` omits `profile` and `activeProgram` when `null`. Clear **only** the exact subset of the 4 `root_*` keys actually included in the pushed payload, guarded by `revision <= snapshotRevision`.
  * **`syncNow` / `pushLocalCacheForUser` clearing rule:** Replace unconditional `db.clearAllDirtyDays(userId: uid)` (`cloud_sync_providers.dart:192,271`) with revision-safe `clearDirtyEntitiesUpToSnapshot` and `clearDirtyDaysUpToSnapshot`.
  * **`day_workouts` push rule:** Include `workouts` in `syncDailyBucket` when `('day_workouts', dateStr)` is dirty so `day_workouts` dirty flags are never stuck unpushed.
* **Surviving failed pulls (`AUD-031`):** When `CloudSyncController._executeSyncNow()` cancels in-memory debounce timers and `hydrateLocalCache` throws, dirty flags stay durably in SQLite and retry automatically on the next `syncNow()` / reconnect.
* **Required Tests:** v11→v12 migration preserving existing rows + adding `revision` to `pending_dirty_days`; guest→account PK-collision merge; backup restore clearing tombstones + marking rows dirty under `uid`; edit-during-push keeping incremented `revision`; delete-beats-dirty; dual-source `day_note` protection; `ProfileDao.clearUserData` wipe; UUID-less negative custom food (`id: -5`) tombstone match and collision remap.

### W1.3 Per-Entity Serialized Write Queue & `syncAll` Guard (`AUD-032`)
* **File:** `lib/presentation/providers/cloud_sync_providers.dart`
* Replace the 19 concurrent `unawaited(_runWrite(...))` calls with `_enqueueEntityWrite(String uid, String entityKey, Future<void> Function() op)`:
  * Namespace map keys by `'$uid:$entityKey'` (so User B never blocks behind User A's 20s timeout).
  * Capture `final epoch = _sessionEpoch;` at enqueue time and re-check `if (!ref.mounted || epoch != _sessionEpoch || _authenticatedUid != uid) return;` **inside** the chained closure before executing `op()`.
  * Clear `_entityQueues.clear()` inside `resetState()` (`L114-121`).
  * Prune the entry in `.whenComplete` only if `identical(_entityQueues[namespacedKey], current)`.
* **Chain `syncAll()` behind `_activeSyncFuture`:** Do **not** drop `syncAll()` if `syncNow()` is already in flight (post-restore push must run):
  ```dart
  final prev = _activeSyncFuture;
  final next = (prev ?? Future<bool>.value(true)).then(
    (_) => _executePushAll(uid, epoch),
  );
  _activeSyncFuture = next;
  ```

### W1.4 Firestore Timeouts & Cursor Pagination (`AUD-029`)
* **File:** `lib/data/repositories/firestore_user_repository.dart`
* Reuse existing `static const int _batchLimit = 450;` (`L118`) and add `static const Duration _opTimeout = Duration(seconds: 20);`.
* Wrap every `.get()`, `.set()`, `.delete()`, and `batch.commit()` with `.timeout(_opTimeout)`.
* For reads (`hydrateLocalCache`): implement `_fetchCollectionPaged(col)` using `.limit(500)` + `.startAfterDocument(lastDoc)` loops until a page returns `< 500` docs.
* For deletes (`deleteAllUserData`): use a **dedicated `_deleteCollectionPaged(col)`** looping `col.limit(_batchLimit).get().timeout(_opTimeout)` (**no `startAfterDocument`** while deleting!), committing each 450-op batch immediately, and stopping when `snap.docs.length < _batchLimit` (prevents hitting the 500-op hard limit or skipping cursor pages).
* **Required Test:** Verify `_fetchCollectionPaged` retrieves `> 500` docs across 2+ pages without truncation, and `_deleteCollectionPaged` deletes `> 450` docs across multiple batches cleanly.

### W1.5 Custom Food `portionUnits` Sync (`AUD-030` Half 1 only)
* **Files:** `lib/data/utils/backup_codec_mappers.dart`, `lib/data/repositories/firestore_user_hydrator.dart`, `lib/data/repositories/firestore_user_repository.dart`
* Serialize custom food `portion_units` (bounded `<= 20` items: `{unitName, gramWeight, isDefault}`) inside `custom_foods/{docId}` on push.
* Restore `portion_units` during `_hydrateCustomFoods` (replacing previous custom food portion units inside the same transaction).
* **Anti-forgery (`AUD-001`):** Force `isVerified: false` and `tags_verified: 0` on custom food push (overriding `FoodItem`'s default `isVerified = true` at `food_models.dart:61`) AND keep them forced `false`/`0` during hydration.

### W1.6 Strict Single-Fleet `firestore.rules` Hardening (`AUD-001`, `AUD-002`, `AUD-003`, `AUD-005`, `AUD-006`, `AUD-030`)
* **Files:** `firestore.rules`, `firestore_rules_tests/firestore.rules.test.mjs`, `test/services/firestore_rules_contract_test.dart`, `lib/data/utils/backup_codec_mappers.dart`, `lib/data/utils/backup_codec.dart`, `lib/presentation/widgets/food/day_note_banner.dart`
* Add a comment in `firestore.rules` noting `400..15000` kcal and `20..350` kg mirror `PhysiologicalBounds` (extracted in Wave 2 `W2.1`).
* **Input length alignment (prevents permanent `permission-denied` retry loops):** Clamp/validate `uuid <= 200` (`backup_codec_mappers.dart:88`), `last_logged_date` (null or valid calendar date) and `created_at` (ISO-8601 `<= 64`) (`backup_codec_mappers.dart:377-382`), `RepeatItemRecord.foodName <= 200` (`day_note_banner.dart:373` / `recipe_models.dart:261-263`), `UserProfile.name <= 120` and `dietType <= 40` (`backup_codec.dart:509-564`).
* **`AUD-005` (`isValidDateDoc`):** Use a **calendar-aware regex** distinguishing 31-day months, 30-day months, Feb `01-28`, and leap-year Feb `29` (`((19|20)(0[48]|[2468][048]|[13579][26])|2000)-02-29`), rejecting `2026-02-31`, `2026-04-31`, and `1900-02-29`.
* **`AUD-001` & `AUD-030` (`isValidCustomFood`):** Add `'portionUnits'` to `hasOnly`. Restrict `isVerified` to `false`/`null` and `tags_verified` to `0`/`false`/`null` (matching W1.5 push forcing). Validate `is_single_ingredient` (`bool` or `0..1 int`), `uuid` string `<= 200`, and `(!('portionUnits' in d) || isValidList(d.portionUnits, 20))` (note CEL cannot loop over 20 nested map elements; `BackupCodec`/`FirestoreUserHydrator` sanitize elements strictly on read).
* **`AUD-002` (`isValidRepeatItem`):** Validate `is_active` (`bool` or `0..1 int`), `last_logged_date` (`null` or calendar-valid `isValidDateDoc`), and `created_at` (nullable timestamp or ISO-8601 string `<= 64`).
* **`AUD-003` (`isValidUserRoot`):**
  * Add `d.profile.keys().hasOnly([...])` with all 35 keys from `UserProfile.toMap()` (`lib/domain/models/user_profile.dart:433-478`) and `(!('allergies' in d.profile) || isValidList(d.profile.allergies, 20))`.
  * Add `d.activeProgram.keys().hasOnly([...])` with all 11 keys from `WeeklyMacroProgram.toJson()` (`lib/domain/models/macro_program.dart:224-236`).
  * **Nullable-safe validators:** Use `isValidOptionalNullableNumber` / `isValidOptionalNullableString` for all keys emitted as explicit `null` when unset (`dateOfBirth`, `customCalories`, `customProteinGrams`, `customCarbsGrams`, `customFatGrams`, `bodyFatRange`, `weightHistoryMax`, `neckCircumferenceCm`, `carbShareOverride`).
  * Explicitly note accepted residual risk for `d.settings` (`map && size() <= 200`) because Firestore Rules CEL has no loops over 200 dynamic map keys (including legacy `day_note:*`).
* **`AUD-006` (`isValidCheckIn`):** Require `checkInDate` (timestamp or ISO-8601 string matching regex `<= 64`, never empty/garbage), `previousCalories`/`recommendedCalories`/`expenditureKcal` (`400..15000`), and `weightTrendKg` (`20..350`, required number). Update `test/data/backup_codec_test.dart:94` (currently `-0.4`) and `firestore_rules_tests/firestore.rules.test.mjs:193-201` (`ci_1` omits `checkInDate`/`weightTrendKg`).
* **CEL 1,000-expression budget & migration note:** Benchmark full max-populated 35-key `profile` + 11-key `activeProgram` in the emulator rules test suite (and update `test/services/firestore_rules_contract_test.dart:45-53,200` to test non-null `profile`/`activeProgram` and `isVerified: false`). Note `pushRootState` uses `SetOptions(merge: true)` (`firestore_user_repository.dart:255`), so pre-existing dev docs with stale keys should be overwritten/cleaned before rolling out `v5.8.0`.

### W1.7 Auth, Crashlytics, SQLite Handle & Sync Hygiene
* **`AUD-010` (`lib/data/repositories/firebase_auth_repository.dart:47-55`):** Cache `Future<void>? _initFuture;` and clear only via `if (identical(_initFuture, current)) _initFuture = null;` in `catch`.
* **`AUD-011` (`lib/data/repositories/firebase_auth_repository.dart:171-188`):** **Do NOT clear SQLite user data inside `getCurrentUser()` on a synchronous cold-start/offline `null`.** Wait for `auth.authStateChanges().first` (bounded timeout) before treating `null` as signed out, and let `idTokenChanges()` (`L71-81`) drive real revocations. Deduplicate teardown between the stream listener and `checkCurrentUser()`.
* **`AUD-013` (`lib/data/services/crashlytics_telemetry.dart:90-128`):** Funnel both `logBreadcrumb` (`L90`) and `recordNonFatal` (`L105`) through **one serial async queue (`_serialQueue`)**. Pass per-error metadata via `recordError(..., information: [...])` instead of mutating global session `setCustomKey`, and wrap `_isActive` / `FirebaseCrashlytics.instance` inside the async `try/catch`.
* **`AUD-016` (`lib/data/local/dao/challenge_nutrient_evaluator.dart:307-333`, `lib/data/local/dao/challenges_dao.dart:211-233`):** Declare nullable `CommonPreparedStatement?` variables outside `try`, assign inside `try`, close both with `?.close()` inside `finally`.
* **`AUD-037` (`lib/data/repositories/firestore_user_hydrator.dart`):** Tally skipped malformed docs per entity type across a hydration pass; if total skipped > 0, emit one summarized `CrashlyticsTelemetry.recordNonFatal` (doc-type counts only, zero PII).
* **`AUD-052` (`lib/presentation/providers/auth_providers.dart:127-135,170-198,217-250,305-345,415-439`):** Introduce one serialized `Future<void> _authTransitionQueue` and monotonic `int _authEpoch` shared by `checkCurrentUser`, `signInWithGoogle` (add missing `_explicitTransitionInProgress = true` in `try/finally`), `signOut`, `deleteAccount`, and the `authStateChanges` listener. Await `_authTransitionQueue` before any DB/state mutation and re-check `epoch == _authEpoch` after every `await`.
* **`AUD-054` (`lib/data/repositories/firestore_user_repository.dart:136-168`):** Fix inside `_firestore` lazy getter (NOT `FirestoreUserRepository()` constructor at `L117-118`, which never throws). When `Firebase.apps.isNotEmpty` and `FirebaseFirestore.instance` fails, throw a typed exception instead of returning `null`, letting `CloudSyncController._handleSyncError` record via `CrashlyticsTelemetry.recordNonFatal` and set `CloudSyncStatus.error`. Keep `NoopUserCloudRepository` strictly for `Firebase.apps.isEmpty`.

---

## Wave 2 — Domain Guardrails, OCR, Integrations & Native Android Fixes (PR #3 · 14 items)

### W2.1 Domain Bounds & Kalman V5 Variance Cap (`AUD-044`, `AUD-038`)
* **New file:** `lib/domain/constants/physiological_bounds.dart` defining canonical constants (`minHeightCm = 80.0`, `maxHeightCm = 260.0`, `minWeightKg = 30.0`, `storageMinWeightKg = 20.0`, `maxWeightKg = 350.0`, `minCalories = 400.0`, `maxCalories = 15000.0`).
* **`AUD-044` (`lib/domain/validation/domain_validator.dart:72-86`):** Reject `!heightCm.isFinite || heightCm < PhysiologicalBounds.minHeightCm || heightCm > PhysiologicalBounds.maxHeightCm` in `validateTargetWeight` before calling `calculateBmi`.
* **`AUD-038` (`lib/domain/algorithms/expenditure_kalman_v5.dart:539-544`):** Clamp `_pEE` in `_regularizeCovariance()` to `[1.0, maxPeeVariance]` where `maxPeeVariance = math.max(360000.0, 4.0 * sigmaE0 * sigmaE0)` (respecting configurable `sigmaE0 = 450.0` for `isNotSureTrend` and any caller passing `sigmaE0 > 600.0`).

### W2.2 Nutrition Label OCR Parser (`AUD-046`, `AUD-047`)
* **Files:** `lib/domain/services/nutrition_label_ocr_parser.dart`, `lib/presentation/widgets/food/nutrition_label_ocr_sheet.dart:159-184`, `test/domain/wave5_audit_regression_test.dart:347-353`
* **`AUD-046`:** Restrict dual-column detection strictly to **header lines** (ignoring footnotes like `"values per serving may vary"` and ignoring `%` DV tokens). When both headers appear on the header line: `per100Idx < perServingIdx` → token 0 = per 100g; `perServingIdx < per100Idx` → token 1 = per 100g. Extract `(value, unit)` pairs per row so dual `kJ`/`kcal` energy rows (`500 kJ (120 kcal) 1758 kJ (420 kcal)`) pick the `kcal` value from the correct column without misapplying `/ 4.184`. Expose `isPerServing` in the UI preview.
* **`AUD-047`:**
  * Order serving-size extraction: parenthetical metric `(g|ml)` first → `fl oz` (`* 29.5735`) → `oz` (`* 28.3495`) → bare `g|ml` (so `1 oz (28g)` → `28g`, `1 cup (8 fl oz / 240 ml)` → `240ml`, `2 cookies (30g)` → `30g`).
  * Keep macro (`100.0`) / fiber (`100.0`) / sodium (`50000.0`) safety clamps documented explicitly; stop silently clamping calories at `1000.0` and instead set `bool hasSuspiciousValues` (`kcal > 950` or `protein + carbs + fat > 105`). Wire `hasSuspiciousValues` + `isPerServing` into `nutrition_label_ocr_sheet.dart:159-184` to warn before saving to SQLite.
  * Update `test/domain/wave5_audit_regression_test.dart:347-353` to assert `hasSuspiciousValues == true` instead of `caloriesPer100g <= 1000.0`.

### W2.3 Health Connect Atomic Upsert, Permissions & Units (`AUD-071`, `AUD-072`, `AUD-073`)
* **Files:** `lib/data/services/health_connect_sync_adapter.dart`, `lib/presentation/providers/health_sync_providers.dart`, `lib/presentation/screens/health_sync_settings_screen.dart:495-497`, `test/services/health_connect_sync_adapter_test.dart:6-97,539-567`
* **`AUD-072`:** Remove `requestAuthorization` from `writeNutritionSummary`. Check `hasPermissions` passively and return `false` silently if revoked. Change `setNutritionWriteBack(bool enabled)` (`health_sync_providers.dart:470-474`) to `Future<bool>`: request `WRITE_NUTRITION` *before* persisting `'hc_write_nutrition' = 'true'`, verify with `hasPermissions`, and keep `'false'` + surface feedback in `health_sync_settings_screen.dart:495-497` on denial/partial grant.
* **`AUD-071`:** Use `health ^14.0.0`'s native Dart `writeMeal` parameters (`health_meal_writes.dart:64` requires **`double? clientRecordVersion`**):
  * `clientRecordId: 'sique:nutrition:$dateStr'`
  * **Monotonic version:** Persist `hc_nutrition_ver:$dateStr` and pass `math.max(lastSentVersion + 1, DateTime.now().millisecondsSinceEpoch).toDouble()`.
  * **One-time legacy migration:** Run a one-time pre-upsert `delete()` for pre-v5.8.0 records lacking `clientRecordId` (gated by a persisted flag) so upgrade-day calories are never double-counted.
  * Thereafter zero blanket `delete()` beforehand. For `0 kcal`, call `deleteByClientRecordId(dataTypeKey: HealthDataType.NUTRITION, clientRecordId: 'sique:nutrition:$dateStr')` (**`dataTypeKey:`**, not `type:`).
  * Migrate single global `hc_last_written_nutrition` (`health_sync_providers.dart:383,401`) to per-date `hc_last_written_nutrition:$dateStr` across the last 7 dirty days.
  * Update `FakeHealth` and `test/services/health_connect_sync_adapter_test.dart:539-567`.
* **`AUD-073`:** Switch explicitly on `point.unit` in `fetchWeights`: `KILOGRAM`, `POUND` (`* 0.45359237`), `GRAM` (`/ 1000.0`), `OUNCE` (`* 0.0283495`); log and skip unknown units.

### W2.4 Local Notifications Serialization (`AUD-075`, `AUD-058`)
* **Files:** `lib/data/services/local_notification_service.dart`, `lib/presentation/providers/notification_providers.dart`
* **`AUD-075`:** Cache `Future<void>? _initFuture` inside `initialize()`. Wrap `reconcile()` in a coalescing single-flight runner (`_activeReconcile` + `_pendingReconcileSnapshot`).
* **`AUD-058`:** Debounce `reconcileNow()` calls in `notification_providers.dart` by `400ms`.

### W2.5 OpenFoodFacts 0-kcal Products & Safe Redirects (`AUD-078`)
* **Files:** `lib/data/services/open_food_facts_service.dart`, `test/regression/wave1b_security_lifecycle_test.dart:242`
* Accept 0-kcal products when `nutriments` explicitly contains `'energy-kcal_100g': 0` (accept `'energy-kcal': 0` fallback **only** when `protein`, `carbs`, and `fat` are also `0`).
* Manual redirect loop (max 2 hops): resolve relative targets via `final nextUri = currentUri.resolve(location);` then require status in `{301, 302, 303, 307, 308}`, `nextUri.scheme == 'https'`, `nextUri.userInfo.isEmpty`, `!nextUri.hasPort || nextUri.port == 443`, `nextUri.host.toLowerCase() == 'world.openfoodfacts.org'`, `nextUri.path.startsWith('/api/')`, and `nextUri.fragment.isEmpty`. Drain each 3xx `streamed.stream`, share one `Stopwatch` total deadline across all hops, and build a fresh `GET` request with only `User-Agent` and `Accept`.
* Build `User-Agent`: `'SiqueNutrition/${AppMetadata.version} (https://sique.app)'`. Update `test/regression/wave1b_security_lifecycle_test.dart:242`.

### W2.6 Android Native Leaks, Monotonic TTL & Main-Thread I/O (`AUD-060`, `AUD-061`, `AUD-062`, `AUD-063`)
* **`AUD-060` (`MainActivity.kt:151-231`):** Store `hapticsChannel`, `soundsChannel`, and `feedbackChannel` as nullable fields alongside `homeWidgetChannel`, and call `setMethodCallHandler(null)` on all 4 in `cleanUpFlutterEngine`.
* **`AUD-061` (`MainActivity.kt:67,124,138`):** Switch `pendingWidgetActionAtMs` to `SystemClock.elapsedRealtime()`.
* **`AUD-062` (`SiqueSoundEngine.kt:179-184`):** In `play()`, return `false` when `refCount <= 0` instead of lazy-creating an unreferenced `SoundPool`.
* **`AUD-063` (`SiqueWidgetStateStore.kt:105-111`):** Replace synchronous `.commit()` with `.apply()` in `clearAndRefresh`.

---

## Wave 3 — UI Contrast, 48dp Touch Targets, 2.0× Text Scaling & GPU Performance (PR #4 · 6 items)

### W3.1 Dark-Mode WCAG AA Contrast Defects (`AUD-083`)
* **`lib/presentation/screens/onboarding/steps/onboarding_step_scaffold.dart:292`:** Select `Colors.white` vs `Colors.black` by computing the **actual WCAG contrast ratio** against `fill` (do NOT use `estimateBrightnessForColor` or `sc.buttonText`, because `estimateBrightnessForColor(#FF375F)` returns `Brightness.dark` → `Colors.white` at `3.52:1`, whereas `Colors.black` on `#FF375F` is **`5.96:1`**). Also fixes `step_profile_basics.dart:81,96` and `step_lifestyle_nutrition.dart:579`.
* **`lib/presentation/screens/onboarding/steps/step_lifestyle_nutrition.dart:158`:** Replace `Colors.white` 15sp label on dark `sc.accent` (`#FF375F`, `3.52:1`) with `sc.buttonBackground` + `sc.buttonText` (verified `>= 15:1` in both themes).

### W3.2 48dp Touch Targets & 360dp / 2.0× Text Scaling (`AUD-091`, `AUD-092`)
* **`lib/presentation/widgets/food/day_note_banner.dart:45,83,231-233` & `lib/presentation/widgets/food/quick_add_macros_sheet.dart:269`:** Use `SiqueBouncy` → `ConstrainedBox(minWidth: 48, minHeight: 48)` → `Center(widthFactor: 1.0, heightFactor: 1.0)` → visual pill (keeps pill sleek while expanding hit area to `48dp`). Ensure the `quick_add_macros_sheet.dart` header `Row` wraps/flexes cleanly at `360dp` + `2.0x`.
* **`lib/presentation/screens/onboarding/steps/step_lifestyle_nutrition.dart:96-119,183-233,449-468`:**
  * `L96-119`: Wrap `'Training days / week'` + `'N days'` header row in `Wrap`/`Expanded` (prevents `RenderFlex overflow` at `360dp` + `2.0x`).
  * `L183-233`: Switch the 7-day selector from 7 `Expanded` chips (`39.4dp` wide on `360dp`) to a `Wrap` (or horizontal scroll) of `>= 48×48dp` chips.
  * `L449-468` (`Step09DietStaples`): Replace `GridView.count(childAspectRatio: 2.8)` with a 2×2 `Column`/`Row` on wide/normal scale and **collapse to 1 column when `textScaler.scale(1.0) > 1.3` or tile width `< 180dp`** (avoids `60.4dp` mid-word wrapping of `Eggetarian` on `360dp`).
* Add widget tests pumping `DayNoteBanner`, `QuickAddMacrosSheet`, `Step08ActivityTraining`, and `Step09DietStaples` at **`Size(360, 800)` + `TextScaler.linear(2.0)`** asserting zero overflow exceptions and `>= 48×48dp` interactive hit bounds.

### W3.3 Shader Performance & Seam Fix (`AUD-066`, `AUD-067`)
* **File:** `shaders/sique_kinetic_pulse.frag:29-38,54,56,61-82`
* Keep `centerGlow` (`L56`) as a single 3-octave `fb()` call (or reuse the hoisted value) and hoist the ring loop `fb()` out of the 6-iteration loop (reducing 35 octaves / 140 hashes per pixel to 3–6 octaves).
* Use the exact continuous `vec2` input: `fb(vec2(cos(a), sin(a)) * 1.5 + vec2(r * 16.0 - uTime * 0.8, 0.0))` (matching `sique_metabolic_core.frag:63-64`) to remove the `±π` seam with no X-axis mirroring.
* Keep the `#000000` OLED dark backdrop to match `WelcomeScreen`.

### W3.4 Remove Animated `Opacity` `saveLayer` Passes (`AUD-096`)
* **`lib/presentation/widgets/onboarding/welcome_metabolic_hero.dart:350,379`** *(corrected from `375`)*: Hoist `Interval` `CurvedAnimation(parent: reveal, curve: ...)` objects so `FadeTransition` runs without per-frame `Opacity` wrappers.
* **`lib/presentation/screens/dashboard_screen.dart:187`:** Drive collapse fade from a real `Animation<double>` (replacing `ValueListenableBuilder<double>` + `Opacity`).
* **`lib/presentation/screens/notifications_screen.dart:56,81,159`:** These are static boolean ternaries (no ticker/animation); keep as-is or switch to explicit disabled color tokens rather than pointless `FadeTransition(AlwaysStoppedAnimation)`.

---

## Wave 4 — Storage Optimization & Domain Model Boundary Cleanup (PR #5 · 4 items)

### W4.1 `BackupCrypto.isEncryptedEnvelope` Bounded Prefix Check (`AUD-009`)
* **File:** `lib/data/utils/backup_crypto.dart:40-59`
* Before running `jsonDecode`, check `input.length >= 32` and inspect only the leading `512` characters (trimmed) for `"sique_encrypted_backup"`.

### W4.2 Type-Safe `deleteWorkoutSession` (`AUD-018`)
* **Files:** `lib/data/local/app_database.dart:285`, `lib/data/local/dao/workout_dao.dart:209`
* Change `deleteWorkoutSession(dynamic id)` to `deleteWorkoutSession(String id)` and update call sites/tests.

### W4.3 Offload Master Catalog Upgrade Sync (`AUD-019`)
* **Files:** `lib/data/local/app_database.dart:345-351,416-423`, `lib/data/local/app_database_schema_bootstrap.dart:133-209`, `lib/data/local/app_database_catalog_sync.dart:59-275`
* Replace the 16 correlated subqueries per row in `_syncBundledMasterCatalogFromFileImpl` with batched `UPDATE ... FROM` / temp-table join.
* **Isolate sequence (zero handle contention, crash-safe cleanup):**
  1. Extract `_initializeFtsAndTriggers(CommonDatabase db)` out of the `AppDatabase` extension into a static/top-level helper accepting `CommonDatabase`.
  2. In `AppDatabase.open()`, check `bundled_catalog_version` on a short-lived handle and **close it** before running `Isolate.run`.
  3. Load `assets/database/foods_master.db` bytes to `tempPath` via `rootBundle.load` on the **main isolate**.
  4. Inside `Isolate.run` (wrapped in main-isolate `try/finally` that deletes `tempPath` plus `-wal`/`-shm`/`-journal` sidecars even if the worker crashes): open the user DB with `PRAGMA busy_timeout = 5000;`, run `DatabaseMigrations.initializeAndMigrate` + `initializeFtsAndTriggers(db)` **first**, run `_syncBundledMasterCatalogFromFileImpl`, and close the worker DB in `finally`.
  5. Open the main-isolate `AppDatabase` handle after `Isolate.run` returns (keeping synchronous path for `:memory:` tests).
* **Required Test:** Verify on-disk catalog upgrade from an older schema runs inside `Isolate.run`, succeeds without `SqliteException`, preserves custom foods (`id < 0`), and leaves no temp file or DB lock.

### W4.4 Domain Model Boundary Cleanup — Part A (`AUD-101`)
* Clean the 5 model files in `lib/domain/models/`:
  * `body_measurement_entry.dart`, `lifestyle_models.dart`, `weekly_challenge_model.dart`: change `fromRow(Row row)` to `fromRow(Map<String, Object?> row)` (dropping `package:sqlite3/common.dart`).
  * `notification_preferences.dart`: `NotificationPreferences` stores zero `TimeOfDay` fields — replace `package:flutter/material.dart` with `package:flutter/foundation.dart` (for `@immutable`) and move `minutesToTimeOfDay` / `timeOfDayToMinutes` (`L284-290`) to `lib/presentation/`, updating its sole caller **`lib/presentation/screens/notifications_screen.dart:26,37,40`**.
  * `all_data_snapshot.dart`: move `DailyBiometricsEntry` DTO from `lib/data/local/dao/biometrics_dao.dart` into `lib/domain/models/daily_biometrics_entry.dart` (re-exporting from `biometrics_dao.dart` if needed).
* Shrink `test/architecture/repo_invariants_test.dart`'s domain firewall allowlist from 11 files down to the 6 deferred SQL-coupled `algorithms/` files.

---

## Rollback, Verification Matrix & `v5.8.0+66` Release Checklist

Every wave PR must pass before merge:
```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --coverage --exclude-tags golden_macos
# When firestore.rules changes (Wave 1):
npx -y firebase-tools@16.0.1 emulators:exec --only firestore --project demo-sique-test "npm --prefix firestore_rules_tests test"
# Wave 0+ CI automatically runs debug + R8 arm64 release smoke builds
```

### Final `v5.8.0+66` Release Gate
1. Bump `pubspec.yaml` to `5.8.0+66` and `lib/domain/constants/app_metadata.dart` to `'v5.8.0'`.
2. Deploy updated `firestore.rules` before publishing the `v5.8.0` tag (per single-fleet decision).
3. Run live Android emulator QA pass: cold launch portal, dark + light themes, `360dp` + `2.0x` text scale on onboarding/food log/day note banner, barcode 0-kcal lookup, notification toggle, and widget render check.
4. Tag `v5.8.0` and verify `Release Pipeline` passes tag/metadata check, rules tests, and signed split-ABI release build.

---

## Review Changelog

* **Round 1 (3 Goldfish Auditors):** Resolved 3 Blockers & 6 Majors (`ProfileDao.clearUserData`/`clearAllData`, monotonic `revision`, `customFoodDocId`, `day_note:*` in `_hydrateRootData`, `syncAll` chaining, nullable Firestore validators, `health ^14.0.0` `double` monotonic `clientRecordVersion`, `Isolate.run` migration order, ProGuard `Signature` attributes, and exact line numbers).
* **Round 2 (4 Adversarial Red-Team Subagents):** Resolved 34 concrete breakage scenarios including:
  * **Critical:** `pending_dirty_days` `revision` column; `restoreBackupIntoDatabase` clearing tombstones under explicit `uid`; `_enqueueEntityWrite` `(uid, epoch)` guard + namespacing + `resetState()` clear; `AUD-011` offline cold-start wipe prevention; `AUD-052` unified `_authTransitionQueue` + `_authEpoch` (`signInWithGoogle` `_explicitTransitionInProgress`); `W0.6` Manifest leading-dot normalization + `>= 4` assertion; `W2.3` `deleteByClientRecordId(dataTypeKey:)`, legacy v5.7.0 `delete()` migration, `Future<bool> setNutritionWriteBack`, per-date signature keys; `W4.3` extracting `initializeFtsAndTriggers(CommonDatabase)` + closing handle before `Isolate.run` + main-isolate `finally` cleanup.
  * **High/Medium:** `AUD-054` lazy `_firestore` getter; `AUD-013` serial queue + `information:`; `AUD-005` leap-year date regex; `AUD-003`/`AUD-006` `allergies` cap, ISO-8601 regex, CEL 1,000-expression benchmark, `BackupCodec` length clamps; `AUD-001` forcing `isVerified: false`; `W2.5` hardened redirect loop; `W2.2` OCR header-line scoping, `kJ`/`kcal` pairing, serving regex order, UI wiring, regression test update; `W3.2` `360dp` + `2.0x` collapse/wrap rules; `W3.1` WCAG contrast comparison for `#FF375F`; `W2.1` dynamic `maxPeeVariance`; `W4.4` `notifications_screen.dart` caller; `W0.2` strict YAML + `app_metadata.dart` check; `W0.3` `sys.exit(1)` on missing `lcov.info`.
