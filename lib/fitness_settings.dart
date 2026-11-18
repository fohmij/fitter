import 'package:flutter/material.dart';
import 'fitness_data.dart';
import 'exercise_chart.dart';
import 'fitness_ui.dart';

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
      return Scaffold(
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
          if (!widget.focusTimerSettings) ...[
            _timerSettings(),
            const SizedBox(height: 27),
          ],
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
    );
    },
  );
}
