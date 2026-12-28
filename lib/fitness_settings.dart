import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'fitness_data.dart';
import 'exercise_chart.dart';
import 'fitness_ui.dart';
import 'fitness_time.dart';

class SettingsPage extends StatefulWidget {
  final FitnessStore store;
  final bool focusTimerSettings;
  const SettingsPage({super.key, required this.store,
    this.focusTimerSettings = false});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _timerExercise = TextEditingController(
      text: widget.store.intervalAutoLogExercise);

  @override
  void dispose() {
    _timerExercise.dispose();
    super.dispose();
  }

  static const _documents = MethodChannel('fitter/backup');
  bool _backupBusy = false;

  Widget _backupSettings() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Datensicherung', style: TextStyle(
        fontWeight: FontWeight.w800, fontSize: 19)),
      const SizedBox(height: 12),
      WhiteCard(child: Column(children: [
        const Text('Speichere dein Tagebuch und deine Einstellungen z. B. '
          'im Ordner Dokumente. Die JSON-Datei enthält unverschlüsselte '
          'Gesundheitsdaten. Laufende Timer werden nicht gesichert.',
          style: TextStyle(fontSize: 13, height: 1.4)),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.file_upload_outlined),
          title: const Text('Backup exportieren'),
          onTap: _backupBusy ? null : () => _backup(export: true),
        ),
        const Divider(height: 1),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.restore_rounded),
          title: const Text('Backup wiederherstellen'),
          subtitle: const Text('Datei auswählen und Inhalt prüfen'),
          onTap: _backupBusy ? null : () => _backup(export: false),
        ),
        if (_backupBusy) const Text('Datensicherung geöffnet …'),
      ])),
    ],
  );

  Future<void> _backup({required bool export}) async {
    if (_backupBusy) return;
    FocusScope.of(context).unfocus();
    setState(() => _backupBusy = true);
    final store = widget.store;
    var failure = export
        ? 'Backup konnte nicht geprüft werden. Fitter bitte nicht deinstallieren. '
          'Versuche es erneut im Ordner Dokumente.'
        : 'Datei konnte nicht gelesen werden. Wähle eine Fitter-JSON-Datei bis 32 MB.';
    try {
      if (export) {
        final raw = await store.createBackup();
        final backup = FitnessBackup.parse(raw);
        final stamp = backup.created.toIso8601String().split('.').first.replaceAll(':', '-');
        final name = 'Fitter-$stamp.json';
        final saved = await _documents.invokeMethod<bool>('save', {
          'name': name, 'bytes': utf8.encode(raw),
        });
        if (!mounted || saved != true) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('Backup gespeichert und geprüft'),
            content: Text('${backup.summary}\n\nBewahre die Datei außerhalb der App auf. '
              'Kopiere sie vor der Deinstallation am besten zusätzlich auf deinen PC.'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx),
              child: const Text('Fertig'))],
          ),
        );
      } else {
        final bytes = await _documents.invokeMethod<Uint8List>('open');
        if (!mounted || bytes == null) return;
        failure = 'Die Datei ist beschädigt oder kein unterstütztes Fitter-Backup. '
            'Es wurden keine Daten geändert.';
        final backup = FitnessBackup.parse(utf8.decode(bytes));
        final local = MaterialLocalizations.of(context);
        final date = local.formatFullDate(backup.created);
        final time = local.formatTimeOfDay(TimeOfDay.fromDateTime(backup.created),
            alwaysUse24HourFormat: true);
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('Backup wiederherstellen?'),
            content: Text('$date, $time\n\n${backup.summary}\n\n'
              'Alle aktuellen Einträge und Einstellungen werden durch '
              'dieses Backup ersetzt. Das lässt sich nicht rückgängig machen.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Abbrechen')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Daten ersetzen')),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        failure = 'Wiederherstellung fehlgeschlagen. Bitte versuche es erneut.';
        await store.restoreBackup(backup);
        if (!mounted) return;
        _timerExercise.text = store.intervalAutoLogExercise;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup wiederhergestellt.')));
      }
    } catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Datensicherung'),
          content: Text(error is StateError ? error.message : failure),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'))],
        ),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Widget _timerSettings() {
    final store = widget.store;
    final sports = store.availableSports;
    final selectedSport = sports.contains(store.intervalAutoLogSport)
        ? store.intervalAutoLogSport : null;
    final suggestions = selectedSport == null
        ? <String>[] : exerciseNamesForSport(store, selectedSport);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Intervall-Timer', style: TextStyle(
        fontWeight: FontWeight.w800, fontSize: 19)),
      const SizedBox(height: 12),
      WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Aktivität automatisch eintragen',
            style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Nur nach allen abgeschlossenen Runden. '
              'Vorzeitig beendete Timer werden nicht eingetragen.'),
          value: store.intervalAutoLogEnabled,
          onChanged: sports.isEmpty ? null : (enabled) {
            store.setIntervalAutoLog(enabled: enabled,
              sport: selectedSport ?? (sports.isNotEmpty ? sports.first : null));
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('timer-sport-${selectedSport ?? 'none'}'),
          initialValue: selectedSport,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Sportart'),
          hint: const Text('Sportart auswählen'),
          items: sports.map((sport) => DropdownMenuItem<String>(
            value: sport, child: Text(sport))).toList(),
          onChanged: sports.isEmpty ? null : (sport) {
            if (sport != null) store.setIntervalAutoLog(sport: sport);
          },
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _timerExercise,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: 'Übung', hintText: 'z. B. Intervalltraining'),
          onChanged: (name) => store.setIntervalAutoLog(exercise: name),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text('Vorhandene Übung auswählen:',
              style: TextStyle(fontSize: 12, color: muted)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final exercise in suggestions)
              ActionChip(label: Text(exercise), onPressed: () {
                _timerExercise.text = exercise;
                store.setIntervalAutoLog(exercise: exercise);
              }),
          ]),
        ],
        const SizedBox(height: 8),
        Text('Die Einheit wird mit den tatsächlichen Trainingsintervallen, '
            'Runden und Pausen gespeichert. Der 5-Sekunden-Startcountdown '
            'zählt nicht zur Trainingszeit.',
            style: TextStyle(fontSize: 12, color: muted, height: 1.4)),
        if (sports.isEmpty) ...[
          const SizedBox(height: 8),
          Text('Aktiviere zuerst eine Sportart in den Einstellungen.',
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ])),
    ]);
  }

  Future<void> _editQuickTime({int? index}) async {
    final store = widget.store;
    final oldValue = index == null ? null : store.durationQuickOptions[index];
    final controller = TextEditingController(
        text: oldValue == null ? '' : formatHms(oldValue));
    final entered = await showDialog<int>(
      context: context,
      builder: (dialogContext) => RouteControllers(
        controllers: [controller],
        child: AlertDialog(
          title: Text(index == null ? 'Schnellzeit hinzufügen' : 'Schnellzeit ändern'),
          content: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Zeit in Stunden, Minuten und Sekunden auswählen.'),
            const SizedBox(height: 16),
            hmsField(controller, quickOptions: store.durationQuickOptions),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Abbrechen')),
            FilledButton(onPressed: () {
              final seconds = parseHms(controller.text);
              if (seconds == null || seconds <= 0 || seconds > 35999999) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(
                  content: Text('Bitte eine Zeit größer als null wählen.')));
                return;
              }
              Navigator.pop(dialogContext, seconds);
            }, child: const Text('Speichern')),
          ],
        ),
      ),
    );
    if (entered == null || !mounted) return;
    final next = [...store.durationQuickOptions];
    if (next.contains(entered) && (index == null || next[index] != entered)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Diese Zeit ist bereits in der Schnellauswahl.')));
      return;
    }
    if (index == null) {
      if (next.length >= 12) return;
      next.add(entered);
    } else {
      next[index] = entered;
    }
    store.setDurationQuickOptions(next);
  }

  Widget _quickTimesSettings() {
    final store = widget.store;
    final times = store.durationQuickOptions;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Zeiteingabe', style: TextStyle(
        fontWeight: FontWeight.w800, fontSize: 19)),
      const SizedBox(height: 12),
      WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        children: [
        Row(children: [
          const Expanded(child: Text('Schnellauswahl', style: TextStyle(
            fontWeight: FontWeight.w700, fontSize: 15))),
          TextButton.icon(
            onPressed: times.length >= 12 ? null : () => _editQuickTime(),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Hinzufügen'),
          ),
        ]),
        const SizedBox(height: 5),
        Text('Diese Vorschläge erscheinen bei der Zeiteingabe für '
            'Aktivitäten, Übungen und den Intervalltimer. '
            'Bis zu 12 Zeiten möglich.',
          style: TextStyle(color: muted, fontSize: 12, height: 1.4)),
        const SizedBox(height: 10),
        if (times.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('Keine Schnellzeiten eingestellt.',
              style: TextStyle(color: muted)))
        else
          for (var i = 0; i < times.length; i++) ...[
            Row(children: [
              Expanded(child: Text(quickDurationLabel(times[i]),
                style: const TextStyle(fontWeight: FontWeight.w600))),
              IconButton(
                tooltip: 'Nach oben',
                onPressed: i == 0 ? null : () {
                  final changed = [...times];
                  final temp = changed[i - 1];
                  changed[i - 1] = changed[i];
                  changed[i] = temp;
                  store.setDurationQuickOptions(changed);
                }, icon: const Icon(Icons.arrow_upward_rounded, size: 19)),
              IconButton(
                tooltip: 'Nach unten',
                onPressed: i == times.length - 1 ? null : () {
                  final changed = [...times];
                  final temp = changed[i + 1];
                  changed[i + 1] = changed[i];
                  changed[i] = temp;
                  store.setDurationQuickOptions(changed);
                }, icon: const Icon(Icons.arrow_downward_rounded, size: 19)),
              IconButton(
                tooltip: 'Bearbeiten',
                onPressed: () => _editQuickTime(index: i),
                icon: const Icon(Icons.edit_outlined, size: 19)),
              IconButton(
                tooltip: 'Entfernen',
                onPressed: () {
                  final changed = [...times]..removeAt(i);
                  store.setDurationQuickOptions(changed);
                }, icon: const Icon(Icons.close_rounded, size: 19)),
            ]),
            if (i < times.length - 1) const Divider(height: 12),
          ],
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: TextButton(
          onPressed: () => store.setDurationQuickOptions(
              [...FitnessStore.defaultDurationQuickOptions]),
          child: const Text('Standardwerte wiederherstellen'),
        )),
      ])),
    ]);
  }

  Widget _healthConnectSettings() {
    final store = widget.store;
    final syncDate = store.healthLastSyncAt;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Health Connect', style: TextStyle(
        fontWeight: FontWeight.w800, fontSize: 19)),
      const SizedBox(height: 12),
      WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        children: [
        Text('Schritte & Radfahren', style: TextStyle(
          fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 7),
        Text('Tägliche Schritte werden im Fortschritt und bei Tracken '
            'angezeigt – nicht als Aktivitäten. Mehrere Radtouren '
            'am gleichen Tag werden zu einer Radfahren-Aktivität addiert. '
            'Es werden nur Daten gelesen, nichts an Health Connect gesendet. '
            'Android kann für Trainingsstrecken zusätzlich nach einer '
            'Standortfreigabe fragen; Fitter zeichnet keine GPS-Route auf.',
          style: TextStyle(color: muted, fontSize: 12, height: 1.4)),
        const SizedBox(height: 13),
        if (syncDate != null) Text('Zuletzt synchronisiert: '
            '${fullDate(syncDate)}',
          style: TextStyle(color: muted, fontSize: 12)),
        if (store.healthSyncMessage != null) ...[
          const SizedBox(height: 8),
          Text(store.healthSyncMessage!,
            style: TextStyle(color: muted, fontSize: 12)),
        ],
        if (store.healthSyncBusy) ...[
          const SizedBox(height: 9),
          const LinearProgressIndicator(minHeight: 2),
        ],
        const SizedBox(height: 14),
        if (!store.healthConnectEnabled)
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: store.healthSyncBusy ? null : () =>
                store.connectHealthConnect(),
            icon: const Icon(Icons.link_rounded),
            label: const Text('Mit Health Connect verbinden'),
          ))
        else ...[
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: store.healthSyncBusy ? null : () =>
                store.syncHealthConnect(force: true),
            icon: const Icon(Icons.sync_rounded),
            label: const Text('Jetzt synchronisieren'),
          )),
          Align(alignment: Alignment.centerLeft, child: TextButton(
            onPressed: store.healthSyncBusy ? null : store.disableHealthConnect,
            child: const Text('Synchronisierung deaktivieren'),
          )),
        ],
        Text('Es werden die letzten 30 Tage eingelesen. Für ältere '
            'Daten ist eine zusätzliche Health-Connect-Freigabe nötig. '
            'Bereits importierte Daten bleiben beim Deaktivieren erhalten.',
          style: TextStyle(color: muted, fontSize: 11, height: 1.4)),
      ])),
    ]);
  }

  Future<void> _addSport(BuildContext context) async {
    final store = widget.store;
    final controller = TextEditingController();
    final name = await showDialog<String>(context: context,
      builder: (dialogContext) => RouteControllers(
        controllers: [controller],
        child: AlertDialog(scrollable: true,
        title: const Text('Sportart hinzufügen'),
        content: TextField(
          controller: controller, autofocus: true, maxLength: 32,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'z. B. Yoga oder Wandern'),
          onSubmitted: (text) => Navigator.pop(dialogContext, text),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Hinzufügen')),
        ],
      )));
    if (name == null || !context.mounted) return;
    if (!store.addSport(name)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Bitte eine neue, noch nicht vorhandene Sportart eingeben.')));
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) {
      final store = widget.store;
      return PopScope(
      canPop: !_backupBusy,
      child: AbsorbPointer(absorbing: _backupBusy, child: Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 40), children: [
          if (widget.focusTimerSettings) ...[
            _timerSettings(),
            const SizedBox(height: 27),
          ],
          Text('Darstellung', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
          const SizedBox(height: 12),
          WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Design', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text('Passe Fitter an deine Umgebung an.',
              style: TextStyle(color: muted, fontSize: 13)),
            const SizedBox(height: 16),
            DropdownButtonFormField<AppAppearance>(
              key: ValueKey(store.appearance),
              initialValue: store.appearance,
              isExpanded: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.brightness_6_outlined),
              ),
              items: const [
                DropdownMenuItem(value: AppAppearance.light, child: Text('Hell')),
                DropdownMenuItem(value: AppAppearance.dark, child: Text('Dunkel')),
                DropdownMenuItem(value: AppAppearance.system, child: Text('System')),
              ],
              onChanged: (value) {
                if (value != null) store.setAppearance(value);
              },
            ),
          ])),
          const SizedBox(height: 27),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
            _backupSettings(),
            const SizedBox(height: 27),
          ],
          if (!widget.focusTimerSettings) ...[
            _timerSettings(),
            const SizedBox(height: 27),
          ],
          _quickTimesSettings(),
          const SizedBox(height: 27),
          _healthConnectSettings(),
          const SizedBox(height: 27),
          Row(children: [
            Expanded(child: Text('Sportarten',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19))),
            TextButton.icon(onPressed: () => _addSport(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Hinzufügen')),
          ]),
          const SizedBox(height: 12),
          WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Aktive Sportarten',
              style: TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (store.availableSports.isEmpty)
              Padding(padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text('Keine Sportart ausgewählt. Über „Hinzufügen“ kannst du eine aktivieren.',
                  style: TextStyle(color: muted, fontSize: 13)))
            else
              for (final sport in store.availableSports) ...[
                Row(children: [
                  Icon(sportIcon(sport), color: accent, size: 20),
                  const SizedBox(width: 12),
                  Expanded(child: Text(sport,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
                  IconButton(tooltip: '$sport entfernen',
                    onPressed: () {
                      store.removeSport(sport);
                      final messenger = ScaffoldMessenger.of(context);
                      // Ein SnackBarAction kann in Flutter bei aktivierter
                      // Bedienungshilfe den automatischen Timeout verhindern.
                      // Deshalb die konkrete Meldung nach 3 Sekunden schließen.
                      // Die Undo-Funktion bleibt währenddessen verfügbar.
                      messenger.clearSnackBars();
                      final notice = messenger.showSnackBar(SnackBar(
                        duration: const Duration(seconds: 3),
                        content: Text('$sport wurde aus der Auswahl entfernt.'),
                        action: SnackBarAction(label: 'Rückgängig',
                          onPressed: () => store.addSport(sport)),
                      ));
                      var noticeVisible = true;
                      notice.closed.then((_) { noticeVisible = false; });
                      Future<void>.delayed(const Duration(seconds: 3), () {
                        if (noticeVisible && messenger.mounted) notice.close();
                      });
                    },
                    icon: Icon(Icons.close_rounded, color: muted, size: 19)),
                ]),
                if (sport != store.availableSports.last) const Divider(height: 8),
              ],
          ])),
          const SizedBox(height: 12),
          Text('Entfernte Sportarten bleiben in bereits gespeicherten Aktivitäten erhalten.',
            style: TextStyle(fontSize: 12, color: muted, height: 1.4)),
          const SizedBox(height: 28),
          Center(child: Text('Fitter · Dein Sporttagebuch',
            style: TextStyle(color: muted, fontSize: 12))),
        ]),
      )),
    )));
    },
  );
}
