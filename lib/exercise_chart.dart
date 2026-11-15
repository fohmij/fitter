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

/// Ein Aktivitätseintrag speichert eine Wiederholungszahl je Satz. Daher steht
/// jeder Punkt für eine protokollierte Einheit (nicht für eine Summe aller Sätze).
class ExerciseProgressPoint {
  final String activityId;
  final DateTime date;
  final int repetitionsPerSet;
  final int sets;

  const ExerciseProgressPoint({
    required this.activityId,
    required this.date,
    required this.repetitionsPerSet,
    required this.sets,
  });
}

bool _hasRepetitionSets(SportEntry entry) =>
    entry.kind == ActivityKind.sets &&
    entry.exercise != null &&
    entry.exercise!.trim().isNotEmpty &&
    entry.secondsPerSet == null &&
    (entry.sets ?? 0) > 0 &&
    (entry.repetitions ?? 0) > 0;

bool _hasRepetitionExercise(WorkoutExercise exercise) =>
    exercise.name.trim().isNotEmpty &&
    exercise.sets > 0 &&
    exercise.reps > 0 &&
    exercise.secondsPerSet == null;

/// Aktive Sportarten bleiben auswählbar; frühere Aktivitäten/Vorlagen sind
/// weiterhin sichtbar, auch wenn die Sportart inzwischen deaktiviert wurde.
List<String> exerciseProgressSports(FitnessStore store) {
  final result = <String>[];
  final normalized = <String>{};
  void add(String sport) {
    final name = sport.trim();
    if (name.isNotEmpty && normalized.add(name.toLowerCase())) result.add(name);
  }

  for (final sport in store.availableSports) add(sport);
  for (final entry in store.activities.where(_hasRepetitionSets)) add(entry.sport);
  for (final workout in store.workouts) {
    if (workout.kind == ActivityKind.sets &&
        workout.exercises.any(_hasRepetitionExercise)) {
      add(workout.sport);
    }
  }
  return result;
}

/// Auch Übungen aus Vorlagen können gewählt werden. Ohne aufgezeichnete
/// Wiederholungssätze zeigt das Diagramm stattdessen einen Leerzustand.
List<String> exerciseNamesForSport(FitnessStore store, String sport) {
  final result = <String>[];
  final normalized = <String>{};
  void add(String exercise) {
    final name = exercise.trim();
    if (name.isNotEmpty && normalized.add(name.toLowerCase())) result.add(name);
  }

  for (final entry in store.activities) {
    if (entry.sport.toLowerCase() == sport.toLowerCase() &&
        _hasRepetitionSets(entry)) {
      add(entry.exercise!);
    }
  }
  for (final workout in store.workouts) {
    if (workout.sport.toLowerCase() != sport.toLowerCase() ||
        workout.kind != ActivityKind.sets) continue;
    for (final exercise in workout.exercises.where(_hasRepetitionExercise)) {
      add(exercise.name);
    }
  }
  result.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return result;
}

List<ExerciseProgressPoint> exerciseProgressPoints(
  List<SportEntry> entries, {
  required String sport,
  required String exercise,
  required ExerciseRange range,
  DateTime? referenceDate,
}) {
  final end = dayOnly(referenceDate ?? DateTime.now());
  final start = DateTime(end.year, end.month, end.day - range.days + 1);
  final filtered = <ExerciseProgressPoint>[];
  for (final entry in entries) {
    if (!_hasRepetitionSets(entry) ||
        entry.sport.toLowerCase() != sport.toLowerCase() ||
        entry.exercise!.trim().toLowerCase() != exercise.trim().toLowerCase()) {
      continue;
    }
    final date = dayOnly(entry.date);
    if (date.isBefore(start) || date.isAfter(end)) continue;
    filtered.add(ExerciseProgressPoint(
      activityId: entry.id,
      date: date,
      repetitionsPerSet: entry.repetitions!,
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

  const ExerciseChart({super.key, required this.points, required this.range});

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return SizedBox(height: 212, child: Center(
        child: Text('Noch keine Wiederholungssätze in diesem Zeitraum.',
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
    const left = 39.0;
    const right = 10.0;
    const top = 14.0;
    const bottom = 38.0;
    final width = math.max(1.0, size.width - left - right);
    final height = math.max(1.0, size.height - top - bottom);

    final mostReps = points.map((p) => p.repetitionsPerSet).reduce(math.max);
    final step = math.max(1, (mostReps / 4).ceil());
    final maximum = step * 4;
    final interval = math.max(1, _dayStamp(end) - _dayStamp(start));

    for (var i = 0; i <= 4; i++) {
      final y = top + height * i / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y),
        Paint()..color = gridColor..strokeWidth = 1);
      _drawLabel(canvas, '${maximum - step * i}', Offset(2, y - 7));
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
      top + height * (1 - point.repetitionsPerSet / maximum),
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
      old.range != range || old.lineColor != lineColor ||
      old.gridColor != gridColor || old.labelColor != labelColor ||
      old.fillColor != fillColor || old.dotBorderColor != dotBorderColor;
}
