# Eclipse Wedge Spatial Portal Cold-Launch Animation

*   **Author:** h4rysh
*   **Status:** Draft
*   **Date:** 2026-12-31

--------------------------------------------------------------------------------

## Overview

Sique currently transitions from Android's static splash screen to the app using Android's default fade-out, with no brand motion tied to the **Eclipse Wedge** symbol (a solid circular disc carved with an asymmetric top-right circular cutout holding a floating **Crimson core** dot). This design defines a silent, wordmark-free `400ms` cold-launch animation (`SiqueLaunchPortalHost`) paired with native Android handoff fixes. On clean launcher icon cold starts, Frame 1 matches Android's static splash screen and executes a three-beat reveal: inward anticipation squeeze, diagonal specular gleam with Crimson core micro-pulse, and a **stroked-annulus radial portal expansion** (an oversized circular stroke drawn over the veil whose inner radius expands past the viewport corners, leaving the center transparent to uncover the live landing screen without `ClipPath`, `saveLayer`, or `toImage()` readbacks).

This design requires no SQLite schema changes (schema `currentVersion = 11` unchanged) and no `firestore.rules` changes.

## The Problem

Two concrete problems affect Sique's cold launch today:

1.  **No cohesive brand handoff without adding utility friction:** Android 12+ fades out the static `Eclipse Wedge` splash view automatically with no motion continuity. Building a naive Flutter splash overlay introduces four defects:
    *   Daily cold-launch friction if the animation exceeds ~400–450ms on top of `Firebase.initializeApp()` and `AppDatabase.open()`.
    *   Double-logo ghosting when Android's default exit fade overlaps Flutter's first rendered frames.
    *   Frame-1 icon size and position jumps caused by Android 12+'s `288dp × 288dp` splash icon container (with its inner `192dp` masked / `160dp` safe-zone circle) and late `SystemUiMode.edgeToEdge` activation in Dart.
    *   Deep-link race conditions because widget, notification, and Health Connect actions are currently read after Frame 1, and onboarding completion is checked inside `OnboardingCoordinator` rather than before `runApp()`.
2.  **Cold-start theme and system-bar mismatch:** Android's native splash always follows OS DayNight (`#ECEEF2` light / `#09090B` dark), whereas Sique's `themeModeProvider` lives in SQLite and can force the opposite polarity. In addition, `lib/main.dart:187-196` hardcodes `Brightness.light` system bar icons before `runApp()`, and `MaterialApp.builder` (`lib/main.dart:442-450`) overrides them immediately using `Theme.of(context).brightness`. During an OS Light + in-app Dark override cold start, both layers produce white-on-light invisible icons on Frame 1 while the veil is still `#ECEEF2`.
3.  **Frame-1 UI-thread contention:** Today, `_SiqueAppState.initState()` unconditionally fires `SiqueLottie.preloadAll()` (4 JSON parses) and `notificationServiceProvider.initialize()` (which synchronously deserializes the IANA timezone database via `tz_data.initializeTimeZones()`), while `ScaffoldWithNavBar.initState()` triggers speculative `defaultFoodBrowseProvider` SQLite warmup on Frame 1.

## Goals

*   Run a silent, wordmark-free **`400ms`** Spatial Portal animation on clean cold launcher icon starts (`0–100ms` inward squeeze `1.0 -> 0.86`, `100–200ms` diagonal gleam + Crimson core micro-pulse, `200–400ms` stroked-annulus radial expansion from the Crimson core).
*   Unlock touch input at **`~250ms`** (flipping `AbsorbPointer` to `IgnorePointer` once the portal clears the central interactive viewport; taps during `0–250ms` are intentionally discarded, not queued). Early taps at `250–400ms` pass through directly to the underlying screen while the portal finishes uninterrupted.
*   Match Android 12+'s Frame-1 geometry by rendering the exact `108×108` `Eclipse Wedge` vector inside a centered `288dp × 288dp` box (ignoring `SafeArea` insets, scaling the crescent to `144dp` diameter and Crimson core to `40dp`), using OS DayNight hex tokens (`#ECEEF2`/`#111113`/`#C4163C` light; `#09090B`/`#F5F5F7`/`#FF375F` dark), with zero double-logo overlap on API 31+.
*   Match initial `SystemUiOverlayStyle` icon brightness to OS `platformBrightness` both pre-`runApp()` and throughout the `0–250ms` portal window, switching to `themeModeProvider`'s brightness only as the portal opens past the status/navigation bars.
*   Guarantee an instant (`Duration.zero`, zero portal widget inserted into the tree) bypass by reading launch-context flags and SQLite onboarding completion **synchronously before `runApp()`** on: warm resumes, configuration changes, all 5 Home-Screen Widget deep links (`open_dashboard`, `search_food`, `scan_barcode`, `quick_add`, `log_weight`), local notification cold taps, Health Connect intents, process-death restores (`savedInstanceState != null`), first-launch `WelcomeScreen`, `DatabaseErrorFallbackApp` (the error screen shown when SQLite fails to open, including its `onRetry`), Reduced Motion (`MediaQuery.disableAnimationsOf`), and default widget tests (`SiqueApp(showLaunchPortal: false)`).
*   Defer `SiqueLottie.preloadAll()`, `notificationServiceProvider.initialize()`, and speculative `defaultFoodBrowseProvider` warmup until portal completion on portal launches, running them immediately via a single shared `onPortalCompleteOrBypass` hook on all bypass paths (guaranteed **exactly once** per launch, including watchdog recovery).
*   Achieve steady frame pacing in `--profile` mode (`p95` raster time `< 16.6ms` at 60Hz / `< 8.3ms` at 120Hz on mid-range Android hardware) with zero `ClipPath`/`saveLayer`/`toImage()` readbacks, a hard `800ms` fail-safe `Timer` watchdog (protecting against paused/stalled tickers, not main-isolate deadlocks) that logs `CrashlyticsTelemetry.recordNonFatal(..., reason: 'launch_portal_timeout')` when `!kDebugMode && Firebase.apps.isNotEmpty`, and zero regressions across `flutter test --exclude-tags golden_macos` plus new portal unit/widget tests.

## Non-Goals

*   Audio or haptic launch stings (the cold launch stays silent in all modes).
*   Displaying a `sique` wordmark during the launch sequence.
*   SQLite schema migrations or `firestore.rules` updates.
*   Adding a separate Android `SplashActivity`.
*   Running the animation on warm resumes, deep links, or first-launch `WelcomeScreen`.

## Open Questions

*   **Question 1 (API 26–30 launch icon continuity):** `minSdk` is `26`, and pre-Android 12 `launch_background.xml` renders a flat color with no icon. The Technical Plan should decide whether to add a centered static vector layer for API 26–30 or fade the Flutter mark in over the first `60ms` on API < 31.
*   **Question 2 (API 31+ OS night-mode sync):** The Technical Plan should decide whether `ThemeModeNotifier.setThemeMode()` should also call `UiModeManager.setApplicationNightMode()` on API 31+ so future native splashes match the user's in-app theme override, or rely strictly on the OS-palette veil opening into the in-app theme. Note: `setApplicationNightMode()` persists an app-level override in Android OS settings, so adopting it requires explicitly clearing to `MODE_NIGHT_AUTO` when the user switches back to `ThemeMode.system` or resets/deletes account data.

## Critical User Journeys (CUJs)

### CUJ 1: Returning User Cold Launcher Start

*   **Given**: An onboarded user with no database-open error launches Sique from the Android home-screen icon with the app process not in memory, `savedInstanceState == null` (not a process-death restore), no deep-link/notification/Health Connect extras, normal animations enabled, and OS theme matching in-app theme.
*   **When**: Android displays the static `Eclipse Wedge` splash and Flutter paints Frame 1.
*   **Then**: Android removes its native splash immediately via `setOnExitAnimationListener` with zero ghost overlap; Flutter plays the `400ms` Spatial Portal sequence (squeeze, gleam + core pulse, radial Crimson-core stroked-annulus expansion) over `FoodLogScreen`; taps during `0–250ms` are discarded, touch input unlocks at `~250ms` (allowing taps through to `FoodLogScreen` while the portal finishes); the overlay unmounts cleanly at `400ms`; deferred warmup (`SiqueLottie.preloadAll()`, notifications/timezone init, `defaultFoodBrowseProvider`) runs exactly once after completion.

### CUJ 2: OS vs. In-App Theme Override Cold Start

*   **Given**: OS DayNight is Light (`#ECEEF2`) while the user's persisted `themeModeProvider` in SQLite is Dark (`#09090B`), or vice versa.
*   **When**: The user cold-launches Sique from the launcher icon.
*   **Then**: Flutter paints Portal Frame 1 using OS `platformBrightness`, matching OS system bar icon brightness, and exact native hex tokens (zero full-screen flash or white-on-light system bar icons). As the Crimson core opens the radial portal past the bars, system bar icon brightness switches to `themeModeProvider`'s brightness and the user's chosen in-app theme is revealed underneath.

### CUJ 3: Cold Launch from Home-Screen Widget or Notification Shortcut

*   **Given**: The app process is terminated and the user taps any of the 5 Home-Screen Widget actions (`open_dashboard`, `search_food`, `scan_barcode`, `quick_add`, `log_weight`), a local notification, or a Health Connect permission intent.
*   **When**: `MainActivity.onCreate()` and `main()` initialize.
*   **Then**: A non-destructive pre-`runApp()` launch-context check detects the deep link and passes `showLaunchPortal: false` to `SiqueApp`. Zero portal overlay is inserted into the tree, the underlying action remains unconsumed for routing, and the target sheet or screen opens immediately.

### CUJ 4: First-Install Launch (`WelcomeScreen`)

*   **Given**: A fresh install where `AppDatabase` indicates onboarding is not yet complete (checked synchronously before `runApp()`).
*   **When**: Sique cold-launches.
*   **Then**: `main()` passes `showLaunchPortal: false` so zero portal overlay mounts (`Duration.zero`). `WelcomeMetabolicHero` (the onboarding hero shader and headline animation) plays its 900ms reveal unblocked.

### CUJ 5: Reduced Motion & TalkBack Accessibility

*   **Given**: A returning user launches Sique with Android Reduced Motion (`MediaQuery.disableAnimationsOf(context) == true`), or with TalkBack enabled during a normal portal launch.
*   **When**: Sique cold-launches.
*   **Then**: Under Reduced Motion, the portal bypasses instantaneously (`Duration.zero`, zero overlay mounted) and TalkBack focus lands directly on the active screen. During a normal portal launch with TalkBack enabled, the transient overlay uses `ExcludeSemantics` and phased `BlockSemantics` (released at `~250ms`) so decorative splash chrome is never announced.

### CUJ 6: Watchdog Recovery on Ticker Stall

*   **Given**: A cold-launch portal has mounted, and a paused or stalled animation ticker (not a deadlocked main isolate) prevents `AnimationStatus.completed` from firing within `400ms`.
*   **When**: The hard `800ms` fail-safe `Timer` fires.
*   **Then**: `SiqueLaunchPortalHost` forcibly unmounts the overlay, restores pointer input, invokes the single-shot deferred warmup callback, and records a non-fatal event via the existing `CrashlyticsTelemetry.recordNonFatal(..., reason: 'launch_portal_timeout')` helper when `!kDebugMode && Firebase.apps.isNotEmpty`.

## Technical Plan (Architecture)

The architecture splits responsibilities cleanly across four layers with zero changes to SQLite schema (`currentVersion = 11`) or `firestore.rules`.

```text
Android OS (WindowManager)
  └─ Static Splash (values-v31 / values-night-v31, 288dp centered Eclipse Wedge)
       │
       ▼
MainActivity.onCreate()
  ├─ enableEdgeToEdge() (prevents 12–24dp API 31–34 inset jump)
  ├─ API 31+: splashScreen.setOnExitAnimationListener { it.remove() }
  └─ Non-destructive peek channel: "getLaunchPortalContext"
       returns { hasPendingWidgetAction, isNonLauncherIntent, isRestoredState }
       │
       ▼
Dart main() — Future.wait([initializeFirebase(), _openDatabase(), peekLaunchContext(), peekNotificationLaunch()])
  ├─ Read db.getSetting('onboarding_completed') synchronously
  ├─ Compute showLaunchPortal = isOnboarded && !isRestoredState
  │                             && !hasPendingWidgetAction && !isNonLauncherIntent
  │                             && !hasNotificationLaunch
  ├─ Set initial SystemUiOverlayStyle from PlatformDispatcher.platformBrightness
  └─ runApp(ProviderScope(..., child: SiqueApp(showLaunchPortal: showLaunchPortal)))
       │
       ▼
SiqueApp (MaterialApp.builder — permanent Stack)
  ├─ Child 0: App content (volatile-storage banner Column + Navigator / OnboardingCoordinator)
  └─ Child 1 (only if _showPortal == true): SiqueLaunchPortalHost
       ├─ Uses OS platformBrightness + exact native hex tokens (#ECEEF2/#111113/#C4163C or #09090B/#F5F5F7/#FF375F)
       ├─ Phase 0ms–100ms:   Inward anticipation squeeze (1.0 -> 0.86)
       ├─ Phase 100ms–200ms: Diagonal specular gleam + Crimson core micro-pulse (1.0 -> 1.18 -> 1.0)
       ├─ Phase 200ms–400ms: Stroked-annulus radial expansion from Crimson core past viewport corners
       ├─ Hit-test handoff:  AbsorbPointer/BlockSemantics during 0–250ms, IgnorePointer after 250ms
       ├─ Watchdog:          800ms Timer forces unmount + CrashlyticsTelemetry.recordNonFatal('launch_portal_timeout')
       └─ On complete/bypass/watchdog: calls onPortalCompleteOrBypass() exactly once
            ├─ SiqueLottie.preloadAll()
            ├─ notificationServiceProvider.initialize() (tz_data init)
            └─ Enables speculative defaultFoodBrowseProvider warmup in ScaffoldWithNavBar
```

### 1. Native Android Handoff (`MainActivity.kt` & Launch Resources)

*   **Edge-to-edge before Flutter boots:** Call `WindowCompat.setDecorFitsSystemWindows(window, false)` / `enableEdgeToEdge()` inside `MainActivity.onCreate()` so Android 12–14 centers the OS splash view in the exact same full-window bounds Flutter uses.
*   **Remove default OS exit fade (API 31+):** Register `splashScreen.setOnExitAnimationListener { splashScreenView -> splashScreenView.remove() }` guarded by `Build.VERSION.SDK_INT >= Build.VERSION_CODES.S`. This eliminates double-logo ghosting when Flutter Frame 1 paints. No `androidx.core:core-splashscreen` dependency is added.
*   **Non-destructive launch-context peek:** Add `getLaunchPortalContext` on the existing `com.h4rysh.sique/home_widget` `MethodChannel`. It returns:
    *   `hasPendingWidgetAction`: true if `pendingWidgetAction != null` and within `PENDING_ACTION_TTL_MS` (does **not** clear `pendingWidgetAction`, preserving all 5 widget routes for `_HomeWidgetSyncListener`).
    *   `isNonLauncherIntent`: true if `intent?.action != Intent.ACTION_MAIN` or `!intent.hasCategory(Intent.CATEGORY_LAUNCHER)` (covers Health Connect permission rationale and usage intents).
    *   `isRestoredState`: true if `savedInstanceState != null` (process-death recreation).
*   **Open Question 1 resolution (API 26–30 continuity):** Keep `drawable/launch_background.xml` flat on API 26–30 and fade the Eclipse Wedge mark in over `0–60ms` when Android API `< 31` (`isPreApi31` returned from `getLaunchPortalContext`). This avoids duplicating static launcher bitmaps for pre-Android 12 devices while preventing a hard pop-in.
*   **Open Question 2 resolution (API 31+ OS night-mode sync):** Do **not** call `UiModeManager.setApplicationNightMode()` in this release. Relying strictly on the OS-palette veil opening via the Crimson portal into the user's in-app theme avoids persisting an out-of-band OS override that can drift from SQLite on `ThemeMode.system` switches or account resets.

### 2. Pre-`runApp()` Bootstrap Gate (`lib/main.dart`)

*   Add a lightweight `peekNotificationLaunch()` check alongside `peekLaunchContext()` inside `main()`'s existing `Future.wait` so cold notification taps bypass the portal without running `tz_data.initializeTimeZones()`.
*   Read `db.getSetting('onboarding_completed') == 'true'` synchronously after `_openDatabase()` finishes inside `main()`.
*   Derive initial `SystemChrome.setSystemUIOverlayStyle` icon brightness from `WidgetsBinding.instance.platformDispatcher.platformBrightness` instead of hardcoding `Brightness.light`.
*   Pass `showLaunchPortal: bool` into `SiqueApp` (defaulting to **`false`** so all existing widget tests and goldens remain untouched without `TestWidgetsFlutterBinding` string-sniffing). `DatabaseErrorFallbackApp` and its `onRetry` callback always pass `showLaunchPortal: false`.

### 3. `SiqueLaunchPortalHost` Widget & Stroked-Annulus Painter

*   **Tree placement:** Rendered inside `MaterialApp.builder` as a permanent `Stack(fit: StackFit.expand)` wrapping *outside* the volatile-storage banner `Column`. The `Stack` stays mounted when `_showPortal` flips to `false` so the `Navigator` subtree never remounts or loses state.
*   **Reduced motion:** On the first build, if `MediaQuery.disableAnimationsOf(context)` is `true`, set `_showPortal = false`, invoke `onPortalCompleteOrBypass()` immediately, and insert zero overlay widgets (`Duration.zero`).
*   **Shared geometry (zero per-frame `Path.combine`):** Extract the analytical two-arc `Eclipse Wedge` crescent path (`108×108` viewport: disc `(54,54,r=27)` minus cutout `(67,41,r=14.5)`, Crimson core `(67,41,r=7.5)`) into a pure helper cached once per size. Render Frame 1 inside a centered `288dp × 288dp` box (ignoring `SafeArea`), using explicit native splash hex tokens (`#ECEEF2`/`#111113`/`#C4163C` light; `#09090B`/`#F5F5F7`/`#FF375F` dark) selected from `MediaQuery.platformBrightnessOf(context)`.
*   **Three-beat timeline (`400ms`, single `AnimationController`):**
    *   `0.00–0.25` (`0–100ms`): Inward anticipation squeeze (`scale: 1.0 -> 0.86`, `AppMotion.easeInOut`).
    *   `0.25–0.50` (`100–200ms`): Diagonal specular gleam sweep across the crescent + Crimson core micro-pulse (`1.0 -> 1.18 -> 1.0`).
    *   `0.50–1.00` (`200–400ms`): Stroked-annulus radial expansion centered on the Crimson core (`center = (67, 41)` mapped to viewport). A single `canvas.drawCircle` stroke expands its inner radius from `0` to `maxRadius + 4.0` (`thickness = maxRadius + 4.0 - r`), uncovering the live landing screen beneath with zero `ClipPath`, zero `saveLayer`, and zero `toImage()` GPU readback. The Crimson core fades out over the first third of the expansion.
*   **Hit-test, semantics & system bars:**
    *   `0–250ms` (`t < 0.625`): `AbsorbPointer(absorbing: true)` + `BlockSemantics(blocking: true)` + `AnnotatedRegion<SystemUiOverlayStyle>` matching OS `platformBrightness`. Taps during this window are discarded, not queued.
    *   `250–400ms` (`t >= 0.625`): `IgnorePointer` + `BlockSemantics(blocking: false)`, releasing `AnnotatedRegion` so system bar icons adopt `themeModeProvider`'s brightness and early taps hit the underlying UI directly while the portal finishes uninterrupted.
    *   Always wrapped in `ExcludeSemantics` so TalkBack never announces transient splash chrome.
*   **No live-scaffold scale:** Omit scaling the underlying `ScaffoldWithNavBar` so its floating dock `BackdropFilter(sigma: 20)` is never re-rasterized across 24–48 frames during cold start.

### 4. Deferred Warmup & Fail-Safe Watchdog

*   In `_SiqueAppState`, hold a one-shot boolean `_warmupStarted`. Define `onPortalCompleteOrBypass()`:
    *   If `showLaunchPortal == false`, call it immediately inside `initState()`.
    *   If `showLaunchPortal == true`, invoke it from `SiqueLaunchPortalHost`'s completion or watchdog callback.
    *   Inside `onPortalCompleteOrBypass()`: trigger `SiqueLottie.preloadAll()`, `ref.read(notificationServiceProvider).initialize()`, and flip `launchPortalActiveProvider` to `false` (unblocking speculative `defaultFoodBrowseProvider` warmup in `ScaffoldWithNavBar`).
*   **Watchdog:** Start a single `Timer(Duration(milliseconds: 800))` when the portal begins (cancelled on normal completion or `dispose()`). If it fires first, unmount the overlay, run `onPortalCompleteOrBypass()`, and call `CrashlyticsTelemetry.recordNonFatal(..., reason: 'launch_portal_timeout')` (active when `!kDebugMode && Firebase.apps.isNotEmpty`).
*   **Telemetry:** Emit one low-cardinality breadcrumb via `CrashlyticsTelemetry.logBreadcrumb('launch_portal:<outcome>')` where `<outcome>` is `completed`, `timeout`, `reduced_motion`, `bypass_widget`, `bypass_notif`, `bypass_intent`, `bypass_restore`, or `bypass_onboarding`.

## Alternatives Considered

### Alternative A: Pure Native `androidx.core:core-splashscreen` Exit (~350ms)

*   **Pros**: Lowest code complexity; animates Android's live `splashScreenView` and `iconView` directly in Kotlin across API 26–37 with zero Dart pixel-matching math, zero MethodChannel handshake, and zero impact on Flutter tests.
*   **Cons**: Cannot render the diagonal specular gleam sweep or the multi-beat Crimson-core stroked-annulus iris reveal without complex `AnimatedVectorDrawable` authoring.
*   **Reason for Rejection**: Rejected by author: the diagonal specular gleam and Crimson-core iris portal are core to the requested visual feel.

### Alternative B: Hybrid Native AVD + Short Flutter Iris Exit

*   **Pros**: Animates the mark natively during cold boot with zero added dwell before running a brief Flutter exit transition.
*   **Cons**: Requires maintaining identical `Eclipse Wedge` animations in two separate systems (Android `AnimatedVectorDrawable` XML for API 31+ and Flutter `CustomPainter`), with a static fallback on API 26–30 and higher cross-platform sync risk.
*   **Reason for Rejection**: Rejected by author: higher dual-platform maintenance complexity compared to a single Flutter `400ms` sequence paired with native exit removal.

### Alternative C: Simple Slide-Fade Choreographies (`Eclipse Lock-In`, `Core Bloom`, `Counterweight Convergence`)

*   **Pros**: Minimal custom painting code and short implementation time.
*   **Cons**: Indistinguishable from generic splash fades; does not use the `Eclipse Wedge` negative-space geometry or Crimson core as a spatial portal.
*   **Reason for Rejection**: Rejected by author: too basic for the intended brand launch feel.

### Alternative D: Longer `550ms` or `750ms` Portal Duration

*   **Pros**: Gives each choreography beat more visual dwell time closer to entertainment apps.
*   **Cons**: Adds unnecessary daily cold-start latency for a high-frequency food-logging utility opened 3–6 times per day.
*   **Reason for Rejection**: Rejected by author: `400ms` total cadence minimizes daily utility friction while preserving the three-beat reveal.

### Alternative E: `200ms` Reduced-Motion Opacity Crossfade

*   **Pros**: Softens the visual cut under Reduced Motion without zoom or clipping movement.
*   **Cons**: Conflicts with Sique's existing `AppMotion.instant` (`Duration.zero`) contract used across `SiqueThemeWipeHost`, `SiqueLogoMark`, and `WelcomeMetabolicHero`, and keeps an overlay mounted for 200ms.
*   **Reason for Rejection**: Rejected by author: instant `Duration.zero` bypass keeps accessibility behavior consistent across the app.

### Alternative F: Playing the Portal on First-Launch `WelcomeScreen`

*   **Pros**: Shows the cold-launch animation on the very first install as well as returning launches.
*   **Cons**: Hides most of `WelcomeMetabolicHero`'s own 900ms shader and headline entrance behind an opaque overlay.
*   **Reason for Rejection**: Rejected by author: `WelcomeScreen` already acts as the brand introduction and should play unblocked.

### Alternative G: Reusing `SiqueThemeWipeHost.triggerReveal` (`toImage()` + `ClipPath`)

*   **Pros**: Reuses an existing reveal helper without writing a stroked-annulus painter.
*   **Cons**: `RenderRepaintBoundary.toImage()` performs a synchronous-feeling GPU readback on the heaviest cold-start frame, and `ClipPath(PathFillType.evenOdd)` adds stencil/offscreen layer cost.
*   **Reason for Rejection**: Rejected for cold-launch performance: a single stroked-annulus `canvas.drawCircle` achieves the same circular cutout with zero readback and zero clip layer.

### Alternative H: Auto-Enabling the Portal Inside `SiqueApp` by Default

*   **Pros**: Removes the `showLaunchPortal` parameter from `SiqueApp`.
*   **Cons**: Breaks existing widget tests and goldens that construct `const SiqueApp()` and expect immediate content on single `pump()`, forcing `TestWidgetsFlutterBinding` string-sniffing hacks that prevent testing the portal itself.
*   **Reason for Rejection**: Rejected for testability: defaulting `SiqueApp(showLaunchPortal: false)` leaves all existing tests untouched while letting new portal tests opt in explicitly.

### Alternative I: Dedicated Android `SplashActivity`

*   **Pros**: Decouples splash layout from `MainActivity`.
*   **Cons**: Violates Android 12+ SplashScreen API guidance, adds a redundant rendering pass, increases cold-start time, and complicates deep-link intent forwarding.
*   **Reason for Rejection**: Rejected per Android 12+ platform guidelines.

### Alternative J: Syncing `UiModeManager.setApplicationNightMode()` on API 31+

*   **Pros**: Causes Android's OS splash to match the user's SQLite `themeModeProvider` override on subsequent cold launches.
*   **Cons**: Persists an app-level override inside Android OS settings that can drift out of sync with SQLite on `ThemeMode.system` switches or account resets/deletions.
*   **Reason for Rejection**: Deferred from this release; OS-palette Frame 1 opening via the Crimson portal into the in-app theme avoids out-of-band OS state.

--------------------------------------------------------------------------------

## Non-Functional Requirements

*   **Performance & Latency**: Total portal duration `400ms`; touch unlocked at `~250ms`; target `p95` raster time `< 16.6ms` (60Hz) / `< 8.3ms` (120Hz) in `--profile` mode on mid-range Android hardware. Zero `ClipPath`, `saveLayer`, or `toImage()` calls.
*   **Accessibility**: `Duration.zero` instant bypass when `MediaQuery.disableAnimationsOf(context)` is `true`; `ExcludeSemantics` + phased `BlockSemantics` (`0–250ms`) so TalkBack never reads transient splash chrome.
*   **Reliability & Telemetry**: Hard `800ms` fail-safe `Timer` watchdog (guards against stalled/paused tickers, not main-isolate deadlocks) invoking `onPortalCompleteOrBypass()` and `CrashlyticsTelemetry.recordNonFatal(..., reason: 'launch_portal_timeout')` when `!kDebugMode && Firebase.apps.isNotEmpty`. One low-cardinality `launch_portal:<outcome>` breadcrumb, zero PII.
*   **Rollout & Rollback**: Single client-side boolean (`showLaunchPortal` in `lib/main.dart`). No database migration, backend change, or Play Store asset migration required.

--------------------------------------------------------------------------------

## Detailed Implementation Plan

### Target Files to Create/Modify

#### 1. `app/android/app/src/main/kotlin/com/h4rysh/sique/MainActivity.kt` (Modify)

*   **Type / Scope**: Android Native Activity & MethodChannel
*   **Proposed Changes**:
    *   Enable edge-to-edge layout in `onCreate()` before `super.onCreate()` / Flutter attach so API 31–34 centers Android's splash icon in the exact full-window bounds Flutter renders into.
    *   On `Build.VERSION.SDK_INT >= Build.VERSION_CODES.S`, register `splashScreen.setOnExitAnimationListener { splashScreenView -> splashScreenView.remove() }` so Android's default fade does not ghost over Flutter Frame 1.
    *   Track `isRestoredState = (savedInstanceState != null)` and `isNonLauncherIntent` (`intent?.action != Intent.ACTION_MAIN || !intent.hasCategory(Intent.CATEGORY_LAUNCHER)`).
    *   Add a non-destructive `getLaunchPortalContext` handler on `com.h4rysh.sique/home_widget` returning `{hasPendingWidgetAction, isNonLauncherIntent, isRestoredState, isPreApi31}` without clearing `pendingWidgetAction`.

#### 2. `app/lib/data/services/home_widget_sync_service.dart` (Modify)

*   **Type / Scope**: Dart Platform Channel Service
*   **Proposed Changes**:
    *   Add a typed `LaunchPortalContext` model and non-destructive `peekLaunchPortalContext()` method invoking `getLaunchPortalContext`.
    *   Catch `MissingPluginException` / platform errors and return safe bypass defaults on non-Android or test environments.

#### 3. `app/lib/presentation/theme/tokens/app_motion.dart` (Modify)

*   **Type / Scope**: Design System Motion Tokens
*   **Proposed Changes**:
    *   Add dedicated constants instead of overloading `AppMotion.replayCooldown`: `launchPortal` (`400ms`), `launchPortalTouchUnlock` (`250ms`), `launchPortalWatchdog` (`800ms`), and `launchPortalPreApi31Fade` (`60ms`).

#### 4. `app/lib/presentation/widgets/sique_logo_mark.dart` (Modify)

*   **Type / Scope**: Flutter Shared Brand Mark
*   **Proposed Changes**:
    *   Extract a pure analytical `EclipseWedgeGeometry` helper (cached two-arc crescent `Path` for the `108×108` viewport plus Crimson core center/radius) so neither `SiqueLogoMark` nor `SiqueLaunchPortalHost` recomputes `Path.combine(PathOperation.difference, ...)` on every `paint()`.
    *   Allow optional explicit `crescentColor` and `coreColor` overrides on the painter while keeping `SiqueLogoMark`'s existing public API and default theme colors unchanged.

#### 5. `app/lib/presentation/widgets/sique_launch_portal.dart` (Create)

*   **Type / Scope**: Flutter Launch Portal Widget & CustomPainter
*   **Proposed Changes**:
    *   Implement `SiqueLaunchPortalHost` accepting `enabled` (`bool`), `isPreApi31` (`bool`), `outcomeTag` (`String`), `child` (`Widget`), and `onCompleteOrBypass` (`VoidCallback`).
    *   Keep a permanent `Stack(fit: StackFit.expand)` so unmounting the overlay never remounts `child` (`Navigator` / `OnboardingCoordinator`).
    *   Bypass with `Duration.zero` (zero overlay inserted, calling `onCompleteOrBypass()` immediately) when `!enabled` or `MediaQuery.disableAnimationsOf(context)` is `true`.
    *   Drive the `400ms` sequence from a single finite `AnimationController`: `0–100ms` inward squeeze (`1.0 -> 0.86`, `AppMotion.easeInOut`), `100–200ms` diagonal specular gleam + Crimson core micro-pulse (`1.0 -> 1.18 -> 1.0`), `200–400ms` stroked-annulus radial expansion (`canvas.drawCircle` with `strokeWidth = maxRadius + 4.0 - r`, zero `ClipPath`/`saveLayer`/`toImage()`).
    *   On `isPreApi31 == true`, fade the Eclipse Wedge mark in over `0–60ms` to match the flat API 26–30 OS background.
    *   Render Frame 1 at **`288dp × 288dp`** centered outside `SafeArea` using OS `MediaQuery.platformBrightnessOf(context)` and exact native hex tokens (`#ECEEF2`/`#111113`/`#C4163C` light; `#09090B`/`#F5F5F7`/`#FF375F` dark).
    *   Gate pointer input and semantics: `AbsorbPointer(absorbing: true)` + `BlockSemantics(blocking: true)` + OS-matched `AnnotatedRegion<SystemUiOverlayStyle>` during `0–250ms`; flip to `IgnorePointer` + `BlockSemantics(blocking: false)` and release `AnnotatedRegion` after `250ms`. Always wrap overlay in `ExcludeSemantics`.
    *   Start an `800ms` fail-safe `Timer` watchdog (cancelled on completion or `dispose()`) that forcibly unmounts the overlay, invokes `onCompleteOrBypass()`, and calls `CrashlyticsTelemetry.recordNonFatal(..., reason: 'launch_portal_timeout')`.
    *   Emit one low-cardinality `CrashlyticsTelemetry.logBreadcrumb('launch_portal:<outcome>')`.

#### 6. `app/lib/presentation/providers/app_providers.dart` (Modify)

*   **Type / Scope**: Riverpod Provider State
*   **Proposed Changes**:
    *   Add a minimal `launchPortalActiveProvider` (boolean state, defaulting to `false`) so `ScaffoldWithNavBar` can defer speculative `defaultFoodBrowseProvider` warmup until the portal completes or bypasses.

#### 7. `app/lib/main.dart` (Modify)

*   **Type / Scope**: App Entrypoint & Root Widget
*   **Proposed Changes**:
    *   Extend `main()`'s existing `Future.wait` with `peekLaunchPortalContext()` and a lightweight `peekNotificationLaunch()` check (without initializing `tz_data`).
    *   Read `db.getSetting('onboarding_completed') == 'true'` synchronously before `runApp()`.
    *   Compute `showLaunchPortal` and a matching `launchPortalOutcome` breadcrumb tag (`completed`/`bypass_widget`/`bypass_notif`/`bypass_intent`/`bypass_restore`/`bypass_onboarding`).
    *   Derive initial `SystemChrome.setSystemUIOverlayStyle` icon brightness from `WidgetsBinding.instance.platformDispatcher.platformBrightness` instead of hardcoding `Brightness.light`.
    *   Add optional parameters `showLaunchPortal = false`, `isPreApi31 = false`, and `launchPortalOutcome = 'bypass'` to `SiqueApp`. Always pass `showLaunchPortal: false` in `DatabaseErrorFallbackApp.onRetry`.
    *   Move `SiqueLottie.preloadAll()` and `notificationServiceProvider.initialize()` into a single-shot `_onPortalCompleteOrBypass()` method invoked immediately in `initState()` when `showLaunchPortal == false`, or from `SiqueLaunchPortalHost` when `showLaunchPortal == true`.
    *   Wrap the returned subtree inside `MaterialApp.builder` (outside the volatile-storage banner `Column`) with `SiqueLaunchPortalHost`.

#### 8. `app/lib/presentation/screens/scaffold_with_nav_bar.dart` (Modify)

*   **Type / Scope**: Main App Shell Warmup Gate
*   **Proposed Changes**:
    *   Guard the speculative `defaultFoodBrowseProvider` warmup in `initState()` so it runs immediately when `launchPortalActiveProvider` is `false`, or listens once for `launchPortalActiveProvider` flipping from `true` to `false`.

#### 9. `app/test/presentation/sique_launch_portal_test.dart` (Create)

*   **Type / Scope**: Widget & Unit Tests
*   **Proposed Changes**:
    *   Cover normal `400ms` completion (unmounted from tree at `t >= 400ms`, zero leaked `Semantics(label: 'Sique logo')` or `Timer`).
    *   Cover `~250ms` hit-test handoff (tap at `100ms` absorbed, tap at `260ms` hits underlying button while portal continues).
    *   Cover `Duration.zero` bypass for `enabled: false`, `MediaQuery.disableAnimationsOf == true`, and default `SiqueApp()` instantiation.
    *   Cover `onPortalCompleteOrBypass()` single-shot guarantee (normal complete, bypass, and watchdog timeout).
    *   Cover OS-vs-app theme mismatch Frame-1 polarity (OS Light + Dark theme renders `#ECEEF2` veil on Frame 1).
    *   Cover `800ms` watchdog recovery when ticker stalls.
    *   Cover `EclipseWedgeGeometry` cached path parity and `isPreApi31` fade-in branch.

### Verification Plan

*   **Formatting**: `dart format --output=none --set-exit-if-changed lib test` (0 changes).
*   **Static Analysis**: `flutter analyze --fatal-infos` (0 issues).
*   **Unit & Widget Tests**: `flutter test --exclude-tags golden_macos` (all existing tests plus new `sique_launch_portal_test.dart` passing).
*   **Build**: `flutter build apk --debug` (clean compile with zero Gradle/Kotlin errors).
*   **Device QA & Frame Budget**: Run on `Pixel_10_Pro_XL` emulator (and `--profile` on physical hardware if available) verifying cold launcher start over `FoodLogScreen`, OS Light + in-app Dark theme override reveal, cold widget deep-link bypass (`search_food` / `scan_barcode`), first-install `WelcomeScreen` bypass, Reduced Motion instant bypass, and `p95` raster frame time (`< 16.6ms` at 60Hz / `< 8.3ms` at 120Hz).

--------------------------------------------------------------------------------

*Drafted with EGM*
