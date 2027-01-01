import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'fitness_data.dart';
import 'fitness_ui.dart';

enum OnDeviceAiAvailability {
  checking,
  available,
  downloadable,
  downloading,
  unavailable,
}

class OnDeviceAiStatusInfo {
  final OnDeviceAiAvailability availability;
  final String? modelName;
  final String? message;
  final int downloadedBytes;
  final int totalBytes;

  const OnDeviceAiStatusInfo({
    required this.availability,
    this.modelName,
    this.message,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
  });
}

class AiChatTurn {
  final bool isUser;
  final String text;

  const AiChatTurn({required this.isUser, required this.text});
}

sealed class AiProposedEntry {
  final DateTime date;
  final String note;

  const AiProposedEntry({required this.date, this.note = ''});

  String get headline;
  String get subtitle;
}

class AiProposedActivity extends AiProposedEntry {
  final String sport;
  final ActivityKind kind;
  final int minutes;
  final double? distanceKm;
  final String? exercise;
  final int? sets;
  final int? repetitions;
  final int? secondsPerSet;

  const AiProposedActivity({
    required this.sport,
    required this.kind,
    required super.date,
    required this.minutes,
    this.distanceKm,
    this.exercise,
    this.sets,
    this.repetitions,
    this.secondsPerSet,
    super.note,
  });

  SportEntry toSportEntry() {
    final cleanNote = note.trim();
    if (kind == ActivityKind.kilometers && (distanceKm ?? 0) > 0) {
      final km = distanceKm!;
      final durationNote = minutes > 0 && cleanNote.isEmpty
          ? '$minutes Min.'
          : cleanNote;
      return SportEntry(
        id: newId(),
        sport: sport,
        date: dayOnly(date),
        minutes: minutes > 0 ? minutes : 0,
        durationSeconds: minutes > 0 ? minutes * 60 : null,
        distanceKm: km,
        kind: ActivityKind.kilometers,
        exercise: exercise,
        note: durationNote,
      );
    }
    if (kind == ActivityKind.sets && (sets ?? 0) > 0) {
      return SportEntry(
        id: newId(),
        sport: sport,
        date: dayOnly(date),
        minutes: minutes > 0 ? minutes : 0,
        kind: ActivityKind.sets,
        exercise: exercise,
        sets: sets,
        repetitions: secondsPerSet == null ? (repetitions ?? 10) : null,
        secondsPerSet: secondsPerSet,
        note: cleanNote,
      );
    }
    final safeMinutes = minutes > 0 ? minutes : 30;
    return SportEntry(
      id: newId(),
      sport: sport,
      date: dayOnly(date),
      minutes: safeMinutes,
      durationSeconds: safeMinutes * 60,
      kind: ActivityKind.duration,
      exercise: exercise,
      note: cleanNote,
    );
  }

  @override
  String get headline => exercise?.trim().isNotEmpty == true
      ? '$sport · ${exercise!.trim()}'
      : sport;

  @override
  String get subtitle {
    final parts = <String>[];
    if (kind == ActivityKind.kilometers && (distanceKm ?? 0) > 0) {
      parts.add('${formatDistanceKm(distanceKm!)} km');
      if (minutes > 0) parts.add('$minutes Min.');
    } else if (kind == ActivityKind.sets && (sets ?? 0) > 0) {
      if ((secondsPerSet ?? 0) > 0) {
        parts.add('$sets × $secondsPerSet Sek.');
      } else {
        parts.add('$sets × ${repetitions ?? 10} Wdh.');
      }
    } else {
      parts.add('${minutes > 0 ? minutes : 30} Min.');
    }
    parts.add(shortDate(date));
    if (note.trim().isNotEmpty) parts.add(note.trim());
    return parts.join(' · ');
  }
}

class AiProposedWeight extends AiProposedEntry {
  final double kg;
  final WeightTimeOfDay timeOfDay;

  const AiProposedWeight({
    required this.kg,
    required super.date,
    this.timeOfDay = WeightTimeOfDay.morning,
    super.note,
  });

  WeightEntry toWeightEntry() => WeightEntry(
        id: newId(),
        date: dayOnly(date),
        kg: kg,
        timeOfDay: timeOfDay,
        note: note.trim(),
      );

  @override
  String get headline => 'Gewicht · ${formatDecimal(kg)} kg';

  @override
  String get subtitle {
    final parts = <String>[timeOfDay.label, shortDate(date)];
    if (note.trim().isNotEmpty) parts.add(note.trim());
    return parts.join(' · ');
  }
}

class AiParsedReply {
  final String text;
  final AiProposedEntry? proposal;

  const AiParsedReply({required this.text, this.proposal});
}

/// Client für Googles ML Kit GenAI Prompt API (Gemini Nano über Android AICore).
class OnDeviceAiClient {
  static const MethodChannel _channel = MethodChannel('fitter/on_device_ai');

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<OnDeviceAiStatusInfo> checkStatus() async {
    if (!_isAndroid) {
      return const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.unavailable,
        message: 'ML Kit GenAI (Gemini Nano) wird nur auf unterstützten Android-Geräten angeboten.',
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('checkStatus');
      return _statusFromMap(raw);
    } on MissingPluginException {
      return const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.unavailable,
        message: 'On-Device KI-Bridge ist in dieser Umgebung nicht verfügbar.',
      );
    } on PlatformException catch (error) {
      return OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.unavailable,
        message: error.message ?? 'On-Device KI konnte nicht geprüft werden.',
      );
    }
  }

  Future<OnDeviceAiStatusInfo> downloadModel({
    bool forceRestart = false,
    void Function(int downloadedBytes, int totalBytes, String? detail)?
        onProgress,
  }) async {
    if (!_isAndroid) {
      return const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.unavailable,
        message: 'Nur auf unterstützten Android-Geräten verfügbar.',
      );
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'downloadProgress' && onProgress != null) {
        final args = call.arguments;
        if (args is Map) {
          final downloaded = (args['bytes'] as num?)?.toInt() ?? 0;
          final total = (args['totalBytes'] as num?)?.toInt() ?? 0;
          final detail = args['detail'] as String?;
          onProgress(downloaded, total, detail);
        }
      }
    });
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'download',
        <String, Object>{'forceRestart': forceRestart},
      );
      return _statusFromMap(raw);
    } on PlatformException catch (error) {
      return OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.downloadable,
        message: error.message ?? 'Modell-Download fehlgeschlagen.',
      );
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  Future<OnDeviceAiStatusInfo> warmup() async {
    if (!_isAndroid) {
      return const OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.unavailable,
        message: 'Nur auf unterstützten Android-Geräten verfügbar.',
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('warmup');
      return _statusFromMap(raw);
    } on PlatformException catch (error) {
      return OnDeviceAiStatusInfo(
        availability: OnDeviceAiAvailability.downloading,
        message: error.message ?? 'Modell konnte noch nicht gestartet werden.',
      );
    }
  }

  Future<String> generate(String prompt) async {
    if (!_isAndroid) {
      throw StateError('On-Device KI wird nur auf Android unterstützt.');
    }
    try {
      final reply = await _channel.invokeMethod<String>(
        'generate',
        <String, Object>{'prompt': prompt},
      );
      return (reply ?? '').trim();
    } on PlatformException catch (error) {
      throw StateError(error.message ?? 'Antwort konnte nicht erzeugt werden.');
    }
  }

  Future<void> cancelGeneration() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('cancelGeneration');
    } catch (_) {
      // Abbruch ist optional.
    }
  }

  OnDeviceAiStatusInfo _statusFromMap(Map<String, dynamic>? raw) {
    final status = raw?['status'] as String?;
    final modelName = raw?['modelName'] as String?;
    final error = raw?['error'] as String?;
    final downloadedBytes = (raw?['downloadedBytes'] as num?)?.toInt() ?? 0;
    final totalBytes = (raw?['totalBytes'] as num?)?.toInt() ?? 0;
    final availability = switch (status) {
      'available' => OnDeviceAiAvailability.available,
      'downloadable' => OnDeviceAiAvailability.downloadable,
      'downloading' => OnDeviceAiAvailability.downloading,
      _ => OnDeviceAiAvailability.unavailable,
    };
    return OnDeviceAiStatusInfo(
      availability: availability,
      modelName: modelName,
      message: error,
      downloadedBytes: downloadedBytes,
      totalBytes: totalBytes,
    );
  }
}

String _compactEntrySummary(SportEntry entry) {
  final parts = <String>[entry.sport];
  if (entry.workoutName?.trim().isNotEmpty == true) {
    parts.add(entry.workoutName!.trim());
  }
  if (entry.exercise?.trim().isNotEmpty == true) {
    parts.add(entry.exercise!.trim());
  }
  if (entry.kind == ActivityKind.kilometers && (entry.distanceKm ?? 0) > 0) {
    parts.add('${formatDistanceKm(entry.distanceKm!)} km');
    if (entry.minutes > 0) parts.add('${entry.minutes} Min.');
  } else if (entry.kind == ActivityKind.sets && (entry.sets ?? 0) > 0) {
    if ((entry.secondsPerSet ?? 0) > 0) {
      parts.add('${entry.sets}x${entry.secondsPerSet}s');
    } else {
      parts.add('${entry.sets}x${entry.repetitions ?? 0}');
    }
  } else if (entry.minutes > 0) {
    parts.add('${entry.minutes} Min.');
  }
  final note = entry.note.trim();
  if (note.isNotEmpty) {
    final clipped = note.length > 40 ? '${note.substring(0, 40)}…' : note;
    parts.add('„$clipped“');
  }
  return parts.join(' · ');
}

class _DateRangeMatch {
  final String label;
  final DateTime start;
  final DateTime end;

  const _DateRangeMatch({
    required this.label,
    required this.start,
    required this.end,
  });

  bool contains(DateTime day) {
    final d = dayOnly(day);
    return !d.isBefore(start) && !d.isAfter(end);
  }
}

class _SportTotals {
  int count = 0;
  int minutes = 0;
  double distanceKm = 0;
}

const Map<String, int> _germanMonthTokens = <String, int>{
  'januar': 1, 'jan': 1,
  'februar': 2, 'feb': 2,
  'märz': 3, 'maerz': 3, 'mär': 3, 'mar': 3,
  'april': 4, 'apr': 4,
  'mai': 5,
  'juni': 6, 'jun': 6,
  'juli': 7, 'jul': 7,
  'august': 8, 'aug': 8,
  'september': 9, 'sept': 9, 'sep': 9,
  'oktober': 10, 'okt': 10,
  'november': 11, 'nov': 11,
  'dezember': 12, 'dez': 12,
};

_DateRangeMatch? _detectTimeRange(String queryLower, DateTime today) {
  final yesterday = DateTime(today.year, today.month, today.day - 1);

  final daysMatch = RegExp(
    r'letzte[ns]?\s+(\d{1,3})\s+tag(?:e|en)?',
  ).firstMatch(queryLower);
  if (daysMatch != null) {
    final n = int.tryParse(daysMatch.group(1)!)?.clamp(1, 365);
    if (n != null) {
      return _DateRangeMatch(
        label: 'Letzte $n Tage',
        start: DateTime(today.year, today.month, today.day - (n - 1)),
        end: today,
      );
    }
  }

  final weeksMatch = RegExp(
    r'letzte[ns]?\s+(\d{1,2})\s+wochen?',
  ).firstMatch(queryLower);
  if (weeksMatch != null) {
    final n = int.tryParse(weeksMatch.group(1)!)?.clamp(1, 52);
    if (n != null) {
      return _DateRangeMatch(
        label: 'Letzte $n Wochen',
        start: DateTime(today.year, today.month, today.day - (n * 7 - 1)),
        end: today,
      );
    }
  }

  for (final entry in _germanMonthTokens.entries) {
    final monthPattern = RegExp(
      '(?:^|[^a-zäöüß])${entry.key}(?:\\.|\\b)(?:\\s+(20\\d{2}))?',
    );
    final match = monthPattern.firstMatch(queryLower);
    if (match != null) {
      final month = entry.value;
      final explicitYear = int.tryParse(match.group(1) ?? '');
      final year = explicitYear ?? (month <= today.month ? today.year : today.year - 1);
      final start = DateTime(year, month, 1);
      final end = DateTime(year, month + 1, 0);
      return _DateRangeMatch(
        label: '${monthNames[month - 1]} $year',
        start: start,
        end: end.isAfter(today) && year == today.year ? today : end,
      );
    }
  }

  if (RegExp(r'\b(letzte[rn]?|vergangene[rn]?|vorige[rn]?)\s+woche\b')
      .hasMatch(queryLower)) {
    final thisWeekStart = startOfWeek(today);
    final lastWeekStart =
        DateTime(thisWeekStart.year, thisWeekStart.month, thisWeekStart.day - 7);
    final lastWeekEnd =
        DateTime(thisWeekStart.year, thisWeekStart.month, thisWeekStart.day - 1);
    return _DateRangeMatch(
      label: 'Letzte Woche',
      start: lastWeekStart,
      end: lastWeekEnd,
    );
  }

  if (RegExp(r'\bdiese[rn]?\s+woche\b').hasMatch(queryLower)) {
    return _DateRangeMatch(
      label: 'Diese Woche',
      start: startOfWeek(today),
      end: today,
    );
  }

  if (RegExp(r'\b(letzte[rn]?|vergangene[rn]?|vorige[rn]?)\s+monat\b|\bvormonat\b')
      .hasMatch(queryLower)) {
    final start = DateTime(today.year, today.month - 1, 1);
    final end = DateTime(today.year, today.month, 0);
    return _DateRangeMatch(
      label: '${monthNames[start.month - 1]} ${start.year}',
      start: start,
      end: end,
    );
  }

  if (RegExp(r'\b(diese[rn]?|aktuelle[rn]?)\s+monat\b').hasMatch(queryLower)) {
    return _DateRangeMatch(
      label: '${monthNames[today.month - 1]} ${today.year}',
      start: DateTime(today.year, today.month, 1),
      end: today,
    );
  }

  if (RegExp(r'\b(letzte[sn]?|vergangene[sn]?|vorige[sn]?)\s+jahr\b|\bvorjahr\b')
      .hasMatch(queryLower)) {
    final year = today.year - 1;
    return _DateRangeMatch(
      label: 'Jahr $year',
      start: DateTime(year, 1, 1),
      end: DateTime(year, 12, 31),
    );
  }

  if (RegExp(r'\b(diese[sn]?|aktuelle[sn]?)\s+jahr\b').hasMatch(queryLower)) {
    return _DateRangeMatch(
      label: 'Jahr ${today.year}',
      start: DateTime(today.year, 1, 1),
      end: today,
    );
  }

  final yearMatch = RegExp(r'\b(20[2-3]\d)\b').firstMatch(queryLower);
  if (yearMatch != null) {
    final year = int.parse(yearMatch.group(1)!);
    final end = year == today.year ? today : DateTime(year, 12, 31);
    return _DateRangeMatch(
      label: 'Jahr $year',
      start: DateTime(year, 1, 1),
      end: end,
    );
  }

  if (RegExp(r'\bvorgestern\b').hasMatch(queryLower)) {
    final day = DateTime(today.year, today.month, today.day - 2);
    return _DateRangeMatch(label: 'Vorgestern', start: day, end: day);
  }
  if (RegExp(r'\bgestern\b').hasMatch(queryLower)) {
    return _DateRangeMatch(label: 'Gestern', start: yesterday, end: yesterday);
  }
  return null;
}

Set<String> _detectMentionedSports(FitnessStore store, String queryLower) {
  final allSports = <String>{
    ...store.availableSports,
    ...store.activities.map((e) => e.sport.trim()).where((s) => s.isNotEmpty),
  };
  final matched = <String>{};
  for (final sport in allSports) {
    final lower = sport.toLowerCase();
    if (queryLower.contains(lower)) {
      matched.add(sport);
      continue;
    }
    if (lower == 'laufen' &&
        RegExp(r'\b(lauf\w*|gelaufen|joggen|gejoggt|renne\w*)\b').hasMatch(queryLower)) {
      matched.add(sport);
    } else if (lower == 'radfahren' &&
        RegExp(r'\b(rad\w*|fahrrad\w*|bike\w*|geradelt|cycling)\b').hasMatch(queryLower)) {
      matched.add(sport);
    } else if (lower == 'schwimmen' &&
        RegExp(r'\b(schwimm\w*|geschwommen)\b').hasMatch(queryLower)) {
      matched.add(sport);
    } else if (lower == 'fitness' &&
        RegExp(r'\b(fitness|kraft\w*|gym|workout\w*)\b').hasMatch(queryLower)) {
      matched.add(sport);
    } else if (lower == 'wandern' &&
        RegExp(r'\b(wander\w*|gewandert)\b').hasMatch(queryLower)) {
      matched.add(sport);
    }
  }
  return matched;
}

Set<String> _detectMentionedExercises(FitnessStore store, String queryLower) {
  final candidates = <String>{
    ...store.activities
        .map((e) => e.exercise?.trim() ?? '')
        .where((name) => name.length >= 3),
    ...store.activities
        .map((e) => e.workoutName?.trim() ?? '')
        .where((name) => name.length >= 3),
    ...store.workouts.map((w) => w.name.trim()).where((name) => name.length >= 3),
    ...store.workouts
        .expand((w) => w.exercises.map((e) => e.name.trim()))
        .where((name) => name.length >= 3),
  };
  final matched = <String>{};
  for (final name in candidates) {
    if (queryLower.contains(name.toLowerCase())) {
      matched.add(name);
    }
  }
  return matched;
}

String _formatRecordLine(PersonalRecord record) {
  final valueText = record.category == 'Zeit'
      ? formatSeconds(record.value.round())
      : record.category == 'Schritte'
          ? '${formatSteps(record.value.round())} Schritte'
          : '${formatDecimal(record.value)} ${record.unit}';
  return '${record.title}: $valueText (${healthDayKey(record.date)})';
}

String _formatChallengeLine(ChallengeEntry challenge, DateTime now) {
  final target = Duration(minutes: challenge.durationMinutes);
  final elapsed = challenge.elapsedAt(now);
  final done = challenge.isCompleteAt(now);
  final percent = target.inSeconds > 0
      ? ((elapsed.inSeconds / target.inSeconds) * 100).round().clamp(0, 100)
      : 100;
  if (done) {
    return '${challenge.title}: abgeschlossen (${challenge.durationMinutes} Min.)';
  }
  final remaining = target - elapsed;
  final remText = remaining.inDays >= 1
      ? '${remaining.inDays}d ${remaining.inHours % 24}h übrig'
      : remaining.inHours >= 1
          ? '${remaining.inHours}h ${remaining.inMinutes % 60}m übrig'
          : '${remaining.inMinutes}m übrig';
  return '${challenge.title}: $percent % ($remText)';
}

/// Erstellt eine vollständige, kompakte Übersicht über alle lokalen App-Daten
/// plus regelbasiert herausgesuchte Detaildaten passend zur aktuellen Frage
/// (lokales RAG-light). Bleibt sicher unter dem ~4.000-Token-Limit von Gemini Nano.
String buildFitnessAiContext({
  required FitnessStore store,
  required String userMessage,
  List<AiChatTurn> history = const <AiChatTurn>[],
  DateTime? referenceDay,
}) {
  final now = referenceDay ?? DateTime.now();
  final today = dayOnly(now);
  final stepSummary = store.stepPeriodSummary(today);
  final sortedActivities = store.sortedActivities;
  final sortedWeights = store.sortedWeights;
  final latestWeight = sortedWeights.isNotEmpty ? sortedWeights.last : null;

  final overview = StringBuffer()
    ..writeln('Gesamtüberblick (alle lokalen App-Daten):')
    ..writeln(
      '- Woche & Streak: ${store.thisWeekSessions}/${store.weeklyGoal} Einheiten diese Woche '
      '(${store.thisWeekMinutes} Min.), aktuelle Streak: ${store.currentStreak} Tage, '
      'längste Streak: ${store.longestStreak} Tage, gesamt: ${sortedActivities.length} Aktivitäten.',
    );

  // Sportarten-Gesamtstatistik
  if (sortedActivities.isNotEmpty) {
    final totalsBySport = <String, _SportTotals>{};
    for (final entry in sortedActivities) {
      final bucket = totalsBySport.putIfAbsent(entry.sport, _SportTotals.new);
      bucket.count++;
      bucket.minutes += entry.minutes > 0
          ? entry.minutes
          : (entry.estimatedSeconds / 60).round();
      if (entry.distanceKm != null && entry.distanceKm! > 0) {
        bucket.distanceKm += entry.distanceKm!;
      }
    }
    final rankedSports = totalsBySport.entries.toList()
      ..sort((a, b) => b.value.count.compareTo(a.value.count));
    final sportParts = rankedSports.take(8).map((e) {
      final details = <String>[];
      if (e.value.distanceKm > 0) {
        details.add('${formatDistanceKm(double.parse(e.value.distanceKm.toStringAsFixed(1)))} km');
      }
      if (e.value.minutes > 0) details.add('${e.value.minutes} Min.');
      return details.isEmpty
          ? '${e.key}: ${e.value.count}×'
          : '${e.key}: ${e.value.count}× (${details.join(', ')})';
    }).join('; ');
    overview.writeln('- Sportarten gesamt: $sportParts.');
  }

  // Schritte-Überblick
  overview
    ..write('- Schritte heute: ${store.stepsOn(today) != null ? formatSteps(store.stepsOn(today)!) : "keine Daten"}. ')
    ..write(
      'Zeitraum (${stepSummary.startWeekday == null ? "Letzte 7 Tage" : "Ab ${weekdayNames[stepSummary.startWeekday! - 1]}"}): '
      '${formatSteps(stepSummary.sum)} Schritte, Ø ${formatSteps(stepSummary.average)}/Tag',
    );
  if (store.stepPeriodGoal != null) {
    final remaining = store.stepPeriodGoal! - stepSummary.sum;
    overview.write(', Ziel: ${formatSteps(store.stepPeriodGoal!)}');
    if (remaining > 0) {
      overview.write(' (noch ${formatSteps(remaining)}');
      if (stepSummary.remainingDays > 0) {
        final perDay = (remaining / stepSummary.remainingDays).ceil();
        overview.write(', Ø ${formatSteps(perDay)}/Resttag');
      }
      overview.write(')');
    } else {
      overview.write(' (erreicht)');
    }
  }
  if (store.healthStepsPerDay.isNotEmpty) {
    final allStepSum =
        store.healthStepsPerDay.values.fold<int>(0, (sum, v) => sum + v);
    final allStepAvg = (allStepSum / store.healthStepsPerDay.length).round();
    overview.write(
      '. Gesamt-Historie: ${store.healthStepsPerDay.length} Tage, Ø ${formatSteps(allStepAvg)}/Tag',
    );
  }
  overview.writeln('.');

  // Gewicht-Überblick
  if (latestWeight != null) {
    final firstWeight = sortedWeights.first;
    final minKg = sortedWeights
        .map((w) => w.kg)
        .reduce((a, b) => a < b ? a : b);
    final maxKg = sortedWeights
        .map((w) => w.kg)
        .reduce((a, b) => a > b ? a : b);
    final delta = latestWeight.kg - firstWeight.kg;
    final deltaSign = delta > 0 ? '+' : '';
    overview.write(
      '- Gewicht (${sortedWeights.length} Messungen): aktuell ${formatDecimal(latestWeight.kg)} kg '
      '(${healthDayKey(latestWeight.date)}'
      '${latestWeight.timeOfDay != null ? ', ${latestWeight.timeOfDay!.label}' : ''})',
    );
    if (sortedWeights.length >= 2) {
      overview.write(
        ', Verlauf: $deltaSign${formatDecimal(double.parse(delta.toStringAsFixed(1)))} kg '
        '(Min ${formatDecimal(minKg)} / Max ${formatDecimal(maxKg)} kg)',
      );
    }
    if (store.weightStartKg != null) {
      overview.write(', Start: ${formatDecimal(store.weightStartKg!)} kg');
    }
    if (store.weightGoalKg != null) {
      overview.write(', Ziel: ${formatDecimal(store.weightGoalKg!)} kg');
    }
    overview.writeln('.');
  }

  // Rekorde, Vorlagen, Challenges kompakt
  final manualRecords = store.sortedRecords;
  final autoRecords = store.automaticRecords;
  if (manualRecords.isNotEmpty || autoRecords.isNotEmpty) {
    overview.writeln(
      '- Rekorde: ${manualRecords.length} manuell, ${autoRecords.length} automatisch berechnet.',
    );
  }
  if (store.workouts.isNotEmpty) {
    final workoutNames = store.workouts
        .take(10)
        .map((w) => '${w.name} (${w.sport})')
        .join(', ');
    overview.writeln(
      '- Workout-Vorlagen (${store.workouts.length}): $workoutNames.',
    );
  }
  if (store.challenges.isNotEmpty) {
    final activeChallenges =
        store.challenges.where((c) => !c.isCompleteAt(now)).toList();
    final preview = (activeChallenges.isNotEmpty
            ? activeChallenges
            : store.challenges)
        .take(4)
        .map((c) => _formatChallengeLine(c, now))
        .join('; ');
    overview.writeln(
      '- Challenges (${activeChallenges.length} aktiv / ${store.challenges.length} gesamt): $preview.',
    );
  }

  if (sortedActivities.isNotEmpty) {
    overview.writeln('- Letzte Aktivitäten:');
    for (final entry in sortedActivities.take(6)) {
      overview.writeln('  * ${healthDayKey(entry.date)}: ${_compactEntrySummary(entry)}');
    }
  }

  // Regelbasiertes Retrieval passend zur Frage (+ letzter Nutzer-Turn bei kurzen Rückfragen)
  final lastUserTurn = history.reversed
      .where((t) => t.isUser)
      .map((t) => t.text)
      .firstOrNull;
  final queryCombined = userMessage.trim().length <= 60 && lastUserTurn != null
      ? '${userMessage.trim()} $lastUserTurn'
      : userMessage.trim();
  final queryLower = queryCombined.toLowerCase();

  final retrieved = StringBuffer();
  final detectedRange = _detectTimeRange(queryLower, today);
  final mentionedSports = _detectMentionedSports(store, queryLower);
  final mentionedExercises = _detectMentionedExercises(store, queryLower);

  // 1. Zeitraumspezifische exakte Auswertung
  if (detectedRange != null) {
    final rangeActivities = sortedActivities
        .where((e) => detectedRange.contains(e.date))
        .toList();
    final rangeMinutes = rangeActivities.fold<int>(
      0,
      (sum, e) => sum + (e.minutes > 0 ? e.minutes : (e.estimatedSeconds / 60).round()),
    );
    final rangeKm = rangeActivities.fold<double>(
      0,
      (sum, e) => sum + (e.distanceKm ?? 0),
    );
    retrieved.writeln(
      'Zeitraum „${detectedRange.label}“ (${healthDayKey(detectedRange.start)} bis ${healthDayKey(detectedRange.end)}):',
    );
    retrieved.write(
      '- Aktivitäten: ${rangeActivities.length} Einheiten, $rangeMinutes Min.',
    );
    if (rangeKm > 0) {
      retrieved.write(
        ', ${formatDistanceKm(double.parse(rangeKm.toStringAsFixed(1)))} km',
      );
    }
    if (rangeActivities.isNotEmpty) {
      final bySport = <String, _SportTotals>{};
      for (final e in rangeActivities) {
        final b = bySport.putIfAbsent(e.sport, _SportTotals.new);
        b.count++;
        b.distanceKm += e.distanceKm ?? 0;
        b.minutes += e.minutes > 0 ? e.minutes : (e.estimatedSeconds / 60).round();
      }
      final breakdown = bySport.entries.map((e) {
        final kmPart = e.value.distanceKm > 0
            ? ', ${formatDistanceKm(double.parse(e.value.distanceKm.toStringAsFixed(1)))} km'
            : '';
        return '${e.key}: ${e.value.count}× ($kmPart${kmPart.isEmpty ? '${e.value.minutes} Min.' : ', ${e.value.minutes} Min.'})'
            .replaceFirst('(, ', '(');
      }).join('; ');
      retrieved.writeln(' ($breakdown).');
      for (final entry in rangeActivities.take(12)) {
        retrieved.writeln(
          '  * ${healthDayKey(entry.date)}: ${_compactEntrySummary(entry)}',
        );
      }
    } else {
      retrieved.writeln('.');
    }

    // Schritte im Zeitraum
    final rangeSteps = store.healthStepsPerDay.entries
        .map((e) => (day: DateTime.tryParse(e.key), count: e.value))
        .where((e) => e.day != null && detectedRange.contains(e.day!))
        .toList();
    if (rangeSteps.isNotEmpty) {
      final sum = rangeSteps.fold<int>(0, (s, e) => s + e.count);
      final avg = (sum / rangeSteps.length).round();
      rangeSteps.sort((a, b) => b.count.compareTo(a.count));
      final best = rangeSteps.first;
      retrieved.writeln(
        '- Schritte im Zeitraum: ${formatSteps(sum)} gesamt (${rangeSteps.length} Tage), '
        'Ø ${formatSteps(avg)}/Tag, bester Tag: ${healthDayKey(best.day!)} (${formatSteps(best.count)}).',
      );
    }

    // Gewicht im Zeitraum
    final rangeWeights = sortedWeights
        .where((w) => detectedRange.contains(w.date))
        .toList();
    if (rangeWeights.isNotEmpty) {
      final first = rangeWeights.first;
      final last = rangeWeights.last;
      final diff = last.kg - first.kg;
      final sign = diff > 0 ? '+' : '';
      retrieved.writeln(
        '- Gewicht im Zeitraum (${rangeWeights.length} Messungen): '
        '${formatDecimal(first.kg)} kg (${healthDayKey(first.date)}) → '
        '${formatDecimal(last.kg)} kg (${healthDayKey(last.date)}), '
        'Änderung: $sign${formatDecimal(double.parse(diff.toStringAsFixed(1)))} kg.',
      );
    }
  }

  // 2. Sportarten- & Übungs-Details
  for (final sport in mentionedSports.take(3)) {
    final matching = sortedActivities.where((e) {
      if (e.sport.toLowerCase() != sport.toLowerCase()) return false;
      return detectedRange == null || detectedRange.contains(e.date);
    }).toList();
    final totalKm = matching.fold<double>(0, (s, e) => s + (e.distanceKm ?? 0));
    final totalMin = matching.fold<int>(
      0,
      (s, e) => s + (e.minutes > 0 ? e.minutes : (e.estimatedSeconds / 60).round()),
    );
    final weeklyStreak = calculateWeeklySportStreak(
      store.activities,
      sport,
      referenceDate: today,
    );
    retrieved.write(
      'Sportart „$sport“${detectedRange != null ? ' (${detectedRange.label})' : ''}: '
      '${matching.length} Einheiten, $totalMin Min.',
    );
    if (totalKm > 0) {
      retrieved.write(
        ', ${formatDistanceKm(double.parse(totalKm.toStringAsFixed(1)))} km',
      );
    }
    retrieved.writeln(', Wochenserie: $weeklyStreak Wochen.');
    for (final entry in matching.take(10)) {
      retrieved.writeln(
        '  * ${healthDayKey(entry.date)}: ${_compactEntrySummary(entry)}',
      );
    }
  }

  for (final exercise in mentionedExercises.take(3)) {
    final lower = exercise.toLowerCase();
    final matching = sortedActivities.where((e) {
      final matchesName = (e.exercise?.toLowerCase() == lower) ||
          (e.workoutName?.toLowerCase() == lower);
      if (!matchesName) return false;
      return detectedRange == null || detectedRange.contains(e.date);
    }).toList();
    if (matching.isNotEmpty) {
      retrieved.writeln('Übung/Workout „$exercise“ (${matching.length} Einträge):');
      for (final entry in matching.take(10)) {
        retrieved.writeln(
          '  * ${healthDayKey(entry.date)}: ${_compactEntrySummary(entry)}',
        );
      }
    }
  }

  // 3. Themenbezogenes Retrieval
  if (RegExp(r'gewicht|kilo|\bkg\b|wiege|waage|abgenommen|zugenommen|bmi')
          .hasMatch(queryLower) &&
      sortedWeights.isNotEmpty) {
    final recentWeights = sortedWeights.length > 14
        ? sortedWeights.sublist(sortedWeights.length - 14)
        : sortedWeights;
    retrieved.writeln('Gewichtsverlauf (letzte ${recentWeights.length} Messungen):');
    for (final w in recentWeights.reversed) {
      final tod = w.timeOfDay != null ? ' (${w.timeOfDay!.label})' : '';
      final note = w.note.trim().isNotEmpty ? ' · ${w.note.trim()}' : '';
      retrieved.writeln('  * ${healthDayKey(w.date)}: ${formatDecimal(w.kg)} kg$tod$note');
    }
  }

  if (RegExp(r'schritt|gehen|spazier|health connect|resttag')
          .hasMatch(queryLower) &&
      store.healthStepsPerDay.isNotEmpty) {
    final stepEntries = store.healthStepsPerDay.entries
        .map((e) => (key: e.key, day: DateTime.tryParse(e.key), count: e.value))
        .where((e) => e.day != null)
        .toList()
      ..sort((a, b) => b.day!.compareTo(a.day!));
    retrieved.writeln('Schritte (letzte 14 aufgezeichnete Tage):');
    for (final item in stepEntries.take(14)) {
      retrieved.writeln('  * ${item.key}: ${formatSteps(item.count)}');
    }
  }

  if (RegExp(r'rekord|bestleistung|bestwert|\bpr\b|\bpb\b|persönlich|maximal|weiteste|längste|meiste|höchst|niedrigst')
          .hasMatch(queryLower) &&
      (manualRecords.isNotEmpty || autoRecords.isNotEmpty)) {
    retrieved.writeln('Alle Rekorde & Bestleistungen:');
    for (final record in manualRecords.take(12)) {
      retrieved.writeln('  * [Manuell] ${_formatRecordLine(record)}');
    }
    for (final record in autoRecords.take(15)) {
      retrieved.writeln('  * [Auto] ${_formatRecordLine(record)}');
    }
  }

  if (RegExp(r'vorlage|workout|plan|routine|programm|übung')
          .hasMatch(queryLower) &&
      store.workouts.isNotEmpty) {
    retrieved.writeln('Gespeicherte Workout-Vorlagen:');
    for (final template in store.workouts.take(12)) {
      final exSummary = template.exercises.map((ex) {
        if (template.kind == ActivityKind.kilometers && (ex.distanceKm ?? 0) > 0) {
          return '${ex.name} (${formatDistanceKm(ex.distanceKm!)} km)';
        }
        if ((ex.secondsPerSet ?? 0) > 0) {
          return '${ex.name} (${ex.sets}×${ex.secondsPerSet}s)';
        }
        return '${ex.name} (${ex.sets}×${ex.reps})';
      }).join(', ');
      retrieved.writeln('  * ${template.name} [${template.sport}]: $exSummary');
    }
  }

  if (RegExp(r'challenge|herausforderung|aufgabe|countdown')
          .hasMatch(queryLower) &&
      store.challenges.isNotEmpty) {
    retrieved.writeln('Alle Challenges:');
    for (final challenge in store.challenges.take(10)) {
      retrieved.writeln('  * ${_formatChallengeLine(challenge, now)}');
    }
  }

  if (RegExp(r'monat|jahr|vergleich|trend|entwicklung|statistik|gesamt|bilanz|historie|überblick')
      .hasMatch(queryLower)) {
    final monthKeys = <String>{};
    for (final e in sortedActivities) {
      monthKeys.add('${e.date.year}-${e.date.month.toString().padLeft(2, '0')}');
    }
    for (final k in store.healthStepsPerDay.keys) {
      if (k.length >= 7) monthKeys.add(k.substring(0, 7));
    }
    for (final w in sortedWeights) {
      monthKeys.add('${w.date.year}-${w.date.month.toString().padLeft(2, '0')}');
    }
    final sortedMonths = monthKeys.toList()..sort((a, b) => b.compareTo(a));
    if (sortedMonths.isNotEmpty) {
      retrieved.writeln('Monatsübersicht (bis zu 6 letzte Monate):');
      for (final ym in sortedMonths.take(6)) {
        final parts = ym.split('-');
        final year = int.parse(parts[0]);
        final month = int.parse(parts[1]);
        final mActs = sortedActivities
            .where((e) => e.date.year == year && e.date.month == month)
            .toList();
        final mMin = mActs.fold<int>(
          0,
          (s, e) => s + (e.minutes > 0 ? e.minutes : (e.estimatedSeconds / 60).round()),
        );
        final mKm = mActs.fold<double>(0, (s, e) => s + (e.distanceKm ?? 0));
        final mSteps = store.healthStepsPerDay.entries
            .where((e) => e.key.startsWith('$ym-'))
            .map((e) => e.value)
            .toList();
        final mWeights = sortedWeights
            .where((w) => w.date.year == year && w.date.month == month)
            .toList();
        final metrics = <String>['${mActs.length} Einheiten ($mMin Min.)'];
        if (mKm > 0) {
          metrics.add('${formatDistanceKm(double.parse(mKm.toStringAsFixed(1)))} km');
        }
        if (mSteps.isNotEmpty) {
          final avg = (mSteps.fold<int>(0, (s, v) => s + v) / mSteps.length).round();
          metrics.add('Ø ${formatSteps(avg)} Schritte/Tag');
        }
        if (mWeights.isNotEmpty) {
          final avgKg = mWeights.fold<double>(0, (s, w) => s + w.kg) / mWeights.length;
          metrics.add('Ø ${formatDecimal(double.parse(avgKg.toStringAsFixed(1)))} kg');
        }
        retrieved.writeln('  * ${monthNames[month - 1]} $year: ${metrics.join(' · ')}');
      }
    }
  }

  final combined = StringBuffer()..write(overview.toString());
  final retrievedText = retrieved.toString().trim();
  if (retrievedText.isNotEmpty) {
    combined
      ..writeln()
      ..writeln('Gezielt herausgesuchte Details zur Frage:')
      ..writeln(retrievedText);
  }

  // Sicher innerhalb des ~4k-Token-Kontextfensters von Gemini Nano bleiben.
  const maxContextChars = 5600;
  final fullText = combined.toString().trimRight();
  if (fullText.length <= maxContextChars) return fullText;
  return '${fullText.substring(0, maxContextChars)}\n… (gekürzt wegen Kontextlimit)';
}

/// Erstellt einen kompakten Prompt für Gemini Nano (innerhalb des ~4k-Token-Limits),
/// sodass das Modell sowohl Fragen zum gesamten lokalen Trainingsstand beantworten
/// als auch strukturierte Aktivitäts- oder Gewichtseinträge vorschlagen kann.
String buildFitnessAiPrompt({
  required FitnessStore store,
  required List<AiChatTurn> history,
  required String userMessage,
  DateTime? referenceDay,
}) {
  final now = referenceDay ?? DateTime.now();
  final today = dayOnly(now);
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  final sports = store.availableSports.isNotEmpty
      ? store.availableSports.join(', ')
      : defaultSports.join(', ');
  final contextBlock = buildFitnessAiContext(
    store: store,
    userMessage: userMessage,
    history: history,
    referenceDay: now,
  );

  final buffer = StringBuffer()
    ..writeln('Du bist der lokale Offline-Fitness-Assistent der App Fitter. Antworte klar strukturiert, freundlich und auf Deutsch. Nutze die exakten Zahlen aus den Nutzerdaten.')
    ..writeln('Heute ist ${weekdayNames[today.weekday - 1]}, ${healthDayKey(today)} (Gestern: ${healthDayKey(yesterday)}).')
    ..writeln('Verfügbare Sportarten: $sports.')
    ..writeln()
    ..writeln(contextBlock)
    ..writeln()
    ..writeln('WICHTIG zum Eintragen:')
    ..writeln('Wenn der Nutzer eine Sport-Aktivität oder ein Gewicht eintragen möchte, schreibe zuerst 1 kurzen Satz auf Deutsch und hänge GENAU EINEN JSON-Block zwischen <<<ACTION und ACTION>>> an:')
    ..writeln('Für Aktivität:')
    ..writeln('<<<ACTION {"type":"activity","sport":"Laufen","kind":"kilometers","date":"${healthDayKey(today)}","minutes":28,"distanceKm":5.0,"exercise":null,"sets":null,"reps":null,"secondsPerSet":null,"note":""} ACTION>>>')
    ..writeln('Regeln: kind ist "kilometers" (bei Distanz), "sets" (bei Sätzen/Wiederholungen) oder "duration" (bei reiner Dauer). sport möglichst aus den verfügbaren Sportarten wählen.')
    ..writeln('Für Gewicht:')
    ..writeln('<<<ACTION {"type":"weight","kg":78.5,"date":"${healthDayKey(today)}","timeOfDay":"morning","note":""} ACTION>>>')
    ..writeln('Regeln: timeOfDay ist "morning", "midday" oder "evening" (Standard: "morning").')
    ..writeln('Wenn der Nutzer nur eine Frage stellt und nichts eintragen will, gib KEINEN <<<ACTION>>>-Block aus.')
    ..writeln();

  final recentTurns = history.length > 6
      ? history.sublist(history.length - 6)
      : history;
  if (recentTurns.isNotEmpty) {
    buffer.writeln('Bisheriger Verlauf:');
    for (final turn in recentTurns) {
      final clean = turn.text.replaceAll('\n', ' ').trim();
      final clipped = clean.length > 220 ? '${clean.substring(0, 220)}…' : clean;
      buffer.writeln('${turn.isUser ? "Nutzer" : "Assistent"}: $clipped');
    }
    buffer.writeln();
  }
  buffer
    ..writeln('Nutzer: ${userMessage.trim()}')
    ..write('Assistent:');
  return buffer.toString();
}

/// Extrahiert eine optionale Aktivitäts- oder Gewichtsvorschlag-Aktion aus der
/// Modellantwort und bereinigt den angezeigten Antworttext.
AiParsedReply parseAiAssistantReply(
  String raw, {
  required List<String> availableSports,
  DateTime? referenceDay,
}) {
  final today = dayOnly(referenceDay ?? DateTime.now());
  var displayText = raw.trim();
  String? jsonCandidate;

  final actionRegex = RegExp(r'<<<ACTION\s*([\s\S]*?)\s*ACTION>>>', caseSensitive: false);
  final actionMatch = actionRegex.firstMatch(displayText);
  if (actionMatch != null) {
    jsonCandidate = actionMatch.group(1)?.trim();
    displayText = displayText.replaceRange(actionMatch.start, actionMatch.end, '').trim();
  } else {
    final fencedRegex = RegExp(r'```(?:json)?\s*(\{[\s\S]*?\})\s*```', caseSensitive: false);
    final fencedMatch = fencedRegex.firstMatch(displayText);
    if (fencedMatch != null) {
      final candidate = fencedMatch.group(1)?.trim();
      if (candidate != null && candidate.contains('"type"')) {
        jsonCandidate = candidate;
        displayText = displayText.replaceRange(fencedMatch.start, fencedMatch.end, '').trim();
      }
    }
  }

  AiProposedEntry? proposal;
  if (jsonCandidate != null && jsonCandidate.isNotEmpty) {
    proposal = _decodeProposal(
      jsonCandidate,
      availableSports: availableSports,
      today: today,
    );
  }

  if (displayText.isEmpty && proposal != null) {
    displayText = 'Ich habe diesen Eintrag für dich vorbereitet:';
  } else if (displayText.isEmpty) {
    displayText = 'Ich konnte dazu leider keine Antwort erzeugen. Formuliere deine Anfrage gerne etwas anders.';
  }

  return AiParsedReply(text: displayText, proposal: proposal);
}

AiProposedEntry? _decodeProposal(
  String jsonText, {
  required List<String> availableSports,
  required DateTime today,
}) {
  try {
    final start = jsonText.indexOf('{');
    final end = jsonText.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    final decoded = jsonDecode(jsonText.substring(start, end + 1));
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);
    final type = (map['type'] as String?)?.trim().toLowerCase();
    final date = _parseDate(map['date'] as String?) ?? today;
    final note = (map['note'] as String?)?.trim() ?? '';

    if (type == 'weight') {
      final kg = _parseDouble(map['kg']);
      if (kg == null || kg < 20 || kg > 400) return null;
      final timeOfDay = switch ((map['timeOfDay'] as String?)?.trim().toLowerCase()) {
        'midday' || 'mittag' || 'mittags' => WeightTimeOfDay.midday,
        'evening' || 'abend' || 'abends' => WeightTimeOfDay.evening,
        _ => WeightTimeOfDay.morning,
      };
      return AiProposedWeight(
        kg: double.parse(kg.toStringAsFixed(1)),
        date: date,
        timeOfDay: timeOfDay,
        note: note,
      );
    }

    if (type == 'activity') {
      final rawSport = (map['sport'] as String?)?.trim() ?? '';
      if (rawSport.isEmpty) return null;
      final sport = _matchSport(rawSport, availableSports);
      final distanceKm = _parseDouble(map['distanceKm']);
      final minutes = _parseInt(map['minutes']) ?? 0;
      final sets = _parseInt(map['sets']);
      final reps = _parseInt(map['reps'] ?? map['repetitions']);
      final secondsPerSet = _parseInt(map['secondsPerSet']);
      final exercise = (map['exercise'] as String?)?.trim();
      final rawKind = (map['kind'] as String?)?.trim().toLowerCase();

      final ActivityKind kind;
      if (rawKind == 'kilometers' || (distanceKm != null && distanceKm > 0)) {
        kind = ActivityKind.kilometers;
      } else if (rawKind == 'sets' || (sets != null && sets > 0)) {
        kind = ActivityKind.sets;
      } else {
        kind = ActivityKind.duration;
      }

      if (kind == ActivityKind.kilometers && (distanceKm == null || distanceKm <= 0 || distanceKm > 500)) {
        return null;
      }
      if (kind == ActivityKind.sets && (sets == null || sets < 1 || sets > 100)) {
        return null;
      }

      return AiProposedActivity(
        sport: sport,
        kind: kind,
        date: date,
        minutes: minutes.clamp(0, 1440),
        distanceKm: distanceKm != null && distanceKm > 0 ? distanceKm : null,
        exercise: exercise?.isNotEmpty == true ? exercise : null,
        sets: sets != null && sets > 0 ? sets : null,
        repetitions: reps != null && reps > 0 ? reps : null,
        secondsPerSet: secondsPerSet != null && secondsPerSet > 0 ? secondsPerSet : null,
        note: note,
      );
    }
  } catch (_) {
    return null;
  }
  return null;
}

String _matchSport(String rawSport, List<String> availableSports) {
  final lower = rawSport.toLowerCase();
  for (final sport in availableSports) {
    if (sport.toLowerCase() == lower) return sport;
  }
  for (final sport in availableSports) {
    if (lower.contains(sport.toLowerCase()) || sport.toLowerCase().contains(lower)) {
      return sport;
    }
  }
  return rawSport;
}

DateTime? _parseDate(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(raw.trim());
  return parsed == null ? null : dayOnly(parsed);
}

double? _parseDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.trim().replaceAll(',', '.'));
  }
  return null;
}

int? _parseInt(Object? value) {
  if (value is num) return value.round();
  if (value is String) {
    return int.tryParse(value.trim()) ??
        double.tryParse(value.trim().replaceAll(',', '.'))?.round();
  }
  return null;
}
