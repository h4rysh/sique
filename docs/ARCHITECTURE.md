# Sique Architecture & Data Flow Specification

## 1. Architectural Philosophy
Sique follows strict **Clean Architecture** with unidirectional data flow powered by **Flutter Riverpod**:

```
Presentation Layer (Widgets, Screens & StateNotifier Providers)
        │
        ▼
   Domain Layer (Pure Dart: Algorithms, Models & Interfaces)
        ▲
        │
   Data Layer (SQLite Storage, DAOs, Services & Adapters)
```

### Layer Rules
1. **Domain Layer (`lib/domain/`)**:
   - No Flutter UI widget or persistence dependencies (models may use `package:flutter/foundation.dart` for `@immutable`; avoid UI widget imports).
   - Houses mathematical engines: `WeightTrendV2Series`, `ExpenditureKalmanV5`, and `CoachingEngine`.
   - Immutable data models (`ScaleWeightEntry`, `WeightTrendPoint`, `ExpenditureState`, `WeeklyMacroProgram`).
   - Repository interfaces (`AuthRepository`).
2. **Data Layer (`lib/data/`)**:
   - Manages SQLite persistence, schema definitions, and full-text search indices via modular DAOs.
   - Adapters for external sensors (`HealthConnectSyncAdapter`).
   - Translates raw SQL rows into typed domain entities.
3. **Presentation Layer (`lib/presentation/`)**:
   - Composed of decoupled widgets, Riverpod state notifiers, and design tokens (`AppTheme`).
   - Consumer widgets react to state changes without triggering redundant repaints.

---

## 2. State Management Topology (Riverpod)

```mermaid
graph TD
    subgraph Data Layer
        DB[(Local SQLite DB)]
        DBProvider[databaseProvider]
        AuthRepo[authRepositoryProvider]
    end

    subgraph State Providers
        UserProvider[userProfileProvider]
        WeightProvider[weightLogsProvider]
        FoodLogProvider[dailyFoodLogsProvider]
        TrendProvider[weightTrendSeriesProvider]
        ExpProvider[expenditureStateProvider]
        WeeklyProgProvider[weeklyMacroProgramProvider]
        SelectedDate[selectedDateProvider]
        DayTarget[dayMacroTargetForSelectedDateProvider]
    end

    DBProvider --> UserProvider
    DBProvider --> WeightProvider
    DBProvider --> FoodLogProvider
    WeightProvider --> TrendProvider
    TrendProvider --> ExpProvider
    FoodLogProvider --> ExpProvider
    ExpProvider --> WeeklyProgProvider
    UserProvider --> WeeklyProgProvider
    WeeklyProgProvider --> DayTarget
    SelectedDate --> DayTarget
```

---

## 3. Storage & Privacy Guarantees
- All food records, scale weights, and profile settings are stored strictly in local SQLite.
- Optional owner-scoped Cloud Firestore synchronization (guarded by `firestore.rules`) is available only when the user signs in and opts in; local SQLite (v12 WAL) remains the primary source of truth.
- Authentication utilizes Firebase Authentication via the abstract `AuthRepository`.
