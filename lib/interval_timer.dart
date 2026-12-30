import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fitness_data.dart';
import 'fitness_time.dart';
import 'fitness_ui.dart';

/// Kompakte Anzeige der laufenden Android-Intervallzeit in der App-Bar.
/// Der Status stammt aus demselben Dienst wie die Benachrichtigung. Dadurch
/// funktioniert die Anzeige auch bei geschlossenem Timer-Bottom-Sheet.
class IntervalTimerAppBarStatus extends StatefulWidget {
  final VoidCallback onTap;
  const IntervalTimerAppBarStatus({super.key, required this.onTap});

  @override
  State<IntervalTimerAppBarStatus> createState() => _IntervalTimerAppBarStatusState();
}

class _IntervalTimerAppBarStatusState extends State<IntervalTimerAppBarStatus>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('fitter/interval_timer');
  Timer? _poller;
  bool _refreshing = false;
  bool _active = true;
  bool _running = false;
  int _remaining = 0;
  int _round = 1;
  int _rounds = 1;
  String _phase = 'prepare';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _poller = Timer.periodic(const Duration(milliseconds: 500), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) _refresh();
  }

  Future<void> _refresh() async {
    if (_refreshing || !_active) return;
    _refreshing = true;
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>('status');
      if (!mounted) return;
      final running = data?['running'] == true;
      final remaining = (data?['remaining'] as num?)?.toInt() ?? 0;
      final round = (data?['round'] as num?)?.toInt() ?? 1;
      final rounds = (data?['rounds'] as num?)?.toInt() ?? 1;
      final phase = data?['phase'] as String? ?? 'prepare';
      if (_running != running || _remaining != remaining || _round != round ||
          _rounds != rounds || _phase != phase) {
        setState(() {
          _running = running;
          _remaining = remaining;
          _round = round;
          _rounds = rounds;
          _phase = phase;
        });
      }
    } on MissingPluginException {
      // Kein Android-Timer verfügbar, z. B. bei Flutter Desktop.
    } on PlatformException {
      // Der nächste Poll-Versuch aktualisiert die Anzeige erneut.
    } finally {
      _refreshing = false;
    }
  }

  @override
  void dispose() {
    _poller?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_running) return const SizedBox.shrink();
    final phaseName = switch (_phase) {
      'prepare' => 'Vorbereitung',
      'rest' => 'Pause',
      _ => 'Training',
    };
    return Tooltip(
      message: '$phaseName · Runde $_round von $_rounds · Timer öffnen',
      child: Material(
        color: accent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              '${formatCompactTime(_remaining)} · $_round/$_rounds',
              maxLines: 1,
              softWrap: false,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom-sheet UI. Der Android-Vordergrunddienst verwaltet laufende Timer
/// unabhängig davon, ob dieses Sheet gerade geöffnet ist.
class IntervalTimerPage extends StatefulWidget {
  final FitnessStore store;
  final VoidCallback onOpenSettings;
  final VoidCallback? onStarted;
  const IntervalTimerPage({super.key, required this.store,
    required this.onOpenSettings, this.onStarted});

  @override
  State<IntervalTimerPage> createState() => _IntervalTimerPageState();
}

class _IntervalTimerPageState extends State<IntervalTimerPage> {
  static const _channel = MethodChannel('fitter/interval_timer');
  static const _workKey = 'interval_timer_work_seconds';
  static const _restKey = 'interval_timer_rest_seconds';
  static const _roundsKey = 'interval_timer_rounds';

  final _work = TextEditingController(text: '00:00:45');
  final _rest = TextEditingController(text: '00:00:15');
  final _rounds = TextEditingController(text: '8');

  Timer? _poller;
  Map<String, dynamic> _status = {};
  String? _error;
  bool _loaded = false;
  bool _refreshing = false;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _restore();
    _refresh();
    _poller = Timer.periodic(const Duration(milliseconds: 500), (_) => _refresh());
  }

  Future<void> _restore() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    _work.text = formatHms(preferences.getInt(_workKey) ?? 45);
    _rest.text = formatHms(preferences.getInt(_restKey) ?? 15);
    _rounds.text = '${preferences.getInt(_roundsKey) ?? 8}';
    _work.addListener(_valuesChanged);
    _rest.addListener(_valuesChanged);
    _rounds.addListener(_valuesChanged);
    setState(() => _loaded = true);
  }

  void _valuesChanged() {
    if (!mounted || !_loaded) return;
    setState(() {});
    unawaited(_saveValues());
  }

  Future<void> _saveValues() async {
    if (!_loaded) return;
    final work = parseHms(_work.text);
    final rest = parseHms(_rest.text);
    final rounds = int.tryParse(_rounds.text.trim());
    final preferences = await SharedPreferences.getInstance();
    if (work != null) await preferences.setInt(_workKey, work);
    if (rest != null) await preferences.setInt(_restKey, rest);
    if (rounds != null) await preferences.setInt(_roundsKey, rounds);
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final value = await _channel.invokeMapMethod<String, dynamic>('status');
      if (mounted) setState(() { _status = value ?? {}; _error = null; });
      if (value?['completed'] == true) {
        unawaited(widget.store.importCompletedIntervalSessions());
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    } on MissingPluginException {
      if (mounted) setState(() => _error = 'Android-Timer nicht eingerichtet.');
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _start() async {
    if (_starting || !_loaded) return;
    final work = parseHms(_work.text);
    final rest = parseHms(_rest.text);
    final rounds = int.tryParse(_rounds.text.trim());
    if (work == null || work < 1 || work > 3600 || rest == null || rest < 0 ||
        rest > 3600 || rounds == null || rounds < 1 || rounds > 200) {
      setState(() => _error = 'Bitte gültige Zeiten und 1–200 Runden eingeben.');
      return;
    }
    setState(() { _starting = true; _error = null; });
    try {
      await _saveValues();
      final sport = widget.store.intervalAutoLogSport;
      final exercise = widget.store.intervalAutoLogExercise.trim();
      final autoLog = widget.store.intervalAutoLogEnabled &&
          sport != null && widget.store.availableSports.contains(sport) &&
          exercise.isNotEmpty;
      await _channel.invokeMethod<void>('start', {
        'work': work, 'rest': rest, 'rounds': rounds,
        'autoLog': autoLog,
        'autoSport': autoLog ? sport : '',
        'autoExercise': autoLog ? exercise : '',
      });
      await _refresh();
      if (mounted) {
        widget.onStarted?.call();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _poller?.cancel();
    // Den zuletzt eingestellten Timer auch ohne Start merken.
    unawaited(_saveValues());
    _work.dispose();
    _rest.dispose();
    _rounds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final running = _status['running'] == true;
    final remaining = (_status['remaining'] as num?)?.toInt() ?? 0;
    final totalRemaining = (_status['totalRemaining'] as num?)?.toInt() ?? remaining;
    final round = (_status['round'] as num?)?.toInt() ?? 0;
    final phase = switch (_status['phase']) {
      'prepare' => 'Vorbereiten',
      'rest' => 'Pause',
      _ => 'Training',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 12, 8),
        child: Row(children: [
          Expanded(child: Text('Timer', style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800))),
          IconButton(tooltip: 'Schließen', onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded)),
        ]),
      ),
      Expanded(child: ListView(
        padding: EdgeInsets.fromLTRB(24, 16, 24,
          24 + MediaQuery.viewInsetsOf(context).bottom),
        children: [
          if (running) ...[
            Text(phase == 'Vorbereiten' ? phase : '$phase · Runde $round', textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(color: colors.onSurfaceVariant)),
            const SizedBox(height: 22),
            FittedBox(fit: BoxFit.scaleDown, child: Text(formatCompactTime(remaining),
              textAlign: TextAlign.center,
              style: theme.textTheme.displayLarge?.copyWith(
                fontSize: 66, fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()]))),
            const SizedBox(height: 12),
            Text('Gesamtzeit verbleibend · inkl. Pausen',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(formatCompactTime(totalRemaining),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(height: 28),
            FilledButton.icon(onPressed: _stop, icon: const Icon(Icons.stop_rounded),
              label: const Text('Beenden')),
          ] else ...[
            Center(child: Text(formatCompactTime(_loaded ? (parseHms(_work.text) ?? 45) : 45),
              textAlign: TextAlign.center,
              style: theme.textTheme.displayLarge?.copyWith(
                fontSize: 60, fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()]))),
            const SizedBox(height: 30),
            _timeField('Training', _work),
            const SizedBox(height: 16),
            _timeField('Pause', _rest),
            const SizedBox(height: 16),
            TextField(controller: _rounds,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Runden')),
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: _loaded && !_starting ? _start : null,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Starten')),
          ],
          const SizedBox(height: 12),
          Center(child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              Text(widget.store.intervalAutoLogEnabled
                  ? 'Aktivitätseintrag nach Abschluss: an'
                  : 'Aktivitätseintrag nach Abschluss: aus',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant)),
              TextButton(onPressed: widget.onOpenSettings,
                child: const Text('Einstellungen',
                  style: TextStyle(fontSize: 12))),
            ],
          )),
          if (_error != null) Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(_error!, textAlign: TextAlign.center,
              style: TextStyle(color: colors.error))),
        ],
      )),
    ]);
  }

  Widget _timeField(String label, TextEditingController controller) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        // Der Picker aktualisiert diesen Controller. Persistenz erfolgt über
        // den Listener, auch wenn der Nutzer das Sheet ohne Start schließt.
        hmsField(controller, quickOptions: widget.store.durationQuickOptions),
      ]);
}
