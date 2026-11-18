import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'fitness_data.dart';
import 'fitness_ui.dart';
import 'chart_calendar_axis.dart';

enum WeightRange { week, month, year }

extension WeightRangeLabel on WeightRange {
  String get label => switch (this) {
    WeightRange.week => 'Woche',
    WeightRange.month => 'Monat',
    WeightRange.year => 'Jahr',
  };
  int get days => switch (this) {
    WeightRange.week => 7,
    WeightRange.month => 30,
    WeightRange.year => 365,
  };
}

class WeightChart extends StatelessWidget {
  final List<WeightEntry> entries;
  final WeightRange range;
  final double? startWeightKg;
  final double? goalWeightKg;
  final int? axisMinKg;
  final int? axisMaxKg;
  const WeightChart({super.key, required this.entries, required this.range,
    this.startWeightKg, this.goalWeightKg,
    this.axisMinKg, this.axisMaxKg});

  @override
  Widget build(BuildContext context) {
    final end = dayOnly(DateTime.now());
    final start = DateTime(end.year, end.month, end.day - range.days + 1);
    final points = entries.where((e) => !e.date.isBefore(start) &&
        !e.date.isAfter(end)).toList()..sort((a, b) => a.date.compareTo(b.date));
    if (points.isEmpty && startWeightKg == null && goalWeightKg == null) {
      return SizedBox(height: 192, child: Center(
        child: Text('Noch keine Gewichtswerte in diesem Zeitraum.',
          textAlign: TextAlign.center, style: TextStyle(color: muted))));
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(height: 210, width: double.infinity,
      child: CustomPaint(painter: WeightChartPainter(points, start, end,
        range: range,
        startWeightKg: startWeightKg, goalWeightKg: goalWeightKg,
        axisMinKg: axisMinKg, axisMaxKg: axisMaxKg,
        startLineColor: isDark ? const Color(0xFFFFBC64) : const Color(0xFFB66B12),
        goalLineColor: isDark ? const Color(0xFF54D7AF) : const Color(0xFF0E9471),
        labelColor: muted, gridColor: border, fillColor: softBlue,
        dotColor: cardColor)));
  }
}

class WeightChartPainter extends CustomPainter {
  final List<WeightEntry> points;
  final DateTime start;
  final DateTime end;
  final WeightRange range;
  final int? axisMinKg;
  final int? axisMaxKg;
  final Color labelColor;
  final Color gridColor;
  final Color fillColor;
  final Color dotColor;
  final double? startWeightKg;
  final double? goalWeightKg;
  final Color startLineColor;
  final Color goalLineColor;
  WeightChartPainter(this.points, this.start, this.end, {
    required this.labelColor, required this.gridColor,
    required this.fillColor, required this.dotColor,
    this.startWeightKg, this.goalWeightKg,
    this.range = WeightRange.month, this.axisMinKg, this.axisMaxKg,
    this.startLineColor = const Color(0xFFB66B12),
    this.goalLineColor = const Color(0xFF0E9471),
  });

  @override
  void paint(Canvas canvas, Size size) {
    final left = 43.0;
    final right = 8.0;
    final hasReferenceLines = startWeightKg != null || goalWeightKg != null;
    // Platz für die Legende, ohne die bestehende Kartenhöhe zu verändern.
    final top = hasReferenceLines ? 37.0 : 16.0;
    final bottom = 33.0;
    final w = math.max(1.0, size.width - left - right);
    final h = math.max(1.0, size.height - top - bottom);

    // Die Grenzen schließen Start- und Zielgewicht ein, auch wenn sie weit
    // außerhalb der vorhandenen Messungen liegen.
    final values = <double>[
      ...points.map((p) => p.kg),
      if (startWeightKg != null) startWeightKg!,
      if (goalWeightKg != null) goalWeightKg!,
    ];
    if (values.isEmpty) return;
    final hasFixedRange = axisMinKg != null && axisMaxKg != null &&
        axisMinKg! < axisMaxKg!;
    final double lower;
    final double upper;
    final int tickStep;
    final int bottomTick;
    final int topTick;
    if (hasFixedRange) {
      lower = axisMinKg!.toDouble();
      upper = axisMaxKg!.toDouble();
      // Gerundete Beschriftung ohne Änderung der gewählten Diagrammgrenzen.
      tickStep = math.max(1, ((upper - lower) / 5).round());
      bottomTick = (lower / tickStep).ceil() * tickStep;
      topTick = (upper / tickStep).floor() * tickStep;
    } else {
      final minKg = values.reduce(math.min);
      final maxKg = values.reduce(math.max);
      final margin = math.max(0.5, (maxKg - minKg) * .25);
      final paddedMin = minKg - margin;
      final paddedMax = maxKg + margin;
      tickStep = math.max(1, ((paddedMax - paddedMin) / 3).ceil());
      bottomTick = (paddedMin / tickStep).floor() * tickStep;
      topTick = (paddedMax / tickStep).ceil() * tickStep;
      lower = bottomTick.toDouble();
      upper = topTick.toDouble();
    }
    final span = math.max(0.01, upper - lower);
    int stamp(DateTime date) => DateTime.utc(
        date.year, date.month, date.day).millisecondsSinceEpoch;
    final interval = math.max(1, stamp(end) - stamp(start));

    void paintText(String text, Offset position, {TextAlign align = TextAlign.left}) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(color: labelColor, fontSize: 10, fontWeight: FontWeight.w500)),
        textDirection: TextDirection.ltr, textAlign: align,
      )..layout();
      final x = align == TextAlign.right ? position.dx - tp.width : position.dx;
      tp.paint(canvas, Offset(x, position.dy));
    }

    for (var kg = bottomTick; kg <= topTick; kg += tickStep) {
      final y = top + h * (1 - (kg - lower) / span);
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y),
        Paint()..color = gridColor..strokeWidth = 1);
      paintText('$kg', Offset(0, y - 7));
    }

    ChartDateAxis.paint(canvas, size: size, start: start, end: end,
      mode: switch (range) {
        WeightRange.week => ChartCalendarAxis.week,
        WeightRange.month => ChartCalendarAxis.month,
        WeightRange.year => ChartCalendarAxis.year,
      },
      left: left, right: right, top: top, bottom: bottom,
      textColor: labelColor, gridColor: gridColor);

    // Kleine Farblegende oberhalb des Diagramms: die Beschriftungen
    // kollidieren dadurch nicht mit Messpunkten oder nahen Referenzlinien.
    if (hasReferenceLines) {
      void paintLegend(String title, double kg, Color color, {bool rightAligned = false}) {
        final label = '$title ${formatDecimal(kg)} kg';
        final tp = TextPainter(
          text: TextSpan(text: label, style: TextStyle(
            color: color, fontSize: 10, fontWeight: FontWeight.w700)),
          textDirection: TextDirection.ltr,
        )..layout();
        final width = tp.width + 16;
        final x = rightAligned ? size.width - right - width : left;
        canvas.drawLine(Offset(x, 13), Offset(x + 10, 13),
          Paint()..color = color..strokeWidth = 2.2..strokeCap = StrokeCap.round);
        tp.paint(canvas, Offset(x + 14, 7));
      }
      if (startWeightKg != null) {
        paintLegend('Start', startWeightKg!, startLineColor);
      }
      if (goalWeightKg != null) {
        paintLegend('Ziel', goalWeightKg!, goalLineColor, rightAligned: true);
      }
    }

    void paintReferenceLine(double value, Color color) {
      final y = top + h * (1 - (value - lower) / span);
      final paint = Paint()..color = color..strokeWidth = 1.8;
      final lastX = size.width - right;
      // Gestrichelte Linien unterscheiden sich klar vom gemessenen Verlauf.
      for (var x = left; x < lastX; x += 11) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 7, lastX), y), paint);
      }
    }

    Offset offset(WeightEntry p) {
      final ratioX = (stamp(p.date) - stamp(start)) / interval;
      final ratioY = (p.kg - lower) / span;
      return Offset(left + w * ratioX.clamp(0.0, 1.0), top + h * (1 - ratioY));
    }

    final sorted = points.map(offset).toList();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(left, top, w, h));
    if (sorted.length > 1) {
      final area = Path()..moveTo(sorted.first.dx, top + h)
        ..lineTo(sorted.first.dx, sorted.first.dy);
      final line = Path()..moveTo(sorted.first.dx, sorted.first.dy);
      for (final p in sorted.skip(1)) {
        line.lineTo(p.dx, p.dy);
        area.lineTo(p.dx, p.dy);
      }
      area.lineTo(sorted.last.dx, top + h);
      area.close();
      canvas.drawPath(area, Paint()..color = fillColor);
      canvas.drawPath(line, Paint()..color = accent..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke);
    }
    // Auch außerhalb der festgelegten Y-Spanne werden keine Kurven gezeichnet.
    // Referenzlinien über der blauen Fläche, aber hinter den Messpunkten.
    if (startWeightKg != null) paintReferenceLine(startWeightKg!, startLineColor);
    if (goalWeightKg != null) paintReferenceLine(goalWeightKg!, goalLineColor);
    for (final p in sorted) {
      canvas.drawCircle(p, 4.7, Paint()..color = dotColor);
      canvas.drawCircle(p, 3.5, Paint()..color = accent);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant WeightChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.start != start ||
      oldDelegate.end != end || oldDelegate.labelColor != labelColor ||
      oldDelegate.gridColor != gridColor || oldDelegate.fillColor != fillColor ||
      oldDelegate.dotColor != dotColor ||
      oldDelegate.startWeightKg != startWeightKg ||
      oldDelegate.goalWeightKg != goalWeightKg ||
      oldDelegate.axisMinKg != axisMinKg ||
      oldDelegate.axisMaxKg != axisMaxKg ||
      oldDelegate.range != range ||
      oldDelegate.startLineColor != startLineColor ||
      oldDelegate.goalLineColor != goalLineColor;
}
