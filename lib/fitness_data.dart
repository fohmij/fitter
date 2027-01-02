import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'dart:async';
import 'health_connect_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'fitness_backup.dart';

/// Zeigt Kilometer ohne künstliches Runden auf eine Nachkommastelle an.
String formatDistanceKm(double km) {
  final value = km.toString();
  return (value.endsWith('.0') ? value.substring(0, value.length - 2) : value)
      .replaceAll('.', ',');
}

/// Deutsche Tausendertrennung für tägliche Schrittzahlen.
String formatSteps(int steps) {
  final digits = steps.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String healthDayKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

String newId() => DateTime.now().microsecondsSinceEpoch.toString();
DateTime dayOnly(DateTime date) => DateTime(date.year, date.month, date.day);
bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
DateTime startOfWeek(DateTime day) => DateTime(day.year, day.month, day.day - day.weekday + 1);

/// Nur diese vier Sportarten erscheinen bei einer frischen Installation.
const defaultSports = <String>['Fitness', 'Radfahren', 'Schwimmen', 'Laufen'];

/// Stabile IDs, damit sich die Reihenfolge bei späteren Updates übernehmen lässt.
const defaultProgressSectionOrder = <String>[
  'rhythm', 'week', 'steps', 'recent', 'exercises', 'challenges', 'weight', 'records',
];

enum AppAppearance { system, light, dark }

/// Wählbare Hauptseite beim App-Start.
enum AppStartTab { progress, track, workouts }

extension AppStartTabInfo on AppStartTab {
  int get tabIndex => switch (this) {
    AppStartTab.progress => 0,
    AppStartTab.track => 1,
    AppStartTab.workouts => 2,
  };

  String get label => switch (this) {
    AppStartTab.progress => 'Fortschritt',
    AppStartTab.track => 'Tracken',
    AppStartTab.workouts => 'Workouts',
  };
}

enum ActivityKind { duration, sets, kilometers }
enum SetUnit { repetitions, seconds }

class SportEntry {
  final String id;
  final String sport;
  final DateTime date;
  /// Minuten bei Dauer-Einträgen; bei Zeitintervallen berechnete Minuten.
  /// Bei Wiederholungssätzen ohne Zeitangabe bleibt der Wert 0.
  final int minutes;
  /// Sekundengenaue Dauer. Bei alten Einträgen ohne Feld gelten die Minuten.
  final int? durationSeconds;
  /// Wegstrecke in Kilometern (nur für Kilometer-Aktivitäten).
  final double? distanceKm;
  final String note;
  final String? workoutName;
  final ActivityKind kind;
  final String? exercise;
  final int? sets;
  final int? repetitions;
  final int? secondsPerSet;
  /// Einzelwerte pro Satz; null bedeutet derselbe Wert in jedem Satz.
  final List<int>? repetitionsBySet;
  final List<int>? durationBySetSeconds;
  final int? restSeconds;

  const SportEntry({required this.id, required this.sport, required this.date,
    required this.minutes, this.durationSeconds, this.distanceKm, this.note = '', this.workoutName,
    this.kind = ActivityKind.duration, this.exercise, this.sets,
    this.repetitions, this.secondsPerSet, this.repetitionsBySet,
    this.durationBySetSeconds, this.restSeconds});

  SetUnit get setUnit => (secondsPerSet != null || durationBySetSeconds != null)
      ? SetUnit.seconds : SetUnit.repetitions;

  /// Alte Datensätze ohne Satzliste werden wie bislang als gleiche Sätze gelesen.
  List<int> get repetitionValues => repetitionsBySet != null &&
          repetitionsBySet!.length == (sets ?? 0) &&
          repetitionsBySet!.every((v) => v > 0)
      ? repetitionsBySet!
      : List<int>.filled(sets ?? 0, repetitions ?? 0);

  List<int> get durationValues => durationBySetSeconds != null &&
          durationBySetSeconds!.length == (sets ?? 0) &&
          durationBySetSeconds!.every((v) => v > 0)
      ? durationBySetSeconds!
      : List<int>.filled(sets ?? 0, secondsPerSet ?? 0);

  int get estimatedSeconds => kind == ActivityKind.duration
      ? (durationSeconds ?? minutes * 60)
      : kind == ActivityKind.kilometers
          ? 0 // Ohne Zeitangabe keine Trainingszeit schätzen.
          : (setUnit == SetUnit.repetitions ? 0
              : durationValues.fold<int>(0, (sum, seconds) => sum + seconds) +
                  ((sets ?? 1) - 1) * (restSeconds ?? 0));

  Map<String, dynamic> toJson() => {
    'id': id, 'sport': sport, 'date': date.toIso8601String(),
    'minutes': minutes, 'durationSeconds': durationSeconds, 'distanceKm': distanceKm,
    'note': note, 'workoutName': workoutName,
    'kind': kind.name, 'exercise': exercise, 'sets': sets,
    'repetitions': repetitions, 'secondsPerSet': secondsPerSet,
    'repetitionsBySet': repetitionsBySet,
    'durationBySetSeconds': durationBySetSeconds,
    'restSeconds': restSeconds,
  };

  factory SportEntry.fromJson(Map<String, dynamic> j) => SportEntry(
    id: j['id'] as String,
    sport: (j['sport'] == 'Krafttraining' ? 'Fitness' : j['sport']) as String,
    date: DateTime.parse(j['date'] as String),
    minutes: (j['minutes'] as num?)?.toInt() ?? 0,
    durationSeconds: (j['durationSeconds'] as num?)?.toInt(),
    distanceKm: (j['distanceKm'] as num?)?.toDouble(),
    note: (j['note'] ?? '') as String, workoutName: j['workoutName'] as String?,
    kind: switch (j['kind']) {
      'sets' => ActivityKind.sets,
      'kilometers' => ActivityKind.kilometers,
      _ => ActivityKind.duration,
    },
    exercise: j['exercise'] as String?,
    sets: (j['sets'] as num?)?.toInt(),
    repetitions: (j['repetitions'] as num?)?.toInt(),
    secondsPerSet: (j['secondsPerSet'] as num?)?.toInt(),
    repetitionsBySet: j['repetitionsBySet'] is List
        ? (j['repetitionsBySet'] as List).whereType<num>()
            .map((v) => v.toInt()).toList()
        : null,
    durationBySetSeconds: j['durationBySetSeconds'] is List
        ? (j['durationBySetSeconds'] as List).whereType<num>()
            .map((v) => v.toInt()).toList()
        : null,
    restSeconds: (j['restSeconds'] as num?)?.toInt(),
  );
}

/// Optionale Tageszeit einer Gewichtsmessung.
/// Ältere Einträge haben noch keine Tageszeit und bleiben unverändert lesbar.
enum WeightTimeOfDay { morning, midday, evening }

extension WeightTimeOfDayLabel on WeightTimeOfDay {
  String get label => switch (this) {
    WeightTimeOfDay.morning => 'Morgens',
    WeightTimeOfDay.midday => 'Mittags',
    WeightTimeOfDay.evening => 'Abends',
  };
}

class WeightEntry {
  final String id;
  final DateTime date;
  final double kg;
  final WeightTimeOfDay? timeOfDay;
  final String note;

  const WeightEntry({
    required this.id, required this.date, required this.kg,
    this.timeOfDay, this.note = '',
  });

  Map<String, dynamic> toJson() => {
    'id': id, 'date': date.toIso8601String(), 'kg': kg,
    'timeOfDay': timeOfDay?.name, 'note': note,
  };

  factory WeightEntry.fromJson(Map<String, dynamic> j) => WeightEntry(
    id: j['id'] as String,
    date: DateTime.parse(j['date'] as String),
    kg: (j['kg'] as num).toDouble(),
    timeOfDay: switch (j['timeOfDay']) {
      'morning' => WeightTimeOfDay.morning,
      'midday' => WeightTimeOfDay.midday,
      'evening' => WeightTimeOfDay.evening,
      _ => null,
    },
    note: j['note'] is String ? j['note'] as String : '',
  );
}

class PersonalRecord {
  final String id;
  final String title;
  final String category;
  /// Sportart für das passende Rekord-Symbol. Bei alten manuellen Rekorden null.
  final String? sport;
  final double value;
  final String unit;
  final DateTime date;
  const PersonalRecord({required this.id, required this.title, required this.category,
    required this.value, required this.unit, required this.date, this.sport});
  Map<String, dynamic> toJson() => {
    'id': id, 'title': title, 'category': category, 'value': value, 'unit': unit,
    'date': date.toIso8601String(), 'sport': sport,
  };
  factory PersonalRecord.fromJson(Map<String, dynamic> j) => PersonalRecord(
    id: j['id'] as String, title: j['title'] as String, category: j['category'] as String,
    value: (j['value'] as num).toDouble(), unit: j['unit'] as String,
    date: DateTime.parse(j['date'] as String),
    sport: j['sport'] is String && (j['sport'] as String).trim().isNotEmpty
        ? j['sport'] as String : null,
  );
}

/// Eine zeitlich begrenzte Challenge. Der Startzeitpunkt ist UTC, damit
/// Sommerzeitwechsel und ein Neustart die vergangene Dauer nicht verändern.
class ChallengeEntry {
  final String id;
  final String title;
  final DateTime startedAt;
  final int durationMinutes;

  const ChallengeEntry({required this.id, required this.title,
    required this.startedAt, required this.durationMinutes});

  Duration elapsedAt(DateTime now) {
    final elapsed = now.toUtc().difference(startedAt.toUtc());
    if (elapsed.isNegative) return Duration.zero;
    final target = Duration(minutes: durationMinutes);
    return elapsed > target ? target : elapsed;
  }

  bool isCompleteAt(DateTime now) =>
      !now.toUtc().isBefore(startedAt.toUtc().add(Duration(minutes: durationMinutes)));

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'durationMinutes': durationMinutes,
  };

  factory ChallengeEntry.fromJson(Map<String, dynamic> json) => ChallengeEntry(
    id: json['id'] as String,
    title: json['title'] as String,
    startedAt: DateTime.parse(json['startedAt'] as String).toUtc(),
    durationMinutes: (json['durationMinutes'] as num).toInt(),
  );
}

class WorkoutExercise {
  final String name;
  final int sets;
  final int reps;
  final int? secondsPerSet;
  final List<int>? repetitionsBySet;
  final List<int>? durationBySetSeconds;
  final int? restSeconds;
  final double? distanceKm;
  const WorkoutExercise({required this.name, required this.sets, required this.reps,
    this.secondsPerSet, this.repetitionsBySet, this.durationBySetSeconds,
    this.restSeconds, this.distanceKm});
  Map<String, dynamic> toJson() => {
    'name': name, 'sets': sets, 'reps': reps,
    'secondsPerSet': secondsPerSet,
    'repetitionsBySet': repetitionsBySet,
    'durationBySetSeconds': durationBySetSeconds,
    'restSeconds': restSeconds, 'distanceKm': distanceKm,
  };
  factory WorkoutExercise.fromJson(Map<String, dynamic> j) => WorkoutExercise(
    name: j['name'] as String, sets: (j['sets'] as num).toInt(),
    reps: (j['reps'] as num).toInt(),
    secondsPerSet: (j['secondsPerSet'] as num?)?.toInt(),
    repetitionsBySet: j['repetitionsBySet'] is List
        ? (j['repetitionsBySet'] as List).whereType<num>()
            .map((v) => v.toInt()).toList()
        : null,
    durationBySetSeconds: j['durationBySetSeconds'] is List
        ? (j['durationBySetSeconds'] as List).whereType<num>()
            .map((v) => v.toInt()).toList()
        : null,
    restSeconds: (j['restSeconds'] as num?)?.toInt(),
    distanceKm: (j['distanceKm'] as num?)?.toDouble(),
  );
}

class WorkoutTemplate {
  final String id;
  final String name;
  final String sport;
  final List<WorkoutExercise> exercises;
  /// Alte Vorlagen ohne kind waren immer Satz-/Intervallvorlagen.
  final ActivityKind kind;
  const WorkoutTemplate({required this.id, required this.name, required this.sport,
    required this.exercises, this.kind = ActivityKind.sets});
  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'sport': sport,
    'kind': kind.name, 'exercises': exercises.map((e) => e.toJson()).toList(),
  };
  factory WorkoutTemplate.fromJson(Map<String, dynamic> j) => WorkoutTemplate(
    id: j['id'] as String, name: j['name'] as String,
    sport: j['sport'] == 'Krafttraining' ? 'Fitness' : (j['sport'] ?? 'Fitness') as String,
    kind: switch (j['kind']) {
      'duration' => ActivityKind.duration,
      'kilometers' => ActivityKind.kilometers,
      _ => ActivityKind.sets,
    },
    exercises: (j['exercises'] as List<dynamic>)
        .map((e) => WorkoutExercise.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
  );
}

class StepPeriodSummary {
  final List<DateTime> days;
  final List<DateTime> elapsedDays;
  final int? startWeekday;
  final int sum;
  final int average;
  final int daysWithData;

  const StepPeriodSummary({
    required this.days,
    required this.elapsedDays,
    required this.startWeekday,
    required this.sum,
    required this.average,
    required this.daysWithData,
  });

  int get remainingDays => days.length - elapsedDays.length;

  int remainingDaysFor({bool includeToday = false}) =>
      remainingDays + (includeToday ? 1 : 0);
}

class FitnessStore extends ChangeNotifier {
  FitnessStore({HealthConnectReader? healthReader})
      : _healthReader = healthReader ?? HealthConnectReader();

  // Bestehenden Schlüssel beibehalten, damit Rhythm-Daten beim Update erhalten bleiben.
  static const _key = 'rhythm_fitness_v1';
  // Android-Homescreen-Widgets bekommen ausschließlich die Challenge-Daten,
  // nicht den übrigen privaten Fitness-Datensatz.
  static const MethodChannel _challengeWidgetChannel =
      MethodChannel('fitter/challenge_widget');

  Future<void> _syncChallengeWidgets() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _challengeWidgetChannel.invokeMethod<void>('setChallenges',
        challenges.map((challenge) => <String, Object>{
          'id': challenge.id,
          'title': challenge.title,
          'startedAtMs': challenge.startedAt.millisecondsSinceEpoch,
          'durationMinutes': challenge.durationMinutes,
        }).toList());
    } on MissingPluginException {
      // Unter flutter test oder vor der nativen Installation kein Android-Kanal.
    } on PlatformException catch (error) {
      debugPrint('Challenge-Widget konnte nicht aktualisiert werden: $error');
    }
  }

  final SharedPreferencesAsync _preferences = SharedPreferencesAsync();
  List<SportEntry> activities = [];
  List<WeightEntry> weights = [];
  List<PersonalRecord> records = [];
  List<WorkoutTemplate> workouts = [];
  List<ChallengeEntry> challenges = [];
  List<String> customSports = [];
  // Nur bei einer frischen Installation sind alle vier Standards aktiv.
  // Deaktivierte Standards werden dauerhaft gespeichert und sind wieder hinzufügbar.
  List<String> disabledDefaultSports = [];
  int weeklyGoal = 3;
  /// Persönliche Schnellauswahl im Zeit-Picker, in Sekunden.
  /// Bisherige fünf Vorschläge bleiben für bestehende Installationen erhalten.
  static const List<int> defaultDurationQuickOptions = [30, 60, 90, 300, 900];
  List<int> durationQuickOptions = [...defaultDurationQuickOptions];

  /// Die Reihenfolge wird bewusst nicht sortiert: sie ist im Menü bearbeitbar.
  void setDurationQuickOptions(List<int> values) {
    final valid = values.where((s) => s > 0 && s <= 35999999)
        .toSet().take(12).toList();
    if (listEquals(valid, durationQuickOptions)) return;
    durationQuickOptions = valid;
    _commit();
  }
  /// Automatischer Aktivitätseintrag ausschließlich nach vollständig
  /// abgeschlossenem Intervalltraining; standardmäßig deaktiviert.
  bool intervalAutoLogEnabled = false;
  String? intervalAutoLogSport;
  String intervalAutoLogExercise = 'Intervalltraining';
  static const MethodChannel _intervalTimerChannel =
      MethodChannel('fitter/interval_timer');
  bool _importingIntervalSessions = false;
  /// Optionale Referenzlinien im Gewichtsdiagramm (kg).
  double? weightStartKg;
  double? weightGoalKg;
  int? weightAxisMinKg;
  int? weightAxisMaxKg;
  /// Leere Auswahl = alle Messungen (auch ältere ohne Tageszeit).
  /// Ansonsten werden ausschließlich die gewählten Messzeiten angezeigt.
  Set<WeightTimeOfDay> weightChartTimeFilter = <WeightTimeOfDay>{};
  /// Letzte Auswahl im Leistungsdiagramm; bleibt nach App-Neustarts erhalten.
  String exerciseChartRange = 'month';
  String exerciseChartValueMode = 'best';
  String? exerciseChartSport;
  String? exerciseChartExercise;

  bool shouldShowWeightOnChart(WeightEntry entry) =>
      weightChartTimeFilter.isEmpty ||
      (entry.timeOfDay != null && weightChartTimeFilter.contains(entry.timeOfDay));
  List<String> progressSectionOrder = [...defaultProgressSectionOrder];
  /// Ausgeblendete Fortschrittsabschnitte bleiben in ihrer Reihenfolge.
  Set<String> hiddenProgressSections = <String>{};

  /// Health-Connect-Daten sind lokal gespeichert und unabhängig von
  /// manuellen Sporteinträgen; Schritte sind ausdrücklich keine Aktivität.
  bool healthConnectEnabled = false;
  Map<String, int> healthStepsPerDay = <String, int>{};
  Set<String> healthExcludedBikeDays = <String>{};
  DateTime? healthLastSyncAt;
  bool healthSyncBusy = false;
  String? healthSyncMessage;
  /// Start-Wochentag für die Schritt-Summe (1 = Mo .. 7 = So, null = letzte 7 Tage).
  int? stepSumStartWeekday;
  /// Optionales Gesamtziel (Schritte) für den gewählten Zeitraum.
  int? stepPeriodGoal;
  /// Ob der aktuelle Tag beim Durchschnitt pro Resttag mitgezählt wird.
  bool stepRemainingIncludeToday = false;
  final HealthConnectReader _healthReader;

  int? stepsOn(DateTime day) => healthStepsPerDay[healthDayKey(day)];
  int get stepsToday => stepsOn(DateTime.now()) ?? 0;

  /// Berechnet Tage, Summe, Durchschnitt und Label für den aktuellen Schritt-Zeitraum.
  StepPeriodSummary stepPeriodSummaryFor({
    int? startWeekday,
    DateTime? referenceDay,
  }) {
    final today = dayOnly(referenceDay ?? DateTime.now());
    final validWeekday = startWeekday != null &&
            startWeekday >= DateTime.monday &&
            startWeekday <= DateTime.sunday
        ? startWeekday
        : null;
    final List<DateTime> days;
    final List<DateTime> elapsedDays;
    if (validWeekday == null) {
      days = [
        for (var i = 6; i >= 0; i--)
          DateTime(today.year, today.month, today.day - i),
      ];
      elapsedDays = days;
    } else {
      final daysSinceStart = (today.weekday - validWeekday + 7) % 7;
      final start = DateTime(today.year, today.month, today.day - daysSinceStart);
      days = [
        for (var i = 0; i < 7; i++)
          DateTime(start.year, start.month, start.day + i),
      ];
      elapsedDays = [
        for (var i = 0; i <= daysSinceStart; i++)
          DateTime(start.year, start.month, start.day + i),
      ];
    }
    var sum = 0;
    var daysWithData = 0;
    for (final day in elapsedDays) {
      final count = stepsOn(day);
      if (count != null) {
        sum += count;
        daysWithData++;
      }
    }
    final average = daysWithData > 0 ? (sum / daysWithData).round() : 0;
    return StepPeriodSummary(
      days: days,
      elapsedDays: elapsedDays,
      startWeekday: validWeekday,
      sum: sum,
      average: average,
      daysWithData: daysWithData,
    );
  }

  StepPeriodSummary stepPeriodSummary([DateTime? referenceDay]) =>
      stepPeriodSummaryFor(
        startWeekday: stepSumStartWeekday,
        referenceDay: referenceDay,
      );

  void setStepSummarySettings({
    int? startWeekday,
    int? periodGoal,
    bool? remainingIncludeToday,
  }) {
    final validWeekday = startWeekday != null &&
            startWeekday >= DateTime.monday &&
            startWeekday <= DateTime.sunday
        ? startWeekday
        : null;
    final validGoal = periodGoal != null &&
            periodGoal >= 1 &&
            periodGoal <= 10000000
        ? periodGoal
        : null;
    final nextIncludeToday =
        remainingIncludeToday ?? stepRemainingIncludeToday;
    if (validWeekday == stepSumStartWeekday &&
        validGoal == stepPeriodGoal &&
        nextIncludeToday == stepRemainingIncludeToday) {
      return;
    }
    stepSumStartWeekday = validWeekday;
    stepPeriodGoal = validGoal;
    stepRemainingIncludeToday = nextIncludeToday;
    _commit();
  }

  AppAppearance appearance = AppAppearance.system;
  AppStartTab startTab = AppStartTab.track;
  bool loading = true;
  String? loadError;
  Future<void> _pendingWrite = Future<void>.value();
  bool _lastWriteSucceeded = true;

  List<String> get availableSports => [
    ...defaultSports.where((sport) => !disabledDefaultSports.contains(sport)),
    ...customSports,
  ];

  void _applyData(Map<String, dynamic> j) {
    weeklyGoal = ((j['weeklyGoal'] as num?)?.toInt() ?? 3).clamp(1, 7).toInt();
    if (j['durationQuickOptions'] is List) {
      durationQuickOptions = (j['durationQuickOptions'] as List)
          .whereType<num>().map((v) => v.toInt())
          .where((s) => s > 0 && s <= 35999999)
          .toSet().take(12).toList();
    }
    intervalAutoLogEnabled = j['intervalAutoLogEnabled'] == true;
    intervalAutoLogSport = (j['intervalAutoLogSport'] as String?)?.trim();
    intervalAutoLogExercise = (j['intervalAutoLogExercise'] as String?)
        ?.trim().isNotEmpty == true
        ? (j['intervalAutoLogExercise'] as String).trim()
        : 'Intervalltraining';
    weightStartKg = (j['weightStartKg'] as num?)?.toDouble();
    weightGoalKg = (j['weightGoalKg'] as num?)?.toDouble();
    weightAxisMinKg = (j['weightAxisMinKg'] as num?)?.toInt();
    weightAxisMaxKg = (j['weightAxisMaxKg'] as num?)?.toInt();
    final savedWeightTimes = (j['weightChartTimeFilter'] is List)
        ? (j['weightChartTimeFilter'] as List).whereType<String>().toSet()
        : <String>{};
    weightChartTimeFilter = WeightTimeOfDay.values
        .where((time) => savedWeightTimes.contains(time.name)).toSet();
    exerciseChartRange = j['exerciseChartRange'] == 'year' ? 'year' : 'month';
    final storedValueMode = j['exerciseChartValueMode'];
    exerciseChartValueMode = storedValueMode == 'average' || storedValueMode == 'sum'
        ? storedValueMode as String : 'best';
    final storedSport = j['exerciseChartSport'];
    final storedExercise = j['exerciseChartExercise'];
    exerciseChartSport = storedSport is String && storedSport.trim().isNotEmpty
        ? storedSport : null;
    exerciseChartExercise = storedExercise is String && storedExercise.trim().isNotEmpty
        ? storedExercise : null;
    if (weightAxisMinKg == null || weightAxisMaxKg == null ||
        weightAxisMinKg! >= weightAxisMaxKg!) {
      weightAxisMinKg = null;
      weightAxisMaxKg = null;
    }
    healthConnectEnabled = j['healthConnectEnabled'] == true;
    healthExcludedBikeDays = (j['healthExcludedBikeDays'] as List? ?? [])
        .whereType<String>().toSet();
    healthStepsPerDay = (j['healthStepsPerDay'] is Map)
        ? (j['healthStepsPerDay'] as Map).map<String, int>((key, value) =>
            MapEntry(key.toString(), (value as num).toInt()))
        : <String, int>{};
    healthLastSyncAt = DateTime.tryParse(
      j['healthLastSyncAt'] as String? ?? '');
    final savedStepStart = (j['stepSumStartWeekday'] as num?)?.toInt();
    stepSumStartWeekday = savedStepStart != null &&
            savedStepStart >= DateTime.monday &&
            savedStepStart <= DateTime.sunday
        ? savedStepStart
        : null;
    final savedStepGoal = (j['stepPeriodGoal'] as num?)?.toInt();
    stepPeriodGoal = savedStepGoal != null &&
            savedStepGoal >= 1 &&
            savedStepGoal <= 10000000
        ? savedStepGoal
        : null;
    stepRemainingIncludeToday = j['stepRemainingIncludeToday'] == true;
    hiddenProgressSections = (j['hiddenProgressSections'] as List? ?? [])
        .whereType<String>()
        .where(defaultProgressSectionOrder.contains).toSet();
    final savedSections = (j['progressSectionOrder'] as List<dynamic>? ?? [])
        .whereType<String>()
        .where(defaultProgressSectionOrder.contains)
        .toSet().toList();
    // Den neuen Challenge-Bereich bei bestehenden Anordnungen direkt
    // hinter Übungen einsetzen, die übrige Reihenfolge beibehalten.
    if (savedSections.isNotEmpty && !savedSections.contains('challenges')) {
      final exerciseIndex = savedSections.indexOf('exercises');
      savedSections.insert(exerciseIndex < 0
          ? savedSections.length : exerciseIndex + 1, 'challenges');
    }
    // Den neuen Schritt-Bereich bei bestehenden Nutzern nach 'Deine Woche'
    // einfügen, ohne die selbst festgelegte Reihenfolge zurückzusetzen.
    if (savedSections.isNotEmpty && !savedSections.contains('steps')) {
      final weekIndex = savedSections.indexOf('week');
      savedSections.insert(weekIndex < 0 ? savedSections.length
          : weekIndex + 1, 'steps');
    }
    progressSectionOrder = [
      ...savedSections,
      ...defaultProgressSectionOrder.where((id) => !savedSections.contains(id)),
    ];
    // Alte Light-/Dark-Einstellung übernehmen, wenn noch kein Dropdown-Wert existiert.
    appearance = switch (j['appearance']) {
      'light' => AppAppearance.light,
      'dark' => AppAppearance.dark,
      'system' => AppAppearance.system,
      _ => j.containsKey('darkMode')
          ? (j['darkMode'] == true ? AppAppearance.dark : AppAppearance.light)
          : AppAppearance.system,
    };
    startTab = switch (j['startTab']) {
      'progress' => AppStartTab.progress,
      'workouts' => AppStartTab.workouts,
      _ => AppStartTab.track,
    };
    disabledDefaultSports = (j['disabledDefaultSports'] as List<dynamic>? ?? [])
        .whereType<String>()
        .where((s) => defaultSports.contains(s))
        .toSet().toList();
    customSports = (j['customSports'] as List<dynamic>? ?? [])
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && !defaultSports.any((d) => d.toLowerCase() == s.toLowerCase()))
        .toSet().toList();
    activities = (j['activities'] as List<dynamic>? ?? [])
        .map((e) => SportEntry.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    weights = (j['weights'] as List<dynamic>? ?? [])
        .map((e) => WeightEntry.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    records = (j['records'] as List<dynamic>? ?? [])
        .map((e) => PersonalRecord.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    workouts = (j['workouts'] as List<dynamic>? ?? [])
        .map((e) => WorkoutTemplate.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    challenges = (j['challenges'] as List<dynamic>? ?? [])
        .map((e) => ChallengeEntry.fromJson(Map<String, dynamic>.from(e as Map)))
        .where((challenge) => challenge.durationMinutes > 0 && challenge.title.trim().isNotEmpty)
        .toList();
    // Einmalige Übernahme alter Sportarten. Nach einem expliziten Entfernen
    // dürfen sie bei späteren Starts NICHT wieder automatisch erscheinen.
    if (!j.containsKey('customSports')) {
      for (final sport in [...activities.map((e) => e.sport), ...workouts.map((e) => e.sport)]) {
        if (!availableSports.any((s) => s.toLowerCase() == sport.toLowerCase())) {
          customSports.add(sport);
        }
      }
    }
  }

  bool _restoring = false;

  Future<String> createBackup() async {
    if (loading || loadError != null || _restoring || healthSyncBusy ||
        _importingIntervalSessions) {
      throw StateError('Daten noch nicht bereit. Bitte erneut versuchen.');
    }
    await importCompletedIntervalSessions();
    final prefs = await SharedPreferences.getInstance();
    return FitnessBackup._encode(_snapshot(), prefs);
  }

  Future<void> restoreBackup(FitnessBackup backup) async {
    if (loading || _restoring || healthSyncBusy || _importingIntervalSessions) {
      throw StateError('Synchronisierung läuft. Bitte erneut versuchen.');
    }
    _restoring = true;
    try {
      await _pendingWrite;
      final prefs = await SharedPreferences.getInstance();
      final previous = FitnessBackup._readTimer(prefs);
      try {
        await FitnessBackup._writeTimer(prefs, backup._timer);
        await _preferences.setString(_key, jsonEncode(backup._data));
      } catch (_) {
        await FitnessBackup._writeTimer(prefs, previous);
        rethrow;
      }
      _applyData(backup._data);
      loadError = null;
      healthSyncMessage = null;
      _lastWriteSucceeded = true;
      notifyListeners();
      await _syncChallengeWidgets();
    } finally {
      _restoring = false;
    }
  }

  Future<void> load() async {
    try {
      final raw = await _preferences.getString(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        _applyData(j);
      }
    } catch (e) {
      loadError = 'Daten konnten nicht geladen werden: $e';
    } finally {
      loading = false;
      notifyListeners();
      // Nach einem Update oder einer Neuinstallation die Widget-Auswahl füllen.
      _syncChallengeWidgets();
      // Native Abschlüsse werden auch dann nachgetragen, wenn Flutter während
      // des letzten Intervalls nicht geöffnet war.
      await importCompletedIntervalSessions();
      // Nur nach einer bereits erteilten Berechtigung, nie ungefragt fragen.
      if (healthConnectEnabled) unawaited(syncHealthConnect());
    }
  }

  Map<String, dynamic> _snapshot() => {
      'weeklyGoal': weeklyGoal,
      'durationQuickOptions': durationQuickOptions,
      'intervalAutoLogEnabled': intervalAutoLogEnabled,
      'intervalAutoLogSport': intervalAutoLogSport,
      'intervalAutoLogExercise': intervalAutoLogExercise,
      'weightStartKg': weightStartKg,
      'weightGoalKg': weightGoalKg,
      'weightAxisMinKg': weightAxisMinKg,
      'weightAxisMaxKg': weightAxisMaxKg,
      'weightChartTimeFilter': weightChartTimeFilter.map((time) => time.name).toList(),
      'exerciseChartRange': exerciseChartRange,
      'exerciseChartValueMode': exerciseChartValueMode,
      'exerciseChartSport': exerciseChartSport,
      'exerciseChartExercise': exerciseChartExercise,
      'progressSectionOrder': progressSectionOrder,
      'hiddenProgressSections': hiddenProgressSections.toList(),
      'healthConnectEnabled': healthConnectEnabled,
      'healthStepsPerDay': healthStepsPerDay,
      'healthExcludedBikeDays': healthExcludedBikeDays.toList(),
      'healthLastSyncAt': healthLastSyncAt?.toIso8601String(),
      'stepSumStartWeekday': stepSumStartWeekday,
      'stepPeriodGoal': stepPeriodGoal,
      'stepRemainingIncludeToday': stepRemainingIncludeToday,
      'appearance': appearance.name,
      'startTab': startTab.name,
      'customSports': customSports,
      'disabledDefaultSports': disabledDefaultSports,
      'activities': activities.map((e) => e.toJson()).toList(),
      'weights': weights.map((e) => e.toJson()).toList(),
      'records': records.map((e) => e.toJson()).toList(),
      'workouts': workouts.map((e) => e.toJson()).toList(),
      'challenges': challenges.map((e) => e.toJson()).toList(),
    };

  void _commit() {
    notifyListeners();
    final payload = jsonEncode(_snapshot());
    _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _preferences.setString(_key, payload);
        _lastWriteSucceeded = true;
      } catch (error) {
        _lastWriteSucceeded = false;
        debugPrint('Speichern fehlgeschlagen: $error');
      }
    });
  }

  void setIntervalAutoLog({bool? enabled, String? sport, String? exercise}) {
    final nextEnabled = enabled ?? intervalAutoLogEnabled;
    final nextSport = sport ?? intervalAutoLogSport;
    final nextExercise = exercise ?? intervalAutoLogExercise;
    if (nextEnabled == intervalAutoLogEnabled &&
        nextSport == intervalAutoLogSport &&
        nextExercise == intervalAutoLogExercise) return;
    intervalAutoLogEnabled = nextEnabled;
    intervalAutoLogSport = nextSport;
    intervalAutoLogExercise = nextExercise;
    _commit();
  }

  /// Liest abgeschlossene Trainingseinheiten aus der nativen Warteschlange.
  /// Die ID ist stabil: wiederholtes Importieren legt keine Duplikate an.
  /// Erst nach dem Schreiben der Fitness-Daten wird der native Eintrag quittiert.
  Future<void> importCompletedIntervalSessions() async {
    if (_restoring || loading || _importingIntervalSessions || kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) return;
    _importingIntervalSessions = true;
    try {
      final raw = await _intervalTimerChannel.invokeMethod<String>(
          'getCompletedSessions');
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final handled = <String>[];
      var changed = false;
      for (final item in decoded) {
        if (item is! Map) continue;
        final session = Map<String, dynamic>.from(item);
        final id = session['id'] as String?;
        final sport = session['sport'] as String?;
        final exercise = session['exercise'] as String?;
        final endMs = (session['completedAtMs'] as num?)?.toInt();
        final work = (session['work'] as num?)?.toInt() ?? 0;
        final rest = (session['rest'] as num?)?.toInt() ?? 0;
        final rounds = (session['rounds'] as num?)?.toInt() ?? 0;
        if (id == null || id.isEmpty || sport == null || sport.trim().isEmpty ||
            exercise == null || exercise.trim().isEmpty || endMs == null ||
            work < 1 || work > 3600 || rest < 0 || rest > 3600 ||
            rounds < 1 || rounds > 200) continue;
        final entryId = 'interval_$id';
        if (!activities.any((entry) => entry.id == entryId)) {
          final activeSeconds = work * rounds + rest * (rounds - 1);
          activities = [...activities, SportEntry(
            id: entryId,
            sport: sport.trim(),
            date: DateTime.fromMillisecondsSinceEpoch(endMs),
            minutes: (activeSeconds / 60).ceil(),
            durationSeconds: activeSeconds,
            kind: ActivityKind.sets,
            exercise: exercise.trim(),
            sets: rounds,
            secondsPerSet: work,
            restSeconds: rest,
            note: 'Automatisch vom Intervall-Timer eingetragen',
          )];
          changed = true;
        }
        handled.add(id);
      }
      if (changed || !_lastWriteSucceeded) {
        _commit();
        await _pendingWrite;
        // Nicht quittieren, solange der Eintrag nicht dauerhaft gespeichert ist.
        if (!_lastWriteSucceeded) return;
      } else if (handled.isNotEmpty) {
        // Eventuell noch ausstehende Schreibvorgänge erst abschließen.
        await _pendingWrite;
        if (!_lastWriteSucceeded) return;
      }
      if (handled.isNotEmpty) {
        await _intervalTimerChannel.invokeMethod<void>(
          'ackCompletedSessions', <String, Object>{'ids': handled});
      }
    } on MissingPluginException {
      // Android-Integration steht bei Tests und anderen Plattformen nicht bereit.
    } on PlatformException catch (error) {
      debugPrint('Intervall-Abschlüsse konnten nicht übernommen werden: $error');
    } on FormatException catch (error) {
      debugPrint('Ungültige gespeicherte Timer-Abschlüsse: $error');
    } finally {
      _importingIntervalSessions = false;
    }
  }

  void setAppearance(AppAppearance value) {
    if (appearance == value) return;
    appearance = value;
    _commit();
  }

  void setStartTab(AppStartTab value) {
    if (startTab == value) return;
    startTab = value;
    _commit();
  }

  /// Gibt auch zuvor entfernte Standard-Sportarten wieder frei.
  /// false bei leerem Namen oder bereits aktivierter Sportart.
  bool addSport(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    for (final standard in defaultSports) {
      if (standard.toLowerCase() == trimmed.toLowerCase()) {
        if (!disabledDefaultSports.contains(standard)) return false;
        disabledDefaultSports = [...disabledDefaultSports.where((s) => s != standard)];
        _commit();
        return true;
      }
    }
    if (availableSports.any((e) => e.toLowerCase() == trimmed.toLowerCase())) {
      return false;
    }
    customSports = [...customSports, trimmed];
    _commit();
    return true;
  }

  /// Das Entfernen verändert nur die Auswahl, nicht die gespeicherten Einträge.
  /// Auch die vier Standard-Sportarten können entfernt werden.
  void removeSport(String name) {
    if (defaultSports.contains(name)) {
      if (disabledDefaultSports.contains(name)) return;
      disabledDefaultSports = [...disabledDefaultSports, name];
    } else {
      if (!customSports.contains(name)) return;
      customSports = customSports.where((s) => s != name).toList();
    }
    _commit();
  }

  /// Anzahl aufeinanderfolgender Kalenderwochen mit mind. einer Einheit
  /// dieser Sportart. Die aktuelle oder – solange noch keine Aktivität
  /// stattfand – die vorige Woche darf die letzte Woche der Serie sein.
  int weeklyStreakForSport(String sport, {DateTime? referenceDate}) =>
      calculateWeeklySportStreak(activities, sport, referenceDate: referenceDate);

  void setWeeklyGoal(int value) { weeklyGoal = value.clamp(1, 7).toInt(); _commit(); }

  void setProgressSectionVisible(String id, {required bool visible}) {
    if (!defaultProgressSectionOrder.contains(id)) return;
    if (visible) {
      hiddenProgressSections.remove(id);
    } else {
      hiddenProgressSections.add(id);
    }
    _commit();
  }

  /// Die Berechtigungsabfrage startet ausschließlich auf Knopfdruck.
  Future<void> connectHealthConnect() async {
    if (healthSyncBusy) return;
    healthSyncBusy = true;
    healthSyncMessage = null;
    notifyListeners();
    try {
      if (!await _healthReader.isAvailable()) {
        healthSyncMessage = 'Health Connect ist nicht verfügbar. '
            'Bitte in Android einrichten oder installieren.';
        return;
      }
      if (!await _healthReader.requestAccess()) {
        healthSyncMessage = 'Zugriff nicht erteilt. Bitte Schritte, '
            'Trainingseinheiten und Entfernung freigeben.';
        return;
      }
      healthConnectEnabled = true;
      _commit();
    } catch (error) {
      healthSyncMessage = 'Verbindung fehlgeschlagen: $error';
      return;
    } finally {
      healthSyncBusy = false;
      notifyListeners();
    }
    await syncHealthConnect(force: true);
  }

  void disableHealthConnect() {
    healthConnectEnabled = false;
    healthSyncMessage = 'Synchronisierung pausiert. Bereits importierte '
        'Tageswerte und Radfahrten bleiben erhalten.';
    _commit();
  }

  /// Synchronisierung beim Start/Fortsetzen mit 15-Minuten-Abstand.
  /// Manuell geänderte Aktivitäten werden nicht angefasst.
  Future<void> syncHealthConnect({
    bool force = false,
    bool requestPermissionsIfNeeded = false,
  }) async {
    if (_restoring || loading || !healthConnectEnabled || healthSyncBusy || kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    if (!force && healthLastSyncAt != null &&
        DateTime.now().difference(healthLastSyncAt!) <
            const Duration(minutes: 15)) {
      return;
    }
    healthSyncBusy = true;
    healthSyncMessage = 'Health Connect wird synchronisiert …';
    notifyListeners();
    try {
      if (!await _healthReader.isAvailable()) {
        healthSyncMessage = 'Health Connect ist auf diesem Gerät nicht verfügbar.';
        return;
      }
      var access = await _healthReader.checkAccess();
      if (!access.hasAll && requestPermissionsIfNeeded) {
        await _healthReader.requestAccess();
        access = await _healthReader.checkAccess();
      }
      if (!access.hasAny) {
        healthSyncMessage = 'Health-Connect-Zugriff fehlt. Bitte über '
            '„Berechtigungen prüfen“ erneut freigeben.';
        return;
      }
      final snapshot = await _healthReader.readRecent(access: access);
      if (snapshot.stepsSynced) {
        final freshSteps = <String, int>{
          for (final item in snapshot.steps.entries)
            healthDayKey(item.key): item.value,
        };
        healthStepsPerDay = {...healthStepsPerDay, ...freshSteps};
      }
      if (snapshot.workoutsSynced) {
        // Eine stabile ID pro Tag verhindert Dubletten auch nach Neustarts.
        // Bestehende manuelle Fahrten bleiben separat erhalten.
        final updated = <SportEntry>[
          for (final entry in activities)
            if (!(entry.id.startsWith('healthconnect_bike_') &&
                !dayOnly(entry.date).isBefore(snapshot.startDay) &&
                !dayOnly(entry.date).isAfter(snapshot.endDay)))
              entry,
          for (final day in snapshot.cycling.keys)
            if (snapshot.cycling[day]!.kilometers > 0 &&
                !healthExcludedBikeDays.contains(healthDayKey(day)))
              SportEntry(
                id: 'healthconnect_bike_${healthDayKey(day)}',
                sport: 'Radfahren',
                date: DateTime(day.year, day.month, day.day, 12),
                minutes: (snapshot.cycling[day]!.seconds / 60).ceil(),
                durationSeconds: snapshot.cycling[day]!.seconds,
                distanceKm: snapshot.cycling[day]!.kilometers,
                kind: ActivityKind.kilometers,
                exercise: 'Radfahren',
                note: '${snapshot.cycling[day]!.rideCount} Fahrt(en) '
                    'aus Health Connect zusammengefasst',
              ),
        ];
        activities = updated;
      }
      if (!snapshot.stepsSynced && !snapshot.workoutsSynced) {
        healthSyncMessage = 'Health Connect konnte keine Daten lesen. '
            'Bitte Berechtigungen prüfen.';
        return;
      }
      healthLastSyncAt = DateTime.now();
      if (!access.workouts) {
        healthSyncMessage = 'Schritte synchronisiert (heute: ${formatSteps(stepsToday)}). '
            'Für Radtouren bitte auch Training, Distanz und Kalorien freigeben.';
      } else if (!access.steps) {
        healthSyncMessage = 'Radtouren synchronisiert. '
            'Für Schritte bitte auch Schritt-Freigabe aktivieren.';
      } else if (snapshot.ridesWithoutDistance > 0) {
        healthSyncMessage = 'Synchronisiert (heute: ${formatSteps(stepsToday)} Schritte). '
            '${snapshot.ridesWithoutDistance} Radtour(en) ohne Kilometer übersprungen.';
      } else {
        healthSyncMessage =
            'Schritte und Radtouren synchronisiert (heute: ${formatSteps(stepsToday)} Schritte).';
      }
      _commit();
      await _pendingWrite;
    } catch (error) {
      healthSyncMessage = 'Health Connect: Synchronisierung fehlgeschlagen: $error';
      debugPrint(healthSyncMessage);
    } finally {
      healthSyncBusy = false;
      notifyListeners();
    }
  }

  /// Reihenfolge der kompletten Fortschrittsabschnitte dauerhaft speichern.
  void reorderProgressSections(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= progressSectionOrder.length ||
        newIndex < 0 || newIndex > progressSectionOrder.length) return;
    if (newIndex > oldIndex) newIndex--;
    if (oldIndex == newIndex) return;
    final reordered = [...progressSectionOrder];
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    progressSectionOrder = reordered;
    _commit();
  }
  void saveActivity(SportEntry value) {
    activities = [...activities.where((e) => e.id != value.id), value]; _commit();
  }
  void deleteActivity(String id) {
    if (id.startsWith('healthconnect_bike_')) {
      // Eine bewusst entfernte importierte Aktivität nicht beim nächsten
      // Öffnen ungefragt wieder anlegen.
      healthExcludedBikeDays.add(id.substring('healthconnect_bike_'.length));
    }
    activities = activities.where((e) => e.id != id).toList(); _commit();
  }
  /// Beide Referenzlinien können unabhängig gesetzt oder entfernt werden.
  void setWeightReferenceLines({double? startKg, double? goalKg}) {
    if (weightStartKg == startKg && weightGoalKg == goalKg) return;
    weightStartKg = startKg;
    weightGoalKg = goalKg;
    _commit();
  }

  /// Eine optionale feste Y-Achsen-Spanne. Ohne Werte bleibt sie automatisch.
  void setWeightAxisRange({int? minKg, int? maxKg}) {
    if ((minKg == null) != (maxKg == null)) return;
    if (minKg != null && (minKg < 1 || maxKg! > 1000 || minKg >= maxKg)) return;
    if (weightAxisMinKg == minKg && weightAxisMaxKg == maxKg) return;
    weightAxisMinKg = minKg;
    weightAxisMaxKg = maxKg;
    _commit();
  }

  void setExerciseChartRange(String value) {
    if ((value != 'month' && value != 'year') || exerciseChartRange == value) return;
    exerciseChartRange = value;
    _commit();
  }

  void setExerciseChartValueMode(String value) {
    if (value != 'best' && value != 'average' && value != 'sum') return;
    if (exerciseChartValueMode == value) return;
    exerciseChartValueMode = value;
    _commit();
  }

  void setExerciseChartSelection({required String sport, required String exercise}) {
    if (sport.trim().isEmpty || exercise.trim().isEmpty) return;
    if (exerciseChartSport == sport && exerciseChartExercise == exercise) return;
    exerciseChartSport = sport;
    exerciseChartExercise = exercise;
    _commit();
  }

  void setWeightChartTimeFilter(Set<WeightTimeOfDay> selected) {
    if (setEquals(weightChartTimeFilter, selected)) return;
    weightChartTimeFilter = Set<WeightTimeOfDay>.of(selected);
    _commit();
  }

  void saveWeight(WeightEntry value) {
    weights = [...weights.where((e) => e.id != value.id), value]; _commit();
  }
  void deleteWeight(String id) {
    weights = weights.where((e) => e.id != id).toList(); _commit();
  }
  void saveRecord(PersonalRecord value) {
    records = [...records.where((e) => e.id != value.id), value]; _commit();
  }
  void deleteRecord(String id) {
    records = records.where((e) => e.id != id).toList(); _commit();
  }
  void saveChallenge(ChallengeEntry entry) {
    if (entry.title.trim().isEmpty || entry.durationMinutes <= 0) return;
    challenges = [...challenges.where((e) => e.id != entry.id), entry];
    _commit();
    _syncChallengeWidgets();
  }

  void deleteChallenge(String id) {
    challenges = challenges.where((e) => e.id != id).toList();
    _commit();
    _syncChallengeWidgets();
  }

  void saveWorkout(WorkoutTemplate value) {
    workouts = [...workouts.where((e) => e.id != value.id), value]; _commit();
  }
  void deleteWorkout(String id) {
    workouts = workouts.where((e) => e.id != id).toList(); _commit();
  }

  List<SportEntry> get sortedActivities => [...activities]
    ..sort((a, b) => b.date.compareTo(a.date));
  List<WeightEntry> get sortedWeights => [...weights]
    ..sort((a, b) => a.date.compareTo(b.date));
  List<PersonalRecord> get sortedRecords => [...records]
    ..sort((a, b) => b.date.compareTo(a.date));

  /// Bestleistungen werden aus den aktuell gespeicherten Aktivitäten und
  /// Health-Connect-Tageswerten berechnet. Sie sind keine manuell editierbaren
  /// Rekorde und werden deshalb nicht zusätzlich in SharedPreferences abgelegt.
  /// Beim Ändern oder Löschen der Quelle wird die Bestleistung neu ermittelt.
  List<PersonalRecord> get automaticRecords {
    final best = <String, PersonalRecord>{};

    void consider({required String key, required String title,
      required String category, required double value, required String unit,
      required DateTime date, String? sport, bool lowestWins = false}) {
      if (!value.isFinite || value <= 0) return;
      final previous = best[key];
      if (previous != null) {
        if (lowestWins ? previous.value < value : previous.value > value) return;
        // Bei identischer Leistung gilt der zeitlich erste Rekord.
        if (previous.value == value && !date.isBefore(previous.date)) return;
      }
      best[key] = PersonalRecord(
        id: 'automatic:$key', title: title, category: category,
        value: value, unit: unit, date: date, sport: sport);
    }

    for (final activity in activities) {
      final sport = activity.sport.trim();
      final exercise = activity.exercise?.trim();
      final label = exercise == null || exercise.isEmpty ? sport : exercise;
      // Identisch angezeigte Übungen müssen denselben Rekord-Schlüssel
      // bekommen, auch wenn sie verschiedenen Sportarten zugeordnet sind.
      // Sonst entstehen optisch doppelte Rekorde (z. B. Intervallläufe).
      final keyName = label.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

      if (activity.kind == ActivityKind.sets) {
        if (activity.setUnit == SetUnit.repetitions) {
          for (final repetitions in activity.repetitionValues) {
            consider(key: 'reps:$keyName', title: 'Meiste Wdh.: $label',
              category: sport, value: repetitions.toDouble(), unit: 'Wdh.',
              date: activity.date, sport: sport);
          }
        } else {
          for (final seconds in activity.durationValues) {
            consider(key: 'interval:$keyName',
              title: 'Längstes Intervall: $label', category: 'Zeit',
              value: seconds.toDouble(), unit: 's', date: activity.date,
              sport: sport);
          }
        }
      }

      if (activity.kind == ActivityKind.kilometers &&
          activity.distanceKm != null) {
        final cycling = sport.toLowerCase() == 'radfahren';
        consider(key: 'distance:$sport',
          title: cycling ? 'Weiteste Radstrecke' : 'Weiteste Strecke: $sport',
          category: sport, value: activity.distanceKm!, unit: 'km',
          date: activity.date, sport: sport);
      }

      if (activity.kind == ActivityKind.duration &&
          activity.estimatedSeconds > 0) {
        consider(key: 'duration:$keyName', title: 'Längste Dauer: $label',
          category: 'Zeit', value: activity.estimatedSeconds.toDouble(),
          unit: 's', date: activity.date, sport: sport);
      }
    }

    for (final item in healthStepsPerDay.entries) {
      final day = DateTime.tryParse(item.key);
      if (day == null) continue;
      consider(key: 'steps:day', title: 'Meiste Schritte an einem Tag',
        category: 'Schritte', value: item.value.toDouble(),
        unit: 'Schritte', date: day, sport: 'Schritte');
    }

    // Nur tatsächlich gespeicherte Messwerte zählen (keine Start-/Zielwerte
    // und unabhängig vom Tageszeitfilter des Gewichtsdiagramms).
    for (final entry in weights) {
      consider(key: 'weight:max', title: 'Höchstes Gewicht',
        category: 'Gewicht', value: entry.kg, unit: 'kg',
        date: entry.date, sport: 'Gewicht');
      consider(key: 'weight:min', title: 'Niedrigstes Gewicht',
        category: 'Gewicht', value: entry.kg, unit: 'kg',
        date: entry.date, sport: 'Gewicht', lowestWins: true);
    }

    // Neuere gleichwertige Leistungen und die wichtigsten Alltagsrekorde
    // werden zuerst angezeigt; bei identischen Werten gewinnt das frühere Datum.
    return best.values.toList()..sort((a, b) {
      final dateOrder = b.date.compareTo(a.date);
      if (dateOrder != 0) return dateOrder;
      return a.title.compareTo(b.title);
    });
  }

  int get thisWeekSessions {
    final today = dayOnly(DateTime.now());
    final start = startOfWeek(today);
    return activities.where((e) => !dayOnly(e.date).isBefore(start) &&
        !dayOnly(e.date).isAfter(today)).length;
  }
  int get thisWeekSeconds {
    final today = dayOnly(DateTime.now());
    final start = startOfWeek(today);
    return activities.where((e) => !dayOnly(e.date).isBefore(start) &&
        !dayOnly(e.date).isAfter(today)).fold<int>(0, (sum, e) => sum + e.estimatedSeconds);
  }
  int get thisWeekMinutes => (thisWeekSeconds / 60).ceil();
  Set<DateTime> get activeDays => activities.map((e) => dayOnly(e.date)).toSet();

  int get currentStreak {
    final days = activeDays;
    var date = dayOnly(DateTime.now());
    if (!days.contains(date)) date = DateTime(date.year, date.month, date.day - 1);
    var count = 0;
    while (days.contains(date)) {
      count++;
      date = DateTime(date.year, date.month, date.day - 1);
    }
    return count;
  }
  int get longestStreak {
    final days = activeDays.toList()..sort();
    int best = 0, run = 0;
    DateTime? previous;
    for (final date in days) {
      if (previous != null && sameDay(date, DateTime(previous.year, previous.month, previous.day + 1))) {
        run++;
      } else { run = 1; }
      if (run > best) best = run;
      previous = date;
    }
    return best;
  }
}

/// Reine Funktion für Sportarten-Wochenserien; mehrere Einheiten in derselben
/// Woche zählen nur einmal. Zukünftige Aktivitäten zählen nicht mit.
int calculateWeeklySportStreak(List<SportEntry> entries, String sport,
    {DateTime? referenceDate}) {
  final today = dayOnly(referenceDate ?? DateTime.now());
  final currentWeek = startOfWeek(today);
  final trainedWeeks = entries
      .where((entry) => entry.sport == sport && !dayOnly(entry.date).isAfter(today))
      .map((entry) => startOfWeek(entry.date))
      .toSet();
  var week = currentWeek;
  if (!trainedWeeks.contains(week)) {
    week = DateTime(week.year, week.month, week.day - 7);
  }
  var streak = 0;
  while (trainedWeeks.contains(week)) {
    streak++;
    week = DateTime(week.year, week.month, week.day - 7);
  }
  return streak;
}
