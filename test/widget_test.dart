import 'package:fitter/fitness_data.dart';
import 'package:fitter/fitness_screens.dart';
import 'package:fitter/fitness_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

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
    expect(tester.getRect(sportFab), activityRect);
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
}
