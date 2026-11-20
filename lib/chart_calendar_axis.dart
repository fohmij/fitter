import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Beschriftungen und senkrechte Rasterlinien für Datumsgrafiken.
/// Monat: Kalenderwochen; Jahr: einzelne Kalendermonate.
enum ChartCalendarAxis { week, month, year }

class ChartDateAxis {
  static const _months = <String>[
    'Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun',
    'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
  ];

  static DateTime _utc(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  static int _isoWeek(DateTime date) {
    final thursday = _utc(date).add(Duration(days: 4 - date.weekday));
    final jan4 = DateTime.utc(thursday.year, 1, 4);
    final firstMonday = jan4.subtract(Duration(days: jan4.weekday - 1));
    return 1 + thursday.difference(firstMonday).inDays ~/ 7;
  }

  static void paint(
    Canvas canvas, {
    required Size size,
    required DateTime start,
    required DateTime end,
    required ChartCalendarAxis mode,
    required double left,
    required double right,
    required double top,
    required double bottom,
    required Color textColor,
    required Color gridColor,
  }) {
    final first = _utc(start);
    final last = _utc(end);
    final msRange = math.max(1, last.millisecondsSinceEpoch - first.millisecondsSinceEpoch);
    final plotWidth = math.max(1.0, size.width - left - right);
    final plotBottom = size.height - bottom;
    double x(DateTime date) => left + plotWidth *
        ((date.millisecondsSinceEpoch - first.millisecondsSinceEpoch) / msRange);

    void label(String value, double atX,
        {double fontSize = 9.5, double topOffset = 10}) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: TextStyle(
          color: textColor, fontSize: fontSize, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final lx = (atX - painter.width / 2)
          .clamp(left - 4, size.width - right - painter.width + 4).toDouble();
      painter.paint(canvas, Offset(lx, plotBottom + topOffset));
    }

    if (mode == ChartCalendarAxis.week) {
      // Sieben Tagespositionen decken sich mit den Mittelpunkten der
      // Gewichtsmessungen. Zwei Achsenzeilen: Wochentage direkt unter dem
      // Plot und Start-/Enddatum darunter, ohne zusätzliche Diagrammhöhe.
      const weekdays = <String>['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
      for (var i = 0; i < 7; i++) {
        final weekday = first.add(Duration(days: i)).weekday;
        final middle = left + plotWidth * (i + .5) / 7;
        label(weekdays[weekday - 1], middle,
          fontSize: 9.5, topOffset: 1);
      }
      label('${first.day}.${first.month}.', left + 17,
        fontSize: 10, topOffset: 20);
      label('${last.day}.${last.month}.', size.width - right - 17,
        fontSize: 10, topOffset: 20);
      return;
    }

    // Für die Monatsansicht beginnt jede Kalenderwoche montags; für die
    // Jahresansicht beginnt der Bereich jeweils am Ersten eines Monats.
    DateTime segmentStart;
    late DateTime Function(DateTime) next;
    if (mode == ChartCalendarAxis.month) {
      segmentStart = first.subtract(Duration(days: first.weekday - 1));
      next = (date) => date.add(const Duration(days: 7));
    } else {
      segmentStart = DateTime.utc(first.year, first.month);
      next = (date) => DateTime.utc(date.year, date.month + 1);
    }
    var safety = 0;
    while (!segmentStart.isAfter(last) && safety++ < 60) {
      final segmentEnd = next(segmentStart);
      final visibleStart = segmentStart.isBefore(first) ? first : segmentStart;
      final visibleEnd = segmentEnd.isAfter(last) ? last : segmentEnd;
      if (!segmentStart.isBefore(first)) {
        final boundary = x(segmentStart);
        if (boundary >= left && boundary <= size.width - right) {
          canvas.drawLine(Offset(boundary, top), Offset(boundary, plotBottom),
            Paint()..color = gridColor.withValues(alpha: .55)..strokeWidth = .8);
        }
      }
      final spanWidth = x(visibleEnd) - x(visibleStart);
      if (spanWidth >= (mode == ChartCalendarAxis.month ? 29.0 : 13.0)) {
        final middle = (x(visibleStart) + x(visibleEnd)) / 2;
        label(mode == ChartCalendarAxis.month
            ? 'KW ${_isoWeek(segmentStart)}'
            : _months[segmentStart.month - 1], middle,
          fontSize: mode == ChartCalendarAxis.month ? 9.5 : 9);
      }
      segmentStart = segmentEnd;
    }
  }
}
