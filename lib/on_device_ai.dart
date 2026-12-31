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
  return parts.join(' · ');
}

/// Erstellt einen kompakten Prompt für Gemini Nano (innerhalb des ~4k-Token-Limits),
/// sodass das Modell sowohl Fragen zum Trainingsstand beantworten als auch
/// strukturierte Aktivitäts- oder Gewichtseinträge vorschlagen kann.
String buildFitnessAiPrompt({
  required FitnessStore store,
  required List<AiChatTurn> history,
  required String userMessage,
  DateTime? referenceDay,
}) {
  final today = dayOnly(referenceDay ?? DateTime.now());
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  final stepSummary = store.stepPeriodSummary(today);
  final latestWeight = store.sortedWeights.isNotEmpty ? store.sortedWeights.last : null;
  final recentActivities = store.sortedActivities.take(8).toList();
  final sports = store.availableSports.isNotEmpty
      ? store.availableSports.join(', ')
      : defaultSports.join(', ');

  final buffer = StringBuffer()
    ..writeln('Du bist der lokale Offline-Fitness-Assistent der App Fitter. Antworte kurz, freundlich und auf Deutsch.')
    ..writeln('Heute ist ${weekdayNames[today.weekday - 1]}, ${healthDayKey(today)} (Gestern: ${healthDayKey(yesterday)}).')
    ..writeln('Verfügbare Sportarten: $sports.')
    ..writeln()
    ..writeln('Aktuelle Nutzerdaten:')
    ..writeln('- Wochenziel: ${store.thisWeekSessions}/${store.weeklyGoal} Einheiten diese Woche (${store.thisWeekMinutes} Min.), Streak: ${store.currentStreak} Tage.')
    ..writeln('- Schritte heute: ${store.stepsOn(today) != null ? formatSteps(store.stepsOn(today)!) : "keine Daten"}.')
    ..write('- Schritt-Zeitraum (${stepSummary.startWeekday == null ? "Letzte 7 Tage" : "Ab ${weekdayNames[stepSummary.startWeekday! - 1]}"}): ')
    ..write('${formatSteps(stepSummary.sum)} Schritte, Ø ${formatSteps(stepSummary.average)}/Tag');
  if (store.stepPeriodGoal != null) {
    final remaining = store.stepPeriodGoal! - stepSummary.sum;
    buffer.write(', Ziel: ${formatSteps(store.stepPeriodGoal!)}');
    if (remaining > 0) {
      buffer.write(' (noch ${formatSteps(remaining)}');
      if (stepSummary.remainingDays > 0) {
        final perDay = (remaining / stepSummary.remainingDays).ceil();
        buffer.write(', Ø ${formatSteps(perDay)}/Resttag');
      }
      buffer.write(')');
    } else {
      buffer.write(' (erreicht)');
    }
  }
  buffer.writeln('.');
  if (latestWeight != null) {
    buffer.write('- Letztes Gewicht: ${formatDecimal(latestWeight.kg)} kg (${healthDayKey(latestWeight.date)})');
    if (store.weightGoalKg != null) {
      buffer.write(', Ziel: ${formatDecimal(store.weightGoalKg!)} kg');
    }
    buffer.writeln('.');
  }
  if (recentActivities.isNotEmpty) {
    buffer.writeln('- Letzte Aktivitäten:');
    for (final entry in recentActivities) {
      buffer.writeln('  * ${healthDayKey(entry.date)}: ${_compactEntrySummary(entry)}');
    }
  }
  buffer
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
