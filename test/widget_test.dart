import 'package:fitter/fitness_data.dart';
import 'package:fitter/fitness_screens.dart';
import 'package:fitter/fitness_settings.dart';
import 'package:fitter/fitness_ui.dart';
import 'package:fitter/health_connect_sync.dart';
import 'package:fitter/on_device_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _FakeHealthConnectReader extends HealthConnectReader {
  HealthAccessStatus access;
  HealthAccessStatus? accessAfterRequest;
  int requestCalls = 0;
  int readCalls = 0;
  int stepsTodayValue;

  _FakeHealthConnectReader({
    this.access = const HealthAccessStatus(steps: true, workouts: true),
    this.accessAfterRequest,
    this.stepsTodayValue = 4321,
  });

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<HealthAccessStatus> checkAccess() async => access;

  @override
  Future<bool> requestAccess() async {
    requestCalls++;
    if (accessAfterRequest != null) {
      access = accessAfterRequest!;
    }
    return access.hasAny;
  }

  @override
  Future<HealthDailySnapshot> readRecent({
    int days = 30,
    HealthAccessStatus? access,
  }) async {
    readCalls++;
    final today = dayOnly(DateTime.now());
    final effective = access ?? this.access;
    return HealthDailySnapshot(
      steps: effective.steps ? {today: stepsTodayValue} : const {},
      cycling: const {},
      startDay: today.subtract(Duration(days: days - 1)),
      endDay: today,
      ridesWithoutDistance: 0,
      stepsSynced: effective.steps,
      workoutsSynced: effective.workouts,
    );
  }
}

void _setupMocks(WidgetTester tester, {
  Future<Object?> Function(MethodCall call)? timerHandler,
}) {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  SharedPreferences.setMockInitialValues({});
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('fitter/challenge_widget'),
    (call) async => null,
  );
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('fitter/interval_timer'),
    timerHandler ?? (call) async {
      if (call.method == 'status') return <String, Object>{'running': false};
      return null;
    },
  );
}

void main() {
  testWidgets('Export, preview, cancel and confirm restore in settings',
      (tester) async {
    _setupMocks(tester);
    final store = FitnessStore()..loading = false;
    Uint8List? bytes;
    const channel = MethodChannel('fitter/backup');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'save') {
        bytes = call.arguments['bytes'] as Uint8List;
        return true;
      }
      return bytes;
    });
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: store)));
    Future<void> tap(String text) async {
      final item = find.text(text);
      if (item.evaluate().isEmpty) {
        await tester.scrollUntilVisible(item, 150);
      }
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    // Datensicherung ist standardmäßig eingeklappt und muss aufgeklappt werden.
    expect(find.text('Backup exportieren'), findsNothing);
    await tap('Datensicherung');
    await tap('Backup exportieren');
    expect(bytes, isNotNull,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join(' '));
    await tap('Fertig');
    store.weeklyGoal = 7;
    await tap('Backup wiederherstellen');
    await tap('Abbrechen');
    expect(store.weeklyGoal, 7);
    await tap('Backup wiederherstellen');
    await tap('Daten ersetzen');
    expect(store.weeklyGoal, 3);
  });

  testWidgets('Settings start page selection controls FitnessShell initial tab',
      (tester) async {
    _setupMocks(tester);
    final store = FitnessStore()..loading = false;
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: store)));

    // Abschnittsüberschriften im what2eat-Stil sind sichtbar.
    expect(find.text('Allgemein'), findsOneWidget);
    expect(find.text('Training'), findsOneWidget);
    expect(find.text('Startseite'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start-tab-track')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Workouts').last);
    await tester.pumpAndSettle();
    expect(store.startTab, AppStartTab.workouts);

    await tester.scrollUntilVisible(find.text('Health Connect'), 150);
    expect(find.text('Health Connect'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: FitnessShell(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('Deine Workouts'), findsOneWidget);
  });

  testWidgets('Tracken FAB stack keeps Sport in place, weight jumps to progress, timer stays on Tracken',
      (tester) async {
    var timerStarted = false;
    _setupMocks(tester, timerHandler: (call) async {
      if (call.method == 'start') {
        timerStarted = true;
        return null;
      }
      if (call.method == 'status') {
        return <String, Object>{
          'running': timerStarted,
          'remaining': 45,
          'totalRemaining': 45,
          'round': 1,
          'rounds': 8,
          'phase': 'work',
        };
      }
      return null;
    });
    final store = FitnessStore()..loading = false;
    await tester.pumpWidget(MaterialApp(home: FitnessShell(store: store)));
    await tester.pumpAndSettle();

    // Ausgangszustand: Aktivität-FAB auf Tracken.
    final activityFab = find.byKey(const Key('track-activity-fab'));
    expect(activityFab, findsOneWidget);
    final activityRect = tester.getRect(activityFab);

    // Ein Tap öffnet den vertikalen Stapel mit Sport exakt an derselben Stelle
    // und einem X-Button ganz oben zum Schließen.
    await tester.tap(activityFab);
    await tester.pumpAndSettle();
    final sportFab = find.byKey(const Key('track-sport-fab'));
    final weightFab = find.byKey(const Key('track-weight-fab'));
    final timerFab = find.byKey(const Key('track-timer-fab'));
    final closeFab = find.byKey(const Key('track-close-fab'));
    expect(sportFab, findsOneWidget);
    expect(weightFab, findsOneWidget);
    expect(timerFab, findsOneWidget);
    expect(closeFab, findsOneWidget);
    expect(tester.getRect(sportFab), rectMoreOrLessEquals(activityRect));
    expect(tester.getRect(weightFab).bottom, lessThan(tester.getRect(sportFab).top));
    expect(tester.getRect(timerFab).bottom, lessThan(tester.getRect(weightFab).top));
    expect(tester.getRect(closeFab).bottom, lessThan(tester.getRect(timerFab).top));

    // X-Button ganz oben schließt den Stapel wieder.
    await tester.tap(closeFab);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('track-activity-fab')), findsOneWidget);
    expect(closeFab, findsNothing);

    // Wieder öffnen und Timer starten -> Sheet schließt, Nutzer bleibt auf Tracken.
    await tester.tap(find.byKey(const Key('track-activity-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('track-timer-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Starten'));
    await tester.pumpAndSettle();
    expect(timerStarted, isTrue);
    expect(find.byKey(const Key('track-activity-fab')), findsOneWidget);

    // Gewicht eintragen -> wechselt zu Fortschritt / Gewichtsverlauf.
    await tester.tap(find.byKey(const Key('track-activity-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('track-weight-fab')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '74,5');
    await tester.tap(find.text('Gewicht speichern'));
    await tester.pumpAndSettle();
    expect(store.weights.length, 1);
    expect(store.weights.single.timeOfDay, WeightTimeOfDay.morning);
    expect(find.text('Gewichtsverlauf'), findsOneWidget);
  });

  testWidgets('WorkoutsPage places Neues Workout first and groups templates by sport as rows',
      (tester) async {
    _setupMocks(tester);
    final store = FitnessStore()
      ..loading = false
      ..workouts = const [
        WorkoutTemplate(
          id: 'w1',
          name: 'Intervalle',
          sport: 'Laufen',
          exercises: [WorkoutExercise(name: 'Lauf', sets: 4, reps: 1)],
        ),
        WorkoutTemplate(
          id: 'w2',
          name: 'Oberkörper',
          sport: 'Fitness',
          exercises: [WorkoutExercise(name: 'Liegestütze', sets: 3, reps: 12)],
        ),
        WorkoutTemplate(
          id: 'w3',
          name: 'Beine',
          sport: 'Fitness',
          exercises: [WorkoutExercise(name: 'Kniebeugen', sets: 3, reps: 15)],
        ),
      ];

    WorkoutTemplate? edited;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: WorkoutsPage(
          store: store,
          onCreate: () {},
          onEdit: (w) => edited = w,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Neues Workout steht über Vorlagen.
    final newWorkoutTop = tester.getTopLeft(find.text('Neues Workout')).dy;
    final templatesTop = tester.getTopLeft(find.text('Vorlagen (3)')).dy;
    expect(newWorkoutTop, lessThan(templatesTop));

    // Eine Karte pro Sportart, alphabetisch sortiert (Fitness vor Laufen).
    final fitnessCard = find.byKey(const ValueKey('workout-sport-card-Fitness'));
    final laufenCard = find.byKey(const ValueKey('workout-sport-card-Laufen'));
    expect(fitnessCard, findsOneWidget);

    // Plus-Knopf rechts neben der Vorlage.
    final plusButton = find.byKey(const ValueKey('workout-log-w2'));
    await tester.scrollUntilVisible(plusButton, 100);
    expect(plusButton, findsOneWidget);
    expect(
      tester.getRect(plusButton).left,
      greaterThan(tester.getRect(find.text('Oberkörper')).right),
    );

    // Tippen auf die Zeile öffnet Bearbeiten.
    await tester.tap(find.text('Oberkörper'));
    await tester.pumpAndSettle();
    expect(edited?.id, 'w2');

    // Laufen-Karte liegt unterhalb der Fitness-Karte.
    await tester.scrollUntilVisible(laufenCard, 150);
    expect(laufenCard, findsOneWidget);
    expect(tester.getTopLeft(fitnessCard).dy, lessThan(tester.getTopLeft(laufenCard).dy));
  });

  testWidgets('Health Connect manual sync recovers missing permissions and Tracken Heute triggers forced sync',
      (tester) async {
    _setupMocks(tester);
    final reader = _FakeHealthConnectReader(
      access: const HealthAccessStatus(steps: false, workouts: false),
      accessAfterRequest: const HealthAccessStatus(steps: true, workouts: true),
      stepsTodayValue: 5120,
    );
    final store = FitnessStore(healthReader: reader)
      ..loading = false
      ..healthConnectEnabled = true;

    // 1. In den Einstellungen auf „Jetzt synchronisieren“ tippen -> fragt fehlende
    // Berechtigungen neu an und synchronisiert danach direkt.
    await tester.pumpWidget(MaterialApp(home: SettingsPage(store: store)));
    await tester.scrollUntilVisible(find.text('Schritte & Radfahren'), 150);
    await tester.ensureVisible(find.text('Schritte & Radfahren'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Schritte & Radfahren'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Jetzt synchronisieren'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jetzt synchronisieren'));
    await tester.pumpAndSettle();

    expect(reader.requestCalls, 1);
    expect(reader.readCalls, 1);
    expect(store.stepsToday, 5120);

    // 2. Auf „Tracken“ auf „Heute“ tippen -> erzwingt sofort eine neue
    // Synchronisierung (trotz gerade eben erfolgtem Sync innerhalb von 15 Min.).
    reader.stepsTodayValue = 6789;
    await tester.pumpWidget(MaterialApp(home: FitnessShell(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Heute'));
    await tester.pumpAndSettle();

    expect(reader.readCalls, 2);
    expect(store.stepsToday, 6789);
  });

  test('stepPeriodSummaryFor calculates sum, average, and weekday start accurately', () {
    final store = FitnessStore()
      ..loading = false
      ..healthStepsPerDay = {
        '2026-12-28': 10000, // Mo
        '2026-12-29': 6000,  // Di
        '2026-12-30': 8000,  // Mi
        '2026-12-31': 10000, // Do (Referenztag)
      };
    final ref = DateTime(2026, 12, 31); // Donnerstag

    final rolling = store.stepPeriodSummaryFor(referenceDay: ref);
    expect(rolling.days.length, 7);
    expect(rolling.sum, 34000);
    expect(rolling.daysWithData, 4);
    expect(rolling.average, 8500);
    expect(rolling.remainingDays, 0);
    expect(rolling.remainingDaysFor(includeToday: false), 0);
    expect(rolling.remainingDaysFor(includeToday: true), 1);

    final fromTuesday = store.stepPeriodSummaryFor(
      startWeekday: DateTime.tuesday,
      referenceDay: ref,
    );
    expect(fromTuesday.days.first, DateTime(2026, 12, 29));
    expect(fromTuesday.days.last, DateTime(2027, 1, 4));
    expect(fromTuesday.elapsedDays.length, 3);
    expect(fromTuesday.remainingDays, 4);
    expect(fromTuesday.remainingDaysFor(includeToday: false), 4);
    expect(fromTuesday.remainingDaysFor(includeToday: true), 5);
    expect(fromTuesday.sum, 24000);
    expect(fromTuesday.average, 8000);
  });

  testWidgets('Steps card on Fortschritt opens settings sheet for weekday start, average, and period goal',
      (tester) async {
    _setupMocks(tester);
    final today = dayOnly(DateTime.now());
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final store = FitnessStore()
      ..loading = false
      ..startTab = AppStartTab.progress
      ..healthConnectEnabled = true
      ..healthStepsPerDay = {
        healthDayKey(yesterday): 6000,
        healthDayKey(today): 9000,
      };

    await tester.pumpWidget(MaterialApp(home: FitnessShell(store: store)));
    await tester.pumpAndSettle();

    final stepsCard = find.byKey(const Key('steps-card'));
    await tester.scrollUntilVisible(
      stepsCard,
      150,
      scrollable: find.descendant(
        of: find.byType(ProgressPage),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.ensureVisible(stepsCard);
    await tester.pumpAndSettle();
    expect(stepsCard, findsOneWidget);
    expect(find.text('Letzte 7 Tage'), findsOneWidget);
    expect(find.text('15.000'), findsOneWidget);

    await tester.tap(stepsCard);
    await tester.pumpAndSettle();

    expect(find.text('Schritte & Ziel'), findsOneWidget);
    expect(find.text('Durchschnitt'), findsOneWidget);
    expect(find.text('Ø 7.500'), findsOneWidget);
    expect(find.text('Summe berechnen ab (inkl. gewähltem Tag)'), findsOneWidget);

    final todayWeekdayName = weekdayNames[today.weekday - 1];
    final startChip = find.text(todayWeekdayName);
    await tester.ensureVisible(startChip);
    await tester.pumpAndSettle();
    await tester.tap(startChip);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ab $todayWeekdayName (inkl.)'), findsOneWidget);

    final goalField = find.byKey(const Key('steps-goal-field'));
    await tester.ensureVisible(goalField);
    await tester.pumpAndSettle();
    await tester.enterText(goalField, '60000');
    await tester.pumpAndSettle();
    expect(find.textContaining('Zeitraumziel: 60.000 Schritte'), findsOneWidget);

    final saveButton = find.byKey(const Key('steps-save-button'));
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(store.stepSumStartWeekday, today.weekday);
    expect(store.stepPeriodGoal, 60000);
    expect(store.stepRemainingIncludeToday, isFalse);
    expect(find.text('Seit inkl. $todayWeekdayName'), findsOneWidget);
    // 60.000 / 7 => ceil = 8.572 /Tag
    expect(find.text('Ziel: 60.000 · entspr. 8.572 /Tag'), findsOneWidget);
    expect(find.text('15 %'), findsOneWidget);
    // 60.000 - 9.000 = 51.000 Restschritte auf 6 Resttage => 8.500 / Resttag am Kartenende
    expect(find.text('Noch 51.000 Schritte · Ø 8.500 / Resttag'), findsOneWidget);
    // Für alle 7 Balken gibt es den Soll-Strich in der Skala.
    for (var weekday = DateTime.monday; weekday <= DateTime.sunday; weekday++) {
      expect(find.byKey(Key('steps-daily-target-marker-$weekday')), findsOneWidget);
    }

    // Toggle „Resttage-Ø inkl. heute“ aktivieren: 51.000 / 7 => ceil = 7.286 / Resttag
    await tester.tap(stepsCard);
    await tester.pumpAndSettle();
    final includeTodayToggle =
        find.byKey(const Key('steps-remaining-include-today-toggle'));
    await tester.ensureVisible(includeTodayToggle);
    await tester.pumpAndSettle();
    await tester.tap(includeTodayToggle);
    await tester.pumpAndSettle();
    expect(find.text('Noch 51.000 Schritte · Ø 7.286 / Resttag'), findsOneWidget);

    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(store.stepRemainingIncludeToday, isTrue);
    expect(find.text('Noch 51.000 Schritte · Ø 7.286 / Resttag'), findsOneWidget);
  });

  test('parseAiAssistantReply parses activity and weight action blocks cleanly', () {
    final ref = DateTime(2026, 12, 31);
    final activityReply = parseAiAssistantReply(
      'Super Lauf! Ich trage dir das ein.\n'
      '<<<ACTION {"type":"activity","sport":"laufen","kind":"kilometers","date":"2026-12-31","minutes":28,"distanceKm":5.0,"note":"Lockere Runde"} ACTION>>>',
      availableSports: defaultSports,
      referenceDay: ref,
    );
    expect(activityReply.text, 'Super Lauf! Ich trage dir das ein.');
    expect(activityReply.proposal, isA<AiProposedActivity>());
    final activity = activityReply.proposal as AiProposedActivity;
    expect(activity.sport, 'Laufen');
    expect(activity.kind, ActivityKind.kilometers);
    expect(activity.distanceKm, 5.0);
    expect(activity.minutes, 28);

    final weightReply = parseAiAssistantReply(
      'Notiert!\n```json\n{"type":"weight","kg":78.4,"date":"2026-12-31","timeOfDay":"morning"}\n```',
      availableSports: defaultSports,
      referenceDay: ref,
    );
    expect(weightReply.text, 'Notiert!');
    expect(weightReply.proposal, isA<AiProposedWeight>());
    final weight = weightReply.proposal as AiProposedWeight;
    expect(weight.kg, 78.4);
    expect(weight.timeOfDay, WeightTimeOfDay.morning);

    final qaReply = parseAiAssistantReply(
      'Du hast diese Woche 2 Einheiten geschafft.',
      availableSports: defaultSports,
      referenceDay: ref,
    );
    expect(qaReply.proposal, isNull);
    expect(qaReply.text, 'Du hast diese Woche 2 Einheiten geschafft.');
  });

  testWidgets('Tracken FAB stack includes KI option that answers questions and logs entries',
      (tester) async {
    _setupMocks(tester);
    final fakeAi = _FakeOnDeviceAiClient(
      status: const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.available,
        modelName: 'Gemini Nano',
      ),
      replies: [
        'Stark! Ich habe deinen Lauf vorbereitet.\n'
            '<<<ACTION {"type":"activity","sport":"Laufen","kind":"kilometers","date":"2026-12-31","minutes":28,"distanceKm":5.0,"note":""} ACTION>>>',
        'Gewicht ist bereit zum Speichern.\n'
            '<<<ACTION {"type":"weight","kg":78.5,"date":"2026-12-31","timeOfDay":"morning","note":""} ACTION>>>',
      ],
    );
    final store = FitnessStore()..loading = false;

    await tester.pumpWidget(MaterialApp(
      home: FitnessShell(store: store, aiClient: fakeAi),
    ));
    await tester.pumpAndSettle();

    // FAB-Stapel auf Tracken öffnen -> KI-Option liegt über Timer und unter ×.
    await tester.tap(find.byKey(const Key('track-activity-fab')));
    await tester.pumpAndSettle();

    final aiFab = find.byKey(const Key('track-ai-fab'));
    final timerFab = find.byKey(const Key('track-timer-fab'));
    final closeFab = find.byKey(const Key('track-close-fab'));
    expect(aiFab, findsOneWidget);
    expect(tester.getTopLeft(closeFab).dy, lessThan(tester.getTopLeft(aiFab).dy));
    expect(tester.getTopLeft(aiFab).dy, lessThan(tester.getTopLeft(timerFab).dy));

    // KI-Sheet öffnen.
    await tester.tap(aiFab);
    await tester.pumpAndSettle();
    expect(find.text('Offline KI-Assistent'), findsOneWidget);
    expect(find.text('Gemini Nano · Offline bereit'), findsOneWidget);
    expect(find.byKey(const Key('ai-offline-privacy-badge')), findsOneWidget);
    expect(find.text('100 % offline · Daten verlassen dein Gerät nicht'), findsOneWidget);

    // 1. Sport-Aktivität per Freitext anlegen.
    await tester.enterText(
      find.byKey(const Key('ai-prompt-field')),
      '5 km Laufen in 28 Min',
    );
    await tester.tap(find.byKey(const Key('ai-send-button')));
    await tester.pumpAndSettle();

    expect(find.text('Stark! Ich habe deinen Lauf vorbereitet.'), findsOneWidget);
    expect(find.text('Laufen'), findsWidgets);
    await tester.tap(find.byKey(const Key('ai-save-proposal-button')));
    await tester.pumpAndSettle();

    expect(store.activities.length, 1);
    expect(store.activities.single.sport, 'Laufen');
    expect(store.activities.single.distanceKm, 5.0);
    expect(store.activities.single.minutes, 28);
    expect(find.text('Gespeichert'), findsOneWidget);

    // 2. Gewicht per Freitext anlegen.
    await tester.enterText(
      find.byKey(const Key('ai-prompt-field')),
      '78,5 kg morgens',
    );
    await tester.tap(find.byKey(const Key('ai-send-button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ai-save-proposal-button')));
    await tester.pumpAndSettle();

    expect(store.weights.length, 1);
    expect(store.weights.single.kg, 78.5);
    expect(store.weights.single.timeOfDay, WeightTimeOfDay.morning);
  });

  testWidgets('AI assistant downloading state offers status check and warmup recovery',
      (tester) async {
    _setupMocks(tester);
    final fakeAi = _FakeOnDeviceAiClient(
      status: const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.downloading,
      ),
      warmupStatus: const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.available,
        modelName: 'Gemini Nano',
      ),
      replies: const ['Alles bereit!'],
    );
    final store = FitnessStore()..loading = false;

    await tester.pumpWidget(MaterialApp(
      home: FitnessShell(store: store, aiClient: fakeAi),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('track-activity-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('track-ai-fab')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('ai-recheck-button')), findsOneWidget);
    expect(find.byKey(const Key('ai-warmup-button')), findsOneWidget);
    expect(find.byKey(const Key('ai-restart-download-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ai-warmup-button')));
    await tester.pumpAndSettle();

    expect(find.text('Gemini Nano · Offline bereit'), findsOneWidget);
    expect(find.byKey(const Key('ai-warmup-button')), findsNothing);
  });

  testWidgets('AI assistant renders Markdown headings, lists, and inline styles cleanly',
      (tester) async {
    _setupMocks(tester);
    final fakeAi = _FakeOnDeviceAiClient(
      status: const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.available,
        modelName: 'Gemini Nano',
      ),
      replies: const [
        '### Wochenrückblick\n'
            'Du hast diese Woche **3 Einheiten** geschafft.\n'
            '- *Lockerer Lauf* über `5 km`\n'
            '1. Weiter so!',
      ],
    );
    final store = FitnessStore()..loading = false;

    await tester.pumpWidget(MaterialApp(
      home: FitnessShell(store: store, aiClient: fakeAi),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('track-activity-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('track-ai-fab')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('ai-prompt-field')),
      'Wie lief meine Woche?',
    );
    await tester.tap(find.byKey(const Key('ai-send-button')));
    await tester.pumpAndSettle();

    // Formatiert ohne rohe Markdown-Syntax.
    expect(find.text('Wochenrückblick'), findsOneWidget);
    expect(find.text('Du hast diese Woche 3 Einheiten geschafft.'), findsOneWidget);
    expect(find.text('Lockerer Lauf über 5 km'), findsOneWidget);
    expect(find.text('Weiter so!'), findsOneWidget);
    expect(find.textContaining('###'), findsNothing);
    expect(find.textContaining('**'), findsNothing);
    expect(find.text('•'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
  });

  test('buildFitnessAiContext retrieves exact time-range, sport, record, and template data locally', () {
    final ref = DateTime(2027, 1, 1);
    final store = FitnessStore()
      ..loading = false
      ..activities = [
        SportEntry(
          id: 'a1',
          sport: 'Laufen',
          date: DateTime(2026, 11, 5),
          minutes: 30,
          distanceKm: 5.5,
          kind: ActivityKind.kilometers,
        ),
        SportEntry(
          id: 'a2',
          sport: 'Laufen',
          date: DateTime(2026, 11, 18),
          minutes: 45,
          distanceKm: 8.5,
          kind: ActivityKind.kilometers,
        ),
        SportEntry(
          id: 'a3',
          sport: 'Fitness',
          date: DateTime(2026, 12, 20),
          minutes: 25,
          kind: ActivityKind.sets,
          exercise: 'Liegestütze',
          sets: 3,
          repetitions: 20,
        ),
      ]
      ..healthStepsPerDay = {
        '2026-11-05': 11000,
        '2026-11-18': 9000,
        '2027-01-01': 7500,
      }
      ..weights = [
        WeightEntry(id: 'w1', date: DateTime(2026, 11, 1), kg: 81.0, timeOfDay: WeightTimeOfDay.morning),
        WeightEntry(id: 'w2', date: DateTime(2026, 12, 31), kg: 78.5, timeOfDay: WeightTimeOfDay.morning),
      ]
      ..records = [
        PersonalRecord(
          id: 'r1',
          title: '10 km Bestzeit',
          category: 'Laufen',
          sport: 'Laufen',
          value: 49,
          unit: 'Min.',
          date: DateTime(2026, 10, 12),
        ),
      ]
      ..workouts = const [
        WorkoutTemplate(
          id: 't1',
          name: 'Ganzkörper',
          sport: 'Fitness',
          exercises: [WorkoutExercise(name: 'Liegestütze', sets: 3, reps: 15)],
        ),
      ]
      ..challenges = [
        ChallengeEntry(
          id: 'c1',
          title: '30 Tage Plank',
          startedAt: DateTime.utc(2026, 12, 25),
          durationMinutes: 30 * 24 * 60,
        ),
      ];

    // 1. Zeitraum + Sportart: November 2026 + Laufen -> 2 Einheiten, 14 km, 75 Min., Ø 10.000 Schritte.
    final novContext = buildFitnessAiContext(
      store: store,
      userMessage: 'Wie viele Kilometer bin ich im November gelaufen?',
      referenceDay: ref,
    );
    expect(novContext, contains('Zeitraum „November 2026“'));
    expect(novContext, contains('14 km'));
    expect(novContext, contains('75 Min.'));
    expect(novContext, contains('Sportart „Laufen“ (November 2026): 2 Einheiten'));
    expect(novContext, contains('Ø 10.000/Tag'));
    expect(novContext, contains('30 Tage Plank'));
    expect(novContext, contains('Ganzkörper (Fitness)'));

    // 2. Rekorde-Retrieval liefert manuelle und automatische Bestleistungen.
    final recordsContext = buildFitnessAiContext(
      store: store,
      userMessage: 'Was sind meine persönlichen Rekorde?',
      referenceDay: ref,
    );
    expect(recordsContext, contains('Alle Rekorde & Bestleistungen:'));
    expect(recordsContext, contains('10 km Bestzeit'));
    expect(recordsContext, contains('Meiste Wdh.: Liegestütze: 20 Wdh.'));

    // 3. Workout-Vorlagen-Retrieval liefert Übungsdetails.
    final workoutContext = buildFitnessAiContext(
      store: store,
      userMessage: 'Welche Workout-Vorlagen habe ich gespeichert?',
      referenceDay: ref,
    );
    expect(workoutContext, contains('Gespeicherte Workout-Vorlagen:'));
    expect(workoutContext, contains('Ganzkörper [Fitness]: Liegestütze (3×15)'));

    // 4. Kontext-Limit bleibt auch bei großer Datenmenge sicher eingehalten.
    store.activities = [
      for (var i = 0; i < 200; i++)
        SportEntry(
          id: 'bulk_$i',
          sport: 'Laufen',
          date: DateTime(2026, 11, 1).add(Duration(days: i % 28)),
          minutes: 30,
          distanceKm: 5.0,
          kind: ActivityKind.kilometers,
          note: 'Langer Trainingseintrag Nummer $i mit vielen Details',
        ),
    ];
    final capped = buildFitnessAiContext(
      store: store,
      userMessage: 'Zeig mir alle Details zu November, Laufen, Gewicht, Schritten, Rekorden, Vorlagen und Monatsvergleich',
      referenceDay: ref,
    );
    expect(capped.length, lessThanOrEqualTo(5660));
  });

  testWidgets('Template names do not appear in tracker entries or ActivityRow',
      (tester) async {
    _setupMocks(tester);
    final today = dayOnly(DateTime.now());
    final store = FitnessStore()
      ..loading = false
      ..workouts = const [
        WorkoutTemplate(
          id: 'tpl1',
          name: 'Oberkörper-Vorlage',
          sport: 'Fitness',
          exercises: [WorkoutExercise(name: 'Liegestütze', sets: 3, reps: 12)],
        ),
      ]
      ..activities = [
        // Älterer gespeicherter Eintrag mit vorhandenem workoutName.
        SportEntry(
          id: 'legacy1',
          sport: 'Fitness',
          date: today,
          minutes: 20,
          kind: ActivityKind.sets,
          workoutName: 'Alte Vorlage',
          exercise: 'Klimmzüge',
          sets: 3,
          repetitions: 8,
        ),
      ];

    await tester.pumpWidget(MaterialApp(home: FitnessShell(store: store)));
    await tester.pumpAndSettle();

    // Auf Tracken darf der alte Vorlagenname nicht auftauchen, sondern die Übung.
    expect(find.text('Klimmzüge'), findsOneWidget);
    expect(find.text('Alte Vorlage'), findsNothing);

    // Vorlage über Workouts-Tab per '+' protokollieren und Übung abändern.
    await tester.tap(find.text('Workouts'));
    await tester.pumpAndSettle();
    final logBtn = find.byKey(const ValueKey('workout-log-tpl1'));
    await tester.ensureVisible(logBtn);
    await tester.pumpAndSettle();
    await tester.tap(logBtn);
    await tester.pumpAndSettle();

    final exerciseField = find.widgetWithText(TextField, 'Liegestütze');
    expect(exerciseField, findsOneWidget);
    await tester.enterText(exerciseField, 'Dips');
    await tester.pumpAndSettle();

    final saveBtn = find.text('Aktivität speichern');
    await tester.ensureVisible(saveBtn);
    await tester.pumpAndSettle();
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    final logged = store.activities.firstWhere((e) => e.id != 'legacy1');
    expect(logged.exercise, 'Dips');
    expect(logged.workoutName, isNull);

    // Zurück zu Tracken: 'Dips' wird angezeigt, 'Oberkörper-Vorlage' nicht.
    await tester.tap(find.text('Tracken'));
    await tester.pumpAndSettle();
    expect(find.text('Dips'), findsOneWidget);
    expect(find.text('Oberkörper-Vorlage'), findsNothing);
  });
}

class _FakeOnDeviceAiClient extends OnDeviceAiClient {
  OnDeviceAiStatusInfo status;
  final OnDeviceAiStatusInfo? warmupStatus;
  final List<String> replies;
  int _replyIndex = 0;

  _FakeOnDeviceAiClient({
    required this.status,
    this.warmupStatus,
    required this.replies,
  });

  @override
  Future<OnDeviceAiStatusInfo> checkStatus() async => status;

  @override
  Future<OnDeviceAiStatusInfo> warmup() async {
    if (warmupStatus != null) status = warmupStatus!;
    return status;
  }

  @override
  Future<String> generate(String prompt) async {
    final reply = replies[_replyIndex % replies.length];
    _replyIndex++;
    return reply;
  }

  @override
  Future<void> cancelGeneration() async {}
}



