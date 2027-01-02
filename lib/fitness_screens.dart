import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'fitness_data.dart';
import 'fitness_forms.dart';
import 'fitness_ui.dart';
import 'fitness_settings.dart';
import 'weight_chart.dart';
import 'exercise_chart.dart';
import 'interval_timer.dart';
import 'challenge_timer.dart';
import 'fitness_time.dart';
import 'ai_assistant_sheet.dart';
import 'on_device_ai.dart';

Future<void> confirmDelete(BuildContext context, VoidCallback onDelete,
    {SportEntry? activity}) async {
  final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: Text(activity == null ? 'Eintrag löschen?' : 'Aktivität löschen?'),
    content: activity == null
        ? const Text('Diese Aktion kann nicht rückgängig gemacht werden.')
        : Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Folgende Aktivität wird gelöscht:'),
            const SizedBox(height: 12),
            Text(activity.exercise?.trim().isNotEmpty == true
                ? activity.exercise!.trim() : activity.sport,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text('${activity.sport} · ${fullDate(activity.date)}',
              style: TextStyle(color: muted)),
            const SizedBox(height: 4),
            Text(activitySummary(activity),
              style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            const Text('Diese Aktion kann nicht rückgängig gemacht werden.'),
          ]),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
      TextButton(onPressed: () => Navigator.pop(ctx, true),
        child: Text('Löschen', style: TextStyle(color: accent))),
    ],
  ));
  if (confirmed == true) onDelete();
}

class FitnessShell extends StatefulWidget {
  final FitnessStore store;
  final OnDeviceAiClient? aiClient;
  FitnessShell({super.key, required this.store, this.aiClient});
  @override
  State<FitnessShell> createState() => _FitnessShellState();
}

class _FitnessShellState extends State<FitnessShell>
    with SingleTickerProviderStateMixin {
  late int _tab = widget.store.startTab.tabIndex;
  late bool _initialTabApplied = !widget.store.loading;
  bool _trackMenuOpen = false;
  late final AnimationController _trackMenuController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 150),
  );
  late final CurvedAnimation _weightFabAnim = CurvedAnimation(
    parent: _trackMenuController,
    curve: const Interval(0.0, 0.58, curve: Curves.easeOutCubic),
    reverseCurve: const Interval(0.0, 0.58, curve: Curves.easeInCubic),
  );
  late final CurvedAnimation _timerFabAnim = CurvedAnimation(
    parent: _trackMenuController,
    curve: const Interval(0.12, 0.72, curve: Curves.easeOutCubic),
    reverseCurve: const Interval(0.12, 0.72, curve: Curves.easeInCubic),
  );
  late final CurvedAnimation _aiFabAnim = CurvedAnimation(
    parent: _trackMenuController,
    curve: const Interval(0.24, 0.86, curve: Curves.easeOutCubic),
    reverseCurve: const Interval(0.24, 0.86, curve: Curves.easeInCubic),
  );
  late final CurvedAnimation _closeFabAnim = CurvedAnimation(
    parent: _trackMenuController,
    curve: const Interval(0.36, 1.0, curve: Curves.easeOutCubic),
    reverseCurve: const Interval(0.36, 1.0, curve: Curves.easeInCubic),
  );
  bool _editingProgressSections = false;
  int _progressWeightFocusRequest = 0;
  DateTime _selectedDate = dayOnly(DateTime.now());
  late DateTime _visibleMonth = DateTime(_selectedDate.year, _selectedDate.month);
  late DateTime _visibleWeek = startOfWeek(_selectedDate);
  CalendarViewMode _calendarMode = CalendarViewMode.week;
  int _calendarFocusRequest = 0;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_syncInitialTab);
  }

  @override
  void didUpdateWidget(covariant FitnessShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_syncInitialTab);
      widget.store.addListener(_syncInitialTab);
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_syncInitialTab);
    _closeFabAnim.dispose();
    _aiFabAnim.dispose();
    _timerFabAnim.dispose();
    _weightFabAnim.dispose();
    _trackMenuController.dispose();
    super.dispose();
  }

  void _openTrackMenu() {
    if (_trackMenuOpen) return;
    setState(() => _trackMenuOpen = true);
    _trackMenuController.forward();
  }

  void _closeTrackMenu({bool immediate = false}) {
    if (immediate) {
      _trackMenuController.value = 0;
      if (_trackMenuOpen) setState(() => _trackMenuOpen = false);
      return;
    }
    if (!_trackMenuOpen && _trackMenuController.isDismissed) return;
    setState(() => _trackMenuOpen = false);
    _trackMenuController.reverse();
  }

  void _syncInitialTab() {
    if (_initialTabApplied || widget.store.loading) return;
    _initialTabApplied = true;
    final startIndex = widget.store.startTab.tabIndex;
    if (_tab != startIndex && mounted) {
      _trackMenuController.value = 0;
      setState(() {
        _tab = startIndex;
        _trackMenuOpen = false;
      });
    }
  }

  void _openCalendarToday() {
    _trackMenuController.value = 0;
    setState(() {
      _tab = 1;
      _trackMenuOpen = false;
      _editingProgressSections = false;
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
    _trackMenuController.value = 0;
    setState(() {
      _tab = 1;
      _trackMenuOpen = false;
      _editingProgressSections = false;
      _selectedDate = dayOnly(savedDay);
      _visibleWeek = startOfWeek(savedDay);
      _visibleMonth = DateTime(savedDay.year, savedDay.month);
      _calendarFocusRequest++;
    });
  }

  /// Nach dem Speichern eines Gewichts direkt rüber zur Gewichtsanzeige wechseln.
  Future<void> _addWeightFromTrack() async {
    final saved = await showWeightForm(context, widget.store);
    if (!mounted || !saved) return;
    if (widget.store.hiddenProgressSections.contains('weight')) {
      widget.store.setProgressSectionVisible('weight', visible: true);
    }
    _trackMenuController.value = 0;
    setState(() {
      _tab = 0;
      _trackMenuOpen = false;
      _editingProgressSections = false;
      _progressWeightFocusRequest++;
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

  /// Öffnet den Intervalltimer als Bottom-Sheet. Wenn [closeOnStart] gesetzt ist
  /// (z. B. aus dem Tracken-Menü), schließt das Sheet nach dem Starten direkt,
  /// sodass der Nutzer auf der Tracken-Seite bleibt.
  void _openIntervalTimer({bool closeOnStart = false}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: 0.85,
        child: IntervalTimerPage(
          store: widget.store,
          onStarted: closeOnStart
              ? () {
                  if (Navigator.of(sheetContext).canPop()) {
                    Navigator.of(sheetContext).pop();
                  }
                }
              : null,
          onOpenSettings: () {
            Navigator.of(sheetContext).pop();
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => SettingsPage(
                store: widget.store, focusTimerSettings: true)));
          },
        ),
      ),
    );
  }

  void _openAiAssistant() {
    showAiAssistantSheet(
      context,
      store: widget.store,
      aiClient: widget.aiClient,
      onActivitySaved: (savedDay) {
        if (!mounted) return;
        setState(() {
          _selectedDate = dayOnly(savedDay);
          _visibleWeek = startOfWeek(savedDay);
          _visibleMonth = DateTime(savedDay.year, savedDay.month);
          _calendarFocusRequest++;
        });
      },
    );
  }

  Widget _animatedTrackMenuItem(Animation<double> animation, Widget child) =>
      FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.35),
            end: Offset.zero,
          ).animate(animation),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(animation),
            alignment: Alignment.bottomRight,
            child: child,
          ),
        ),
      );

  Widget _buildTrackSpeedDial() {
    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedBuilder(
            animation: _trackMenuController,
            builder: (context, _) {
              if (!_trackMenuOpen && _trackMenuController.isDismissed) {
                return const SizedBox.shrink();
              }
              return IgnorePointer(
                ignoring: !_trackMenuOpen,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _animatedTrackMenuItem(
                      _closeFabAnim,
                      Align(
                        alignment: Alignment.centerRight,
                        child: FloatingActionButton.small(
                          key: const Key('track-close-fab'),
                          heroTag: 'track-close-fab',
                          tooltip: 'Auswahl schließen',
                          onPressed: _closeTrackMenu,
                          backgroundColor: cardColor,
                          foregroundColor: ink,
                          elevation: 3,
                          child: const Icon(Icons.close_rounded),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _animatedTrackMenuItem(
                      _aiFabAnim,
                      FloatingActionButton.extended(
                        key: const Key('track-ai-fab'),
                        heroTag: 'track-ai-fab',
                        tooltip: 'Offline KI-Assistent öffnen',
                        onPressed: () {
                          _closeTrackMenu();
                          _openAiAssistant();
                        },
                        backgroundColor: cardColor,
                        foregroundColor: ink,
                        elevation: 3,
                        icon: const Icon(Icons.auto_awesome_rounded, color: accent),
                        label: const Text('KI',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _animatedTrackMenuItem(
                      _timerFabAnim,
                      FloatingActionButton.extended(
                        key: const Key('track-timer-fab'),
                        heroTag: 'track-timer-fab',
                        tooltip: 'Intervalltimer öffnen',
                        onPressed: () {
                          _closeTrackMenu();
                          _openIntervalTimer(closeOnStart: true);
                        },
                        backgroundColor: cardColor,
                        foregroundColor: ink,
                        elevation: 3,
                        icon: const Icon(Icons.timer_outlined, color: accent),
                        label: const Text('Timer',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _animatedTrackMenuItem(
                      _weightFabAnim,
                      FloatingActionButton.extended(
                        key: const Key('track-weight-fab'),
                        heroTag: 'track-weight-fab',
                        tooltip: 'Gewicht eintragen',
                        onPressed: () {
                          _closeTrackMenu();
                          _addWeightFromTrack();
                        },
                        backgroundColor: cardColor,
                        foregroundColor: ink,
                        elevation: 3,
                        icon: const Icon(Icons.monitor_weight_outlined, color: accent),
                        label: const Text('Gewicht',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              );
            },
          ),
          // „Sport“ liegt exakt an derselben Stelle und mit derselben Breite
          // wie zuvor „Aktivität“, damit man ohne Daumenwechsel doppelt tippen kann.
          FloatingActionButton.extended(
            key: Key(_trackMenuOpen ? 'track-sport-fab' : 'track-activity-fab'),
            heroTag: 'track-primary-fab',
            tooltip: _trackMenuOpen
                ? 'Sport-Aktivität für heute eintragen'
                : 'Auswahl zum Eintragen öffnen',
            onPressed: () {
              if (_trackMenuOpen) {
                _closeTrackMenu();
                _addActivityForToday();
              } else {
                _openTrackMenu();
              }
            },
            backgroundColor: accent,
            foregroundColor: Colors.white,
            elevation: 2,
            icon: Icon(_trackMenuOpen
                ? Icons.directions_run_rounded
                : Icons.add_rounded),
            label: Stack(
              alignment: Alignment.center,
              children: [
                const Opacity(
                  opacity: 0,
                  child: Text('Aktivität',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                Text(_trackMenuOpen ? 'Sport' : 'Aktivität',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ],
      ),
    );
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
        0 => ProgressPage(store: widget.store, onTrack: _openCalendarToday,
          editing: _editingProgressSections,
          weightFocusRequest: _progressWeightFocusRequest),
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
          // Die Timer-Pille ist unabhängig von den rechten Aktions-Icons
          // horizontal zur gesamten App-Bar zentriert.
          flexibleSpace: SafeArea(
            child: Center(
              child: IntervalTimerAppBarStatus(onTap: _openIntervalTimer),
            ),
          ),
          actions: [
            if (_tab == 0)
              IconButton(
                tooltip: _editingProgressSections
                    ? 'Anordnung fertig' : 'Abschnitte anordnen',
                icon: Icon(_editingProgressSections
                    ? Icons.check_rounded : Icons.edit_outlined),
                onPressed: () => setState(() =>
                    _editingProgressSections = !_editingProgressSections),
              ),
            IconButton(tooltip: 'Einstellungen', icon: Icon(Icons.settings_outlined),
              onPressed: () {
                _closeTrackMenu(immediate: true);
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => SettingsPage(store: widget.store)));
              }),
            SizedBox(width: 12),
          ],
        ),
        body: Stack(
          children: [
            page,
            if (_tab == 1 && _trackMenuOpen)
              Positioned.fill(
                child: GestureDetector(
                  key: const Key('track-fab-backdrop'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeTrackMenu,
                  child: const ColoredBox(color: Colors.transparent),
                ),
              ),
          ],
        ),
        // Konstanter Key verhindert die Standard-Dreh-/Skalier-Animation des
        // Scaffolds beim Tab-Wechsel, sodass der FAB auf „Tracken“ sofort da ist.
        floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
        floatingActionButton: KeyedSubtree(
          key: const Key('shell-fab-slot'),
          child: _tab == 1
            ? _buildTrackSpeedDial()
            : _tab == 2 ? FloatingActionButton.extended(
                key: const Key('workout-timer-fab'),
                heroTag: 'workout-timer-fab',
                tooltip: 'Intervalltimer öffnen',
                onPressed: _openIntervalTimer,
                backgroundColor: accent,
                foregroundColor: Colors.white,
                elevation: 2,
                icon: const Icon(Icons.timer_outlined),
                label: const Text('Timer',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              ) : const SizedBox.shrink(),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab, backgroundColor: cardColor, indicatorColor: softBlue,
          elevation: 0, height: 68,
          onDestinationSelected: (i) {
            if (i == 1) {
              _openCalendarToday();
            } else {
              _trackMenuController.value = 0;
              setState(() {
                _tab = i;
                _trackMenuOpen = false;
                _editingProgressSections = false;
              });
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
Map<String, List<Widget>> buildOverviewSections(
    BuildContext context, FitnessStore store, VoidCallback onTrack) {
    final today = dayOnly(DateTime.now());
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final days = store.activeDays;
    // Ein Punkt pro Aktivität statt nur ein Punkt pro aktivem Tag.
    final activityCountsByDay = <DateTime, int>{};
    for (final activity in store.activities) {
      final activityDay = dayOnly(activity.date);
      activityCountsByDay[activityDay] =
          (activityCountsByDay[activityDay] ?? 0) + 1;
    }
    final recent = store.sortedActivities.take(5).toList();
    return {
      'rhythm': [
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
      ],
      'week': [
      SectionHeading(title: 'Deine Woche', action: 'Tracken', onAction: onTrack),
      WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start,
          children: List.generate(7, (i) {
          final day = monday.add(Duration(days: i));
          final activityCount = activityCountsByDay[day] ?? 0;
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
            // Bei vielen Aktivitäten umbrechen, statt Punkte abzuschneiden.
            SizedBox(width: 38, child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 3,
              runSpacing: 3,
              children: List.generate(activityCount, (_) => Container(
                width: 4, height: 4,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle, color: accent),
              )),
            )),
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
      ],
      'recent': [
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
      ],
    };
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
  if (entry.kind == ActivityKind.kilometers)
    return '${formatDistanceKm(entry.distanceKm ?? 0)} km';
  final varyingReps = entry.repetitionsBySet;
  final varyingTimes = entry.durationBySetSeconds;
  final String description;
  if (varyingReps != null && varyingReps.isNotEmpty) {
    description = '${entry.sets} Sätze · ${varyingReps.join('/')} Wdh.';
  } else if (varyingTimes != null && varyingTimes.isNotEmpty) {
    description = '${entry.sets} Sätze · ${compactSetDurations(varyingTimes)}';
  } else {
    final amount = entry.secondsPerSet == null
        ? '${entry.repetitions ?? 0} Wdh.'
        : formatSeconds(entry.secondsPerSet!);
    description = '${entry.sets ?? 0} × $amount';
  }
  return '$description${entry.restSeconds == null ? '' : ' · ${formatSeconds(entry.restSeconds!)} Pause'}';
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
        Text(entry.exercise?.trim().isNotEmpty == true
            ? entry.exercise!.trim() : entry.sport,
          style: TextStyle(fontWeight: emphasized ? FontWeight.w900 : FontWeight.w800,
            fontSize: emphasized ? 16 : 14,
            color: emphasized ? focusedText : ink)),
        SizedBox(height: 4),
        Text('${shortDate(entry.date)} · ${entry.sport} · ${activitySummary(entry)}',
          style: TextStyle(color: emphasized ? focusedSecondary : muted,
            fontSize: emphasized ? 13 : 12,
            fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400)),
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
          if (value == 'delete') confirmDelete(context,
              () => store.deleteActivity(entry.id), activity: entry);
        },
        itemBuilder: (_) => [
          if (!entry.id.startsWith('healthconnect_bike_'))
            PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
          PopupMenuItem(value: 'delete', child: Text(
            entry.id.startsWith('healthconnect_bike_')
                ? 'Löschen und nicht erneut importieren' : 'Löschen')),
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
  // Nach Änderungen an Aktivitäten soll der Fokusrahmen sofort auf die
  // neu gemessene Tageshöhe springen. Beim normalen Tageswechsel animiert er.
  bool _instantFocusResize = false;
  bool _isSnapping = false;
  bool _selectionFromScroll = false;
  int _snapGeneration = 0;
  double _headerDragDistance = 0;
  double _contentDragDistance = 0;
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
      // Bei Löschen/Bearbeiten ändert sich die Höhe des aktiven Tages.
      // Beides im selben Layout-Zyklus nachmessen und ohne Scrollanimation
      // neu ausrichten, statt erst einen normalen Tages-Snap abzuwarten.
      _scheduleFocusSyncAfterActivityChange();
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

  /// Synchronisiert den Fokus nach Änderungen in der Aktivitätsliste.
  /// Die Liste ist beim nächsten Post-Frame-Callback bereits neu aufgebaut.
  /// Eine eventuell noch laufende Zentrieranimation wird dabei verworfen.
  void _scheduleFocusSyncAfterActivityChange() {
    final generation = ++_snapGeneration;
    _isSnapping = true;
    _instantFocusResize = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.mode != CalendarViewMode.week ||
          generation != _snapGeneration) return;
      final index = _indexFor(_focusedDay);
      if (index < 0 || index > 6) {
        _instantFocusResize = false;
        _isSnapping = false;
        return;
      }

      final render = _sectionKeys[index].currentContext?.findRenderObject();
      if (render is RenderBox && render.hasSize &&
          (_focusHeight - render.size.height).abs() > 0.5) {
        setState(() => _focusHeight = render.size.height);
      }
      // Die Scrollposition direkt zur neuen Mitte korrigieren; ein animiertes
      // Scrollen würde den verkleinerten Fokus vorübergehend verschieben.
      _moveSectionToCenter(index, animated: false);
      // Eine zweite Messung fängt weitere Layoutänderungen nach setState ab.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _snapGeneration) return;
        final updated = _sectionKeys[index].currentContext?.findRenderObject();
        if (updated is RenderBox && updated.hasSize &&
            (_focusHeight - updated.size.height).abs() > 0.5) {
          setState(() => _focusHeight = updated.size.height);
        }
        _moveSectionToCenter(index, animated: false);
        // Erst nach dem Layout mit der neuen Rahmenhöhe die normale
        // Animation wieder einschalten.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || generation != _snapGeneration) return;
          _instantFocusResize = false;
          _isSnapping = false;
        });
      });
    });
  }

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
    _instantFocusResize = false;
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

  void _handlePageSwipe(DragEndDetails details, double distance) {
    final velocity = details.primaryVelocity ?? 0;
    if (distance.abs() < 44 && velocity.abs() < 450) return;
    final direction = distance.abs() > 14 ? distance : velocity;
    // Nach links wischen = vorwärts; nach rechts = zurück.
    _changePage(direction < 0);
  }

  void _handleHeaderSwipe(DragEndDetails details) {
    _handlePageSwipe(details, _headerDragDistance);
    _headerDragDistance = 0;
  }

  void _handleContentSwipe(DragEndDetails details) {
    _handlePageSwipe(details, _contentDragDistance);
    _contentDragDistance = 0;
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
    if (widget.store.healthConnectEnabled) {
      unawaited(widget.store.syncHealthConnect(force: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWeek = widget.mode == CalendarViewMode.week;
    final weekEnd = DateTime(widget.visibleWeek.year,
        widget.visibleWeek.month, widget.visibleWeek.day + 6);
    final month = widget.visibleMonth;
    // Gesten über die gesamte Tracken-Seite, auch auf freiem Bereich.
    // Vertikales Scrollen der Tageslisten bleibt unabhängig davon möglich.
    return GestureDetector(
      key: const Key('calendar-content-swipe'),
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _contentDragDistance = 0,
      onHorizontalDragUpdate: (details) =>
          _contentDragDistance += details.delta.dx,
      onHorizontalDragEnd: _handleContentSwipe,
      onHorizontalDragCancel: () => _contentDragDistance = 0,
      child: Column(children: [
      Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
          child: Column(children: [
            Row(children: [
              const Expanded(child: Text('Tracken', style: TextStyle(
                fontSize: 29, fontWeight: FontWeight.w900, letterSpacing: -1))),
              Container(padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: cardColor,
                  border: Border.all(color: border),
                  borderRadius: BorderRadius.circular(11)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _modeButton('Woche', CalendarViewMode.week),
                  _modeButton('Monat', CalendarViewMode.month),
                ])),
            ]),
            const SizedBox(height: 5),
            Align(alignment: Alignment.centerLeft,
              child: Text('Fleiß festhalten.', style: TextStyle(
                color: muted, fontSize: 14, height: 1.5))),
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
      if (widget.store.healthSyncBusy)
        const LinearProgressIndicator(minHeight: 2)
      else
        const Divider(height: 1),
      Expanded(child: isWeek ? _weekTimeline() : _monthContent()),
    ]));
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
        duration: _instantFocusResize
            ? Duration.zero : const Duration(milliseconds: 210),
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
              _instantFocusResize = false;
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
      child: Container(width: 62, height: 28, alignment: Alignment.center,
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
        SectionHeading(title: '${fullDate(widget.selectedDate)}${widget.store.stepsOn(widget.selectedDate) == null ? '' : ' · ${formatSteps(widget.store.stepsOn(widget.selectedDate)!)} Schritte'}', action: 'Eintragen',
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
                Text('${fullDate(day)}${store.stepsOn(day) == null ? '' : ' · ${formatSteps(store.stepsOn(day)!)} Schritte'}',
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

/// Den Namen einer vorhandenen Vorlage ändern, ohne die Übungen anzufassen.
Future<void> showRenameWorkoutDialog(BuildContext context,
    FitnessStore store, WorkoutTemplate workout) async {
  var name = workout.name;
  final newName = await showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('Vorlage umbenennen'),
        content: TextFormField(
          initialValue: workout.name,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onTapOutside: (_) => FocusScope.of(dialogContext).unfocus(),
          decoration: const InputDecoration(labelText: 'Name der Vorlage'),
          onChanged: (value) => setDialogState(() => name = value),
          onFieldSubmitted: (_) {
            if (name.trim().isNotEmpty) {
              Navigator.of(dialogContext).pop(name.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: name.trim().isEmpty
                ? null : () => Navigator.of(dialogContext).pop(name.trim()),
            child: const Text('Speichern'),
          ),
        ],
      ),
    ),
  );
  if (newName == null || newName == workout.name) return;
  store.saveWorkout(WorkoutTemplate(
    id: workout.id,
    name: newName,
    sport: workout.sport,
    exercises: workout.exercises,
    kind: workout.kind,
  ));
}

class WorkoutsPage extends StatelessWidget {
  final FitnessStore store;
  final VoidCallback onCreate;
  final ValueChanged<WorkoutTemplate> onEdit;
  const WorkoutsPage({super.key, required this.store,
    required this.onCreate, required this.onEdit});

  String _workoutSummary(WorkoutTemplate workout) {
    final count = workout.exercises.length;
    if (count == 0) return 'Keine Übungen';
    if (count == 1) {
      final ex = workout.exercises.first;
      final detail = workout.kind == ActivityKind.kilometers
          ? '${formatDistanceKm(ex.distanceKm ?? 0)} km'
          : exerciseDescription(ex);
      return detail.isEmpty ? '1 Übung' : detail;
    }
    return '$count Übungen';
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<WorkoutTemplate>>{};
    for (final workout in store.workouts) {
      grouped.putIfAbsent(workout.sport, () => <WorkoutTemplate>[]).add(workout);
    }
    final sports = grouped.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    for (final templates in grouped.values) {
      templates.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }

    return AppScrollPage(children: [
      PageIntro(title: 'Deine Workouts',
        subtitle: 'Baue Routinen, speichere Übungen und protokolliere sie mit einem Tap.'),
      const SectionHeading(title: 'Neues Workout'),
      WhiteCard(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Stelle dir eine neue Vorlage aus Übungen und Sätzen zusammen.',
            style: TextStyle(color: muted, fontSize: 13)),
          const SizedBox(height: 14),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Workout erstellen'),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13))),
          )),
        ],
      )),
      const SizedBox(height: 24),
      SectionHeading(title: 'Vorlagen (${store.workouts.length})'),
      if (store.workouts.isEmpty)
        const EmptyHint(icon: Icons.fitness_center_outlined, title: 'Noch keine Workouts',
          subtitle: 'Erstelle deine erste Vorlage mit Übungen, Sätzen und Wiederholungen.')
      else
        for (final sport in sports) ...[
          WhiteCard(
            key: ValueKey('workout-sport-card-$sport'),
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Row(children: [
                    SportBubble(sport: sport),
                    const SizedBox(width: 12),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sport, style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          '${grouped[sport]!.length} ${grouped[sport]!.length == 1 ? 'Vorlage' : 'Vorlagen'}',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    )),
                  ]),
                ),
                const SizedBox(height: 10),
                const Divider(height: 1),
                for (var i = 0; i < grouped[sport]!.length; i++) ...[
                  Builder(builder: (context) {
                    final workout = grouped[sport]![i];
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onEdit(workout),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(children: [
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(workout.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 2),
                                Text(_workoutSummary(workout),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: muted, fontSize: 12)),
                              ],
                            )),
                            PopupMenuButton<String>(
                              tooltip: 'Workout-Optionen',
                              onSelected: (choice) {
                                if (choice == 'rename') {
                                  showRenameWorkoutDialog(context, store, workout);
                                } else if (choice == 'edit') {
                                  onEdit(workout);
                                } else if (choice == 'delete') {
                                  confirmDelete(context, () => store.deleteWorkout(workout.id));
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'rename', child: Text('Umbenennen')),
                                PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
                                PopupMenuItem(value: 'delete', child: Text('Löschen')),
                              ],
                              icon: Icon(Icons.more_horiz_rounded, color: muted, size: 20),
                            ),
                            IconButton(
                              key: ValueKey('workout-log-${workout.id}'),
                              tooltip: 'Als Training eintragen',
                              onPressed: () => showSportForm(
                                context, store, fromWorkout: workout),
                              icon: const Icon(Icons.add_circle_rounded),
                              color: accent,
                              iconSize: 28,
                            ),
                          ]),
                        ),
                      ),
                    );
                  }),
                  if (i < grouped[sport]!.length - 1) const Divider(height: 1),
                ],
              ],
            ),
          ),
          const SizedBox(height: 13),
        ],
    ]);
  }
}

class ProgressPage extends StatefulWidget {
  final FitnessStore store;
  final VoidCallback onTrack;
  final bool editing;
  final int weightFocusRequest;
  const ProgressPage({super.key, required this.store, required this.onTrack,
    this.editing = false, this.weightFocusRequest = 0});
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _weightSectionKey = GlobalKey();
  WeightRange _range = WeightRange.month;
  bool _weightBackVisible = false;
  // Das Icon folgt der Kartendrehung erst nach Ende der Animation.
  bool _weightIconBackVisible = false;
  double _weightSwipeDistance = 0;
  ExerciseRange get _exerciseRange => widget.store.exerciseChartRange == 'year'
      ? ExerciseRange.year : ExerciseRange.month;
  ExerciseValueMode get _exerciseValueMode => switch (widget.store.exerciseChartValueMode) {
    'average' => ExerciseValueMode.average,
    'sum' => ExerciseValueMode.sum,
    _ => ExerciseValueMode.best,
  };
  bool _exerciseBackVisible = false;
  // Wie beim Gewichtsverlauf folgt das Symbol erst nach der Drehung.
  bool _exerciseIconBackVisible = false;
  double _exerciseSwipeDistance = 0;

  @override
  void initState() {
    super.initState();
    if (widget.weightFocusRequest > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToWeight());
    }
  }

  @override
  void didUpdateWidget(covariant ProgressPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.weightFocusRequest != oldWidget.weightFocusRequest &&
        widget.weightFocusRequest > 0) {
      _weightBackVisible = false;
      _weightIconBackVisible = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToWeight());
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToWeight() {
    if (!mounted) return;
    final targetContext = _weightSectionKey.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: 0.04,
    );
  }

  /// Die Karte zeigt vorne den Gewichtsverlauf, hinten die letzten fünf
  /// Messungen. Beide Seiten haben exakt dieselbe Höhe und Breite.
  Widget _buildWeightCard(List<WeightEntry> weights) {
    // Der Filter betrifft Diagramm und zugehörige Kennzahlen, nicht die Historie.
    final chartWeights = weights.where(widget.store.shouldShowWeightOnChart).toList();
    final latest = chartWeights.isEmpty ? null : chartWeights.last;
    final first = chartWeights.isEmpty ? null : chartWeights.first;
    final difference = latest == null || first == null
        ? null : latest.kg - first.kg;
    // Auch bei größerer Systemschrift bleibt Platz für Diagramm und Historie.
    final height = MediaQuery.textScalerOf(context)
        .scale(395.0).clamp(395.0, 760.0).toDouble();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _weightSwipeDistance = 0,
      onHorizontalDragUpdate: (details) =>
          _weightSwipeDistance += details.primaryDelta ?? 0,
      onHorizontalDragEnd: (details) {
        final distance = _weightSwipeDistance.abs();
        _weightSwipeDistance = 0;
        if (distance >= 45 ||
            (details.primaryVelocity?.abs() ?? 0) >= 550) {
          _toggleWeightCard();
        }
      },
      onHorizontalDragCancel: () => _weightSwipeDistance = 0,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: _weightBackVisible ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 430),
        curve: Curves.easeInOutCubic,
        onEnd: () {
          if (mounted && _weightIconBackVisible != _weightBackVisible) {
            setState(() => _weightIconBackVisible = _weightBackVisible);
          }
        },
        builder: (context, progress, _) {
          final showBack = progress >= .5;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..rotateY(progress * math.pi),
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..rotateY(showBack ? math.pi : 0),
              child: showBack
                  ? _weightCardBack(weights.reversed.take(5).toList())
                  : _weightCardFront(chartWeights, latest, difference),
            ),
          );
        },
        ),
      ),
    );
  }

  void _toggleWeightCard() =>
      setState(() => _weightBackVisible = !_weightBackVisible);

  Widget _flipWeightButton() => IconButton(
    tooltip: _weightIconBackVisible
        ? 'Gewichtsdiagramm anzeigen' : 'Letzte fünf Gewichtsdaten anzeigen',
    icon: Icon(_weightIconBackVisible
        ? Icons.show_chart_rounded : Icons.list_rounded),
    color: accent,
    onPressed: _toggleWeightCard,
  );

  /// Dieselben Aktivitäten wie in der Übungsauswahl, unabhängig vom
  /// Diagrammzeitraum. Die Historie darf auch ältere Sätze enthalten.
  List<SportEntry> _exerciseHistoryEntries(String sport, String exercise) {
    final result = widget.store.activities.where((entry) =>
      entry.kind == ActivityKind.sets &&
      entry.sport.trim().toLowerCase() == sport.trim().toLowerCase() &&
      entry.exercise?.trim().toLowerCase() == exercise.trim().toLowerCase()
    ).toList();
    result.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });
    return result;
  }

  void _toggleExerciseCard() =>
      setState(() => _exerciseBackVisible = !_exerciseBackVisible);

  Widget _flipExerciseButton() => IconButton(
    tooltip: _exerciseIconBackVisible
        ? 'Leistungsdiagramm anzeigen' : 'Letzte fünf Übungseinträge anzeigen',
    icon: Icon(_exerciseIconBackVisible
        ? Icons.show_chart_rounded : Icons.list_rounded),
    color: accent,
    onPressed: _toggleExerciseCard,
  );

  void _showExerciseHistory(String sport, String exercise) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: .85,
        minChildSize: .38,
        maxChildSize: .97,
        expand: false,
        builder: (sheetContext, scrollController) => AnimatedBuilder(
          animation: widget.store,
          builder: (sheetContext, _) {
            final entries = _exerciseHistoryEntries(sport, exercise);
            return ListView.builder(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              itemCount: entries.length + 1,
              itemBuilder: (itemContext, index) {
                if (index == 0) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Alle Übungseinträge', style: TextStyle(
                      fontSize: 23, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 5),
                    Text('$sport → $exercise',
                      style: TextStyle(fontSize: 14, color: muted)),
                    const SizedBox(height: 5),
                    Text('${entries.length} ${entries.length == 1 ? 'Eintrag' : 'Einträge'}',
                      style: TextStyle(fontSize: 12, color: muted)),
                    if (entries.isEmpty) ...[
                      const SizedBox(height: 28),
                      Text('Für diese Übung gibt es noch keine Einträge.',
                        style: TextStyle(color: muted)),
                    ],
                  ],
                );
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: WhiteCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                    child: ActivityRow(entry: entries[index - 1],
                      store: widget.store)),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _exerciseCardBack(String sport, String exercise) {
    final recent = _exerciseHistoryEntries(sport, exercise).take(5).toList();
    return WhiteCard(child: Column(children: [
      Row(children: [
        const Expanded(child: Text('Letzte 5 Einträge', style: TextStyle(
          fontSize: 17, fontWeight: FontWeight.w800))),
        _flipExerciseButton(),
      ]),
      Align(alignment: Alignment.centerLeft,
        child: Text('$sport → $exercise', maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: muted))),
      const SizedBox(height: 8),
      Expanded(child: recent.isEmpty
        ? Center(child: Text('Noch keine Einträge für diese Übung.',
            textAlign: TextAlign.center, style: TextStyle(color: muted)))
        : ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: recent.length,
            itemBuilder: (context, index) => ActivityRow(
              entry: recent[index], store: widget.store),
            separatorBuilder: (_, __) => const Divider(height: 1),
          )),
      const SizedBox(height: 8),
      SizedBox(width: double.infinity, child: OutlinedButton.icon(
        onPressed: () => _showExerciseHistory(sport, exercise),
        icon: const Icon(Icons.history_rounded, size: 19),
        label: const Text('Alle Daten'),
      )),
    ]));
  }

  /// Wie bei der Gewichtskarte: per Listen-Symbol oder horizontaler Wischgeste
  /// zwischen Diagramm und den letzten fünf Übungseinträgen umblättern.
  Widget _buildExerciseCard(
    List<({String sport, String exercise})> combinations,
    ({String sport, String exercise})? selectedCombination,
    ExerciseMetric exerciseMetric,
    List<ExerciseProgressPoint> exercisePoints,
  ) {
    final sport = selectedCombination?.sport;
    final exercise = selectedCombination?.exercise;
    final front = WhiteCard(
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 10),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (combinations.isEmpty)
          Text('Noch keine Übung vorhanden. Lege zuerst eine Satzübung an.',
            style: TextStyle(color: muted))
        else ...[
          Row(children: [
          Expanded(child: DropdownButtonFormField<({String sport, String exercise})>(
            key: ValueKey('progress-combination-${selectedCombination?.sport}-${selectedCombination?.exercise}'),
            value: selectedCombination,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Sportart → Übung',
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
            items: combinations.map((item) =>
              DropdownMenuItem<({String sport, String exercise})>(
                value: item,
                child: Text('${item.sport} → ${item.exercise}',
                  overflow: TextOverflow.ellipsis),
              )).toList(),
            onChanged: (value) {
              if (value == null) return;
              widget.store.setExerciseChartSelection(
                sport: value.sport, exercise: value.exercise);
            },
          )),
          if (combinations.isNotEmpty) _flipExerciseButton(),
          ]),
          const SizedBox(height: 10),
          // Gleiche Darstellung wie die Zeitraum-Auswahl im Gewichtsverlauf:
          // zwei kompakte Schaltflächen mit dunkler Schrift auf hellblauem Grund.
          Row(children: [
            Expanded(flex: 2, child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => widget.store.setExerciseChartRange(
                  _exerciseRange == ExerciseRange.month ? 'year' : 'month'),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: softBlue,
                  borderRadius: BorderRadius.circular(12)),
                child: Text(_exerciseRange.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12,
                    fontWeight: FontWeight.w700, color: ink)),
              ),
            )),
            const SizedBox(width: 3),
            Expanded(flex: 3, child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => widget.store.setExerciseChartValueMode(
                  switch (_exerciseValueMode) {
                    ExerciseValueMode.best => 'average',
                    ExerciseValueMode.average => 'sum',
                    ExerciseValueMode.sum => 'best',
                  }),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: softBlue,
                  borderRadius: BorderRadius.circular(12)),
                child: Text(switch (_exerciseValueMode) {
                    ExerciseValueMode.best => exerciseMetric == ExerciseMetric.duration
                        ? 'Längste Zeit' : 'Meiste Wdh.',
                    ExerciseValueMode.average => exerciseMetric == ExerciseMetric.duration
                        ? 'Ø Zeit' : 'Ø Wdh.',
                    ExerciseValueMode.sum => exerciseMetric == ExerciseMetric.duration
                        ? 'Summe Zeit' : 'Summe Wdh.',
                  },
                  textAlign: TextAlign.center,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12,
                    fontWeight: FontWeight.w700, color: ink)),
              ),
            )),
          ]),
          const SizedBox(height: 10),
          if (exercise == null)
            SizedBox(height: 150, child: Center(child: Text(
              'Noch keine Übung eingetragen.',
              style: TextStyle(color: muted), textAlign: TextAlign.center)))
          else ...[
            ExerciseChart(points: exercisePoints, range: _exerciseRange,
              metric: exerciseMetric),
            const SizedBox(height: 8),
            Row(children: [
              Container(width: 18, height: 3, decoration: BoxDecoration(
                color: accent, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 8),
              Expanded(child: Text(switch (_exerciseValueMode) {
                  ExerciseValueMode.best => exerciseMetric == ExerciseMetric.duration
                      ? 'Längste Satzdauer je Training'
                      : 'Meiste Wiederholungen in einem Satz je Training',
                  ExerciseValueMode.average => exerciseMetric == ExerciseMetric.duration
                      ? 'Durchschnittliche Satzdauer je Training'
                      : 'Durchschnittliche Wiederholungen je Satz',
                  ExerciseValueMode.sum => exerciseMetric == ExerciseMetric.duration
                      ? 'Gesamtdauer aller Sätze je Training (ohne Pausen)'
                      : 'Summe aller Wiederholungen je Training',
                }, style: TextStyle(color: muted, fontSize: 12))),
            ]),
            if (exercisePoints.isNotEmpty) ...[
              const SizedBox(height: 9),
              Text(
                'Zuletzt: ${exerciseMetric == ExerciseMetric.duration ? formatSeconds(exercisePoints.last.value.round()) : '${formatDecimal(exercisePoints.last.value)} Wdh.'} · '
                '${exercisePoints.last.sets} Sätze · '
                '${fullDate(exercisePoints.last.date)}',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ],
        ],
      ],
    ));
    if (sport == null || exercise == null) return front;
    final height = MediaQuery.textScalerOf(context)
        .scale(430.0).clamp(430.0, 900.0).toDouble();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _exerciseSwipeDistance = 0,
      onHorizontalDragUpdate: (details) =>
          _exerciseSwipeDistance += details.primaryDelta ?? 0,
      onHorizontalDragEnd: (details) {
        final distance = _exerciseSwipeDistance.abs();
        _exerciseSwipeDistance = 0;
        if (distance >= 45 ||
            (details.primaryVelocity?.abs() ?? 0) >= 550) {
          _toggleExerciseCard();
        }
      },
      onHorizontalDragCancel: () => _exerciseSwipeDistance = 0,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(
            begin: 0.0, end: _exerciseBackVisible ? 1.0 : 0.0),
          duration: const Duration(milliseconds: 430),
          curve: Curves.easeInOutCubic,
          onEnd: () {
            if (mounted && _exerciseIconBackVisible != _exerciseBackVisible) {
              setState(() => _exerciseIconBackVisible = _exerciseBackVisible);
            }
          },
          builder: (context, progress, _) {
            final showBack = progress >= .5;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.001)
                ..rotateY(progress * math.pi),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..rotateY(showBack ? math.pi : 0),
                child: showBack
                  ? _exerciseCardBack(sport, exercise)
                  : front,
              ),
            );
          },
        ),
      ),
    );
  }

  /// Die Daten werden erst geändert, wenn das Bottom Sheet komplett aus dem
  /// Navigator entfernt ist. Dadurch wird die Fortschrittsseite nicht während
  /// der laufenden Schließanimation neu aufgebaut.
  Future<void> _editWeightReferenceLines() async {
    ModalRoute<_WeightChartSettings>? sheetRoute;
    final values = await showModalBottomSheet<_WeightChartSettings>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        sheetRoute ??= ModalRoute.of<_WeightChartSettings>(sheetContext);
        return _WeightReferenceLinesSheet(
          startKg: widget.store.weightStartKg,
          goalKg: widget.store.weightGoalKg,
          axisMinKg: widget.store.weightAxisMinKg,
          axisMaxKg: widget.store.weightAxisMaxKg,
          timeFilter: widget.store.weightChartTimeFilter,
        );
      },
    );
    if (values == null) return;
    // showModalBottomSheet liefert das Ergebnis schon beim Pop zurück, während
    // die Route noch animiert. completed wartet auf das tatsächliche Entfernen.
    if (sheetRoute != null) await sheetRoute!.completed;
    if (!mounted) return;
    widget.store.setWeightReferenceLines(
      startKg: values.startKg,
      goalKg: values.goalKg,
    );
    widget.store.setWeightAxisRange(
      minKg: values.axisMinKg,
      maxKg: values.axisMaxKg,
    );
    widget.store.setWeightChartTimeFilter(values.timeFilter);
  }

  Widget _weightCardFront(
      List<WeightEntry> weights, WeightEntry? latest, double? difference) {
    return WhiteCard(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (latest != null) ...[
                Text('${formatDecimal(latest.kg)} kg', style: const TextStyle(
                  fontSize: 29, fontWeight: FontWeight.w900,
                  letterSpacing: -.7)),
                if (difference != null && weights.length >= 2)
                  Text('${difference > 0 ? '+' : ''}${formatDecimal(difference)} kg gesamt',
                    style: TextStyle(color: muted, fontWeight: FontWeight.w600,
                      fontSize: 12)),
                const SizedBox(height: 5),
                Text('Zuletzt gemessen am ${fullDate(latest.date)}'
                    '${latest.timeOfDay == null ? '' : ' · ${latest.timeOfDay!.label}'}',
                  style: TextStyle(color: muted, fontSize: 12)),
                if (widget.store.weightChartTimeFilter.isNotEmpty)
                  Text('Filter: ${WeightTimeOfDay.values.where(
                    widget.store.weightChartTimeFilter.contains,
                  ).map((time) => time.label).join(', ')}',
                    style: TextStyle(color: muted, fontSize: 11)),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(widget.store.weightChartTimeFilter.isNotEmpty
                      ? 'Keine Messungen für diesen Filter'
                      : 'Noch kein Gewicht erfasst',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                ),
            ],
          )),
          IconButton(
            tooltip: 'Gewicht hinzufügen',
            icon: const Icon(Icons.add_circle_outline_rounded),
            color: accent,
            onPressed: () => showWeightForm(context, widget.store),
          ),
          IconButton(
            tooltip: 'Start-, Zielgewicht, Diagrammbereich und Messzeiten einstellen',
            icon: const Icon(Icons.tune_rounded),
            color: accent,
            onPressed: _editWeightReferenceLines,
          ),
          _flipWeightButton(),
        ]),
        // Fester Abstand: Die Zeitraum-Auswahl soll direkt auf die
        // Messungsinformation folgen, nicht an den Kartenboden rutschen.
        const SizedBox(height: 12),
        Row(children: [
          for (final (index, range) in WeightRange.values.indexed) ...[
            if (index != 0) const SizedBox(width: 3),
            Expanded(child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _range = range),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _range == range ? softBlue : surface,
                  borderRadius: BorderRadius.circular(12)),
                child: Text(range.label, textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                    color: _range == range ? accent : muted)),
              ),
            )),
          ],
        ]),
        const SizedBox(height: 12),
        // Nimmt genau den verbleibenden Raum ein. Bei einem Tageszeitfilter
        // braucht der Kopf eine zusätzliche Textzeile, ohne die 395px-Karte
        // unten zu überfüllen oder die Rückseite zu verändern.
        Expanded(child: WeightChart(
          entries: weights,
          range: _range,
          startWeightKg: widget.store.weightStartKg,
          goalWeightKg: widget.store.weightGoalKg,
          axisMinKg: widget.store.weightAxisMinKg,
          axisMaxKg: widget.store.weightAxisMaxKg,
        )),
      ],
    ));
  }

  Widget _weightCardBack(List<WeightEntry> recentWeights) {
    return WhiteCard(child: Column(children: [
      Row(children: [
        const Expanded(child: Text('Letzte 5 Messungen', style: TextStyle(
          fontSize: 17, fontWeight: FontWeight.w800))),
        _flipWeightButton(),
      ]),
      const SizedBox(height: 4),
      Expanded(child: recentWeights.isEmpty
        ? Center(child: Text('Noch keine Gewichtsdaten vorhanden.',
            textAlign: TextAlign.center, style: TextStyle(color: muted)))
        : ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: recentWeights.length,
            itemBuilder: (context, index) =>
                _weightHistoryRow(context, recentWeights[index], compact: true),
            separatorBuilder: (_, __) => const Divider(height: 1),
          )),
      const SizedBox(height: 8),
      SizedBox(width: double.infinity, child: OutlinedButton.icon(
        onPressed: _showWeightHistory,
        icon: const Icon(Icons.history_rounded, size: 19),
        label: const Text('Alle Daten'),
      )),
    ]));
  }

  Widget _weightHistoryRow(BuildContext context, WeightEntry entry,
      {bool compact = false}) {
    final details = <String>[
      if (entry.timeOfDay != null) entry.timeOfDay!.label,
      if (entry.note.isNotEmpty) entry.note,
    ];
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 4 : 8),
      child: Row(children: [
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(fullDate(entry.date),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            if (details.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(details.join(' · '), maxLines: compact ? 1 : 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: compact ? 11 : 12, color: muted)),
            ],
          ],
        )),
        const SizedBox(width: 8),
        Text('${formatDecimal(entry.kg)} kg',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        SizedBox(width: 44, height: 44, child: PopupMenuButton<String>(
          tooltip: 'Gewicht-Optionen',
          iconSize: 20,
          padding: EdgeInsets.zero,
          onSelected: (choice) {
            if (choice == 'edit') {
              showWeightForm(context, widget.store, existing: entry);
            } else if (choice == 'delete') {
              confirmDelete(context, () => widget.store.deleteWeight(entry.id));
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
            PopupMenuItem(value: 'delete', child: Text('Löschen')),
          ],
          icon: Icon(Icons.more_horiz_rounded, color: muted),
        )),
      ]),
    );
  }

  /// Die Kalender-Historie verwendet dieselbe Monatsnavigation wie Tracken.
  void _showWeightHistory() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _WeightHistorySheet(
        store: widget.store,
        rowBuilder: (context, entry) => _weightHistoryRow(context, entry),
      ),
    );
  }

  void _openStepsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _StepsSummarySheet(store: widget.store),
    );
  }

  Widget _buildStepsCard() {
    final store = widget.store;
    final today = dayOnly(DateTime.now());
    final summary = store.stepPeriodSummary(today);
    final periodHeaderLabel = summary.startWeekday == null
        ? 'Letzte 7 Tage'
        : 'Seit inkl. ${weekdayNames[summary.startWeekday! - 1]}';
    final highest = summary.days
        .map((day) => day.isAfter(today) ? 0 : (store.stepsOn(day) ?? 0))
        .fold<int>(1, (maximum, value) => math.max(maximum, value));
    final goal = store.stepPeriodGoal;
    final int? dailyTarget =
        goal != null ? (goal / summary.days.length).ceil() : null;
    // Wenn das Tages-Soll noch nicht erreicht/überschritten wurde, bleibt rechts
    // vom Soll-Strich extra Platz (~18 %), damit die Markierung klar sichtbar ist.
    final int scaleMax = dailyTarget == null
        ? highest
        : math.max(highest, (dailyTarget * 1.18).ceil());
    final double? targetFraction =
        dailyTarget != null ? (dailyTarget / scaleMax).clamp(0.0, 1.0) : null;
    final goalProgress = goal != null ? (summary.sum / goal).clamp(0.0, 1.0) : 0.0;
    final goalPercent = goal != null ? ((summary.sum / goal) * 100).round() : 0;
    final goalReached = goal != null && summary.sum >= goal;
    final remaining = goal != null ? math.max(0, goal - summary.sum) : 0;
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('steps-card'),
        onTap: _openStepsSheet,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(Icons.directions_walk_rounded, color: ink, size: 25),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(store.healthStepsPerDay.isEmpty && !store.healthConnectEnabled
                        ? 'Noch nicht verbunden' : periodHeaderLabel,
                      style: TextStyle(color: muted, fontSize: 12)),
                    Text(summary.daysWithData == 0 ? '–' : formatSteps(summary.sum),
                      style: TextStyle(fontSize: 29, fontWeight: FontWeight.w900,
                        color: ink)),
                  ])),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Schritte', style: TextStyle(color: muted, fontSize: 12)),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, color: muted, size: 18),
                ]),
              ]),
              if (goal != null) ...[
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Ziel: ${formatSteps(goal)} · entspr. ${formatSteps(dailyTarget!)} /Tag',
                        maxLines: 1,
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(goalReached ? '$goalPercent % · Erreicht' : '$goalPercent %',
                    style: TextStyle(
                      color: goalReached ? primary : ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: goalProgress,
                    minHeight: 7,
                    backgroundColor: border,
                    valueColor: AlwaysStoppedAnimation<Color>(primary),
                  ),
                ),
              ],
              const SizedBox(height: 15),
              for (final day in summary.days) ...[
                Builder(builder: (_) {
                  final isFuture = day.isAfter(today);
                  final daySteps = isFuture ? null : store.stepsOn(day);
                  final isToday = sameDay(day, today);
                  final barValue = ((daySteps ?? 0) / scaleMax).clamp(0.0, 1.0);
                  return Row(children: [
                    SizedBox(width: 29, child: Text(weekdays[day.weekday - 1],
                      style: TextStyle(
                        color: isFuture
                            ? muted.withValues(alpha: .45)
                            : (isToday ? ink : muted),
                        fontSize: 12,
                        fontWeight: isToday ? FontWeight.w700 : FontWeight.normal))),
                    Expanded(
                      child: SizedBox(
                        height: 14,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth;
                            final markerLeft = targetFraction == null
                                ? null
                                : (width * targetFraction - 1.0)
                                    .clamp(0.0, math.max(0.0, width - 2.0))
                                    .toDouble();
                            return Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: barValue,
                                    minHeight: 8,
                                    backgroundColor: isFuture
                                        ? border.withValues(alpha: .55)
                                        : border,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      isToday
                                          ? ink
                                          : muted.withValues(alpha: .55),
                                    ),
                                  ),
                                ),
                                if (markerLeft != null)
                                  Positioned(
                                    left: markerLeft,
                                    top: 0,
                                    bottom: 0,
                                    child: Container(
                                      key: Key('steps-daily-target-marker-${day.weekday}'),
                                      width: 2,
                                      decoration: BoxDecoration(
                                        color: primary.withValues(
                                          alpha: isFuture ? 0.45 : 0.9,
                                        ),
                                        borderRadius: BorderRadius.circular(1),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(width: 64, child: Text(daySteps == null
                        ? '–' : formatSteps(daySteps),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: isFuture ? muted.withValues(alpha: .45) : ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w600))),
                  ]);
                }),
                if (day != summary.days.last) const SizedBox(height: 9),
              ],
              if (goal != null && !goalReached) ...[
                const SizedBox(height: 13),
                Builder(builder: (_) {
                  final remainingDays = summary.remainingDaysFor(
                    includeToday: store.stepRemainingIncludeToday,
                  );
                  return Text(
                    remainingDays > 0
                        ? 'Noch ${formatSteps(remaining)} Schritte · Ø ${formatSteps((remaining / remainingDays).ceil())} / Resttag'
                        : 'Noch ${formatSteps(remaining)} Schritte bis zum Ziel',
                    style: TextStyle(color: muted, fontSize: 12),
                  );
                }),
              ],
              if (store.healthStepsPerDay.isEmpty) ...[
                const SizedBox(height: 13),
                Text('Schritte werden aus Health Connect übernommen und '
                    'nicht als Aktivitäten gezählt.',
                  style: TextStyle(color: muted, fontSize: 12)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.settings_outlined, size: 17),
                  label: const Text('Health Connect einrichten'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) =>
                      SettingsPage(store: store))),
                ),
              ],
              if (store.healthSyncBusy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(minHeight: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReorderView() {
    const labels = <String, String>{
      'rhythm': 'Dein Rhythmus',
      'week': 'Deine Woche',
      'steps': 'Schritte',
      'recent': 'Zuletzt gemacht',
      'exercises': 'Leistungsentwicklung',
      'challenges': 'Challenge-Timer',
      'weight': 'Gewichtsverlauf',
      'records': 'Persönliche Rekorde',
    };
    const icons = <String, IconData>{
      'rhythm': Icons.local_fire_department_outlined,
      'week': Icons.calendar_view_week_outlined,
      'steps': Icons.directions_walk_rounded,
      'recent': Icons.history_rounded,
      'exercises': Icons.fitness_center_outlined,
      'challenges': Icons.flag_outlined,
      'weight': Icons.monitor_weight_outlined,
      'records': Icons.emoji_events_outlined,
    };
    final order = widget.store.progressSectionOrder;
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: ReorderableListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
        buildDefaultDragHandles: false,
        header: Padding(
          padding: const EdgeInsets.only(top: 17, bottom: 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Abschnitte anordnen', style: TextStyle(
              fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -1)),
            const SizedBox(height: 8),
            Text('Am Griff ziehen und mit dem Auge Abschnitte ein- oder ausblenden.',
              style: TextStyle(color: muted, fontSize: 13)),
          ]),
        ),
        itemCount: order.length,
        onReorder: widget.store.reorderProgressSections,
        itemBuilder: (context, index) {
          final id = order[index];
          return Padding(
            key: ValueKey('progress-section-$id'),
            padding: const EdgeInsets.only(bottom: 9),
            child: Material(
              color: cardColor,
              borderRadius: BorderRadius.circular(15),
              child: SizedBox(height: 70, child: Row(children: [
                const SizedBox(width: 17),
                Icon(icons[id]!, color: muted, size: 25),
                const SizedBox(width: 19),
                Expanded(child: Text(labels[id]!, style: TextStyle(
                  color: widget.store.hiddenProgressSections.contains(id)
                      ? muted : ink,
                  fontWeight: FontWeight.w700, fontSize: 16))),
                IconButton(
                  tooltip: widget.store.hiddenProgressSections.contains(id)
                      ? '${labels[id]} einblenden' : '${labels[id]} ausblenden',
                  icon: Icon(widget.store.hiddenProgressSections.contains(id)
                      ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    color: widget.store.hiddenProgressSections.contains(id)
                        ? muted : ink),
                  onPressed: () => widget.store.setProgressSectionVisible(id,
                    visible: widget.store.hiddenProgressSections.contains(id)),
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: Tooltip(
                    message: '${labels[id]} verschieben',
                    child: SizedBox(width: 64, height: 70,
                      child: Icon(Icons.drag_indicator_rounded,
                        color: muted, size: 28)),
                  ),
                ),
              ])),
            ),
          );
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.editing) return _buildReorderView();
    final weights = widget.store.sortedWeights;
    final records = widget.store.sortedRecords;
    final automaticRecords = widget.store.automaticRecords;
    final sports = exerciseProgressSports(widget.store);
    final combinations = <({String sport, String exercise})>[
      for (final s in sports)
        for (final e in exerciseNamesForSport(widget.store, s))
          (sport: s, exercise: e),
    ];
    final selectedCombination = combinations.isEmpty ? null
        : combinations.firstWhere(
            (item) => item.sport == widget.store.exerciseChartSport &&
                item.exercise == widget.store.exerciseChartExercise,
            orElse: () => combinations.firstWhere(
              (item) => item.sport == 'Fitness',
              orElse: () => combinations.first));
    final sport = selectedCombination?.sport;
    final exercise = selectedCombination?.exercise;
    final exerciseMetric = sport != null && exercise != null
        ? exerciseMetricForSport(widget.store, sport, exercise)
        : ExerciseMetric.repetitions;
    final exercisePoints = sport != null && exercise != null
        ? exerciseProgressPoints(widget.store.activities,
            sport: sport, exercise: exercise, range: _exerciseRange,
            metric: exerciseMetric, valueMode: _exerciseValueMode)
        : <ExerciseProgressPoint>[];
    final overview = buildOverviewSections(context, widget.store, widget.onTrack);
    final sections = <String, List<Widget>>{
      ...overview,
      'steps': [
        const SectionHeading(title: 'Schritte'),
        _buildStepsCard(),
      ],
      'exercises': [
        const SectionHeading(title: 'Leistungsentwicklung'),
        _buildExerciseCard(combinations, selectedCombination,
          exerciseMetric, exercisePoints),
      ],
      'challenges': [
        SectionHeading(title: 'Challenge-Timer', action: 'Hinzufügen',
          onAction: () => showChallengeForm(context, widget.store)),
        ChallengeTimerSection(store: widget.store),
      ],
      'weight': [
        SectionHeading(title: 'Gewichtsverlauf', action: 'Hinzufügen',
          onAction: () => showWeightForm(context, widget.store)),
        _buildWeightCard(weights),
      ],
      'records': [
        SectionHeading(title: 'Persönliche Rekorde', action: 'Neuer Rekord',
          onAction: () => showRecordForm(context, widget.store)),
        if (records.isEmpty && automaticRecords.isEmpty)
          EmptyHint(icon: Icons.emoji_events_outlined, title: 'Noch keine Rekorde',
            subtitle: 'Trage eine Aktivität ein oder füge einen eigenen Rekord hinzu.',
            action: 'Rekord hinzufügen',
            onAction: () => showRecordForm(context, widget.store))
        else ...[
          if (automaticRecords.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.only(bottom: 9),
              child: Text('Automatisch aus Aktivitäten, Schritten und Gewicht',
                style: TextStyle(fontSize: 12, color: muted,
                  fontWeight: FontWeight.w600))),
            WhiteCard(padding: const EdgeInsets.symmetric(
                horizontal: 16, vertical: 5),
              child: Column(children: [
                for (var i = 0; i < automaticRecords.length; i++) ...[
                  RecordRow(record: automaticRecords[i],
                    store: widget.store, automatic: true),
                  if (i != automaticRecords.length - 1)
                    const Divider(height: 1),
                ],
              ])),
          ],
          if (records.isNotEmpty) ...[
            if (automaticRecords.isNotEmpty) const SizedBox(height: 17),
            Padding(padding: const EdgeInsets.only(bottom: 9),
              child: Text('Manuell eingetragen', style: TextStyle(
                fontSize: 12, color: muted, fontWeight: FontWeight.w600))),
            WhiteCard(padding: const EdgeInsets.symmetric(
                horizontal: 16, vertical: 5),
              child: Column(children: [
                for (var i = 0; i < records.length; i++) ...[
                  RecordRow(record: records[i], store: widget.store),
                  if (i != records.length - 1) const Divider(height: 1),
                ],
              ])),
          ],
        ],
      ],
    };
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(20, 17, 20, 110),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageIntro(title: 'Fortschritt',
                subtitle: 'Regelmäßigkeit ist wichtiger als eine einzelne starke Einheit. '
                  'Die Leistung folgt mit der Zeit.'),
              if (widget.store.hiddenProgressSections.length ==
                  widget.store.progressSectionOrder.length)
                Padding(padding: const EdgeInsets.only(top: 16),
                  child: Text('Alle Abschnitte sind ausgeblendet. Mit dem '
                      'Stift-Symbol oben kannst du sie wieder einblenden.',
                    style: TextStyle(color: muted))),
              for (final sectionId in widget.store.progressSectionOrder)
                if (!widget.store.hiddenProgressSections.contains(sectionId)) ...[
                  if (sectionId == 'weight')
                    KeyedSubtree(
                      key: _weightSectionKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: sections[sectionId] ?? const [],
                      ),
                    )
                  else
                    ...?sections[sectionId],
                  const SizedBox(height: 27),
                ],
            ],
          ),
        ),
      ),
    );
  }
}


typedef _WeightChartSettings = ({
  double? startKg,
  double? goalKg,
  int? axisMinKg,
  int? axisMaxKg,
  Set<WeightTimeOfDay> timeFilter,
});

/// Eigentümer der Textfeld-Controller ist das Bottom Sheet selbst. Die
/// Controller bleiben damit auch während der Schließanimation gültig.
class _WeightReferenceLinesSheet extends StatefulWidget {
  final double? startKg;
  final double? goalKg;
  final int? axisMinKg;
  final int? axisMaxKg;
  final Set<WeightTimeOfDay> timeFilter;

  const _WeightReferenceLinesSheet({this.startKg, this.goalKg,
      this.axisMinKg, this.axisMaxKg, required this.timeFilter});

  @override
  State<_WeightReferenceLinesSheet> createState() =>
      _WeightReferenceLinesSheetState();
}

class _WeightReferenceLinesSheetState extends State<_WeightReferenceLinesSheet> {
  late final TextEditingController _startController;
  late final TextEditingController _goalController;
  late final TextEditingController _axisMinController;
  late final TextEditingController _axisMaxController;
  late Set<WeightTimeOfDay> _timeFilter;

  @override
  void initState() {
    super.initState();
    _timeFilter = Set<WeightTimeOfDay>.of(widget.timeFilter);
    _startController = TextEditingController(
      text: widget.startKg == null ? '' : formatDecimal(widget.startKg!),
    );
    _goalController = TextEditingController(
      text: widget.goalKg == null ? '' : formatDecimal(widget.goalKg!),
    );
    _axisMinController = TextEditingController(
      text: widget.axisMinKg?.toString() ?? '',
    );
    _axisMaxController = TextEditingController(
      text: widget.axisMaxKg?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _startController.dispose();
    _goalController.dispose();
    _axisMinController.dispose();
    _axisMaxController.dispose();
    super.dispose();
  }

  double? _parseKg(String input) {
    final value = double.tryParse(input.trim().replaceAll(',', '.'));
    return value != null && value.isFinite && value > 0 && value <= 1000
        ? value : null;
  }

  int? _parseAxis(String input) {
    final value = int.tryParse(input.trim());
    return value != null && value >= 1 && value <= 1000 ? value : null;
  }

  void _save({required bool clearReferenceLines}) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop<_WeightChartSettings>((
      startKg: clearReferenceLines ? null : _parseKg(_startController.text),
      goalKg: clearReferenceLines ? null : _parseKg(_goalController.text),
      axisMinKg: _parseAxis(_axisMinController.text),
      axisMaxKg: _parseAxis(_axisMaxController.text),
      timeFilter: Set<WeightTimeOfDay>.of(_timeFilter),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final startText = _startController.text.trim();
    final goalText = _goalController.text.trim();
    final startInvalid = startText.isNotEmpty && _parseKg(startText) == null;
    final goalInvalid = goalText.isNotEmpty && _parseKg(goalText) == null;
    final minText = _axisMinController.text.trim();
    final maxText = _axisMaxController.text.trim();
    final minKg = _parseAxis(minText);
    final maxKg = _parseAxis(maxText);
    final axisInvalid = (minText.isEmpty != maxText.isEmpty) ||
        (minText.isNotEmpty && (minKg == null || maxKg == null || minKg >= maxKg));

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20, 12, 20, MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Gewichtsdiagramm', style: TextStyle(
            fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('Leere Linienfelder blenden die Linie aus. Leere Bereichsfelder verwenden die automatische Skala.',
            style: TextStyle(color: muted, fontSize: 13)),
          const SizedBox(height: 22),
          TextField(
            controller: _startController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Startgewicht', suffixText: 'kg',
              prefixIcon: const Icon(Icons.flag_outlined),
              errorText: startInvalid ? 'Bitte gültiges Gewicht eingeben' : null,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _goalController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Zielgewicht', suffixText: 'kg',
              prefixIcon: const Icon(Icons.track_changes_outlined),
              errorText: goalInvalid ? 'Bitte gültiges Gewicht eingeben' : null,
            ),
          ),
          const SizedBox(height: 20),
          const Text('Angezeigte Gewichtsspanne', style: TextStyle(
            fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 6),
          Text('Optional: feste Unter- und Obergrenze in ganzen kg.',
            style: TextStyle(color: muted, fontSize: 12)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(
              controller: _axisMinController,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Von', suffixText: 'kg'),
            )),
            const SizedBox(width: 12),
            Expanded(child: TextField(
              controller: _axisMaxController,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Bis', suffixText: 'kg'),
            )),
          ]),
          if (axisInvalid) ...[
            const SizedBox(height: 6),
            const Text('Bitte beide Grenzen eingeben (Von kleiner als Bis, 1–1000 kg).',
              style: TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
          const SizedBox(height: 10),
          Text('Messungen außerhalb der Spanne bleiben gespeichert, sind im Diagramm aber ausgeblendet.',
            style: TextStyle(color: muted, fontSize: 12)),
          const SizedBox(height: 20),
          const Text('Messzeitpunkte im Diagramm', style: TextStyle(
            fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 8),
          Text('Wähle eine oder mehrere Tageszeiten. „Alle“ zeigt auch ältere Messungen ohne Tageszeit.',
            style: TextStyle(color: muted, fontSize: 12)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            FilterChip(
              label: const Text('Alle'),
              labelStyle: TextStyle(color: muted, fontWeight: FontWeight.w600),
              selected: _timeFilter.isEmpty,
              selectedColor: softBlue,
              checkmarkColor: muted,
              onSelected: (_) => setState(() => _timeFilter.clear()),
            ),
            for (final time in WeightTimeOfDay.values)
              FilterChip(
                label: Text(time.label),
                labelStyle: TextStyle(color: muted, fontWeight: FontWeight.w600),
                selected: _timeFilter.contains(time),
                selectedColor: softBlue,
                checkmarkColor: muted,
                onSelected: (enabled) => setState(() {
                  if (enabled) {
                    _timeFilter.add(time);
                  } else {
                    _timeFilter.remove(time);
                  }
                }),
              ),
          ]),
          const SizedBox(height: 24),
          Row(children: [
            TextButton(
              onPressed: axisInvalid ? null : () => _save(clearReferenceLines: true),
              child: const Text('Beide entfernen'),
            ),
            const SizedBox(width: 12),
            Expanded(child: FilledButton(
              onPressed: startInvalid || goalInvalid || axisInvalid ? null :
                  () => _save(clearReferenceLines: false),
              child: const Text('Speichern'),
            )),
          ]),
        ],
      ),
    );
  }
}


/// Gewichtshistorie mit Monatskalender und Auswahl einzelner Messtage.
/// Das Bottom Sheet bleibt hochziehbar; nur die eigentliche Liste scrollt.
class _WeightHistorySheet extends StatefulWidget {
  final FitnessStore store;
  final Widget Function(BuildContext, WeightEntry) rowBuilder;

  const _WeightHistorySheet({required this.store, required this.rowBuilder});

  @override
  State<_WeightHistorySheet> createState() => _WeightHistorySheetState();
}

class _WeightHistorySheetState extends State<_WeightHistorySheet> {
  late DateTime _selectedDay;
  late DateTime _visibleMonth;
  bool _showAll = false;
  double _headerDragDistance = 0;
  int _headerDirection = 1;

  @override
  void initState() {
    super.initState();
    _selectedDay = dayOnly(DateTime.now());
    _visibleMonth = DateTime(_selectedDay.year, _selectedDay.month);
  }

  void _changeMonth(int offset) {
    final next = DateTime(_visibleMonth.year, _visibleMonth.month + offset);
    setState(() {
      _headerDirection = offset.isNegative ? -1 : 1;
      _visibleMonth = next;
      _selectedDay = DateTime(next.year, next.month);
      _showAll = false;
    });
  }

  void _endMonthSwipe(DragEndDetails details) {
    if (_headerDragDistance.abs() >= 35) {
      _changeMonth(_headerDragDistance < 0 ? 1 : -1);
    }
    _headerDragDistance = 0;
  }

  void _showToday() {
    final today = dayOnly(DateTime.now());
    setState(() {
      _headerDirection = 1;
      _visibleMonth = DateTime(today.year, today.month);
      _selectedDay = today;
      _showAll = false;
    });
  }

  Widget _monthHeader() {
    final month = _visibleMonth;
    final currentMonthKey = ValueKey('weight-${month.year}-${month.month}');
    return GestureDetector(
      key: const Key('weight-month-header-swipe'),
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _headerDragDistance = 0,
      onHorizontalDragUpdate: (details) =>
          _headerDragDistance += details.delta.dx,
      onHorizontalDragEnd: _endMonthSwipe,
      onHorizontalDragCancel: () => _headerDragDistance = 0,
      child: SizedBox(height: 48, child: Row(children: [
        IconButton(
          tooltip: 'Vorheriger Monat',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: () => _changeMonth(-1),
        ),
        Expanded(child: ClipRect(child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final incoming = child.key == currentMonthKey;
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: Offset((incoming ? .16 : -.16) * _headerDirection, 0),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: SizedBox(
            key: currentMonthKey,
            width: double.infinity,
            child: Text('${monthNames[month.month - 1]} ${month.year}',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16,
                fontWeight: FontWeight.w800)),
          ),
        ))),
        IconButton(
          tooltip: 'Nächster Monat',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: () => _changeMonth(1),
        ),
        TextButton(
          onPressed: _showToday,
          child: const Text('Heute', style: TextStyle(fontSize: 12)),
        ),
      ])),
    );
  }

  Widget _monthCalendar(Set<DateTime> daysWithWeights) {
    final month = _visibleMonth;
    final first = DateTime(month.year, month.month);
    final leading = first.weekday - DateTime.monday;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final cells = ((leading + daysInMonth + 6) ~/ 7) * 7;
    final today = dayOnly(DateTime.now());
    final count = daysWithWeights.where((day) =>
      day.year == month.year && day.month == month.month).length;

    return WhiteCard(padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(children: [
        Row(children: [for (final weekday in weekdays)
          Expanded(child: Center(child: Text(weekday,
            style: TextStyle(color: muted, fontSize: 11,
              fontWeight: FontWeight.w700))))]),
        const SizedBox(height: 10),
        GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: true,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7, childAspectRatio: .95),
          itemCount: cells,
          itemBuilder: (context, index) {
            final number = index - leading + 1;
            if (number < 1 || number > daysInMonth) {
              return const SizedBox.shrink();
            }
            final day = DateTime(month.year, month.month, number);
            final selected = sameDay(day, _selectedDay);
            final isToday = sameDay(day, today);
            final recorded = daysWithWeights.contains(day);
            return InkWell(
              onTap: () => setState(() {
                _selectedDay = day;
                _showAll = false;
              }),
              borderRadius: BorderRadius.circular(12),
              child: Column(mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 34, height: 34, alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? accent
                        : isToday ? softBlue
                        : recorded ? softBlue : Colors.transparent,
                      borderRadius: BorderRadius.circular(11)),
                    child: Text('$number', style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected || isToday || recorded
                        ? FontWeight.w800 : FontWeight.w500,
                      color: selected ? Colors.white : ink,
                    )),
                  ),
                  const SizedBox(height: 3),
                  Container(width: 4, height: 4, decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: recorded ? accent : Colors.transparent,
                  )),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        const Divider(height: 1),
        const SizedBox(height: 12),
        Row(children: [
          Container(width: 8, height: 8, decoration: const BoxDecoration(
            color: accent, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text('$count ${count == 1 ? 'Messtag' : 'Messtage'} in diesem Monat',
            style: TextStyle(color: muted, fontSize: 12,
              fontWeight: FontWeight.w600)),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    initialChildSize: .85,
    minChildSize: .38,
    maxChildSize: .97,
    expand: false,
    builder: (sheetContext, scrollController) => AnimatedBuilder(
      animation: widget.store,
      builder: (sheetContext, _) {
        final all = widget.store.sortedWeights.reversed.toList();
        final daysWithWeights = all.map((entry) => dayOnly(entry.date)).toSet();
        final visible = _showAll ? all : all.where((entry) =>
          sameDay(entry.date, _selectedDay)).toList();
        return ListView.builder(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          itemCount: visible.isEmpty ? 2 : visible.length + 1,
          itemBuilder: (itemContext, index) {
            if (index == 0) {
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Expanded(child: Text('Alle Gewichtsdaten',
                      style: TextStyle(fontSize: 23,
                        fontWeight: FontWeight.w800, letterSpacing: -.5))),
                    IconButton(
                      tooltip: 'Gewicht hinzufügen',
                      onPressed: () => showWeightForm(sheetContext, widget.store,
                        initialDate: _selectedDay),
                      icon: const Icon(Icons.add_circle_outline_rounded,
                        color: accent),
                    ),
                  ]),
                  Text('${all.length} ${all.length == 1 ? 'Messung' : 'Messungen'}',
                    style: TextStyle(color: muted, fontSize: 12)),
                  const SizedBox(height: 12),
                  _monthHeader(),
                  const SizedBox(height: 12),
                  _monthCalendar(daysWithWeights),
                  const SizedBox(height: 19),
                  Row(children: [
                    Expanded(child: Text(
                      _showAll ? 'Alle Messungen' : fullDate(_selectedDay),
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18,
                        fontWeight: FontWeight.w800))),
                    if (!_showAll)
                      TextButton(
                        onPressed: () => showWeightForm(sheetContext,
                          widget.store, initialDate: _selectedDay),
                        child: const Text('Eintragen'),
                      ),
                  ]),
                  Align(alignment: Alignment.centerRight, child: TextButton.icon(
                    onPressed: () => setState(() => _showAll = !_showAll),
                    icon: Icon(_showAll ? Icons.calendar_month_outlined
                      : Icons.list_rounded, size: 18),
                    label: Text(_showAll ? 'Tagesansicht' : 'Alle Messungen'),
                  )),
                  const SizedBox(height: 5),
                ],
              );
            }
            if (visible.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 30),
                child: Center(child: Text(_showAll
                    ? 'Noch keine Gewichtsdaten vorhanden.'
                    : 'Keine Gewichtsdaten an diesem Tag.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted))),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: WhiteCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                child: widget.rowBuilder(sheetContext, visible[index - 1]),
              ),
            );
          },
        );
      },
    ),
  );
}

/// Das Symbol beschreibt die Sportart statt alle Rekorde als Pokal darzustellen.
/// Für ältere manuelle Rekorde ohne Sportart werden sinnvolle Kategorie-Symbole
/// verwendet; bereits vorhandene Daten müssen dafür nicht migriert werden.
IconData recordSportIcon(PersonalRecord record) {
  if (record.category == 'Gewicht' || record.sport == 'Gewicht') {
    return Icons.monitor_weight_outlined;
  }
  if (record.category == 'Schritte' || record.sport == 'Schritte') {
    return Icons.directions_walk_rounded;
  }
  final sport = record.sport?.trim();
  if (sport != null && sport.isNotEmpty) return sportIcon(sport);
  return switch (record.category) {
    'Wiederholungen' => Icons.fitness_center_rounded,
    'Distanz' => Icons.route_rounded,
    'Zeit' => Icons.timer_outlined,
    _ => sportIcon(record.category),
  };
}

class RecordRow extends StatelessWidget {
  final PersonalRecord record;
  final FitnessStore store;
  final bool automatic;
  const RecordRow({super.key, required this.record, required this.store,
    this.automatic = false});
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 9),
    child: Row(children: [
      Container(width: 43, height: 43, decoration: BoxDecoration(
        color: softBlue, borderRadius: BorderRadius.circular(13)),
        child: Icon(recordSportIcon(record), color: ink, size: 22)),
      SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(record.title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        SizedBox(height: 3),
        Text('${record.sport ?? record.category} · ${shortDate(record.date)}',
          style: TextStyle(color: muted, fontSize: 12)),
      ])),
      Text(record.category == 'Zeit'
          ? formatSeconds(storedRecordSeconds(record.value, record.unit))
          : record.category == 'Schritte'
              ? formatSteps(record.value.round())
              : '${formatDecimal(record.value)} ${record.unit}',
        style: const TextStyle(fontWeight: FontWeight.w800)),
      if (automatic)
        Padding(padding: const EdgeInsets.only(left: 12, right: 4),
          child: Tooltip(message: 'Automatisch berechnet',
            child: Icon(Icons.auto_awesome_outlined,
              color: muted, size: 19)))
      else
        PopupMenuButton<String>(tooltip: 'Rekord-Optionen',
          onSelected: (choice) {
            if (choice == 'edit') showRecordForm(context, store, existing: record);
            if (choice == 'delete') confirmDelete(context,
              () => store.deleteRecord(record.id));
          }, itemBuilder: (_) => [
            const PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
            const PopupMenuItem(value: 'delete', child: Text('Löschen')),
          ], icon: Icon(Icons.more_horiz_rounded, color: muted)),
    ]),
  );
}

class _StepsSummarySheet extends StatefulWidget {
  final FitnessStore store;

  const _StepsSummarySheet({required this.store});

  @override
  State<_StepsSummarySheet> createState() => _StepsSummarySheetState();
}

class _StepsSummarySheetState extends State<_StepsSummarySheet> {
  static const List<int> _quickGoals = [30000, 50000, 70000, 100000];
  int? _startWeekday;
  late bool _remainingIncludeToday;
  late final TextEditingController _goalController;

  @override
  void initState() {
    super.initState();
    _startWeekday = widget.store.stepSumStartWeekday;
    _remainingIncludeToday = widget.store.stepRemainingIncludeToday;
    _goalController = TextEditingController(
      text: widget.store.stepPeriodGoal?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _goalController.dispose();
    super.dispose();
  }

  int? _parseGoal(String raw) {
    final cleaned = raw.trim().replaceAll('.', '').replaceAll(' ', '');
    if (cleaned.isEmpty) return null;
    final value = int.tryParse(cleaned);
    if (value == null || value < 1 || value > 10000000) return null;
    return value;
  }

  void _save() {
    final goalText = _goalController.text.trim();
    final goal = _parseGoal(goalText);
    if (goalText.isNotEmpty && goal == null) return;
    FocusScope.of(context).unfocus();
    widget.store.setStepSummarySettings(
      startWeekday: _startWeekday,
      periodGoal: goal,
      remainingIncludeToday: _remainingIncludeToday,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.store.stepPeriodSummaryFor(
      startWeekday: _startWeekday,
    );
    final goalText = _goalController.text.trim();
    final goal = _parseGoal(goalText);
    final goalInvalid = goalText.isNotEmpty && goal == null;
    final periodLabel = _startWeekday == null
        ? 'Letzte 7 Tage'
        : 'Ab ${weekdayNames[_startWeekday! - 1]} (inkl.)';
    final rangeLabel =
        '${shortDate(summary.days.first)} – ${shortDate(summary.days.last)}';
    final primary = Theme.of(context).colorScheme.primary;
    final goalProgress = goal != null ? (summary.sum / goal).clamp(0.0, 1.0) : 0.0;
    final goalPercent = goal != null ? ((summary.sum / goal) * 100).round() : 0;
    final remaining = goal != null ? math.max(0, goal - summary.sum) : 0;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Schritte & Ziel',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: ink)),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$periodLabel · $rangeLabel',
                  style: TextStyle(color: muted, fontSize: 12,
                    fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Summe',
                            style: TextStyle(color: muted, fontSize: 12)),
                          const SizedBox(height: 2),
                          Text(formatSteps(summary.sum),
                            style: TextStyle(fontSize: 22,
                              fontWeight: FontWeight.w900, color: ink)),
                          Text('Schritte',
                            style: TextStyle(color: muted, fontSize: 11)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Durchschnitt',
                            style: TextStyle(color: muted, fontSize: 12)),
                          const SizedBox(height: 2),
                          Text('Ø ${formatSteps(summary.average)}',
                            style: TextStyle(fontSize: 22,
                              fontWeight: FontWeight.w900, color: ink)),
                          Text(
                            summary.daysWithData > 0
                                ? 'Schritte / Tag (${summary.daysWithData} ${summary.daysWithData == 1 ? 'Tag' : 'Tage'})'
                                : 'Schritte / Tag',
                            style: TextStyle(color: muted, fontSize: 11)),
                        ],
                      ),
                    ),
                  ],
                ),
                if (goal != null) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: Text(
                        'Zeitraumziel: ${formatSteps(goal)} Schritte',
                        style: TextStyle(color: ink, fontSize: 12,
                          fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text('$goalPercent %',
                      style: TextStyle(
                        color: summary.sum >= goal ? primary : ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: goalProgress,
                      minHeight: 7,
                      backgroundColor: border,
                      valueColor: AlwaysStoppedAnimation<Color>(primary),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Builder(builder: (_) {
                    final remainingDays = summary.remainingDaysFor(
                      includeToday: _remainingIncludeToday,
                    );
                    return Text(
                      summary.sum >= goal
                          ? 'Ziel erreicht (+${formatSteps(summary.sum - goal)} Schritte)'
                          : remainingDays > 0
                              ? 'Noch ${formatSteps(remaining)} Schritte · Ø ${formatSteps((remaining / remainingDays).ceil())} / Resttag'
                              : 'Noch ${formatSteps(remaining)} Schritte bis zum Ziel',
                      style: TextStyle(color: muted, fontSize: 12),
                    );
                  }),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('Summe berechnen ab (inkl. gewähltem Tag)',
            style: TextStyle(fontWeight: FontWeight.w800, color: ink, fontSize: 14)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Letzte 7 Tage'),
                selected: _startWeekday == null,
                onSelected: (_) => setState(() => _startWeekday = null),
              ),
              for (var day = DateTime.monday; day <= DateTime.sunday; day++)
                ChoiceChip(
                  label: Text(weekdayNames[day - 1]),
                  selected: _startWeekday == day,
                  onSelected: (_) => setState(() => _startWeekday = day),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text('Zeitraumziel (Schritte)',
            style: TextStyle(fontWeight: FontWeight.w800, color: ink, fontSize: 14)),
          const SizedBox(height: 8),
          TextField(
            key: const Key('steps-goal-field'),
            controller: _goalController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'z. B. 50000 (leer = kein Ziel)',
              errorText: goalInvalid ? 'Bitte eine gültige Zahl ab 1 eingeben.' : null,
              suffixIcon: _goalController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded),
                      tooltip: 'Ziel entfernen',
                      onPressed: () => setState(() => _goalController.clear()),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final preset in _quickGoals)
                ActionChip(
                  label: Text(formatSteps(preset)),
                  onPressed: () => setState(() {
                    _goalController.text = preset.toString();
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SwitchListTile.adaptive(
            key: const Key('steps-remaining-include-today-toggle'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Resttage-Ø inkl. heute'),
            subtitle: Text(
              _remainingIncludeToday
                  ? 'Aktueller Tag wird bei den Resttagen mitgezählt'
                  : 'Aktueller Tag wird bei den Resttagen nicht mitgezählt',
            ),
            value: _remainingIncludeToday,
            onChanged: (value) =>
                setState(() => _remainingIncludeToday = value),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('steps-save-button'),
              onPressed: goalInvalid ? null : _save,
              child: const Text('Speichern'),
            ),
          ),
        ],
      ),
    );
  }
}

