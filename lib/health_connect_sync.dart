import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
import 'package:permission_handler/permission_handler.dart';

DateTime _dayOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// Ein Kalendertag mit den aus Radfahr-Sessions berechneten Summen.
class CyclingDay {
  final double kilometers;
  final int seconds;
  final int rideCount;
  const CyclingDay(this.kilometers, this.seconds, this.rideCount);
}

class HealthAccessStatus {
  final bool steps;
  final bool workouts;
  const HealthAccessStatus({required this.steps, required this.workouts});

  bool get hasAny => steps || workouts;
  bool get hasAll => steps && workouts;
}

class HealthDailySnapshot {
  final Map<DateTime, int> steps;
  final Map<DateTime, CyclingDay> cycling;
  final DateTime startDay;
  final DateTime endDay;
  final int ridesWithoutDistance;
  final bool stepsSynced;
  final bool workoutsSynced;
  const HealthDailySnapshot({required this.steps, required this.cycling,
    required this.startDay, required this.endDay,
    required this.ridesWithoutDistance,
    this.stepsSynced = true,
    this.workoutsSynced = true});
}

/// Liest nur Schritte, Trainingseinheiten und Distanzen. Es werden keine
/// Health-Connect-Daten verändert oder dorthin zurückgeschrieben.
class HealthConnectReader {
  final Health _health = Health();
  bool _configured = false;
  static const _stepTypes = <HealthDataType>[HealthDataType.STEPS];
  static const _workoutTypes = <HealthDataType>[
    HealthDataType.WORKOUT,
    HealthDataType.DISTANCE_DELTA,
    HealthDataType.TOTAL_CALORIES_BURNED,
  ];
  static const _allTypes = <HealthDataType>[
    HealthDataType.STEPS,
    HealthDataType.WORKOUT,
    HealthDataType.DISTANCE_DELTA,
    HealthDataType.TOTAL_CALORIES_BURNED,
  ];

  Future<void> _configure() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw StateError('Health Connect steht nur auf Android zur Verfügung.');
    }
    if (!_configured) {
      await _health.configure();
      _configured = true;
    }
  }

  Future<bool> isAvailable() async {
    await _configure();
    return _health.isHealthConnectAvailable();
  }

  Future<HealthAccessStatus> checkAccess() async {
    await _configure();
    final steps = await _health.hasPermissions(
      _stepTypes,
      permissions: const [HealthDataAccess.READ],
    ) ?? false;
    final workouts = await _health.hasPermissions(
      _workoutTypes,
      permissions: const [
        HealthDataAccess.READ,
        HealthDataAccess.READ,
        HealthDataAccess.READ,
      ],
    ) ?? false;
    return HealthAccessStatus(steps: steps, workouts: workouts);
  }

  Future<bool> hasAccess() async => (await checkAccess()).hasAny;

  Future<bool> requestAccess() async {
    await _configure();
    if (!await _health.isHealthConnectAvailable()) return false;
    // Laufzeitberechtigungen best-effort anfragen, aber niemals den eigentlichen
    // Health-Connect-Berechtigungsdialog blockieren.
    try {
      await Permission.activityRecognition.request();
    } catch (_) {}
    try {
      await Permission.location.request();
    } catch (_) {}
    final granted = await _health.requestAuthorization(
      _allTypes,
      permissions: const [
        HealthDataAccess.READ,
        HealthDataAccess.READ,
        HealthDataAccess.READ,
        HealthDataAccess.READ,
      ],
    );
    if (!granted) return (await checkAccess()).hasAny;
    return (await checkAccess()).hasAny;
  }

  /// Standardmäßig nur die letzten 30 Tage: Health Connect begrenzt
  /// historische Zugriffe ohne separate HISTORY-Berechtigung.
  Future<HealthDailySnapshot> readRecent({
    int days = 30,
    HealthAccessStatus? access,
  }) async {
    await _configure();
    final effectiveAccess = access ?? await checkAccess();
    final now = DateTime.now();
    final endDay = _dayOnly(now);
    final startDay = DateTime(endDay.year, endDay.month,
      endDay.day - days + 1);

    // Aggregierte Tagesabfragen vermeiden, Schritte aus mehreren Quellen
    // einfach zu summieren (und damit mehrfach zu zählen).
    final steps = <DateTime, int>{};
    var stepsSynced = false;
    if (effectiveAccess.steps) {
      for (var offset = 0; offset < days; offset++) {
        final day = DateTime(startDay.year, startDay.month,
          startDay.day + offset);
        final dayEnd = DateTime(day.year, day.month, day.day + 1);
        final queryEnd = dayEnd.isAfter(now) ? now : dayEnd;
        if (!queryEnd.isAfter(day)) continue;
        try {
          final value = await _health.getTotalStepsInInterval(day, queryEnd);
          if (value != null) {
            steps[day] = value;
            stepsSynced = true;
          }
        } catch (error) {
          debugPrint('Health Connect Schritte ($day): $error');
        }
      }
      // Fallback, falls die aggregierte Abfrage auf dem Gerät nichts liefert.
      if (!stepsSynced) {
        try {
          final rawPoints = await _health.getHealthDataFromTypes(
            types: const [HealthDataType.STEPS],
            startTime: startDay,
            endTime: now,
          );
          final deduped = _health.removeDuplicates(rawPoints);
          for (final point in deduped) {
            if (point.value is! NumericHealthValue) continue;
            final day = _dayOnly(point.dateFrom.toLocal());
            final count = (point.value as NumericHealthValue).numericValue.round();
            if (count > 0) {
              steps.update(day, (v) => v + count, ifAbsent: () => count);
            }
          }
          stepsSynced = true;
        } catch (error) {
          debugPrint('Health Connect Schritte-Fallback: $error');
        }
      }
    }

    // WORKOUT identifiziert Radfahren; DISTANCE_DELTA dient nur dann als
    // Fallback, wenn zur einzelnen Radtour keine Workout-Distanz geliefert wird.
    final kilometers = <DateTime, double>{};
    final duration = <DateTime, int>{};
    final counts = <DateTime, int>{};
    var missingDistance = 0;
    var workoutsSynced = false;
    if (effectiveAccess.workouts) {
      try {
        final points = await _health.getHealthDataFromTypes(
          types: const [HealthDataType.WORKOUT, HealthDataType.DISTANCE_DELTA],
          startTime: startDay, endTime: now);
        final rides = points.where((p) => p.type == HealthDataType.WORKOUT &&
          p.value is WorkoutHealthValue &&
          (p.value as WorkoutHealthValue).workoutActivityType ==
              HealthWorkoutActivityType.BIKING).toList();
        final distances = points.where((p) =>
          p.type == HealthDataType.DISTANCE_DELTA &&
          p.value is NumericHealthValue).toList();

        final candidates = <_Ride>[];
        for (final ride in rides) {
          final start = ride.dateFrom.toLocal();
          final end = ride.dateTo.toLocal();
          if (!end.isAfter(start) || end.isAfter(now)) continue;
          final value = ride.value as WorkoutHealthValue;
          var meters = _distanceMeters(value.totalDistance,
            value.totalDistanceUnit ?? HealthDataUnit.METER);
          if (meters <= 0) {
            // Nur Distanz-Segmente derselben aufzeichnenden App und innerhalb
            // der Session heranziehen, niemals die Tages-Gesamtdistanz.
            final matching = distances.where((d) => d.sourceId == ride.sourceId &&
              !d.dateFrom.toLocal().isBefore(start.subtract(const Duration(seconds: 5))) &&
              !d.dateTo.toLocal().isAfter(end.add(const Duration(seconds: 5))));
            final seen = <String>{};
            meters = 0;
            for (final part in matching) {
              if (!seen.add(part.uuid)) continue;
              meters += _distanceMeters(
                (part.value as NumericHealthValue).numericValue,
                part.unit);
            }
          }
          if (meters <= 0) {
            missingDistance++;
            continue;
          }
          candidates.add(_Ride(start, end, meters));
        }

        // Identische Workouts, die z.B. Google Fit und eine Smartwatch
        // beide nach Health Connect geschrieben haben, nur einmal zählen.
        candidates.sort((a, b) => b.meters.compareTo(a.meters));
        final unique = <_Ride>[];
        for (final ride in candidates) {
          if (unique.any((other) => _sameRide(other, ride))) continue;
          unique.add(ride);
        }

        for (final ride in unique) {
          final totalSeconds = ride.end.difference(ride.start).inMilliseconds / 1000;
          var cursor = ride.start.isBefore(startDay) ? startDay : ride.start;
          while (cursor.isBefore(ride.end)) {
            final day = _dayOnly(cursor);
            final next = DateTime(day.year, day.month, day.day + 1);
            final boundary = ride.end.isBefore(next) ? ride.end : next;
            final seconds = boundary.difference(cursor).inMilliseconds / 1000;
            if (seconds <= 0) break;
            final portion = seconds / totalSeconds;
            kilometers.update(day, (v) => v + ride.meters * portion / 1000,
              ifAbsent: () => ride.meters * portion / 1000);
            duration.update(day, (v) => v + (seconds).round(),
              ifAbsent: () => seconds.round());
            counts.update(day, (v) => v + 1, ifAbsent: () => 1);
            cursor = boundary;
          }
        }
        workoutsSynced = true;
      } catch (error) {
        debugPrint('Health Connect Workouts: $error');
      }
    }

    return HealthDailySnapshot(
      steps: steps,
      cycling: {
        for (final day in kilometers.keys)
          day: CyclingDay(kilometers[day]!, math.max(1, duration[day] ?? 0),
            counts[day] ?? 1),
      },
      startDay: startDay, endDay: endDay,
      ridesWithoutDistance: missingDistance,
      stepsSynced: stepsSynced,
      workoutsSynced: workoutsSynced,
    );
  }

  double _distanceMeters(num? value, HealthDataUnit unit) {
    if (value == null || value <= 0) return 0;
    return switch (unit) {
      HealthDataUnit.MILE => value.toDouble() * 1609.344,
      HealthDataUnit.FOOT => value.toDouble() * 0.3048,
      HealthDataUnit.YARD => value.toDouble() * 0.9144,
      HealthDataUnit.CENTIMETER => value.toDouble() / 100,
      _ => value.toDouble(),
    };
  }

  bool _sameRide(_Ride a, _Ride b) {
    final startsClose = a.start.difference(b.start).inSeconds.abs() <= 90;
    final endsClose = a.end.difference(b.end).inSeconds.abs() <= 90;
    final distanceClose = (a.meters - b.meters).abs() <=
        math.max(300, math.max(a.meters, b.meters) * 0.1);
    return startsClose && endsClose && distanceClose;
  }
}

class _Ride {
  final DateTime start;
  final DateTime end;
  final double meters;
  const _Ride(this.start, this.end, this.meters);
}
