import 'dart:convert';

import 'package:fitter/fitness_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const rounds = 'interval_timer_rounds';
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SharedPreferences.setMockInitialValues({rounds: 17});
  });

  test('Backup survives reinstall and reload without merging entries',
      () async {
    final date = DateTime(2026, 12, 14);
    final source = FitnessStore()
      ..loading = false
      ..weeklyGoal = 6
      ..startTab = AppStartTab.progress
      ..records = [
        PersonalRecord(
            id: 'r',
            title: 'Rekord',
            category: 'Test',
            value: 10,
            unit: 'kg',
            date: date)
      ]
      ..workouts = [
        const WorkoutTemplate(
            id: 't',
            name: 'Training',
            sport: 'Fitness',
            exercises: [WorkoutExercise(name: 'Test', sets: 2, reps: 4)])
      ]
      ..customSports = ['Klettern']
      ..activities = [
        SportEntry(id: 'a', sport: 'Klettern', date: date, minutes: 45)
      ]
      ..weights = [WeightEntry(id: 'w', date: date, kg: 73.2, note: 'Früh')]
      ..healthStepsPerDay = {'2026-12-14': 2500}
      ..stepSumStartWeekday = DateTime.tuesday
      ..stepPeriodGoal = 50000
      ..stepRemainingIncludeToday = true
      ..challenges = [
        ChallengeEntry(
            id: 'c', title: 'Test', startedAt: date, durationMinutes: 45)
      ];
    final raw = await source.createBackup();
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final target = FitnessStore();
    await target.load();
    final backup = FitnessBackup.parse(raw);
    await target.restoreBackup(backup);
    await target.restoreBackup(backup);
    final fresh = FitnessStore();
    await fresh.load();
    expect(fresh.activities.single.sport, 'Klettern');
    expect(fresh.weights.single.note, 'Früh');
    expect(fresh.challenges.single.title, 'Test');
    expect(fresh.weeklyGoal, 6);
    expect(fresh.startTab, AppStartTab.progress);
    expect(fresh.healthStepsPerDay, source.healthStepsPerDay);
    expect(fresh.stepSumStartWeekday, DateTime.tuesday);
    expect(fresh.stepPeriodGoal, 50000);
    expect(fresh.stepRemainingIncludeToday, isTrue);
    expect((await SharedPreferences.getInstance()).getInt(rounds), 17);
    expect(jsonDecode(await fresh.createBackup())['backup']['data'],
        jsonDecode(raw)['backup']['data']);
  });

  test('Rejects damaged, foreign or unsupported backups', () async {
    final store = FitnessStore()..loading = false;
    final raw = await store.createBackup();
    for (final bad in [
      '{}',
      raw.substring(1),
      raw.replaceFirst('"version":1', '"version":2'),
      raw.replaceFirst('"weeklyGoal":3', '"weeklyGoal":7')
    ]) {
      expect(() => FitnessBackup.parse(bad), throwsA(anything));
    }
    expect(store.weeklyGoal, 3);
  });
}
