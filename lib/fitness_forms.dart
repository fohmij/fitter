import 'package:flutter/material.dart';
import 'fitness_data.dart';
import 'fitness_ui.dart';
import 'fitness_time.dart';

Widget modalFrame(BuildContext context, {required String title,
    required List<Widget> children, bool manualHandle = true}) {
  final keyboard = MediaQuery.viewInsetsOf(context).bottom;
  final availableHeight = MediaQuery.sizeOf(context).height - keyboard - 28;
  return AnimatedPadding(
    padding: EdgeInsets.only(bottom: keyboard),
    duration: const Duration(milliseconds: 160),
    curve: Curves.easeOut,
    child: SafeArea(top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: availableHeight.clamp(120.0,
          MediaQuery.sizeOf(context).height).toDouble()),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 26),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min, children: [
              if (manualHandle) ...[
                Center(child: Container(width: 34, height: 4,
                  decoration: BoxDecoration(color: border,
                    borderRadius: BorderRadius.circular(2)))),
                const SizedBox(height: 23),
              ],
              Text(title, style: const TextStyle(fontSize: 23,
                fontWeight: FontWeight.w800, letterSpacing: -.5)),
              const SizedBox(height: 22),
              ...children,
            ]),
        ),
      ),
    ),
  );
}

Widget formLabel(String text) => Padding(
  padding: EdgeInsets.only(bottom: 8),
  child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: ink)),
);

Widget dateButton(BuildContext context, DateTime date, VoidCallback onPressed) =>
  OutlinedButton.icon(
    onPressed: onPressed,
    icon: Icon(Icons.calendar_today_outlined, size: 18),
    label: Text(fullDate(date)),
    style: OutlinedButton.styleFrom(
      minimumSize: Size.fromHeight(50), alignment: Alignment.centerLeft,
      foregroundColor: ink, side: BorderSide(color: border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );

void formError(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

OverlayEntry? _activityInputToast;

void _dismissActivityInputToast() {
  final entry = _activityInputToast;
  _activityInputToast = null;
  if (entry == null) return;
  entry.remove();
  entry.dispose();
}

/// Fehlermeldung über dem Aktivitäts-Bottom-Sheet anzeigen, auch bei
/// geöffneter Tastatur. Ein SnackBar der Seite läge hinter dem Bottom Sheet.
void activityInputToast(BuildContext context, String message) {
  final overlay = Overlay.of(context, rootOverlay: true);
  _dismissActivityInputToast();

  late final OverlayEntry entry;
  entry = OverlayEntry(builder: (overlayContext) {
    final colors = Theme.of(overlayContext).colorScheme;
    return Positioned(
      left: 16,
      right: 16,
      bottom: MediaQuery.viewInsetsOf(overlayContext).bottom + 24,
      child: IgnorePointer(child: Material(
        elevation: 8,
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            Icon(Icons.error_outline_rounded, color: colors.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(child: Text(message, style: TextStyle(
              color: colors.onErrorContainer, fontWeight: FontWeight.w600))),
          ]),
        ),
      )),
    );
  });
  _activityInputToast = entry;
  overlay.insert(entry);
  Future<void>.delayed(const Duration(seconds: 4), () {
    if (!identical(_activityInputToast, entry)) return;
    _activityInputToast = null;
    entry.remove();
    entry.dispose();
  });
}

/// Erlaubt genau einen positiven Wert pro Satz, z. B. "3, 4, 5".
/// Leerzeichen, Semikolon und Komma sind Trennzeichen.
List<int>? _parseIndividualReps(String text, [int? expectedCount]) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final groups = trimmed.split(RegExp(r'[,;\n]'));
  if (groups.any((group) => group.trim().isEmpty)) return null;
  final parts = groups.expand((group) => group.trim().split(RegExp(r'\s+')))
      .where((value) => value.isNotEmpty).toList();
  if (parts.isEmpty || parts.length > 1000 ||
      (expectedCount != null && parts.length != expectedCount)) return null;
  final values = parts.map(int.tryParse).toList();
  if (values.any((value) => value == null || value <= 0 || value > 10000)) {
    return null;
  }
  return values.cast<int>();
}

/// Für einzelne Zeitintervalle sind mm:ss und hh:mm:ss zulässig.
List<int>? _parseIndividualTimes(String text, [int? expectedCount]) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final parts = trimmed.split(RegExp(r'[,;\n]'))
      .map((value) => value.trim()).toList();
  if (parts.isEmpty || parts.length > 1000 ||
      parts.any((value) => value.isEmpty) ||
      (expectedCount != null && parts.length != expectedCount)) return null;
  final values = parts.map((value) {
    final normalized = RegExp(r'^\d{1,2}:[0-5]\d$').hasMatch(value)
        ? '00:${value.padLeft(5, '0')}' : value;
    return parseHms(normalized);
  }).toList();
  if (values.any((value) => value == null || value < 1 || value > 86400)) {
    return null;
  }
  return values.cast<int>();
}

/// Drei Arten: Dauer, Sätze mit Wiederholungen / Zeit oder Wegstrecke in km.
/// Bei Sätzen kann eine Pause zwischen den Sätzen angegeben werden.
Future<DateTime?> showSportForm(BuildContext context, FitnessStore store,
    {DateTime? initialDate, SportEntry? existing, WorkoutTemplate? fromWorkout}) async {
  final firstExercise = fromWorkout?.exercises.isNotEmpty == true
      ? fromWorkout!.exercises.first : null;
  final durationField = TextEditingController(text: existing?.kind == ActivityKind.duration
      ? formatHms(existing!.estimatedSeconds)
      : fromWorkout?.kind == ActivityKind.duration && firstExercise?.secondsPerSet != null
          ? formatHms(firstExercise!.secondsPerSet!) : '');
  final kilometers = TextEditingController(text: existing?.distanceKm != null
      ? formatDistanceKm(existing!.distanceKm!)
      : firstExercise?.distanceKm != null
          ? formatDistanceKm(firstExercise!.distanceKm!) : '');
  final exercise = TextEditingController(text: existing?.exercise ?? firstExercise?.name ?? '');
  final sets = TextEditingController(text: '${existing?.sets ?? firstExercise?.sets ?? 3}');
  final reps = TextEditingController(text: '${existing?.repetitions ?? firstExercise?.reps ?? 5}');
  final individualReps = TextEditingController(text:
      (existing?.repetitionsBySet ?? firstExercise?.repetitionsBySet)?.join(', ') ?? '');
  final individualTimes = TextEditingController(text:
      (existing?.durationBySetSeconds ?? firstExercise?.durationBySetSeconds)
          ?.map(formatHms).join(', ') ?? '');
  final interval = TextEditingController(text: formatHms(
      existing?.secondsPerSet ?? firstExercise?.secondsPerSet ?? 120));
  final rest = TextEditingController(text: (existing?.restSeconds ?? firstExercise?.restSeconds) == null
      ? '' : formatHms((existing?.restSeconds ?? firstExercise?.restSeconds)!));
  final note = TextEditingController(text: existing?.note ?? '');
  final templateName = TextEditingController();
  final choices = [...store.availableSports];
  // Bereits bestehende Einträge bleiben bearbeitbar, selbst wenn ihre
  // Sportart inzwischen aus der Auswahl entfernt wurde. Neue Einträge
  // zeigen dagegen ausschließlich aktivierte Sportarten an.
  final historicSport = existing?.sport;
  if (historicSport != null && !choices.contains(historicSport)) {
    choices.add(historicSport);
  }
  if (choices.isEmpty) {
    for (final controller in [durationField, kilometers, exercise, sets, reps,
        individualReps, individualTimes, interval, rest, note, templateName]) {
      controller.dispose();
    }
    formError(context, 'Bitte füge zuerst in den Einstellungen eine Sportart hinzu.');
    return null;
  }
  var sport = historicSport ??
      (choices.contains(fromWorkout?.sport) ? fromWorkout!.sport
        : (choices.contains('Fitness') ? 'Fitness' : choices.first));
  var date = existing?.date ?? initialDate ?? DateTime.now();
  var kind = existing?.kind ?? fromWorkout?.kind ?? ActivityKind.duration;
  var saveAsTemplate = false;
  var selectedTemplate = fromWorkout;
  var setUnit = existing?.setUnit ??
      (firstExercise?.secondsPerSet == null && firstExercise?.durationBySetSeconds == null
          ? SetUnit.repetitions : SetUnit.seconds);
  var differentSets = existing?.repetitionsBySet != null ||
      existing?.durationBySetSeconds != null ||
      firstExercise?.repetitionsBySet != null ||
      firstExercise?.durationBySetSeconds != null;

  final savedDate = await showModalBottomSheet<DateTime>(
    context: context, isScrollControlled: true, useSafeArea: true,
    backgroundColor: cardColor, showDragHandle: true,
    enableDrag: true, isDismissible: true,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (sheetContext) => RouteControllers(
      controllers: [durationField, kilometers, exercise, sets, reps,
          individualReps, individualTimes, interval, rest, note, templateName],
      child: StatefulBuilder(builder: (sheetContext, setSheetState) =>
      GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusScope.of(sheetContext).unfocus(),
        child: modalFrame(sheetContext, manualHandle: false,
        title: existing == null ? 'Aktivität eintragen' : 'Eintrag bearbeiten', children: [
        if (store.workouts.isNotEmpty) ...[
          formLabel('Gespeicherte Vorlage verwenden'),
          DropdownButtonFormField<String>(
            key: ValueKey('template-${selectedTemplate?.id ?? 'none'}'),
            value: store.workouts.any((w) => w.id == selectedTemplate?.id)
                ? selectedTemplate?.id : null,
            isExpanded: true,
            hint: const Text('Vorlage auswählen'),
            decoration: const InputDecoration(prefixIcon: Icon(Icons.bookmarks_outlined)),
            items: store.workouts.map((w) => DropdownMenuItem(
              value: w.id, child: Text(w.name, overflow: TextOverflow.ellipsis))).toList(),
            onChanged: (id) {
              if (id == null) return;
              final template = store.workouts.firstWhere((w) => w.id == id);
              if (template.exercises.isEmpty) return;
              final entry = template.exercises.first;
              setSheetState(() {
                selectedTemplate = template;
                if (choices.contains(template.sport)) sport = template.sport;
                kind = template.kind;
                exercise.text = entry.name;
                sets.text = entry.sets.toString();
                reps.text = entry.reps.toString();
                individualReps.text = entry.repetitionsBySet?.join(', ') ?? '';
                individualTimes.text = entry.durationBySetSeconds
                    ?.map(formatHms).join(', ') ?? '';
                differentSets = entry.repetitionsBySet != null ||
                    entry.durationBySetSeconds != null;
                kilometers.text = entry.distanceKm == null
                    ? '' : formatDistanceKm(entry.distanceKm!);
                setUnit = entry.secondsPerSet == null && entry.durationBySetSeconds == null
                    ? SetUnit.repetitions : SetUnit.seconds;
                if (entry.secondsPerSet != null) {
                  interval.text = formatHms(entry.secondsPerSet!);
                  if (template.kind == ActivityKind.duration) {
                    durationField.text = formatHms(entry.secondsPerSet!);
                  }
                }
                rest.text = entry.restSeconds == null ? '' : formatHms(entry.restSeconds!);
              });
            },
          ),
          const SizedBox(height: 18),
        ],
        formLabel('Sportart'),
        DropdownButtonFormField<String>(
          key: ValueKey('activity-sport-$sport'),
          value: sport, isExpanded: true,
          decoration: InputDecoration(prefixIcon: Icon(sportIcon(sport))),
          items: choices.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
          onChanged: (v) { if (v != null) setSheetState(() => sport = v); },
        ),
        if (selectedTemplate != null) ...[
          SizedBox(height: 10),
          Text('Vorlage: ${selectedTemplate!.name}',
            style: TextStyle(color: muted, fontSize: 13)),
        ],
        SizedBox(height: 18),
        formLabel('Datum'),
        dateButton(sheetContext, date, () async {
          final next = await showDatePicker(
            context: sheetContext, initialDate: date,
            firstDate: DateTime(2000), lastDate: DateTime(2100),
          );
          if (next != null) setSheetState(() => date = next);
        }),
        SizedBox(height: 20),
        formLabel('Art der Aktivität'),
        Wrap(spacing: 8, runSpacing: 4, children: [
          ChoiceChip(label: const Text('Dauer'), selected: kind == ActivityKind.duration,
            onSelected: (_) => setSheetState(() => kind = ActivityKind.duration)),
          ChoiceChip(label: const Text('Sätze / Intervalle'), selected: kind == ActivityKind.sets,
            onSelected: (_) => setSheetState(() => kind = ActivityKind.sets)),
          ChoiceChip(label: const Text('Strecke'), selected: kind == ActivityKind.kilometers,
            onSelected: (_) => setSheetState(() => kind = ActivityKind.kilometers)),
        ]),
        SizedBox(height: 18),
        if (kind == ActivityKind.duration) ...[
          formLabel('Dauer * (hh:mm:ss)'),
          hmsField(durationField, hint: '00:45:00', quickOptions: store.durationQuickOptions),
        ] else if (kind == ActivityKind.kilometers) ...[
          formLabel('Strecke in Kilometern *'),
          TextField(
            onTapOutside: (_) => FocusScope.of(sheetContext).unfocus(),
            controller: kilometers,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: 'z. B. 5,25', suffixText: 'km'),
          ),
        ] else ...[
          formLabel('Aktivität / Übung'),
          TextField(
            onTapOutside: (_) => FocusScope.of(sheetContext).unfocus(),
            controller: exercise,
            decoration: InputDecoration(hintText: 'z. B. Klimmzüge oder Intervalllauf')),
          SizedBox(height: 15),
          formLabel('Art der Sätze'),
          Wrap(spacing: 8, runSpacing: 4, children: [
            ChoiceChip(label: const Text('Wiederholungen'),
              selected: setUnit == SetUnit.repetitions,
              onSelected: (_) => setSheetState(() => setUnit = SetUnit.repetitions)),
            ChoiceChip(label: const Text('Zeit pro Satz'),
              selected: setUnit == SetUnit.seconds,
              onSelected: (_) => setSheetState(() => setUnit = SetUnit.seconds)),
          ]),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Unterschiedliche Werte pro Satz'),
            subtitle: Text(setUnit == SetUnit.repetitions
                ? 'Zum Beispiel 3, 4, 5 Wiederholungen'
                : 'Zum Beispiel 01:00, 01:30, 02:00'),
            value: differentSets,
            onChanged: (enabled) => setSheetState(() {
              differentSets = enabled;
              if (enabled) {
                final count = int.tryParse(sets.text.trim()) ?? 0;
                if (count > 0 && count <= 1000) {
                  if (setUnit == SetUnit.repetitions &&
                      individualReps.text.trim().isEmpty) {
                    individualReps.text = List.filled(count, reps.text.trim()).join(', ');
                  } else if (setUnit == SetUnit.seconds &&
                      individualTimes.text.trim().isEmpty) {
                    individualTimes.text = List.filled(count,
                        interval.text.trim()).join(', ');
                  }
                }
              } else {
                final values = setUnit == SetUnit.repetitions
                    ? _parseIndividualReps(individualReps.text)
                    : _parseIndividualTimes(individualTimes.text);
                if (values != null) sets.text = values.length.toString();
              }
            }),
          ),
          const SizedBox(height: 12),
          if (differentSets) ...[
            formLabel(setUnit == SetUnit.repetitions
                ? 'Wiederholungen für jeden Satz *'
                : 'Zeit für jeden Satz * (mm:ss oder hh:mm:ss)'),
            TextField(
              onTapOutside: (_) => FocusScope.of(sheetContext).unfocus(),
              controller: setUnit == SetUnit.repetitions
                  ? individualReps : individualTimes,
              keyboardType: TextInputType.text,
              maxLines: 2,
              onChanged: (_) => setSheetState(() {}),
              decoration: InputDecoration(
                hintText: setUnit == SetUnit.repetitions
                    ? '3, 4, 5' : '01:00, 01:30, 02:00',
                helperText: 'Ein Wert pro Satz, durch Komma getrennt',
              ),
            ),
            const SizedBox(height: 6),
            Text('Anzahl der Sätze: ${(
                setUnit == SetUnit.repetitions
                    ? _parseIndividualReps(individualReps.text)
                    : _parseIndividualTimes(individualTimes.text))?.length ?? '–'}',
              style: TextStyle(color: muted, fontSize: 12)),
          ] else ...[
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                formLabel('Sätze *'),
                TextField(onTapOutside: (_) => FocusScope.of(sheetContext).unfocus(),
                  controller: sets, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(hintText: '3')),
              ])),
              const SizedBox(width: 12),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                formLabel(setUnit == SetUnit.repetitions
                    ? 'Wdh. je Satz *' : 'Zeit je Satz * (hh:mm:ss)'),
                if (setUnit == SetUnit.repetitions)
                  TextField(onTapOutside: (_) => FocusScope.of(sheetContext).unfocus(),
                    controller: reps, keyboardType: TextInputType.number,
                    decoration: const InputDecoration(hintText: '5'))
                else hmsField(interval, hint: '00:02:00', quickOptions: store.durationQuickOptions),
              ])),
            ]),
          ],
          const SizedBox(height: 16),
          formLabel('Pause zwischen Sätzen (hh:mm:ss, optional)'),
          hmsField(rest, hint: '00:01:30', quickOptions: store.durationQuickOptions),
          SizedBox(height: 9),
          Text(setUnit == SetUnit.repetitions
              ? 'Beispiel: 3 × 5 Klimmzüge · 00:01:30 Pause'
              : 'Beispiel: 6 × 00:02:00 laufen · 00:01:00 Pause',
            style: TextStyle(color: muted, fontSize: 12)),
        ],
        SizedBox(height: 18),
        formLabel('Notiz (optional)'),
        TextField(onTapOutside: (_) => FocusScope.of(sheetContext).unfocus(),
          controller: note, maxLines: 2,
          decoration: InputDecoration(hintText: 'Wie lief dein Training?')),
        SizedBox(height: 16),
        if (existing == null) ...[
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Als Vorlage speichern'),
            subtitle: const Text('Auf Workouts und direkt beim Eintragen wiederverwenden'),
            value: saveAsTemplate,
            onChanged: (value) => setSheetState(() => saveAsTemplate = value ?? false),
          ),
          if (saveAsTemplate) ...[
            const SizedBox(height: 8),
            formLabel('Name der Vorlage'),
            TextField(
              controller: templateName,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
              onTapOutside: (_) => FocusScope.of(sheetContext).unfocus(),
              decoration: const InputDecoration(
                hintText: 'z. B. Intervallläufe kurz',
                helperText: 'Leer lassen für einen automatisch erzeugten Namen',
              ),
            ),
          ],
        ],
        const SizedBox(height: 16),
        ElevatedButton(onPressed: () {
          var duration = 0;
          int? durationSeconds;
          double? distanceKm;
          int? setCount;
          int? repetitions;
          int? secondsPerSet;
          List<int>? repetitionsBySet;
          List<int>? durationBySetSeconds;
          int? restSeconds;
          if (kind == ActivityKind.duration) {
            durationSeconds = parseHms(durationField.text);
            if (durationSeconds == null || durationSeconds < 1 || durationSeconds > 86400) {
              activityInputToast(sheetContext,
                  'Dauer: Bitte hh:mm:ss eingeben, z. B. 00:45:00 (maximal 24 Stunden).');
              return;
            }
            duration = (durationSeconds / 60).ceil();
          } else if (kind == ActivityKind.kilometers) {
            distanceKm = double.tryParse(kilometers.text.trim().replaceAll(',', '.'));
            if (distanceKm == null || !distanceKm.isFinite ||
                distanceKm <= 0 || distanceKm > 100000) {
              activityInputToast(sheetContext,
                  'Strecke: Bitte eine positive Kilometerzahl eingeben, z. B. 5,25.');
              return;
            }
          } else {
            if (exercise.text.trim().isEmpty) {
              activityInputToast(sheetContext,
                  'Übung: Bitte einen Namen eingeben, z. B. Klimmzüge.');
              return;
            }
            if (!differentSets) {
              setCount = int.tryParse(sets.text.trim());
              if (setCount == null || setCount < 1 || setCount > 1000) {
                activityInputToast(sheetContext,
                    'Sätze: Bitte eine ganze Zahl zwischen 1 und 1000 eingeben.');
                return;
              }
            }
            if (setUnit == SetUnit.repetitions) {
              if (differentSets) {
                repetitionsBySet = _parseIndividualReps(individualReps.text);
                if (repetitionsBySet == null) {
                  activityInputToast(sheetContext,
                      'Wiederholungen je Satz: Positive ganze Zahlen mit Komma trennen, z. B. 3, 4, 5 (maximal 1000 Sätze).');
                  return;
                }
                setCount = repetitionsBySet.length;
                repetitions = repetitionsBySet.first;
              } else {
                repetitions = int.tryParse(reps.text.trim());
                if (repetitions == null || repetitions < 1 || repetitions > 10000) {
                  activityInputToast(sheetContext,
                      'Wiederholungen je Satz: Bitte eine ganze Zahl von 1 bis 10000 eingeben.');
                  return;
                }
              }
            } else {
              if (differentSets) {
                durationBySetSeconds = _parseIndividualTimes(individualTimes.text);
                if (durationBySetSeconds == null) {
                  activityInputToast(sheetContext,
                      'Zeit je Satz: Zeiten mit Komma trennen, z. B. 01:00, 01:30, 02:00 (jeweils höchstens 24 Stunden).');
                  return;
                }
                setCount = durationBySetSeconds.length;
                secondsPerSet = durationBySetSeconds.first;
              } else {
                secondsPerSet = parseHms(interval.text);
                if (secondsPerSet == null || secondsPerSet < 1 || secondsPerSet > 86400) {
                  activityInputToast(sheetContext,
                      'Zeit je Satz: Bitte hh:mm:ss eingeben, z. B. 00:02:00.');
                  return;
                }
              }
            }
            if (rest.text.trim().isNotEmpty) {
              restSeconds = parseHms(rest.text);
              if (restSeconds == null || restSeconds < 0 || restSeconds > 3600) {
                activityInputToast(sheetContext,
                    'Pause zwischen Sätzen: Bitte hh:mm:ss eingeben (maximal 01:00:00).');
                return;
              }
            }
            if (setUnit == SetUnit.seconds) {
              final totalSeconds = durationBySetSeconds == null
                  ? setCount! * secondsPerSet!
                  : durationBySetSeconds.fold<int>(0, (sum, value) => sum + value);
              duration = ((totalSeconds + (setCount! - 1) * (restSeconds ?? 0)) / 60).ceil();
            }
          }
          store.saveActivity(SportEntry(
            id: existing?.id ?? newId(), sport: sport, date: date,
            minutes: duration, durationSeconds: durationSeconds,
            distanceKm: distanceKm, note: note.text.trim(),
            workoutName: selectedTemplate?.name ?? existing?.workoutName,
            kind: kind, exercise: kind == ActivityKind.sets ? exercise.text.trim() : null,
            sets: setCount, repetitions: repetitions,
            secondsPerSet: secondsPerSet,
            repetitionsBySet: repetitionsBySet,
            durationBySetSeconds: durationBySetSeconds,
            restSeconds: restSeconds,
          ));
          if (saveAsTemplate && existing == null) {
            final generatedName = switch (kind) {
              ActivityKind.sets => exercise.text.trim(),
              ActivityKind.kilometers => '$sport · ${formatDistanceKm(distanceKm!)} km',
              ActivityKind.duration => '$sport · ${formatHms(durationSeconds!)}',
            };
            store.saveWorkout(WorkoutTemplate(
              id: newId(),
              name: templateName.text.trim().isEmpty
                  ? generatedName : templateName.text.trim(),
              sport: sport,
              exercises: [WorkoutExercise(
                name: kind == ActivityKind.sets ? exercise.text.trim() : sport,
                sets: kind == ActivityKind.sets ? setCount! : 1,
                reps: kind == ActivityKind.sets ? (repetitions ?? 0) : 0,
                secondsPerSet: kind == ActivityKind.sets ? secondsPerSet : durationSeconds,
                repetitionsBySet: repetitionsBySet,
                durationBySetSeconds: durationBySetSeconds,
                restSeconds: restSeconds, distanceKm: distanceKm,
              )],
              kind: kind,
            ));
          }
          Navigator.of(sheetContext).pop(dayOnly(date));
        }, child: Text('Aktivität speichern')),
      ])))),
  );
  _dismissActivityInputToast();
  return savedDate;
}

Future<bool> showWeightForm(BuildContext context, FitnessStore store,
    {WeightEntry? existing, DateTime? initialDate}) async {
  final value = TextEditingController(
    text: existing == null ? '' : formatDecimal(existing.kg));
  final note = TextEditingController(text: existing?.note ?? '');
  var date = existing?.date ?? initialDate ?? DateTime.now();
  WeightTimeOfDay? timeOfDay =
      existing == null ? WeightTimeOfDay.morning : existing.timeOfDay;
  final saved = await showModalBottomSheet<bool>(
    context: context, isScrollControlled: true, useSafeArea: true,
    backgroundColor: cardColor,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (sheetContext) => RouteControllers(
      controllers: [value, note],
      child: StatefulBuilder(builder: (sheetContext, setSheetState) =>
      modalFrame(sheetContext, title: existing == null ? 'Gewicht erfassen' : 'Gewicht bearbeiten', children: [
        formLabel('Gewicht in Kilogramm'),
        TextField(controller: value, autofocus: true,
          keyboardType: TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(hintText: 'z. B. 75,4', suffixText: 'kg')),
        SizedBox(height: 18),
        formLabel('Datum'),
        dateButton(sheetContext, date, () async {
          final next = await showDatePicker(context: sheetContext,
            initialDate: date, firstDate: DateTime(2000),
            lastDate: DateTime.now().add(Duration(days: 365)));
          if (next != null) setSheetState(() => date = next);
        }),
        SizedBox(height: 18),
        formLabel('Tageszeit (optional)'),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final option in WeightTimeOfDay.values)
            ChoiceChip(
              label: Text(option.label),
              selected: timeOfDay == option,
              onSelected: (selected) => setSheetState(() {
                timeOfDay = selected ? option : null;
              }),
            ),
        ]),
        SizedBox(height: 18),
        formLabel('Notiz (optional)'),
        TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: 'z. B. nach dem Frühstück'),
        ),
        SizedBox(height: 25),
        ElevatedButton(onPressed: () {
          final kg = double.tryParse(value.text.trim().replaceAll(',', '.'));
          if (kg == null || !kg.isFinite || kg <= 0 || kg > 600) {
            formError(sheetContext, 'Bitte ein gültiges Gewicht eingeben.');
            return;
          }
          store.saveWeight(WeightEntry(
            id: existing?.id ?? newId(), date: date, kg: kg,
            timeOfDay: timeOfDay, note: note.text.trim(),
          ));
          Navigator.of(sheetContext).pop(true);
        }, child: Text('Gewicht speichern')),
      ]))),
  );
  return saved == true;
}

Future<void> showRecordForm(BuildContext context, FitnessStore store,
    {PersonalRecord? existing}) async {
  final categories = ['Wiederholungen', 'Distanz', 'Zeit', 'Sonstiges'];
  final title = TextEditingController(text: existing?.title ?? '');
  final value = TextEditingController(text: existing == null ? ''
      : existing.category == 'Zeit'
          ? formatHms(storedRecordSeconds(existing.value, existing.unit))
          : formatDecimal(existing.value));
  final unit = TextEditingController(text: existing?.unit ?? 'Wdh.');
  var category = existing?.category ?? categories.first;
  // Optionale Sportart für individuelle Rekord-Symbole, auch bei manuellen
  // Einträgen. Ein ehemals benutzter, inzwischen deaktivierter Sport bleibt
  // beim Bearbeiten auswählbar.
  final sports = [...store.availableSports];
  var selectedSport = existing?.sport ?? '';
  if (selectedSport.isNotEmpty && !sports.contains(selectedSport)) {
    sports.add(selectedSport);
  }
  var date = existing?.date ?? DateTime.now();
  await showModalBottomSheet<void>(
    context: context, isScrollControlled: true, useSafeArea: true,
    backgroundColor: cardColor,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (sheetContext) => RouteControllers(
      controllers: [title, value, unit],
      child: StatefulBuilder(builder: (sheetContext, setSheetState) =>
      modalFrame(sheetContext, title: existing == null ? 'Rekord festhalten' : 'Rekord bearbeiten', children: [
        formLabel('Name'),
        TextField(controller: title, decoration: InputDecoration(hintText: 'z. B. Pull-ups, 5 km Laufen')),
        SizedBox(height: 16),
        formLabel('Kategorie'),
        DropdownButtonFormField<String>(value: category,
          items: categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
          onChanged: (next) {
            if (next == null) return;
            setSheetState(() { category = next; });
            if (next == 'Zeit') {
              value.text = existing?.category == 'Zeit'
                  ? formatHms(storedRecordSeconds(existing!.value, existing.unit))
                  : '00:00:00';
              unit.text = 's';
            } else {
              value.clear();
              unit.text = switch (next) {
                'Wiederholungen' => 'Wdh.',
                'Distanz' => 'km',
                _ => '',
              };
            }
          },
        ),
        SizedBox(height: 16),
        formLabel('Sportart (für das Rekord-Symbol)'),
        DropdownButtonFormField<String>(
          value: selectedSport,
          isExpanded: true,
          items: [
            const DropdownMenuItem(value: '', child: Text('Ohne Sportart')),
            for (final sport in sports)
              DropdownMenuItem(value: sport, child: Text(sport)),
          ],
          onChanged: (next) => setSheetState(() => selectedSport = next ?? ''),
        ),
        SizedBox(height: 16),
        Row(children: [
          Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: [formLabel(category == 'Zeit' ? 'Zeit (hh:mm:ss)' : 'Wert'),
              if (category == 'Zeit') hmsField(value, hint: '00:05:00', quickOptions: store.durationQuickOptions)
              else TextField(controller: value,
                keyboardType: TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(hintText: 'z. B. 15'))])),
          SizedBox(width: 12),
          if (category != 'Zeit') Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [formLabel('Einheit'), TextField(controller: unit,
              decoration: const InputDecoration(hintText: 'km'))])),
        ]),
        SizedBox(height: 18),
        formLabel('Datum'),
        dateButton(sheetContext, date, () async {
          final next = await showDatePicker(context: sheetContext,
            initialDate: date, firstDate: DateTime(2000),
            lastDate: DateTime.now().add(Duration(days: 365)));
          if (next != null) setSheetState(() => date = next);
        }),
        SizedBox(height: 25),
        ElevatedButton(onPressed: () {
          final double? number = category == 'Zeit'
              ? parseHms(value.text)?.toDouble()
              : double.tryParse(value.text.trim().replaceAll(',', '.'));
          if (title.text.trim().isEmpty || number == null || !number.isFinite || number <= 0 ||
              (category != 'Zeit' && unit.text.trim().isEmpty)) {
            formError(sheetContext, 'Bitte Name, positiven Wert und Einheit eingeben.');
            return;
          }
          store.saveRecord(PersonalRecord(
            id: existing?.id ?? newId(), title: title.text.trim(), category: category,
            value: number, unit: category == 'Zeit' ? 's' : unit.text.trim(),
            date: date, sport: selectedSport.isEmpty ? null : selectedSport,
          ));
          Navigator.of(sheetContext).pop();
        }, child: Text('Rekord speichern')),
      ]))),
  );
}

Future<WorkoutExercise?> showExerciseForm(BuildContext context, FitnessStore store, {WorkoutExercise? existing}) async {
  final name = TextEditingController(text: existing?.name ?? '');
  final sets = TextEditingController(text: (existing?.sets ?? 3).toString());
  final reps = TextEditingController(text: (existing?.reps ?? 10).toString());
  final individualReps = TextEditingController(
      text: existing?.repetitionsBySet?.join(', ') ?? '');
  final individualTimes = TextEditingController(
      text: existing?.durationBySetSeconds?.map(formatHms).join(', ') ?? '');
  final timeField = TextEditingController(text: formatHms(existing?.secondsPerSet ?? 120));
  final rest = TextEditingController(text: existing?.restSeconds == null
      ? '' : formatHms(existing!.restSeconds!));
  var timed = existing?.secondsPerSet != null || existing?.durationBySetSeconds != null;
  var differentSets = existing?.repetitionsBySet != null ||
      existing?.durationBySetSeconds != null;
  final result = await showDialog<WorkoutExercise>(context: context, builder: (dialogContext) =>
    RouteControllers(controllers: [name, sets, reps, individualReps,
        individualTimes, timeField, rest], child: StatefulBuilder(builder: (dialogContext, refresh) => AlertDialog(
      title: Text(existing == null ? 'Übung hinzufügen' : 'Übung bearbeiten'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
        formLabel('Übung'),
        TextField(controller: name, autofocus: true,
          decoration: InputDecoration(hintText: 'z. B. Klimmzüge')),
        if (!differentSets) ...[
          const SizedBox(height: 12),
          formLabel('Sätze'),
          TextField(controller: sets, keyboardType: TextInputType.number),
        ],
        const SizedBox(height: 12),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero, title: Text('Zeit statt Wiederholungen'),
          value: timed, onChanged: (v) => refresh(() => timed = v)),
        if (!differentSets) ...[
          formLabel(timed ? 'Zeit pro Satz (hh:mm:ss)' : 'Wiederholungen pro Satz'),
          if (timed) hmsField(timeField, hint: '00:02:00', quickOptions: store.durationQuickOptions)
          else TextField(controller: reps, keyboardType: TextInputType.number,
            decoration: const InputDecoration(hintText: '10')),
        ],
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Unterschiedliche Werte pro Satz'),
          value: differentSets,
          onChanged: (value) => refresh(() {
            differentSets = value;
            final count = int.tryParse(sets.text.trim()) ?? 0;
            if (value && count > 0 && count <= 1000) {
              if (timed && individualTimes.text.trim().isEmpty) {
                individualTimes.text = List.filled(count, timeField.text).join(', ');
              } else if (!timed && individualReps.text.trim().isEmpty) {
                individualReps.text = List.filled(count, reps.text).join(', ');
              }
            } else if (!value) {
              final values = timed
                  ? _parseIndividualTimes(individualTimes.text)
                  : _parseIndividualReps(individualReps.text);
              if (values != null) sets.text = values.length.toString();
            }
          }),
        ),
        if (differentSets) ...[
          formLabel(timed ? 'Zeit je Satz (mit Komma getrennt)'
              : 'Wiederholungen je Satz (mit Komma getrennt)'),
          TextField(
            controller: timed ? individualTimes : individualReps,
            maxLines: 2,
            onChanged: (_) => refresh(() {}),
            decoration: InputDecoration(hintText: timed
                ? '01:00, 01:30, 02:00' : '3, 4, 5'),
          ),
          const SizedBox(height: 6),
          Text('Anzahl der Sätze: ${(
              timed ? _parseIndividualTimes(individualTimes.text)
                    : _parseIndividualReps(individualReps.text))?.length ?? '–'}',
            style: TextStyle(color: muted, fontSize: 12)),
        ],
        SizedBox(height: 12),
        formLabel('Pause zwischen Sätzen (hh:mm:ss, optional)'),
        hmsField(rest, hint: '00:01:30', quickOptions: store.durationQuickOptions),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text('Abbrechen')),
        FilledButton(onPressed: () {
          if (name.text.trim().isEmpty) {
            formError(dialogContext, 'Übung: Bitte einen Namen eingeben.');
            return;
          }
          final variedReps = differentSets && !timed
              ? _parseIndividualReps(individualReps.text) : null;
          final variedTimes = differentSets && timed
              ? _parseIndividualTimes(individualTimes.text) : null;
          final s = differentSets
              ? (timed ? variedTimes?.length : variedReps?.length)
              : int.tryParse(sets.text.trim());
          if (s == null || s < 1 || s > 1000) {
            formError(dialogContext, differentSets
                ? 'Satzwerte: Bitte gültige, kommaseparierte Werte angeben (maximal 1000 Sätze).'
                : 'Sätze: Bitte eine ganze Zahl zwischen 1 und 1000 eingeben.');
            return;
          }
          final r = int.tryParse(reps.text.trim());
          final perSet = parseHms(timeField.text);
          if (!timed && !differentSets && (r == null || r < 1 || r > 10000)) {
            formError(dialogContext, 'Wiederholungen: Bitte eine positive ganze Zahl eingeben.');
            return;
          }
          if (timed && !differentSets &&
              (perSet == null || perSet <= 0 || perSet > 86400)) {
            formError(dialogContext, 'Zeit pro Satz: Bitte hh:mm:ss eingeben.');
            return;
          }
          final pause = rest.text.trim().isEmpty ? null : parseHms(rest.text);
          if (rest.text.trim().isNotEmpty &&
              (pause == null || pause < 0 || pause > 3600)) {
            formError(dialogContext, 'Pause: Bitte hh:mm:ss eingeben (maximal 01:00:00).');
            return;
          }
          Navigator.pop(dialogContext, WorkoutExercise(name: name.text.trim(), sets: s,
            reps: timed ? 0 : (variedReps?.first ?? r!),
            secondsPerSet: timed ? (variedTimes?.first ?? perSet) : null,
            repetitionsBySet: variedReps, durationBySetSeconds: variedTimes,
            restSeconds: pause));
        }, child: Text('Übernehmen')),
      ],
    ))));
  return result;
}

/// Zeigt aufeinanderfolgende gleich lange Sätze kompakt an, behält aber
/// deren Reihenfolge bei: 2:00, 2:00, 2:20 -> 2x2:00/2:20.
/// Die gespeicherten Einzelzeiten werden dabei nicht verändert.
String compactSetDurations(List<int> secondsBySet) {
  final parts = <String>[];
  var index = 0;
  while (index < secondsBySet.length) {
    final seconds = secondsBySet[index];
    var next = index + 1;
    while (next < secondsBySet.length && secondsBySet[next] == seconds) {
      next++;
    }
    final formatted = formatSeconds(seconds);
    final shortTime = seconds < 3600 && formatted.startsWith('0')
        ? formatted.substring(1) : formatted;
    final count = next - index;
    parts.add(count == 1 ? shortTime : '${count}x$shortTime');
    index = next;
  }
  return parts.join('/');
}

String exerciseDescription(WorkoutExercise e) {
  final values = e.repetitionsBySet?.join('/') ??
      (e.durationBySetSeconds == null
          ? null : compactSetDurations(e.durationBySetSeconds!));
  final description = values != null
      ? '${e.sets} Sätze · $values${e.secondsPerSet == null ? ' Wdh.' : ''}'
      : '${e.sets} × ${e.secondsPerSet == null ? '${e.reps} Wdh.' : formatSeconds(e.secondsPerSet!)}';
  return '$description${e.restSeconds == null ? '' : ' · ${formatSeconds(e.restSeconds!)} Pause'}';
}

class WorkoutEditorPage extends StatefulWidget {
  final FitnessStore store;
  final WorkoutTemplate? existing;
  WorkoutEditorPage({super.key, required this.store, this.existing});
  @override
  State<WorkoutEditorPage> createState() => _WorkoutEditorPageState();
}

class _WorkoutEditorPageState extends State<WorkoutEditorPage> {
  late final TextEditingController _name;
  late String _sport;
  late List<WorkoutExercise> _exercises;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    final sports = widget.store.availableSports;
    _sport = widget.existing?.sport ??
      (sports.contains('Fitness') ? 'Fitness' : (sports.isEmpty ? '' : sports.first));
    _exercises = [...?widget.existing?.exercises];
  }
  @override
  void dispose() { _name.dispose(); super.dispose(); }

  Future<void> _addExercise({int? index}) async {
    final result = await showExerciseForm(context, widget.store,
      existing: index == null ? null : _exercises[index]);
    if (!mounted || result == null) return;
    setState(() {
      if (index == null) { _exercises.add(result); }
      else { _exercises[index] = result; }
    });
  }

  void _save() {
    if (_name.text.trim().isEmpty) {
      formError(context, 'Gib deinem Workout einen Namen.');
      return;
    }
    if (_exercises.isEmpty) {
      formError(context, 'Füge mindestens eine Übung hinzu.');
      return;
    }
    widget.store.saveWorkout(WorkoutTemplate(
      id: widget.existing?.id ?? newId(), name: _name.text.trim(),
      sport: _sport, exercises: [..._exercises],
      kind: widget.existing?.kind ?? ActivityKind.sets,
    ));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.existing == null ? 'Workout erstellen' : 'Workout bearbeiten'),
      actions: [TextButton(onPressed: _save, child: Text('Speichern'))]),
    body: ListView(padding: EdgeInsets.fromLTRB(20, 15, 20, 35), children: [
      WhiteCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        formLabel('Sportart'),
        DropdownButtonFormField<String>(value: _sport, isExpanded: true,
          items: [...widget.store.availableSports,
            if (!widget.store.availableSports.contains(_sport)) _sport].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
          onChanged: (value) { if (value != null) setState(() => _sport = value); }),
        SizedBox(height: 18),
        formLabel('Workout-Name'),
        TextField(controller: _name,
          decoration: InputDecoration(hintText: 'z. B. Oberkörper A')),
      ])),
      SizedBox(height: 25),
      SectionHeading(title: 'Übungen (${_exercises.length})', action: 'Hinzufügen',
        onAction: () => _addExercise()),
      if (_exercises.isEmpty) EmptyHint(
        icon: Icons.format_list_bulleted_rounded,
        title: 'Noch keine Übungen', subtitle: 'Füge Übungen mit Sätzen und Wiederholungen hinzu.'),
      for (var i = 0; i < _exercises.length; i++) ...[
        WhiteCard(child: Row(children: [
          Container(width: 36, height: 36, alignment: Alignment.center,
            decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(10)),
            child: Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w800))),
          SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_exercises[i].name, style: TextStyle(fontWeight: FontWeight.w700)),
            Text(exerciseDescription(_exercises[i]),
              style: TextStyle(color: muted, fontSize: 13)),
          ])),
          IconButton(onPressed: () => _addExercise(index: i), icon: Icon(Icons.edit_outlined, size: 20)),
          IconButton(onPressed: () => setState(() => _exercises.removeAt(i)),
            icon: Icon(Icons.close, color: muted, size: 20)),
        ])),
        SizedBox(height: 10),
      ],
      SizedBox(height: 20),
      ElevatedButton(onPressed: _save, child: Text('Workout speichern')),
    ]),
  );
}
