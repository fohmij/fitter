import 'package:flutter/material.dart';
import 'fitness_data.dart';
import 'fitness_forms.dart';
import 'fitness_ui.dart';
import 'fitness_settings.dart';
import 'weight_chart.dart';
import 'exercise_chart.dart';
import 'interval_timer.dart';
import 'fitness_time.dart';

Future<void> confirmDelete(BuildContext context, VoidCallback onDelete) async {
  final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: Text('Eintrag löschen?'),
    content: Text('Diese Aktion kann nicht rückgängig gemacht werden.'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Abbrechen')),
      TextButton(onPressed: () => Navigator.pop(ctx, true),
        child: Text('Löschen', style: TextStyle(color: accent))),
    ],
  ));
  if (confirmed == true) onDelete();
}

class FitnessShell extends StatefulWidget {
  final FitnessStore store;
  FitnessShell({super.key, required this.store});
  @override
  State<FitnessShell> createState() => _FitnessShellState();
}

class _FitnessShellState extends State<FitnessShell> {
  int _tab = 1;
  DateTime _selectedDate = dayOnly(DateTime.now());
  late DateTime _visibleMonth = DateTime(_selectedDate.year, _selectedDate.month);
  late DateTime _visibleWeek = startOfWeek(_selectedDate);
  CalendarViewMode _calendarMode = CalendarViewMode.week;
  int _calendarFocusRequest = 0;

  void _openCalendarToday() {
    setState(() {
      _tab = 1;
      _calendarMode = CalendarViewMode.week;
      _selectedDate = dayOnly(DateTime.now());
      _visibleWeek = startOfWeek(_selectedDate);
      _calendarFocusRequest++;
    });
  }

  /// Nach dem Speichern den tatsächlich eingetragenen Tag anzeigen. Der FAB
  /// startet zwar mit heute, das Datum ist im Formular aber änderbar.
  Future<void> _addActivityForToday() async {
    final savedDay = await showSportForm(context, widget.store,
        initialDate: dayOnly(DateTime.now()));
    if (!mounted || savedDay == null) return;
    setState(() {
      _tab = 1;
      _selectedDate = dayOnly(savedDay);
      _visibleWeek = startOfWeek(savedDay);
      _visibleMonth = DateTime(savedDay.year, savedDay.month);
      _calendarFocusRequest++;
    });
  }

  void _openWorkoutEditor({WorkoutTemplate? workout}) {
    if (workout == null && widget.store.availableSports.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Füge zuerst in den Einstellungen eine Sportart hinzu.')));
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => WorkoutEditorPage(store: widget.store, existing: workout)));
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) {
      if (widget.store.loading) {
        return Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (widget.store.loadError != null) {
        return Scaffold(body: Center(child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(widget.store.loadError!, textAlign: TextAlign.center))));
      }
      final page = switch (_tab) {
        0 => ProgressPage(store: widget.store, onTrack: _openCalendarToday),
        1 => CalendarPage(store: widget.store, selectedDate: _selectedDate,
          visibleMonth: _visibleMonth, visibleWeek: _visibleWeek, mode: _calendarMode,
          focusRequest: _calendarFocusRequest,
          onModeChange: (mode) => setState(() {
            _calendarMode = mode;
            if (mode == CalendarViewMode.week) {
              _visibleWeek = startOfWeek(_selectedDate);
            } else {
              _visibleMonth = DateTime(_selectedDate.year, _selectedDate.month);
            }
          }),
          onDateChange: (d) => setState(() {
            _selectedDate = d;
            _visibleWeek = startOfWeek(d);
            _visibleMonth = DateTime(d.year, d.month);
          }),
          onWeekChange: (d) => setState(() {
            // Beim Blättern denselben Wochentag im Fokus behalten.
            final weekdayOffset = _selectedDate.weekday - DateTime.monday;
            _visibleWeek = startOfWeek(d);
            _selectedDate = DateTime(_visibleWeek.year, _visibleWeek.month,
                _visibleWeek.day + weekdayOffset);
          }),
          onMonthChange: (d) => setState(() {
            _visibleMonth = d;
            _selectedDate = DateTime(d.year, d.month, 1);
          })),
        _ => WorkoutsPage(store: widget.store, onCreate: () => _openWorkoutEditor(),
          onEdit: (w) => _openWorkoutEditor(workout: w)),
      };
      return Scaffold(
        appBar: AppBar(
          toolbarHeight: 60,
          titleSpacing: 20,
          // Reiner Schriftzug: kein App-Icon in der oberen Navigationsleiste.
          title: const Text('Fitter', style: TextStyle(fontSize: 23,
            fontWeight: FontWeight.w900, letterSpacing: -1.1)),
          actions: [
            Padding(padding: EdgeInsets.only(right: 4),
              child: Center(child: Text(shortDate(DateTime.now()),
                style: TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w700)))),
            IconButton(tooltip: 'Einstellungen', icon: Icon(Icons.settings_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => SettingsPage(store: widget.store)))),
            SizedBox(width: 12),
          ],
        ),
        body: page,
        floatingActionButton: _tab == 1
          ? FloatingActionButton.extended(
              key: const Key('track-activity-fab'),
              tooltip: 'Aktivität für heute eintragen',
              onPressed: _addActivityForToday,
              backgroundColor: accent,
              foregroundColor: Colors.white,
              elevation: 2,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Aktivität',
                style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : _tab == 2 ? FloatingActionButton.extended(
              onPressed: () => _openWorkoutEditor(),
              backgroundColor: accent,
              foregroundColor: Colors.white,
              elevation: 2,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Workout erstellen',
                style: TextStyle(fontWeight: FontWeight.w800)),
            ) : null,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab, backgroundColor: cardColor, indicatorColor: softBlue,
          elevation: 0, height: 68,
          onDestinationSelected: (i) {
            if (i == 1) {
              _openCalendarToday();
            } else {
              setState(() => _tab = i);
            }
          },
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights_rounded, color: accent),
              label: 'Fortschritt',
            ),
            NavigationDestination(
              icon: Icon(Icons.add_circle_outline_rounded),
              selectedIcon: Icon(Icons.add_circle_rounded, color: accent),
              label: 'Tracken',
            ),
            NavigationDestination(
              icon: Icon(Icons.fitness_center_outlined),
              selectedIcon: Icon(Icons.fitness_center_rounded, color: accent),
              label: 'Workouts',
            ),
          ],
        ),
      );
    },
  );
}

class AppScrollPage extends StatelessWidget {
  final List<Widget> children;
  AppScrollPage({super.key, required this.children});
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 680),
      child: ListView(padding: EdgeInsets.fromLTRB(20, 17, 20, 110),
        children: children)),
  );
}

class PageIntro extends StatelessWidget {
  final String title;
  final String subtitle;
  PageIntro({super.key, required this.title, required this.subtitle});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: TextStyle(fontSize: 29, height: 1.15,
        fontWeight: FontWeight.w900, letterSpacing: -1)),
      SizedBox(height: 7),
      Text(subtitle, style: TextStyle(color: muted, fontSize: 14, height: 1.5)),
      SizedBox(height: 24),
    ]);
}

/// Bausteine der früheren Übersicht: gemeinsam mit Gewicht und Rekorden
/// innerhalb EINER scrollbaren Fortschrittsseite statt zweier Tabs.
List<Widget> buildOverviewSections(
    BuildContext context, FitnessStore store, VoidCallback onTrack) {
    final today = dayOnly(DateTime.now());
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final days = store.activeDays;
    final recent = store.sortedActivities.take(5).toList();
    return [
      SectionHeading(title: 'Dein Rhythmus'),
      SizedBox(height: 136, child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: 3 + store.availableSports.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          if (index == 0) {
            return RhythmMetricCard(value: '${store.thisWeekSessions}',
              label: 'Einheiten diese Woche', icon: Icons.bolt_rounded);
          }
          if (index == 1) {
            return RhythmMetricCard(value: '${store.currentStreak}',
              label: 'Tage in Folge', icon: Icons.local_fire_department_outlined);
          }
          if (index == 2) {
            return RhythmMetricCard(value: '${store.longestStreak}',
              label: 'Längste Serie · Tage', icon: Icons.emoji_events_outlined);
          }
          final sport = store.availableSports[index - 3];
          return RhythmMetricCard(
            value: '${store.weeklyStreakForSport(sport)}',
            label: '$sport · Wochen in Folge', icon: sportIcon(sport));
        },
      )),
      const SizedBox(height: 22),
      SectionHeading(title: 'Deine Woche', action: 'Tracken', onAction: onTrack),
      WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: List.generate(7, (i) {
          final day = monday.add(Duration(days: i));
          final done = days.contains(day);
          final isToday = sameDay(day, today);
          return Expanded(child: Column(children: [
            Text(weekdays[i], style: TextStyle(color: muted, fontSize: 11, fontWeight: FontWeight.w600)),
            SizedBox(height: 10),
            Container(height: 38, width: 38, alignment: Alignment.center,
              decoration: BoxDecoration(
                color: done ? accent : (isToday ? softBlue : surface),
                shape: BoxShape.circle,
                border: isToday && !done ? Border.all(color: accent, width: 1.5) : null,
              ),
              child: Text('${day.day}', style: TextStyle(fontSize: 13,
                fontWeight: FontWeight.w800, color: done ? Colors.white : ink))),
            SizedBox(height: 8),
            Container(width: 4, height: 4, decoration: BoxDecoration(
              shape: BoxShape.circle, color: done ? accent : Colors.transparent)),
          ]));
        })),
        SizedBox(height: 16),
        Divider(height: 1),
        SizedBox(height: 14),
        Row(children: [
          Expanded(child: Text('Dein Wochenziel',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
          Text('${store.thisWeekSessions} / ${store.weeklyGoal}',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: accent)),
          SizedBox(width: 5),
          InkWell(onTap: () => showWeeklyGoalDialog(context, store),
            child: Icon(Icons.edit_outlined, size: 16, color: muted)),
        ]),
        SizedBox(height: 10),
        ClipRRect(borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: (store.thisWeekSessions / store.weeklyGoal).clamp(0.0, 1.0).toDouble(),
            backgroundColor: surface, color: accent, minHeight: 7)),
        SizedBox(height: 13),
        Row(children: [
          Icon(Icons.timer_outlined, size: 17, color: muted),
          SizedBox(width: 8),
          Text('${formatSeconds(store.thisWeekSeconds)} erfasste Trainingszeit',
            style: TextStyle(color: muted, fontWeight: FontWeight.w600, fontSize: 12)),
        ]),
      ])),
      SizedBox(height: 27),
      SectionHeading(title: 'Zuletzt gemacht', action: 'Alle ansehen', onAction: onTrack),
      if (recent.isEmpty)
        EmptyHint(icon: Icons.calendar_today_outlined, title: 'Dein Sporttagebuch startet hier',
          subtitle: 'Trag dein erstes Training ein und mach deine Routine sichtbar.',
          action: 'Erstes Training eintragen',
          onAction: () => showSportForm(context, store))
      else
        WhiteCard(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          child: Column(children: [for (var i = 0; i < recent.length; i++) ...[
            ActivityRow(entry: recent[i], store: store),
            if (i != recent.length - 1) Divider(height: 1),
          ]])),
    ];
}

Future<void> showWeeklyGoalDialog(BuildContext context, FitnessStore store) async {
  var value = store.weeklyGoal;
  final selected = await showDialog<int>(context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, change) => AlertDialog(
        title: Text('Wochenziel festlegen'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('$value Trainings pro Woche',
            style: TextStyle(fontWeight: FontWeight.w800)),
          SizedBox(height: 12),
          Slider(value: value.toDouble(), min: 1, max: 7, divisions: 6,
            label: '$value', onChanged: (v) => change(() => value = v.round())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
            child: Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, value),
            child: Text('Speichern')),
        ],
      ),
    ));
  if (selected != null) store.setWeeklyGoal(selected);
}

/// Kompakte Kacheln; Übersicht und Sport-Wochenstreaks sind gemeinsam scrollbar.
class RhythmMetricCard extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  const RhythmMetricCard({super.key, required this.value,
    required this.label, required this.icon});

  @override
  Widget build(BuildContext context) => SizedBox(width: 158,
    child: WhiteCard(padding: const EdgeInsets.all(14), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: accent, size: 20),
        const Spacer(),
        Text(value, style: const TextStyle(fontSize: 29, height: 1.1,
          fontWeight: FontWeight.w900, letterSpacing: -1)),
        const SizedBox(height: 5),
        Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: muted, height: 1.25,
            fontWeight: FontWeight.w600, fontSize: 12)),
      ],
    )),
  );
}

class MetricCard extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  MetricCard({super.key, required this.value, required this.label, required this.icon});
  @override
  Widget build(BuildContext context) => WhiteCard(child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 22, color: accent),
      SizedBox(height: 16),
      Text(value, style: TextStyle(fontSize: 33, fontWeight: FontWeight.w900, letterSpacing: -1)),
      SizedBox(height: 3),
      Text(label, maxLines: 2,
        style: TextStyle(color: muted, fontWeight: FontWeight.w600, fontSize: 12)),
    ]));
}

String activitySummary(SportEntry entry) {
  if (entry.kind == ActivityKind.duration) return formatSeconds(entry.estimatedSeconds);
  final amount = entry.secondsPerSet == null
      ? '${entry.repetitions ?? 0} Wdh.'
      : formatSeconds(entry.secondsPerSet!);
  return '${entry.sets ?? 0} × $amount'
      '${entry.restSeconds == null ? '' : ' · ${formatSeconds(entry.restSeconds!)} Pause'}';
}

class ActivityRow extends StatelessWidget {
  final SportEntry entry;
  final FitnessStore store;
  final bool emphasized;
  final ValueChanged<DateTime>? onActivitySaved;
  ActivityRow({super.key, required this.entry, required this.store,
    this.emphasized = false, this.onActivitySaved});
  @override
  Widget build(BuildContext context) {
    final lightFocus = emphasized && Theme.of(context).brightness == Brightness.light;
    final focusedText = lightFocus ? ink : Colors.white;
    final focusedSecondary = lightFocus ? const Color(0xFF52677F) : Colors.white70;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(children: [
      if (emphasized)
        Container(width: 44, height: 44,
          decoration: BoxDecoration(color: lightFocus
              ? accent.withValues(alpha: .10)
              : Colors.white.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(13)),
          child: Icon(sportIcon(entry.sport),
            color: lightFocus ? accent : Colors.white, size: 22))
      else SportBubble(sport: entry.sport),
      SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(entry.workoutName ?? entry.exercise ?? entry.sport,
          style: TextStyle(fontWeight: emphasized ? FontWeight.w900 : FontWeight.w800,
            fontSize: emphasized ? 16 : 14,
            color: emphasized ? focusedText : ink)),
        SizedBox(height: 4),
        Text('${shortDate(entry.date)} · ${entry.sport} · ${activitySummary(entry)}',
          style: TextStyle(color: emphasized ? focusedSecondary : muted,
            fontSize: emphasized ? 13 : 12,
            fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400)),
        if (entry.kind == ActivityKind.sets && entry.exercise != null &&
            entry.workoutName != null) ...[
          SizedBox(height: 4),
          Text(entry.exercise!, style: TextStyle(
            color: emphasized ? focusedSecondary : muted,
            fontSize: emphasized ? 13 : 12,
            fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400)),
        ],
        if (entry.note.isNotEmpty) ...[
          SizedBox(height: 4),
          Text(entry.note, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: emphasized ? focusedSecondary : muted,
            fontSize: emphasized ? 13 : 12,
            fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400)),
        ],
      ])),
      PopupMenuButton<String>(icon: Icon(Icons.more_horiz_rounded,
        color: emphasized ? focusedSecondary : muted),
        tooltip: 'Optionen', onSelected: (value) {
          if (value == 'edit') {
            showSportForm(context, store, existing: entry).then((saved) {
              if (saved != null) onActivitySaved?.call(saved);
            });
          }
          if (value == 'delete') confirmDelete(context, () => store.deleteActivity(entry.id));
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
          PopupMenuItem(value: 'delete', child: Text('Löschen')),
        ]),
    ]),
    );
  }
}

enum CalendarViewMode { week, month }

/// Nur die Tagesliste scrollt. Die Markierung ist im Viewport befestigt und
/// bleibt exakt an derselben Position, während die Tage darunter vorbeiziehen.
class CalendarPage extends StatefulWidget {
  final FitnessStore store;
  final DateTime selectedDate;
  final DateTime visibleMonth;
  final DateTime visibleWeek;
  final CalendarViewMode mode;
  final int focusRequest;
  final ValueChanged<CalendarViewMode> onModeChange;
  final ValueChanged<DateTime> onDateChange;
  final ValueChanged<DateTime> onMonthChange;
  final ValueChanged<DateTime> onWeekChange;

  const CalendarPage({super.key, required this.store,
    required this.selectedDate, required this.visibleMonth,
    required this.visibleWeek, required this.mode,
    required this.focusRequest, required this.onModeChange,
    required this.onDateChange, required this.onMonthChange,
    required this.onWeekChange});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  final ScrollController _daysController = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();
  final List<GlobalKey> _sectionKeys = List.generate(7, (_) => GlobalKey());
  late DateTime _focusedDay = dayOnly(widget.selectedDate);
  double _focusHeight = 160;
  bool _focusUpdateScheduled = false;
  bool _isSnapping = false;
  bool _selectionFromScroll = false;
  int _snapGeneration = 0;
  double _headerDragDistance = 0;
  int _headerDirection = 1;
  late List<SportEntry> _lastActivities = widget.store.activities;

  @override
  void initState() {
    super.initState();
    _scheduleCenter(widget.selectedDate, animated: false);
  }

  @override
  void didUpdateWidget(covariant CalendarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mode != CalendarViewMode.week) {
      // Ein eventueller Snap der Wochenansicht ist nun gegenstandslos.
      _snapGeneration++;
      _isSnapping = false;
      return;
    }
    final changingWeek = !sameDay(widget.visibleWeek, oldWidget.visibleWeek);
    final changingDate = !sameDay(widget.selectedDate, oldWidget.selectedDate);
    final acceptedScrollSelection = _selectionFromScroll &&
        changingDate && !changingWeek;
    _selectionFromScroll = false;
    final requested = widget.focusRequest != oldWidget.focusRequest;
    final enteredWeekMode = oldWidget.mode != CalendarViewMode.week;
    // FitnessStore ersetzt die Liste bei jedem Speichern/Löschen. Eine
    // Höhenänderung verschiebt den Mittelpunkt der Tagessektion, auch wenn
    // der Fokusrahmen bereits die korrekte neue Höhe hat.
    final activitiesChanged = !identical(_lastActivities, widget.store.activities);
    _lastActivities = widget.store.activities;
    if (changingWeek || (changingDate && !acceptedScrollSelection) ||
        requested || enteredWeekMode) {
      _scheduleCenter(widget.selectedDate,
          animated: !changingWeek && !enteredWeekMode);
    } else if (activitiesChanged) {
      // Erst nach dem neuen Layout rechnen, dann den ganzen Tag mittig
      // einrasten lassen. Nicht während normaler Scroll-Gesten korrigieren.
      _scheduleCenter(_focusedDay, animated: true);
    } else {
      _scheduleFocusMeasurement();
    }
  }

  @override
  void dispose() {
    _snapGeneration++;
    _daysController.dispose();
    super.dispose();
  }

  DateTime _dateAt(int index) => DateTime(widget.visibleWeek.year,
      widget.visibleWeek.month, widget.visibleWeek.day + index);

  int _indexFor(DateTime day) => DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(widget.visibleWeek.year,
          widget.visibleWeek.month, widget.visibleWeek.day)).inDays;

  void _scheduleCenter(DateTime day, {required bool animated}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.mode == CalendarViewMode.week) {
        _focusOnDay(day, animated: animated);
      }
    });
  }

  // Der Fokus wird erst am Ende einer Wischbewegung umgeschaltet. Würden die
  // vergrößerten Texte bereits beim Ziehen ihre Höhe ändern, ruckelt die Liste.
  void _focusOnDay(DateTime day,
      {required bool animated, bool notifySelection = false}) {
    if (widget.mode != CalendarViewMode.week || !_daysController.hasClients) {
      return;
    }
    final index = _indexFor(day);
    if (index < 0 || index > 6) return;
    final generation = ++_snapGeneration;
    _isSnapping = true;
    if (!sameDay(_focusedDay, day)) {
      setState(() => _focusedDay = dayOnly(day));
    }
    // Zuerst den hervorgehobenen Tag neu layouten. Dann die *neuen* Maße für
    // das Ziel verwenden, statt eine alte Position abrupt zu korrigieren.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _snapGeneration) return;
      _scheduleFocusMeasurement();
      await _moveSectionToCenter(index, animated: animated);
      if (!mounted || generation != _snapGeneration) return;

      // Seltene Nachmessungen (z. B. durch Textumbruch) gleiten ebenfalls.
      // Bei einem normalen Snap ist dieser zweite Schritt meist überflüssig.
      final remaining = _distanceFromCenter(index);
      if (remaining != null && remaining.abs() > 1.5) {
        await _moveSectionToCenter(index, animated: animated,
            correction: true);
      }
      if (!mounted || generation != _snapGeneration) return;
      _isSnapping = false;
      _scheduleFocusMeasurement();
      if (notifySelection && !sameDay(widget.selectedDate, day)) {
        _selectionFromScroll = true;
        widget.onDateChange(dayOnly(day));
      }
    });
  }

  double? _distanceFromCenter(int index) {
    if (!_daysController.hasClients) return null;
    final section = _sectionKeys[index].currentContext?.findRenderObject();
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (section is! RenderBox || viewport is! RenderBox ||
        !section.hasSize || !viewport.hasSize) return null;
    return section.localToGlobal(Offset(0, section.size.height / 2)).dy -
        viewport.localToGlobal(Offset(0, viewport.size.height / 2)).dy;
  }

  Future<void> _moveSectionToCenter(int index,
      {required bool animated, bool correction = false}) async {
    final difference = _distanceFromCenter(index);
    if (difference == null || difference.abs() < 0.8) return;
    final position = _daysController.position;
    final target = (_daysController.offset + difference)
        .clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
    final distance = (target - _daysController.offset).abs();
    if (distance < 0.8) return;
    if (!animated) {
      // Nur beim ersten Öffnen und beim Wechsel ganzer Wochen unmittelbar
      // positionieren. Nach einer Geste niemals jumpTo verwenden.
      _daysController.jumpTo(target);
      return;
    }
    final duration = correction
        ? const Duration(milliseconds: 180)
        : Duration(milliseconds: (310 + distance * 0.35)
            .round().clamp(310, 520).toInt());
    await _daysController.animateTo(target, duration: duration,
        curve: Curves.easeOutCubic);
  }

  /// Welcher der sieben *vollständigen* Tagesabschnitte ist der festen Mitte
  /// des Kalenders am nächsten? Abstände werden aus RenderBox-Größen ermittelt.
  int? _dayAtViewportCenter() {
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return null;
    final middle = viewport.localToGlobal(
        Offset(0, viewport.size.height / 2)).dy;
    int? nearest;
    var nearestDistance = double.infinity;
    for (var index = 0; index < 7; index++) {
      final section = _sectionKeys[index].currentContext?.findRenderObject();
      if (section is! RenderBox || !section.hasSize) continue;
      final top = section.localToGlobal(Offset.zero).dy;
      final bottom = top + section.size.height;
      if (middle >= top && middle < bottom) return index;
      final distance = (middle - (top + section.size.height / 2)).abs();
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = index;
      }
    }
    return nearest;
  }

  void _scheduleFocusMeasurement() {
    if (_focusUpdateScheduled || !mounted) return;
    _focusUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusUpdateScheduled = false;
      if (!mounted || widget.mode != CalendarViewMode.week) return;
      final index = _indexFor(_focusedDay);
      if (index < 0 || index > 6) return;
      final render = _sectionKeys[index].currentContext?.findRenderObject();
      if (render is! RenderBox || !render.hasSize) return;
      if ((_focusHeight - render.size.height).abs() > 0.5) {
        setState(() => _focusHeight = render.size.height);
      }
    });
  }

  void _snapToClosestDay() {
    if (_isSnapping || !_daysController.hasClients) return;
    final index = _dayAtViewportCenter();
    if (index != null) {
      _focusOnDay(_dateAt(index), animated: true, notifySelection: true);
    }
  }

  void _changePage(bool forward) {
    _headerDirection = forward ? 1 : -1;
    if (widget.mode == CalendarViewMode.week) {
      final delta = forward ? 7 : -7;
      widget.onWeekChange(DateTime(widget.visibleWeek.year,
          widget.visibleWeek.month, widget.visibleWeek.day + delta));
    } else {
      final delta = forward ? 1 : -1;
      widget.onMonthChange(DateTime(widget.visibleMonth.year,
          widget.visibleMonth.month + delta));
    }
  }

  void _handleHeaderSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_headerDragDistance.abs() < 44 && velocity.abs() < 450) return;
    final direction = _headerDragDistance.abs() > 14
        ? _headerDragDistance : velocity;
    // Nach links wischen = vorwärts; nach rechts = zurück.
    _changePage(direction < 0);
  }

  /// Von einem Tages-Plus oder einem bearbeiteten Eintrag aus fokussieren.
  void _onActivitySaved(DateTime day) {
    if (!mounted) return;
    final savedDay = dayOnly(day);
    if (!sameDay(widget.selectedDate, savedDay)) {
      widget.onDateChange(savedDay);
    } else {
      _scheduleCenter(savedDay, animated: true);
    }
  }

  void _today() {
    final now = dayOnly(DateTime.now());
    if (widget.mode == CalendarViewMode.week) {
      widget.onDateChange(now);
      if (sameDay(widget.selectedDate, now)) {
        _scheduleCenter(now, animated: true);
      }
    } else {
      widget.onMonthChange(DateTime(now.year, now.month));
      widget.onDateChange(now);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWeek = widget.mode == CalendarViewMode.week;
    final weekEnd = DateTime(widget.visibleWeek.year,
        widget.visibleWeek.month, widget.visibleWeek.day + 6);
    final month = widget.visibleMonth;
    return Column(children: [
      Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
          child: Column(children: [
            Row(children: [
              const Expanded(child: Text('Tracken', style: TextStyle(
                fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -.7))),
              Container(padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: cardColor,
                  border: Border.all(color: border),
                  borderRadius: BorderRadius.circular(11)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _modeButton('Woche', CalendarViewMode.week),
                  _modeButton('Monat', CalendarViewMode.month),
                ])),
            ]),
            const SizedBox(height: 10),
            // In der Datumsleiste kann man zusätzlich zu den Pfeilen
            // horizontal wischen: rechts = zurück, links = vorwärts.
            GestureDetector(
              key: const Key('calendar-header-swipe'),
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _headerDragDistance = 0,
              onHorizontalDragUpdate: (details) =>
                  _headerDragDistance += details.delta.dx,
              onHorizontalDragEnd: _handleHeaderSwipe,
              onHorizontalDragCancel: () => _headerDragDistance = 0,
              child: SizedBox(height: 42, child: Row(children: [
                IconButton(
                  onPressed: () => _changePage(false),
                  tooltip: isWeek ? 'Vorherige Woche' : 'Vorheriger Monat',
                  icon: const Icon(Icons.chevron_left_rounded),
                  padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                Expanded(child: ClipRect(child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final currentKey = ValueKey(isWeek
                        ? 'w-${widget.visibleWeek.toIso8601String()}'
                        : 'm-${month.year}-${month.month}');
                    final isIncoming = child.key == currentKey;
                    final slide = Tween<Offset>(
                      begin: Offset((isIncoming ? 0.16 : -0.16) *
                          _headerDirection, 0),
                      end: Offset.zero,
                    ).animate(animation);
                    return FadeTransition(opacity: animation,
                        child: SlideTransition(position: slide, child: child));
                  },
                  child: SizedBox(
                    key: ValueKey(isWeek
                        ? 'w-${widget.visibleWeek.toIso8601String()}'
                        : 'm-${month.year}-${month.month}'),
                    width: double.infinity,
                    child: Text(isWeek
                        ? '${shortDate(widget.visibleWeek)} – ${shortDate(weekEnd)}'
                        : '${monthNames[month.month - 1]} ${month.year}',
                      textAlign: TextAlign.center,
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14,
                          fontWeight: FontWeight.w800))),
                ))),
                IconButton(
                  onPressed: () => _changePage(true),
                  tooltip: isWeek ? 'Nächste Woche' : 'Nächster Monat',
                  icon: const Icon(Icons.chevron_right_rounded),
                  padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                TextButton(onPressed: _today,
                  child: const Text('Heute', style: TextStyle(fontSize: 12))),
              ])),
            ),
          ]),
        ),
      )),
      const Divider(height: 1),
      Expanded(child: isWeek ? _weekTimeline() : _monthContent()),
    ]);
  }

  Widget _weekTimeline() => LayoutBuilder(builder: (context, limits) {
    final now = dayOnly(DateTime.now());
    final darkFocus = Theme.of(context).brightness == Brightness.dark;
    // Der Balken übernimmt die gemessene Höhe des Tages inklusive Aktivitäten.
    // Extrem volle Tage dürfen maximal den verfügbaren Viewport belegen.
    final bannerHeight = _focusHeight.clamp(0.0,
        (limits.maxHeight - 8).clamp(0.0, double.infinity)).toDouble();
    // Die Randabstände garantieren, dass auch Montag und Sonntag trotz
    // unterschiedlich hoher Aktivitätslisten in der Mitte einrasten können.
    final edgeSpace = limits.maxHeight / 2;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.mode == CalendarViewMode.week) {
        _scheduleFocusMeasurement();
      }
    });
    return Stack(key: _viewportKey, fit: StackFit.expand, children: [
      AnimatedPositioned(
        duration: const Duration(milliseconds: 210),
        curve: Curves.easeOutCubic,
        left: 0, right: 0,
        top: (limits.maxHeight - bannerHeight) / 2,
        height: bannerHeight,
        child: IgnorePointer(child: Container(
          key: const Key('calendar-focus-banner'),
          decoration: BoxDecoration(
            color: darkFocus ? const Color(0xFF263549) : const Color(0xFFEAF3FF),
            border: Border.symmetric(horizontal:
              BorderSide(color: accent.withValues(alpha: darkFocus ? .9 : .48),
                width: 1.5)),
          ),
          child: Stack(children: [
            Positioned(left: 0, top: 0, bottom: 0,
              child: Container(width: 5, color: accent)),
            Positioned(right: 18, top: 8,
              child: Text(sameDay(_focusedDay, now) ? 'HEUTE' : 'IM FOKUS',
                style: TextStyle(color: darkFocus
                    ? const Color(0xFFACD0FF) : accent,
                  fontSize: 10, fontWeight: FontWeight.w900,
                  letterSpacing: 1.0))),
          ]),
        )),
      ),
      Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth != 0) return false;
            if (notification is ScrollStartNotification &&
                notification.dragDetails != null) {
              // Eine neue Berührung darf eine laufende Zentrierung abbrechen.
              _snapGeneration++;
              _isSnapping = false;
            } else if (notification is ScrollEndNotification) {
              // Beim Loslassen sanft zum nächsten vollständigen Tag gleiten.
              _snapToClosestDay();
            }
            return false;
          },
          child: SingleChildScrollView(
            key: const Key('calendar-days-scroll'),
            controller: _daysController,
            physics: const ClampingScrollPhysics(),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: edgeSpace),
                for (var index = 0; index < 7; index++)
                  TimelineDaySection(
                    key: _sectionKeys[index],
                    store: widget.store,
                    day: _dateAt(index),
                    isToday: sameDay(_dateAt(index), now),
                    inBanner: sameDay(_focusedDay, _dateAt(index)),
                    onSelect: () {
                      final day = _dateAt(index);
                      if (sameDay(widget.selectedDate, day)) {
                        _focusOnDay(day, animated: true);
                      } else {
                        widget.onDateChange(day);
                      }
                    },
                    onActivitySaved: _onActivitySaved,
                  ),
                SizedBox(height: edgeSpace),
              ],
            ),
          ),
        ),
      )),
    ]);
  });

  Widget _modeButton(String label, CalendarViewMode value) {
    final selected = widget.mode == value;
    return InkWell(onTap: () => widget.onModeChange(value),
      borderRadius: BorderRadius.circular(8),
      child: Container(width: 72, height: 30, alignment: Alignment.center,
        decoration: BoxDecoration(color: selected ? softBlue : Colors.transparent,
          borderRadius: BorderRadius.circular(8)),
        child: Text(label, style: TextStyle(fontSize: 12,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          color: selected ? accent : muted))));
  }

  Widget _monthContent() {
    final first = DateTime(widget.visibleMonth.year, widget.visibleMonth.month);
    final leading = first.weekday - 1;
    final daysInMonth = DateTime(first.year, first.month + 1, 0).day;
    final cells = ((leading + daysInMonth + 6) ~/ 7) * 7;
    final active = widget.store.activeDays;
    final entries = widget.store.sortedActivities
        .where((entry) => sameDay(entry.date, widget.selectedDate)).toList();
    final activeCount = active.where((day) => day.year == first.year &&
        day.month == first.month).length;
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 90), children: [
        WhiteCard(padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
          child: Column(children: [
            Row(children: [for (final day in weekdays)
              Expanded(child: Center(child: Text(day,
                style: TextStyle(color: muted, fontSize: 11,
                  fontWeight: FontWeight.w700))))]),
            const SizedBox(height: 10),
            GridView.builder(
              physics: const NeverScrollableScrollPhysics(), shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7, childAspectRatio: .95),
              itemCount: cells,
              itemBuilder: (context, index) {
                final dayNumber = index - leading + 1;
                if (dayNumber < 1 || dayNumber > daysInMonth) {
                  return const SizedBox.shrink();
                }
                final date = DateTime(first.year, first.month, dayNumber);
                final selected = sameDay(date, widget.selectedDate);
                final today = sameDay(date, dayOnly(DateTime.now()));
                final done = active.contains(date);
                return InkWell(onTap: () => widget.onDateChange(date),
                  borderRadius: BorderRadius.circular(12),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(width: 34, height: 34, alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: today ? const Color(0xFF263549)
                          : selected ? accent : done ? softBlue : Colors.transparent,
                        borderRadius: BorderRadius.circular(11)),
                      child: Text('$dayNumber', style: TextStyle(fontSize: 13,
                        fontWeight: today || done || selected
                          ? FontWeight.w800 : FontWeight.w500,
                        color: today || selected ? Colors.white : ink))),
                    const SizedBox(height: 3),
                    Container(width: 4, height: 4, decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done ? accent : Colors.transparent)),
                  ]));
              },
            ),
            const SizedBox(height: 6),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(children: [
              Container(width: 8, height: 8,
                decoration: const BoxDecoration(color: accent, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text('$activeCount aktive Tage in diesem Monat',
                style: TextStyle(color: muted, fontSize: 12,
                  fontWeight: FontWeight.w600)),
            ]),
          ])),
        const SizedBox(height: 19),
        SectionHeading(title: fullDate(widget.selectedDate), action: 'Eintragen',
          onAction: () async {
            final saved = await showSportForm(context, widget.store,
                initialDate: widget.selectedDate);
            if (saved != null) _onActivitySaved(saved);
          }),
        if (entries.isEmpty)
          EmptyHint(icon: Icons.event_available_outlined,
            title: 'Kein Training an diesem Tag',
            subtitle: 'Wähle einen anderen Tag oder füge eine Aktivität hinzu.',
            action: 'Sport eintragen',
            onAction: () async {
              final saved = await showSportForm(context, widget.store,
                  initialDate: widget.selectedDate);
              if (saved != null) _onActivitySaved(saved);
            })
        else
          WhiteCard(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Column(children: [
              for (var index = 0; index < entries.length; index++) ...[
                ActivityRow(entry: entries[index], store: widget.store,
                  onActivitySaved: _onActivitySaved),
                if (index != entries.length - 1) const Divider(height: 1),
              ],
            ])),
      ]),
    ));
  }
}

/// Ganzer Tag als einheitliche, unterschiedlich hohe Fokus-Einheit:
/// Überschrift UND alle Aktivitäten bekommen denselben Lupen-Zustand.
class TimelineDaySection extends StatelessWidget {
  final FitnessStore store;
  final DateTime day;
  final bool isToday;
  final bool inBanner;
  final VoidCallback onSelect;
  final ValueChanged<DateTime>? onActivitySaved;
  const TimelineDaySection({super.key, required this.store, required this.day,
    required this.isToday, required this.inBanner, required this.onSelect,
    this.onActivitySaved});

  @override
  Widget build(BuildContext context) {
    final entries = store.activities.where((e) => sameDay(e.date, day)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final lightFocus = inBanner && Theme.of(context).brightness == Brightness.light;
    final primary = inBanner && !lightFocus ? Colors.white : ink;
    final secondary = inBanner
        ? (lightFocus ? const Color(0xFF52677F) : const Color(0xFFD0DCEB))
        : muted;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(height: 83, child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 5, 20, 0),
        child: Row(children: [
          Container(width: inBanner ? 10 : 8, height: inBanner ? 10 : 8,
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: inBanner
                ? (lightFocus ? accent : const Color(0xFF77B6FF))
                : isToday ? accent : border)),
          const SizedBox(width: 14),
          Expanded(child: InkWell(onTap: onSelect,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(weekdayNames[day.weekday - 1],
                  style: TextStyle(color: primary,
                    fontSize: inBanner ? 22 : 17,
                    fontWeight: FontWeight.w900, letterSpacing: -.5)),
                const SizedBox(height: 3),
                Text(fullDate(day),
                  style: TextStyle(color: secondary,
                    fontSize: inBanner ? 13 : 12,
                    fontWeight: inBanner ? FontWeight.w700 : FontWeight.w400)),
              ]))),
          IconButton(onPressed: () async {
              final saved = await showSportForm(context, store, initialDate: day);
              if (saved != null) onActivitySaved?.call(saved);
            },
            tooltip: 'Aktivität eintragen',
            icon: Icon(Icons.add_circle_outline_rounded,
              color: inBanner && !lightFocus ? Colors.white : accent)),
        ]),
      )),
      Padding(padding: const EdgeInsets.fromLTRB(42, 0, 20, 20),
        child: entries.isEmpty
          ? Container(width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
              decoration: BoxDecoration(border: Border(left: BorderSide(
                color: inBanner
                  ? (lightFocus ? accent : const Color(0xFF77B6FF))
                  : border,
                width: inBanner ? 3 : 2))),
              child: Text('Noch keine Aktivität',
                style: TextStyle(color: secondary,
                  fontSize: inBanner ? 14 : 12,
                  fontWeight: inBanner ? FontWeight.w700 : FontWeight.w400)))
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
              decoration: BoxDecoration(
                color: inBanner
                  ? (lightFocus ? Colors.white.withValues(alpha: .78)
                      : Colors.white.withValues(alpha: .08))
                  : cardColor,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: inBanner
                  ? (lightFocus ? accent.withValues(alpha: .18)
                      : Colors.white.withValues(alpha: .22))
                  : border)),
              child: Column(children: [
                for (var index = 0; index < entries.length; index++) ...[
                  ActivityRow(entry: entries[index], store: store,
                    emphasized: inBanner, onActivitySaved: onActivitySaved),
                  if (index != entries.length - 1) Divider(height: 1,
                    color: inBanner
                      ? (lightFocus ? accent.withValues(alpha: .14) : Colors.white24)
                      : border),
                ],
              ])),
      ),
    ]);
  }
}

class WorkoutsPage extends StatelessWidget {
  final FitnessStore store;
  final VoidCallback onCreate;
  final ValueChanged<WorkoutTemplate> onEdit;
  WorkoutsPage({super.key, required this.store,
    required this.onCreate, required this.onEdit});
  @override
  Widget build(BuildContext context) => AppScrollPage(children: [
    PageIntro(title: 'Deine Workouts',
      subtitle: 'Baue Routinen, speichere Übungen und protokolliere sie mit einem Tap.'),
    WhiteCard(child: ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.timer_outlined, color: accent),
      title: Text('Timer', style: TextStyle(fontWeight: FontWeight.w800)),
      trailing: Icon(Icons.keyboard_arrow_up_rounded),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => FractionallySizedBox(
          heightFactor: 0.85,
          child: const IntervalTimerPage(),
        ),
      ),
    )),
    SizedBox(height: 20),
    SectionHeading(title: 'Vorlagen (${store.workouts.length})',
      action: 'Neu erstellen', onAction: onCreate),
    if (store.workouts.isEmpty)
      EmptyHint(icon: Icons.fitness_center_outlined, title: 'Noch keine Workouts',
        subtitle: 'Erstelle deine erste Vorlage mit Übungen, Sätzen und Wiederholungen.',
        action: 'Workout erstellen', onAction: onCreate)
    else
      for (final workout in store.workouts) ...[
        WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SportBubble(sport: workout.sport),
            SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(workout.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                SizedBox(height: 3),
                Text('${workout.sport} · ${workout.exercises.length} Übungen',
                  style: TextStyle(color: muted, fontSize: 12)),
              ])),
            PopupMenuButton<String>(tooltip: 'Workout-Optionen',
              onSelected: (choice) {
                if (choice == 'edit') onEdit(workout);
                if (choice == 'delete') confirmDelete(context, () => store.deleteWorkout(workout.id));
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
                PopupMenuItem(value: 'delete', child: Text('Löschen')),
              ],
              child: Icon(Icons.more_horiz_rounded, color: muted)),
          ]),
          SizedBox(height: 14),
          Divider(height: 1),
          SizedBox(height: 10),
          for (final exercise in workout.exercises.take(5))
            Padding(padding: EdgeInsets.symmetric(vertical: 5), child: Row(children: [
              Icon(Icons.check_circle_outline_rounded, color: muted, size: 16),
              SizedBox(width: 9),
              Expanded(child: Text(exercise.name,
                style: TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: 13))),
              Text(exerciseDescription(exercise),
                style: TextStyle(color: muted, fontSize: 12)),
            ])),
          if (workout.exercises.length > 5)
            Padding(padding: EdgeInsets.only(top: 4),
              child: Text('+ ${workout.exercises.length - 5} weitere',
                style: TextStyle(color: muted, fontSize: 12))),
          SizedBox(height: 16),
          SizedBox(width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => showSportForm(context, store, fromWorkout: workout),
              icon: Icon(Icons.add_circle_outline_rounded, size: 18),
              label: Text('Als Training eintragen'),
              style: OutlinedButton.styleFrom(foregroundColor: accent,
                minimumSize: Size.fromHeight(45),
                side: BorderSide(color: accent),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
            )),
        ])),
        SizedBox(height: 13),
      ],
  ]);
}

class ProgressPage extends StatefulWidget {
  final FitnessStore store;
  final VoidCallback onTrack;
  ProgressPage({super.key, required this.store, required this.onTrack});
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  WeightRange _range = WeightRange.month;
  ExerciseRange _exerciseRange = ExerciseRange.month;
  String? _selectedSport;
  String? _selectedExercise;
  @override
  Widget build(BuildContext context) {
    final weights = widget.store.sortedWeights;
    final recentWeights = weights.reversed.take(4).toList();
    final latest = weights.isEmpty ? null : weights.last;
    final first = weights.isEmpty ? null : weights.first;
    final difference = latest != null && first != null ? latest.kg - first.kg : null;
    final records = widget.store.sortedRecords;
    final sports = exerciseProgressSports(widget.store);
    final sport = sports.contains(_selectedSport)
        ? _selectedSport
        : (sports.contains('Fitness') ? 'Fitness'
            : (sports.isEmpty ? null : sports.first));
    final exercises = sport == null
        ? <String>[] : exerciseNamesForSport(widget.store, sport);
    final exercise = exercises.contains(_selectedExercise)
        ? _selectedExercise
        : (exercises.isEmpty ? null : exercises.first);
    final exerciseMetric = sport != null && exercise != null
        ? exerciseMetricForSport(widget.store, sport, exercise)
        : ExerciseMetric.repetitions;
    final exercisePoints = sport != null && exercise != null
        ? exerciseProgressPoints(widget.store.activities,
            sport: sport, exercise: exercise, range: _exerciseRange,
            metric: exerciseMetric)
        : <ExerciseProgressPoint>[];
    return AppScrollPage(children: [
      PageIntro(title: 'Fortschritt',
        subtitle: 'Regelmäßigkeit ist wichtiger als eine einzelne starke Einheit. '
          'Die Leistung folgt mit der Zeit.'),
      ...buildOverviewSections(context, widget.store, widget.onTrack),
      const SizedBox(height: 27),
      const SectionHeading(title: 'Übungen'),
      WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (sports.isEmpty)
          Text('Lege zunächst eine Sportart in den Einstellungen an.',
            style: TextStyle(color: muted))
        else ...[
          DropdownButtonFormField<String>(
            key: ValueKey('progress-sport-$sport'),
            value: sport,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Sportart'),
            items: sports.map((s) => DropdownMenuItem<String>(
              value: s, child: Text(s, overflow: TextOverflow.ellipsis))).toList(),
            onChanged: (value) => setState(() {
              _selectedSport = value;
              _selectedExercise = null;
            }),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('progress-exercise-$sport-$exercise'),
            value: exercise,
            isExpanded: true,
            hint: const Text('Keine Übung vorhanden'),
            decoration: const InputDecoration(labelText: 'Übung'),
            items: exercises.map((e) => DropdownMenuItem<String>(
              value: e, child: Text(e, overflow: TextOverflow.ellipsis))).toList(),
            onChanged: exercises.isEmpty ? null : (value) =>
                setState(() => _selectedExercise = value),
          ),
          const SizedBox(height: 19),
          Text(exerciseMetric == ExerciseMetric.duration
              ? 'Satzdauer pro Satz' : 'Wiederholungen pro Satz', style: TextStyle(
            fontSize: 14, fontWeight: FontWeight.w700, color: ink)),
          const SizedBox(height: 10),
          Row(children: [
            for (final range in ExerciseRange.values)
              Expanded(child: Center(
                child: ChoiceChip(
                  label: Text(range.label),
                  selected: _exerciseRange == range,
                  onSelected: (_) => setState(() => _exerciseRange = range),
                ),
              )),
          ]),
          const SizedBox(height: 14),
          if (exercise == null)
            SizedBox(height: 150, child: Center(child: Text(
              'Noch keine Übung eingetragen.',
              style: TextStyle(color: muted), textAlign: TextAlign.center)))
          else ...[
            ExerciseChart(points: exercisePoints, range: _exerciseRange,
              metric: exerciseMetric),
            if (exercisePoints.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Zuletzt: ${exerciseMetric == ExerciseMetric.duration ? formatSeconds(exercisePoints.last.secondsPerSet ?? 0) : '${exercisePoints.last.repetitionsPerSet} Wdh.'} je Satz · '
                '${exercisePoints.last.sets} Sätze · '
                '${fullDate(exercisePoints.last.date)}',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ],
        ],
      ])),
      const SizedBox(height: 27),
      SectionHeading(title: 'Gewichtsverlauf', action: 'Hinzufügen',
        onAction: () => showWeightForm(context, widget.store)),
      WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (latest != null) ...[
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${formatDecimal(latest.kg)} kg', style: TextStyle(
              fontSize: 29, fontWeight: FontWeight.w900, letterSpacing: -.7)),
            SizedBox(width: 12),
            if (difference != null && weights.length >= 2)
              Padding(padding: EdgeInsets.only(bottom: 5),
                child: Text('${difference > 0 ? '+' : ''}${formatDecimal(difference)} kg gesamt',
                  style: TextStyle(color: muted, fontWeight: FontWeight.w600, fontSize: 12))),
          ]),
          SizedBox(height: 5),
          Text('Zuletzt gemessen am ${fullDate(latest.date)}'
              '${latest.timeOfDay == null ? '' : ' · ${latest.timeOfDay!.label}'}',
            style: TextStyle(color: muted, fontSize: 12)),
        ] else
          Text('Noch kein Gewicht erfasst',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        SizedBox(height: 22),
        Row(children: [for (final range in WeightRange.values)
          Expanded(child: Padding(padding: EdgeInsets.only(right: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _range = range),
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _range == range ? softBlue : surface,
                  borderRadius: BorderRadius.circular(12)),
                child: Text(range.label, textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                    color: _range == range ? accent : muted)),
              ),
            ))),
        ]),
        SizedBox(height: 12),
        WeightChart(entries: weights, range: _range),
      ])),
      if (recentWeights.isNotEmpty) ...[
        SizedBox(height: 13),
        WhiteCard(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            for (var i = 0; i < recentWeights.length; i++) ...[
              Row(children: [
                Icon(Icons.monitor_weight_outlined, color: muted, size: 21),
                SizedBox(width: 12),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fullDate(recentWeights[i].date),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    if (recentWeights[i].timeOfDay != null ||
                        recentWeights[i].note.isNotEmpty) ...[
                      SizedBox(height: 3),
                      Text([
                        if (recentWeights[i].timeOfDay != null)
                          recentWeights[i].timeOfDay!.label,
                        if (recentWeights[i].note.isNotEmpty)
                          recentWeights[i].note,
                      ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: muted, fontSize: 12)),
                    ],
                  ],
                )),
                Text('${formatDecimal(recentWeights[i].kg)} kg',
                  style: TextStyle(fontWeight: FontWeight.w800)),
                PopupMenuButton<String>(tooltip: 'Gewicht-Optionen',
                  onSelected: (choice) {
                    if (choice == 'edit') showWeightForm(context, widget.store, existing: recentWeights[i]);
                    if (choice == 'delete') confirmDelete(context,
                      () => widget.store.deleteWeight(recentWeights[i].id));
                  }, itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
                    PopupMenuItem(value: 'delete', child: Text('Löschen')),
                  ], icon: Icon(Icons.more_horiz_rounded, color: muted)),
              ]),
              if (i != recentWeights.length - 1) Divider(height: 1),
            ],
          ])),
      ],
      SizedBox(height: 28),
      SectionHeading(title: 'Persönliche Rekorde', action: 'Neuer Rekord',
        onAction: () => showRecordForm(context, widget.store)),
      if (records.isEmpty)
        EmptyHint(icon: Icons.emoji_events_outlined, title: 'Noch keine Rekorde',
          subtitle: 'Halte z. B. deine Pull-ups, Bestzeit oder weiteste Strecke fest.',
          action: 'Rekord hinzufügen',
          onAction: () => showRecordForm(context, widget.store))
      else
        WhiteCard(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 5),
          child: Column(children: [for (var i = 0; i < records.length; i++) ...[
            RecordRow(record: records[i], store: widget.store),
            if (i != records.length - 1) Divider(height: 1),
          ]])),
    ]);
  }
}

class RecordRow extends StatelessWidget {
  final PersonalRecord record;
  final FitnessStore store;
  RecordRow({super.key, required this.record, required this.store});
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 9),
    child: Row(children: [
      Container(width: 43, height: 43, decoration: BoxDecoration(
        color: softBlue, borderRadius: BorderRadius.circular(13)),
        child: Icon(Icons.emoji_events_outlined, color: accent, size: 22)),
      SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(record.title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        SizedBox(height: 3),
        Text('${record.category} · ${shortDate(record.date)}',
          style: TextStyle(color: muted, fontSize: 12)),
      ])),
      Text(record.category == 'Zeit'
          ? formatSeconds(storedRecordSeconds(record.value, record.unit))
          : '${formatDecimal(record.value)} ${record.unit}',
        style: TextStyle(fontWeight: FontWeight.w800)),
      PopupMenuButton<String>(tooltip: 'Rekord-Optionen',
        onSelected: (choice) {
          if (choice == 'edit') showRecordForm(context, store, existing: record);
          if (choice == 'delete') confirmDelete(context,
            () => store.deleteRecord(record.id));
        }, itemBuilder: (_) => [
          PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
          PopupMenuItem(value: 'delete', child: Text('Löschen')),
        ], icon: Icon(Icons.more_horiz_rounded, color: muted)),
    ]),
  );
}
