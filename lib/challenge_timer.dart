import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'fitness_data.dart';
import 'fitness_ui.dart';

enum _ChallengeUnit {
  hours('Stunden', 60),
  days('Tage', 24 * 60),
  weeks('Wochen', 7 * 24 * 60);

  const _ChallengeUnit(this.label, this.minutes);
  final String label;
  final int minutes;
}

/// Challenge anlegen wie andere Einträge als Bottom Sheet.
Future<void> showChallengeForm(BuildContext context, FitnessStore store) async {
  ModalRoute<ChallengeEntry>? sheetRoute;
  final entry = await showModalBottomSheet<ChallengeEntry>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetContext) {
      sheetRoute ??= ModalRoute.of<ChallengeEntry>(sheetContext);
      return const _CreateChallengeSheet();
    },
  );
  if (entry == null) return;
  // App-Daten erst nach der Schließanimation neu aufbauen.
  if (sheetRoute != null) await sheetRoute!.completed;
  store.saveChallenge(entry);
}

class _CreateChallengeSheet extends StatefulWidget {
  const _CreateChallengeSheet();

  @override
  State<_CreateChallengeSheet> createState() => _CreateChallengeSheetState();
}

class _CreateChallengeSheetState extends State<_CreateChallengeSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _amount = TextEditingController(text: '2');
  _ChallengeUnit _unit = _ChallengeUnit.weeks;

  bool get _valid {
    final count = int.tryParse(_amount.text.trim());
    return _title.text.trim().isNotEmpty && count != null &&
        count > 0 && count <= 3650 &&
        count * _unit.minutes <= 3650 * 24 * 60;
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _create() {
    if (!_valid) return;
    final entry = ChallengeEntry(
      id: newId(),
      title: _title.text.trim(),
      startedAt: DateTime.now().toUtc(),
      durationMinutes: int.parse(_amount.text.trim()) * _unit.minutes,
    );
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20, 10, 20, MediaQuery.viewInsetsOf(context).bottom + 28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Neue Challenge', style: TextStyle(
          fontSize: 23, fontWeight: FontWeight.w900)),
        const SizedBox(height: 20),
        TextField(
          controller: _title,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 100,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Was möchtest du schaffen?',
            hintText: 'z. B. 2 Wochen keinen Alkohol trinken',
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Dauer'),
          )),
          const SizedBox(width: 12),
          Expanded(child: DropdownButtonFormField<_ChallengeUnit>(
            value: _unit,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Einheit'),
            items: [for (final unit in _ChallengeUnit.values)
              DropdownMenuItem(value: unit, child: Text(unit.label))],
            onChanged: (unit) {
              if (unit != null) setState(() => _unit = unit);
            },
          )),
        ]),
        const SizedBox(height: 24),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: _valid ? _create : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Challenge starten'),
        )),
      ],
    ),
  );
}

/// Die Zeit wird aus dem gespeicherten UTC-Start abgeleitet. Ein Android-
/// Hintergrunddienst oder WakeLock ist hierfür nicht nötig. Während die
/// Seite sichtbar ist, aktualisieren wir nur beim nächsten Minutenwechsel.
class ChallengeTimerSection extends StatefulWidget {
  const ChallengeTimerSection({super.key, required this.store});
  final FitnessStore store;

  @override
  State<ChallengeTimerSection> createState() => _ChallengeTimerSectionState();
}

class _ChallengeTimerSectionState extends State<ChallengeTimerSection>
    with WidgetsBindingObserver {
  Timer? _tick;
  DateTime _now = DateTime.now().toUtc();
  bool _active = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleTick();
  }

  @override
  void didUpdateWidget(covariant ChallengeTimerSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _now = DateTime.now().toUtc();
    _scheduleTick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      setState(() => _now = DateTime.now().toUtc());
      _scheduleTick();
    } else {
      _tick?.cancel();
    }
  }

  void _scheduleTick() {
    _tick?.cancel();
    if (!_active || !mounted) return;

    final now = DateTime.now().toUtc();
    int? nextMilliseconds;
    for (final challenge in widget.store.challenges) {
      if (challenge.isCompleteAt(now)) continue;
      final elapsed = now.difference(challenge.startedAt).inMilliseconds;
      if (elapsed < 0) continue;
      final nextMinute = 60000 - elapsed % 60000;
      final untilDone = challenge.durationMinutes * 60000 - elapsed;
      final wait = nextMinute < untilDone ? nextMinute : untilDone;
      if (wait > 0 && (nextMilliseconds == null || wait < nextMilliseconds)) {
        nextMilliseconds = wait;
      }
    }
    if (nextMilliseconds == null) return;
    _tick = Timer(Duration(milliseconds: nextMilliseconds + 100), () {
      if (!mounted) return;
      setState(() => _now = DateTime.now().toUtc());
      _scheduleTick();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _delete(ChallengeEntry challenge) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Challenge löschen?'),
        content: Text('„${challenge.title}“ wird entfernt.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) widget.store.deleteChallenge(challenge.id);
  }

  String _elapsedLabel(Duration elapsed) {
    final minutes = elapsed.inMinutes;
    final days = minutes ~/ (24 * 60);
    final hours = (minutes % (24 * 60)) ~/ 60;
    final remainder = minutes % 60;
    return '$days ${days == 1 ? 'Tag' : 'Tage'}  '
        '${hours.toString().padLeft(2, '0')} Std.  '
        '${remainder.toString().padLeft(2, '0')} Min.';
  }

  String _targetLabel(int durationMinutes) {
    if (durationMinutes % (7 * 24 * 60) == 0) {
      final weeks = durationMinutes ~/ (7 * 24 * 60);
      return '$weeks ${weeks == 1 ? 'Woche' : 'Wochen'}';
    }
    if (durationMinutes % (24 * 60) == 0) {
      final days = durationMinutes ~/ (24 * 60);
      return '$days ${days == 1 ? 'Tag' : 'Tage'}';
    }
    final hours = durationMinutes ~/ 60;
    return '$hours ${hours == 1 ? 'Stunde' : 'Stunden'}';
  }

  @override
  Widget build(BuildContext context) {
    final entries = [...widget.store.challenges]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    if (entries.isEmpty) {
      return WhiteCard(child: Column(children: [
        Icon(Icons.flag_outlined, color: accent, size: 32),
        const SizedBox(height: 10),
        const Text('Noch keine Challenge', style: TextStyle(
          fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => showChallengeForm(context, widget.store),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Challenge erstellen'),
        ),
      ]));
    }

    return Column(children: [
      for (final challenge in entries) ...[
        _challengeCard(challenge),
        if (challenge != entries.last) const SizedBox(height: 10),
      ],
    ]);
  }

  Widget _challengeCard(ChallengeEntry challenge) {
    final elapsed = challenge.elapsedAt(_now);
    final complete = challenge.isCompleteAt(_now);
    final progress = (elapsed.inMinutes / challenge.durationMinutes)
        .clamp(0.0, 1.0).toDouble();
    return WhiteCard(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: Text(challenge.title, style: const TextStyle(
            fontSize: 16, fontWeight: FontWeight.w800))),
          IconButton(
            tooltip: 'Challenge löschen',
            onPressed: () => _delete(challenge),
            icon: Icon(Icons.delete_outline_rounded, color: muted),
          ),
        ]),
        Text('Ziel: ${_targetLabel(challenge.durationMinutes)}',
          style: TextStyle(color: muted, fontSize: 12)),
        const SizedBox(height: 14),
        Text(_elapsedLabel(elapsed), style: const TextStyle(
          fontSize: 22, fontWeight: FontWeight.w900,
        )),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: surface,
            color: accent,
          ),
        ),
        const SizedBox(height: 8),
        Text(complete ? 'Geschafft!' : 'Läuft seit dem Start',
          style: TextStyle(fontSize: 12, color: complete ? accent : muted,
            fontWeight: FontWeight.w700)),
      ],
    ));
  }
}
