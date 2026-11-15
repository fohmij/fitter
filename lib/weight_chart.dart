import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'fitness_data.dart';
import 'fitness_ui.dart';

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
  WeightChart({super.key, required this.entries, required this.range});

  @override
  Widget build(BuildContext context) {
    final end = DateTime.now();
    final start = dayOnly(end).subtract(Duration(days: range.days - 1));
    final points = entries.where((e) => !e.date.isBefore(start) &&
        !e.date.isAfter(end)).toList()..sort((a, b) => a.date.compareTo(b.date));
    if (points.isEmpty) {
      return SizedBox(height: 192, child: Center(
        child: Text('Noch keine Gewichtswerte in diesem Zeitraum.',
          textAlign: TextAlign.center, style: TextStyle(color: muted))));
    }
    return SizedBox(height: 210, width: double.infinity,
      child: CustomPaint(painter: WeightChartPainter(points, start, end,
        labelColor: muted, gridColor: border, fillColor: softBlue, dotColor: cardColor)));
  }
}

class WeightChartPainter extends CustomPainter {
  final List<WeightEntry> points;
  final DateTime start;
  final DateTime end;
  final Color labelColor;
  final Color gridColor;
  final Color fillColor;
  final Color dotColor;
  WeightChartPainter(this.points, this.start, this.end, {
    required this.labelColor, required this.gridColor,
    required this.fillColor, required this.dotColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final left = 43.0;
    final right = 8.0;
    final top = 16.0;
    final bottom = 33.0;
    final w = math.max(1.0, size.width - left - right);
    final h = math.max(1.0, size.height - top - bottom);

    final minKg = points.map((p) => p.kg).reduce(math.min);
    final maxKg = points.map((p) => p.kg).reduce(math.max);
    final lower = minKg - math.max(0.5, (maxKg - minKg) * .25);
    final upper = maxKg + math.max(0.5, (maxKg - minKg) * .25);
    final span = upper - lower;
    final interval = math.max(1, end.millisecondsSinceEpoch - start.millisecondsSinceEpoch);

    void paintText(String text, Offset position, {TextAlign align = TextAlign.left}) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(color: labelColor, fontSize: 10, fontWeight: FontWeight.w500)),
        textDirection: TextDirection.ltr, textAlign: align,
      )..layout();
      final x = align == TextAlign.right ? position.dx - tp.width : position.dx;
      tp.paint(canvas, Offset(x, position.dy));
    }

    for (var i = 0; i <= 3; i++) {
      final y = top + h * i / 3;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y),
        Paint()..color = gridColor..strokeWidth = 1);
      paintText((upper - span * i / 3).toStringAsFixed(1).replaceAll('.', ','), Offset(0, y - 7));
    }

    Offset offset(WeightEntry p) {
      final ratioX = (p.date.millisecondsSinceEpoch - start.millisecondsSinceEpoch) / interval;
      final ratioY = (p.kg - lower) / span;
      return Offset(left + w * ratioX.clamp(0.0, 1.0), top + h * (1 - ratioY));
    }

    final sorted = points.map(offset).toList();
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
    for (final p in sorted) {
      canvas.drawCircle(p, 4.7, Paint()..color = dotColor);
      canvas.drawCircle(p, 3.5, Paint()..color = accent);
    }
    paintText(shortDate(start), Offset(left, size.height - 17));
    paintText(shortDate(end), Offset(size.width - right, size.height - 17), align: TextAlign.right);
  }

  @override
  bool shouldRepaint(covariant WeightChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.start != start ||
      oldDelegate.end != end || oldDelegate.labelColor != labelColor ||
      oldDelegate.gridColor != gridColor || oldDelegate.fillColor != fillColor ||
      oldDelegate.dotColor != dotColor;
}
