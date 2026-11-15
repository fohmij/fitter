import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'fitness_data.dart';
import 'fitness_ui.dart';

/// Zeitraum wie beim Gewichtsverlauf: die letzten 30 bzw. 365 Tage.
enum ExerciseRange { month, year }

extension ExerciseRangeLabel on ExerciseRange {
  String get label => this == ExerciseRange.month ? 'Monat' : 'Jahr';
  int get days => this == ExerciseRange.month ? 30 : 365;
}

/// Die Achse passt sich dem Satztyp an: Wiederholungen oder Sekunden.
enum ExerciseMetric { repetitions, duration }

/// Jeder Punkt steht für eine protokollierte Einheit. Eine Einheit speichert
/// bislang einen gemeinsamen Wert für die Sätze, nicht jeden Satz einzeln.
class ExerciseProgressPoint {
  final String activityId;
  final DateTime date;
  final int repetitionsPerSet;
  final int? secondsPerSet;
  final int sets;

  const ExerciseProgressPoint({
    required this.activityId,
    required this.date,
    required this.repetitionsPerSet,
    required this.sets,
    this.secondsPerSet,
  });

  int get value => secondsPerSet ?? repetitionsPerSet;
}

bool _hasChartableSets(SportEntry entry) =>
    entry.kind == ActivityKind.sets &&
    entry.exercise != null &&
    entry.exercise!.trim().isNotEmpty &&
    (entry.sets ?? 0) > 0 &&
    (entry.secondsPerSet == null
        ? (entry.repetitions ?? 0) > 0
        : entry.secondsPerSet! > 0);

bool _hasChartableExercise(WorkoutExercise exercise) =>
    exercise.name.trim().isNotEmpty &&
    exercise.sets > 0 &&
    (exercise.secondsPerSet == null
        ? exercise.reps > 0 : exercise.secondsPerSet! > 0);

bool _matchesExercise(SportEntry entry, String sport, String exercise) =>
    _hasChartableSets(entry) &&
    entry.sport.trim().toLowerCase() == sport.trim().toLowerCase() &&
    entry.exercise!.trim().toLowerCase() == exercise.trim().toLowerCase();

/// Auch frühere Sportarten und zeitbasierte Übungen aus gespeicherten
/// Aktivitäten und Vorlagen stehen zur Auswahl.
List<String> exerciseProgressSports(FitnessStore store) {
  final result = <String>[];
  final normalized = <String>{};
  void add(String sport) {
    final name = sport.trim();
    if (name.isNotEmpty && normalized.add(name.toLowerCase())) result.add(name);
  }

  for (final sport in store.availableSports) add(sport);
  for (final entry in store.activities.where(_hasChartableSets)) add(entry.sport);
  for (final workout in store.workouts) {
    if (workout.kind == ActivityKind.sets &&
        workout.exercises.any(_hasChartableExercise)) {
      add(workout.sport);
    }
  }
  return result;
}

List<String> exerciseNamesForSport(FitnessStore store, String sport) {
  final result = <String>[];
  final normalized = <String>{};
  void add(String exercise) {
    final name = exercise.trim();
    if (name.isNotEmpty && normalized.add(name.toLowerCase())) result.add(name);
  }

  for (final entry in store.activities) {
    if (entry.sport.trim().toLowerCase() == sport.trim().toLowerCase() &&
        _hasChartableSets(entry)) {
      add(entry.exercise!);
    }
  }
  for (final workout in store.workouts) {
    if (workout.sport.trim().toLowerCase() != sport.trim().toLowerCase() ||
        workout.kind != ActivityKind.sets) continue;
    for (final exercise in workout.exercises.where(_hasChartableExercise)) {
      add(exercise.name);
    }
  }
  result.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return result;
}

/// Falls derselbe Übungsname sowohl zeit- als auch wiederholungsbasierte
/// Einträge hat, bestimmt der neueste Eintrag den angezeigten Achsentyp.
/// So werden unterschiedliche Einheiten nie in einer Linie vermischt.
ExerciseMetric exerciseMetricForSport(
    FitnessStore store, String sport, String exercise) {
  final sessions = store.activities
      .where((entry) => _matchesExercise(entry, sport, exercise)).toList()
    ..sort((a, b) {
      final date = b.date.compareTo(a.date);
      return date == 0 ? b.id.compareTo(a.id) : date;
    });
  if (sessions.isNotEmpty) {
    return sessions.first.secondsPerSet != null
        ? ExerciseMetric.duration : ExerciseMetric.repetitions;
  }
  for (final workout in store.workouts.reversed) {
    if (workout.kind != ActivityKind.sets ||
        workout.sport.trim().toLowerCase() != sport.trim().toLowerCase()) {
      continue;
    }
    for (final item in workout.exercises.reversed) {
      if (_hasChartableExercise(item) &&
          item.name.trim().toLowerCase() == exercise.trim().toLowerCase()) {
        return item.secondsPerSet != null
            ? ExerciseMetric.duration : ExerciseMetric.repetitions;
      }
    }
  }
  return ExerciseMetric.repetitions;
}

List<ExerciseProgressPoint> exerciseProgressPoints(
  List<SportEntry> entries, {
  required String sport,
  required String exercise,
  required ExerciseRange range,
  ExerciseMetric? metric,
  DateTime? referenceDate,
}) {
  final end = dayOnly(referenceDate ?? DateTime.now());
  final start = DateTime(end.year, end.month, end.day - range.days + 1);
  final matching = entries
      .where((entry) => _matchesExercise(entry, sport, exercise)).toList()
    ..sort((a, b) {
      final date = b.date.compareTo(a.date);
      return date == 0 ? b.id.compareTo(a.id) : date;
    });
  // Ohne explizite Auswahl folgt die Darstellung der neuesten protokollierten
  // Einheit; die Fortschrittsseite übergibt denselben Typ explizit.
  final selectedMetric = metric ??
      (matching.isNotEmpty && matching.first.secondsPerSet != null
          ? ExerciseMetric.duration : ExerciseMetric.repetitions);
  final filtered = <ExerciseProgressPoint>[];
  for (final entry in matching) {
    final isTimed = entry.secondsPerSet != null;
    if (isTimed != (selectedMetric == ExerciseMetric.duration)) continue;
    final date = dayOnly(entry.date);
    if (date.isBefore(start) || date.isAfter(end)) continue;
    filtered.add(ExerciseProgressPoint(
      activityId: entry.id,
      date: date,
      repetitionsPerSet: entry.repetitions ?? 0,
      secondsPerSet: entry.secondsPerSet,
      sets: entry.sets!,
    ));
  }
  filtered.sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.activityId.compareTo(b.activityId);
  });
  return filtered;
}

class ExerciseChart extends StatelessWidget {
  final List<ExerciseProgressPoint> points;
  final ExerciseRange range;
  final ExerciseMetric metric;

  const ExerciseChart({super.key, required this.points, required this.range,
    this.metric = ExerciseMetric.repetitions});

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return SizedBox(height: 212, child: Center(
        child: Text(metric == ExerciseMetric.duration
            ? 'Noch keine Zeitsätze in diesem Zeitraum.'
            : 'Noch keine Wiederholungssätze in diesem Zeitraum.',
          style: TextStyle(color: muted), textAlign: TextAlign.center),
      ));
    }
    final end = dayOnly(DateTime.now());
    final start = DateTime(end.year, end.month, end.day - range.days + 1);
    return SizedBox(height: 222, width: double.infinity,
      child: CustomPaint(painter: _ExerciseChartPainter(
        points: points,
        start: start,
        end: end,
        range: range,
        metric: metric,
        lineColor: accent,
        gridColor: border,
        labelColor: muted,
        fillColor: softBlue,
        dotBorderColor: cardColor,
      )),
    );
  }
}

class _ExerciseChartPainter extends CustomPainter {
  final List<ExerciseProgressPoint> points;
  final DateTime start;
  final DateTime end;
  final ExerciseRange range;
  final ExerciseMetric metric;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;
  final Color fillColor;
  final Color dotBorderColor;

  const _ExerciseChartPainter({
    required this.points,
    required this.start,
    required this.end,
    required this.range,
    required this.metric,
    required this.lineColor,
    required this.gridColor,
    required this.labelColor,
    required this.fillColor,
    required this.dotBorderColor,
  });

  static int _dayStamp(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch;

  void _drawLabel(Canvas canvas, String text, Offset position,
      {TextAlign align = TextAlign.left}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: TextStyle(
        color: labelColor, fontSize: 10, fontWeight: FontWeight.w500)),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout();
    var x = position.dx;
    if (align == TextAlign.right) x -= painter.width;
    if (align == TextAlign.center) x -= painter.width / 2;
    painter.paint(canvas, Offset(x, position.dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final left = metric == ExerciseMetric.duration ? 62.0 : 39.0;
    const right = 10.0;
    const top = 14.0;
    const bottom = 38.0;
    final width = math.max(1.0, size.width - left - right);
    final height = math.max(1.0, size.height - top - bottom);

    final maxValue = points.map((p) => p.value).reduce(math.max);
    final step = math.max(1, (maxValue / 4).ceil());
    final maximum = step * 4;
    final interval = math.max(1, _dayStamp(end) - _dayStamp(start));

    for (var i = 0; i <= 4; i++) {
      final y = top + height * i / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y),
        Paint()..color = gridColor..strokeWidth = 1);
      _drawLabel(canvas, metric == ExerciseMetric.duration
          ? formatSeconds(maximum - step * i)
          : '${maximum - step * i}', Offset(2, y - 7));
    }

    const abbreviatedMonths = [
      'Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun',
      'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
    ];
    final tickCount = range == ExerciseRange.month ? 3 : 5;
    for (var i = 0; i < tickCount; i++) {
      final ratio = i / (tickCount - 1);
      final d = DateTime.fromMillisecondsSinceEpoch(
        (_dayStamp(start) + interval * ratio).round(), isUtc: true);
      final label = range == ExerciseRange.month
          ? '${d.day}. ${abbreviatedMonths[d.month - 1]}'
          : '${abbreviatedMonths[d.month - 1]} ${d.year % 100}';
      final align = i == 0 ? TextAlign.left
          : i == tickCount - 1 ? TextAlign.right : TextAlign.center;
      _drawLabel(canvas, label, Offset(left + width * ratio, size.height - 23),
          align: align);
    }

    Offset position(ExerciseProgressPoint point) => Offset(
      left + width * ((_dayStamp(point.date) - _dayStamp(start)) / interval)
          .clamp(0.0, 1.0),
      top + height * (1 - point.value / maximum),
    );

    final plotted = points.map(position).toList();
    if (plotted.length > 1) {
      final line = Path()..moveTo(plotted.first.dx, plotted.first.dy);
      for (final point in plotted.skip(1)) {
        line.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(line, Paint()
        ..color = lineColor
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke);
    }
    for (final point in plotted) {
      canvas.drawCircle(point, 5, Paint()..color = dotBorderColor);
      canvas.drawCircle(point, 3.5, Paint()..color = lineColor);
    }
  }

  @override
  bool shouldRepaint(covariant _ExerciseChartPainter old) =>
      old.points != points || old.start != start || old.end != end ||
      old.range != range || old.metric != metric ||
      old.lineColor != lineColor ||
      old.gridColor != gridColor || old.labelColor != labelColor ||
      old.fillColor != fillColor || old.dotBorderColor != dotBorderColor;
}
