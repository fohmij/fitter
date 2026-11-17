import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Zeigt Kilometer ohne künstliches Runden auf eine Nachkommastelle an.
String formatDistanceKm(double km) {
  final value = km.toString();
  return (value.endsWith('.0') ? value.substring(0, value.length - 2) : value)
      .replaceAll('.', ',');
}

String newId() => DateTime.now().microsecondsSinceEpoch.toString();
DateTime dayOnly(DateTime date) => DateTime(date.year, date.month, date.day);
bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
DateTime startOfWeek(DateTime day) => DateTime(day.year, day.month, day.day - day.weekday + 1);

/// Nur diese vier Sportarten erscheinen bei einer frischen Installation.
const defaultSports = <String>['Fitness', 'Radfahren', 'Schwimmen', 'Laufen'];

/// Stabile IDs, damit sich die Reihenfolge bei späteren Updates übernehmen lässt.
const defaultProgressSectionOrder = <String>[
  'rhythm', 'week', 'recent', 'exercises', 'challenges', 'weight', 'records',
];

enum AppAppearance { system, light, dark }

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
  final int? restSeconds;

  const SportEntry({required this.id, required this.sport, required this.date,
    required this.minutes, this.durationSeconds, this.distanceKm, this.note = '', this.workoutName,
    this.kind = ActivityKind.duration, this.exercise, this.sets,
    this.repetitions, this.secondsPerSet, this.restSeconds});

  SetUnit get setUnit => secondsPerSet != null ? SetUnit.seconds : SetUnit.repetitions;
  int get estimatedSeconds => kind == ActivityKind.duration
      ? (durationSeconds ?? minutes * 60)
      : kind == ActivityKind.kilometers
          ? 0 // Ohne Zeitangabe keine Trainingszeit schätzen.
          : (secondsPerSet == null ? 0 : (sets ?? 0) * secondsPerSet! +
              ((sets ?? 1) - 1) * (restSeconds ?? 0));

  Map<String, dynamic> toJson() => {
    'id': id, 'sport': sport, 'date': date.toIso8601String(),
    'minutes': minutes, 'durationSeconds': durationSeconds, 'distanceKm': distanceKm,
    'note': note, 'workoutName': workoutName,
    'kind': kind.name, 'exercise': exercise, 'sets': sets,
    'repetitions': repetitions, 'secondsPerSet': secondsPerSet,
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
  final double value;
  final String unit;
  final DateTime date;
  const PersonalRecord({required this.id, required this.title, required this.category,
    required this.value, required this.unit, required this.date});
  Map<String, dynamic> toJson() => {
    'id': id, 'title': title, 'category': category, 'value': value, 'unit': unit,
    'date': date.toIso8601String(),
  };
  factory PersonalRecord.fromJson(Map<String, dynamic> j) => PersonalRecord(
    id: j['id'] as String, title: j['title'] as String, category: j['category'] as String,
    value: (j['value'] as num).toDouble(), unit: j['unit'] as String,
    date: DateTime.parse(j['date'] as String),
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
  final int? restSeconds;
  final double? distanceKm;
  const WorkoutExercise({required this.name, required this.sets, required this.reps,
    this.secondsPerSet, this.restSeconds, this.distanceKm});
  Map<String, dynamic> toJson() => {
    'name': name, 'sets': sets, 'reps': reps,
    'secondsPerSet': secondsPerSet, 'restSeconds': restSeconds,
    'distanceKm': distanceKm,
  };
  factory WorkoutExercise.fromJson(Map<String, dynamic> j) => WorkoutExercise(
    name: j['name'] as String, sets: (j['sets'] as num).toInt(),
    reps: (j['reps'] as num).toInt(),
    secondsPerSet: (j['secondsPerSet'] as num?)?.toInt(),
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

class FitnessStore extends ChangeNotifier {
  // Bestehenden Schlüssel beibehalten, damit Rhythm-Daten beim Update erhalten bleiben.
  static const _key = 'rhythm_fitness_v1';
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
  /// Optionale Referenzlinien im Gewichtsdiagramm (kg).
  double? weightStartKg;
  double? weightGoalKg;
  List<String> progressSectionOrder = [...defaultProgressSectionOrder];
  AppAppearance appearance = AppAppearance.system;
  bool loading = true;
  String? loadError;
  Future<void> _pendingWrite = Future<void>.value();

  List<String> get availableSports => [
    ...defaultSports.where((sport) => !disabledDefaultSports.contains(sport)),
    ...customSports,
  ];

  Future<void> load() async {
    try {
      final raw = await _preferences.getString(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        weeklyGoal = ((j['weeklyGoal'] as num?)?.toInt() ?? 3).clamp(1, 7).toInt();
        weightStartKg = (j['weightStartKg'] as num?)?.toDouble();
        weightGoalKg = (j['weightGoalKg'] as num?)?.toDouble();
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
    } catch (e) {
      loadError = 'Daten konnten nicht geladen werden: $e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void _commit() {
    notifyListeners();
    final payload = jsonEncode({
      'weeklyGoal': weeklyGoal,
      'weightStartKg': weightStartKg,
      'weightGoalKg': weightGoalKg,
      'progressSectionOrder': progressSectionOrder,
      'appearance': appearance.name,
      'customSports': customSports,
      'disabledDefaultSports': disabledDefaultSports,
      'activities': activities.map((e) => e.toJson()).toList(),
      'weights': weights.map((e) => e.toJson()).toList(),
      'records': records.map((e) => e.toJson()).toList(),
      'workouts': workouts.map((e) => e.toJson()).toList(),
      'challenges': challenges.map((e) => e.toJson()).toList(),
    });
    _pendingWrite = _pendingWrite.then((_) async {
      await _preferences.setString(_key, payload);
    }).catchError((Object error) {
      debugPrint('Speichern fehlgeschlagen: $error');
    });
  }

  void setAppearance(AppAppearance value) {
    if (appearance == value) return;
    appearance = value;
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
    activities = activities.where((e) => e.id != id).toList(); _commit();
  }
  /// Beide Referenzlinien können unabhängig gesetzt oder entfernt werden.
  void setWeightReferenceLines({double? startKg, double? goalKg}) {
    if (weightStartKg == startKg && weightGoalKg == goalKg) return;
    weightStartKg = startKg;
    weightGoalKg = goalKg;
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
  }

  void deleteChallenge(String id) {
    challenges = challenges.where((e) => e.id != id).toList();
    _commit();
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
