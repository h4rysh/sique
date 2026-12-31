import { readFileSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, before, beforeEach, describe, it } from 'node:test';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  doc,
  getDoc,
  setDoc,
  deleteDoc,
} from 'firebase/firestore';

const __dirname = dirname(fileURLToPath(import.meta.url));
const rules = readFileSync(resolve(__dirname, '../firestore.rules'), 'utf8');

let testEnv;

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'demo-sique-test',
    firestore: {
      rules,
      host: '127.0.0.1',
      port: 8080,
    },
  });
});

beforeEach(async () => {
  await testEnv.clearFirestore();
});

after(async () => {
  await testEnv.cleanup();
});

function aliceDb() {
  return testEnv.authenticatedContext('alice').firestore();
}

function bobDb() {
  return testEnv.authenticatedContext('bob').firestore();
}

function unauthDb() {
  return testEnv.unauthenticatedContext().firestore();
}

describe('Sique Firestore Security Rules', () => {
  it('denies unauthenticated reads and writes and arbitrary top-level paths', async () => {
    await assertFails(getDoc(doc(unauthDb(), 'users/alice')));
    await assertFails(setDoc(doc(unauthDb(), 'users/alice'), { onboardingCompleted: true }));
    await assertFails(getDoc(doc(aliceDb(), 'secrets/doc1')));
    await assertFails(setDoc(doc(aliceDb(), 'secrets/doc1'), { x: 1 }));
  });

  it('denies cross-tenant reads, writes, and deletes', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users/bob'), { onboardingCompleted: true });
      await setDoc(doc(ctx.firestore(), 'users/bob/weight_logs/2026-12-26'), { weightKg: 72 });
    });

    await assertFails(getDoc(doc(aliceDb(), 'users/bob')));
    await assertFails(setDoc(doc(aliceDb(), 'users/bob'), { onboardingCompleted: false }));
    await assertFails(deleteDoc(doc(aliceDb(), 'users/bob')));
    await assertFails(getDoc(doc(aliceDb(), 'users/bob/weight_logs/2026-12-26')));
    await assertFails(setDoc(doc(bobDb(), 'users/alice/weight_logs/2026-12-26'), { weightKg: 70 }));
  });

  it('validates users/{uid} root document allow-list, full profile/activeProgram, and types', async () => {
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice'), {
        onboardingCompleted: true,
        settings: { theme_mode: 'dark' },
        updatedAt: '2026-12-26T00:00:00Z',
      }),
    );

    // Full 35-key UserProfile (explicit nulls on nullable fields) + full 11-key WeeklyMacroProgram
    // to verify we stay well within Firestore's 1,000-expression CEL evaluation budget.
    const fullProfile = {
      id: 'active_user',
      name: 'Alice',
      currentWeightKg: 70.0,
      targetWeightKg: 66.0,
      heightCm: 170.0,
      age: 29,
      dateOfBirth: null,
      isMale: false,
      goalType: 'fatLoss',
      programMode: 'coached',
      weeklyRateOfChangePct: 0.5,
      proteinPreference: 'moderate',
      calorieFloor: 1300,
      baselineExpenditureKcal: 2200,
      customCalories: null,
      customProteinGrams: null,
      customCarbsGrams: null,
      customFatGrams: null,
      dietType: 'balanced',
      calorieFloorType: 'standard',
      liftingExperience: 'intermediate',
      cardioExperience: 'moderate',
      bodyFatRange: null,
      weightHistoryMax: null,
      distributionMode: 'even',
      recentWeightTrend: 'steady',
      exerciseFrequency: 'moderate',
      dailyActivity: 'moderate',
      reverseDietPacing: 'moderate',
      isInDietBreak: false,
      dailyWaterTargetMl: 2500,
      defaultFastingProtocol: '16:8',
      periWorkoutTimingEnabled: false,
      neckCircumferenceCm: null,
      allergies: ['peanut', 'shellfish'],
    };
    const fullProgram = {
      id: 'prog_1',
      style: 'balanced',
      mode: 'coached',
      allocationType: 'even',
      workoutDays: [1, 3, 5],
      dailyAverageCalories: 1950,
      days: [
        { day: 1 },
        { day: 2 },
        { day: 3 },
        { day: 4 },
        { day: 5 },
        { day: 6 },
        { day: 7 },
      ],
      createdAt: '2026-12-26T00:00:00.000Z',
      lastCheckInDate: '2026-12-26T00:00:00.000',
      checkInDayOfWeek: 1,
      carbShareOverride: null,
    };
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice'), {
        profile: fullProfile,
        activeProgram: fullProgram,
        settings: { theme_mode: 'dark', unit: 'metric' },
        onboardingCompleted: true,
        updatedAt: '2026-12-26T00:00:00Z',
      }),
    );

    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice'), {
        onboardingCompleted: true,
        unexpectedKey: 'blocked',
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice'), {
        onboardingCompleted: 'not-a-bool',
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice'), {
        profile: { ...fullProfile, unknownProfileKey: 'nope' },
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice'), {
        profile: { ...fullProfile, allergies: new Array(21).fill('soy') },
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice'), {
        activeProgram: { ...fullProgram, unknownProgramKey: 'nope' },
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice'), {
        activeProgram: { ...fullProgram, carbShareOverride: 1.5 },
      }),
    );
  });

  it('validates daily_logs calendar-aware date format and bounds', async () => {
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/2026-12-26'), {
        date: '2026-12-26',
        foodLogs: [],
        waterLogs: [],
        steps: 8500,
        dayComplete: true,
        dayNote: 'Steady day',
        updatedAt: '2026-12-26T00:00:00Z',
      }),
    );
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/2024-02-29'), { steps: 5000 }),
    );
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/2000-02-29'), { steps: 5000 }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/bad-date'), { steps: 100 }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/2026-02-31'), { steps: 100 }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/2026-04-31'), { steps: 100 }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/1900-02-29'), { steps: 100 }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/0000-00-00'), { steps: 100 }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/9999-99-99'), { steps: 100 }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/2026-12-26'), {
        date: '2026-12-25',
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/2026-12-26'), {
        steps: -5,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/daily_logs/2026-12-26'), {
        foodLogs: new Array(201).fill({ id: 1 }),
      }),
    );
  });

  it('validates weight_logs bounds and date match', async () => {
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/weight_logs/2026-12-26'), {
        date: '2026-12-26',
        weightKg: 70.5,
        source: 'manual',
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/weight_logs/2026-12-26'), {
        weightKg: 10,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/weight_logs/2026-12-26'), {
        weightKg: 500,
      }),
    );
  });

  it('validates micro_goals document ID and positive target', async () => {
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/micro_goals/1'), {
        nutrientId: 1,
        target: 25,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/micro_goals/2'), {
        nutrientId: 1,
        target: 25,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/micro_goals/1'), {
        nutrientId: 1,
        target: 0,
      }),
    );
  });

  it('validates body_measurements ownership and physiological bounds', async () => {
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/body_measurements/bm_1'), {
        id: 'bm_1',
        user_id: 'alice',
        date: '2026-12-26',
        waist_cm: 80,
        body_fat_pct: 18,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/body_measurements/bm_2'), {
        id: 'bm_2',
        user_id: 'default_user',
        date: '2026-12-26',
        waist_cm: 80,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/body_measurements/bm_3'), {
        id: 'bm_3',
        user_id: 'alice',
        date: '2026-12-26',
        body_fat_pct: 95,
      }),
    );
  });

  it('validates check_ins required fields, calorie/weight bounds, and string size caps', async () => {
    const validCheckIn = {
      id: 'ci_1',
      checkInDate: '2026-12-26T09:30:00.123456',
      previousCalories: 2000,
      recommendedCalories: 1900,
      expenditureKcal: 2400,
      weightTrendKg: 70.2,
      statusNote: 'On track',
    };
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/check_ins/ci_1'), validCheckIn),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/check_ins/ci_2'), {
        ...validCheckIn,
        id: 'ci_2',
        recommendedCalories: 100,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/check_ins/ci_3'), {
        ...validCheckIn,
        id: 'ci_3',
        statusNote: 'x'.repeat(5000),
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/check_ins/ci_4'), {
        id: 'ci_4',
        previousCalories: 2000,
        recommendedCalories: 1900,
        expenditureKcal: 2400,
        weightTrendKg: 70.2,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/check_ins/ci_5'), {
        id: 'ci_5',
        checkInDate: '2026-12-26T09:30:00Z',
        previousCalories: 2000,
        recommendedCalories: 1900,
        expenditureKcal: 2400,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/check_ins/ci_6'), {
        ...validCheckIn,
        id: 'ci_6',
        weightTrendKg: 15,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/check_ins/ci_7'), {
        ...validCheckIn,
        id: 'ci_7',
        checkInDate: 'not-a-date',
      }),
    );
  });

  it('validates weekly_challenges ownership and target_value bounds', async () => {
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/weekly_challenges/ch_1'), {
        id: 'ch_1',
        user_id: 'alice',
        title: 'Protein Anchor',
        description: 'Hit target 4 days.',
        target_value: 4,
        current_value: 1,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/weekly_challenges/ch_2'), {
        id: 'ch_2',
        user_id: 'default_user',
        target_value: 4,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/weekly_challenges/ch_3'), {
        id: 'ch_3',
        user_id: 'alice',
        target_value: 0,
      }),
    );
  });

  it('validates custom_recipes, custom_foods, and repeat_items constraints', async () => {
    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/custom_recipes/rec_1'), {
        id: 'rec_1',
        user_id: 'alice',
        name: 'Dal Tadka',
        servings: 2,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/custom_recipes/rec_2'), {
        id: 'rec_2',
        user_id: 'alice',
        name: 'Bad Recipe',
        servings: 0,
      }),
    );

    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/custom_foods/custom_-1'), {
        id: -1,
        uuid: 'food-uuid-1',
        name: 'Homemade Paneer',
        caloriesPer100g: 265,
        isVerified: false,
        tags_verified: 0,
        is_single_ingredient: 1,
        portionUnits: [{ name: 'cup', grams: 150 }],
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/custom_foods/custom_-2'), {
        id: -2,
        name: 'Impossible Food',
        caloriesPer100g: 1500,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/custom_foods/custom_-3'), {
        id: -3,
        name: 'Spoofed Verified',
        caloriesPer100g: 100,
        isVerified: true,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/custom_foods/custom_-4'), {
        id: -4,
        name: 'Spoofed Tags Verified',
        caloriesPer100g: 100,
        tags_verified: 1,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/custom_foods/custom_-5'), {
        id: -5,
        name: 'Too Many Units',
        caloriesPer100g: 100,
        portionUnits: new Array(21).fill({ name: 'g', grams: 1 }),
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/custom_foods/custom_-6'), {
        id: -6,
        name: 'Bad Single Ingredient Flag',
        caloriesPer100g: 100,
        is_single_ingredient: 2,
      }),
    );

    await assertSucceeds(
      setDoc(doc(aliceDb(), 'users/alice/repeat_items/rep_1'), {
        id: 'rep_1',
        user_id: 'alice',
        food_name: 'Filter Coffee',
        calories: 90,
        hour: 8,
        active_days_mask: 127,
        is_active: 1,
        last_logged_date: '2026-12-26',
        created_at: '2026-12-26T08:00:00Z',
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/repeat_items/rep_2'), {
        id: 'rep_2',
        user_id: 'alice',
        food_name: 'Bad Hour',
        calories: 90,
        hour: 25,
        active_days_mask: 127,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/repeat_items/rep_3'), {
        id: 'rep_3',
        user_id: 'alice',
        food_name: 'Bad Mask',
        calories: 90,
        hour: 8,
        active_days_mask: 999,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/repeat_items/rep_4'), {
        id: 'rep_4',
        user_id: 'alice',
        food_name: 'Bad Active Flag',
        calories: 90,
        hour: 8,
        active_days_mask: 127,
        is_active: 2,
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/repeat_items/rep_5'), {
        id: 'rep_5',
        user_id: 'alice',
        food_name: 'Bad Last Logged Date',
        calories: 90,
        hour: 8,
        active_days_mask: 127,
        last_logged_date: '2026-02-31',
      }),
    );
    await assertFails(
      setDoc(doc(aliceDb(), 'users/alice/repeat_items/rep_6'), {
        id: 'rep_6',
        user_id: 'alice',
        food_name: 'Empty Created At',
        calories: 90,
        hour: 8,
        active_days_mask: 127,
        created_at: '',
      }),
    );
  });
});
