import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'fitness_time.dart';

// Fitter: reduziertes Blau statt Rot, mit vollständig angepasster Dark-Palette.
const accent = Color(0xFF2476E8);
bool _darkPalette = false;
void setAppPalette(bool dark) => _darkPalette = dark;
Color get ink => _darkPalette ? const Color(0xFFEFF4FB) : const Color(0xFF1D2836);
Color get muted => _darkPalette ? const Color(0xFFAAB6C7) : const Color(0xFF788698);
Color get surface => _darkPalette ? const Color(0xFF121A26) : const Color(0xFFF6F8FB);
Color get cardColor => _darkPalette ? const Color(0xFF1B2736) : Colors.white;
Color get border => _darkPalette ? const Color(0xFF304153) : const Color(0xFFE5EBF2);
Color get softBlue => _darkPalette ? const Color(0xFF203A5B) : const Color(0xFFEAF3FF);

ThemeData buildTheme(bool dark) {
  final bg = dark ? const Color(0xFF121A26) : const Color(0xFFF6F8FB);
  final card = dark ? const Color(0xFF1B2736) : Colors.white;
  final text = dark ? const Color(0xFFEFF4FB) : const Color(0xFF1D2836);
  final outline = dark ? const Color(0xFF304153) : const Color(0xFFE5EBF2);
  final blueSoft = dark ? const Color(0xFF203A5B) : const Color(0xFFEAF3FF);
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    primary: dark ? const Color(0xFF76ABFF) : accent,
    onPrimary: dark ? const Color(0xFF10243E) : Colors.white,
    surface: bg,
    onSurface: text,
    brightness: dark ? Brightness.dark : Brightness.light,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    fontFamily: 'Roboto',
    appBarTheme: AppBarTheme(
      backgroundColor: bg, foregroundColor: text, surfaceTintColor: Colors.transparent,
      centerTitle: false, elevation: 0,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card, indicatorColor: blueSoft,
    ),
    dialogTheme: DialogThemeData(backgroundColor: card),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: card, modalBackgroundColor: card),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: dark ? const Color(0xFF76ABFF) : accent)),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: accent, foregroundColor: Colors.white, elevation: 0,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    cardTheme: CardThemeData(
      color: card, elevation: 0, margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: outline)),
    ),
    dividerColor: outline,
  );
}

const monthNames = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni',
  'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];
const weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
const weekdayNames = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag',
  'Freitag', 'Samstag', 'Sonntag'];
String shortDate(DateTime date) => '${date.day}. ${monthNames[date.month - 1].substring(0, 3)}';
String fullDate(DateTime date) => '${date.day}. ${monthNames[date.month - 1]} ${date.year}';
String formatDecimal(double n) => n == n.roundToDouble()
    ? n.toStringAsFixed(0) : n.toStringAsFixed(1).replaceAll('.', ',');
String formatSeconds(int secs) => formatCompactTime(secs);

/// In Formularen bleibt das gespeicherte Format hh:mm:ss. Zum Bearbeiten
/// genügen zwei Zahlenfelder für Minuten und Sekunden (Stunden sind optional).
String quickDurationLabel(int totalSeconds) {
  if (totalSeconds % 3600 == 0) return '${totalSeconds ~/ 3600} Std.';
  if (totalSeconds < 60) return '$totalSeconds Sek.';
  if (totalSeconds % 60 == 0) return '${totalSeconds ~/ 60} Min.';
  if (totalSeconds < 3600) {
    return '${totalSeconds ~/ 60}:${(totalSeconds % 60).toString().padLeft(2, '0')} Min.';
  }
  return formatHms(totalSeconds);
}

Widget hmsField(TextEditingController controller, {
  String hint = '00:01:30',
  List<int> quickOptions = const [30, 60, 90, 300, 900],
}) =>
    Builder(builder: (fieldContext) => TextField(
      controller: controller,
      readOnly: true,
      showCursor: false,
      onTap: () => _openDurationPicker(fieldContext, controller, quickOptions),
      decoration: InputDecoration(
        hintText: hint,
        suffixIcon: const Icon(Icons.timer_outlined),
      ),
    ));

/// Öffnet einen einfachen Dauerauswahldialog statt einer Tastatur, in der
/// Doppelpunkte und führende Nullen eingegeben werden müssten.
///
/// Der Context stammt vom angetippten TextField; das Modal besitzt eigene
/// TextController und ändert den aufrufenden Wert erst bei "Übernehmen".
Future<void> _openDurationPicker(
    BuildContext context, TextEditingController output, List<int> quickOptions) async {
  final initial = parseHms(output.text) ?? 0;
  final hours = TextEditingController(text: (initial ~/ 3600).toString());
  final minutes = TextEditingController(text: ((initial % 3600) ~/ 60).toString());
  final seconds = TextEditingController(text: (initial % 60).toString());
  var showHours = initial >= 3600;
  String? error;

  Widget numericPart(String name, TextEditingController controller) => TextField(
    controller: controller,
    textAlign: TextAlign.center,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(5),
    ],
    decoration: InputDecoration(labelText: name, hintText: '0'),
  );

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => RouteControllers(
      controllers: [hours, minutes, seconds],
      child: StatefulBuilder(builder: (sheetContext, update) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: SingleChildScrollView(child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Dauer einstellen',
              style: Theme.of(sheetContext).textTheme.titleLarge),
            const SizedBox(height: 5),
            const Text('Minuten und Sekunden einfach als Zahlen eingeben.'),
            const SizedBox(height: 20),
            Row(children: [
              if (showHours) ...[
                Expanded(child: numericPart('Stunden', hours)),
                const SizedBox(width: 10),
              ],
              Expanded(child: numericPart('Minuten', minutes)),
              const SizedBox(width: 10),
              Expanded(child: numericPart('Sekunden', seconds)),
            ]),
            TextButton.icon(
              onPressed: () => update(() {
                showHours = !showHours;
                if (!showHours) {
                  final h = int.tryParse(hours.text) ?? 0;
                  minutes.text = ((int.tryParse(minutes.text) ?? 0) + h * 60).toString();
                  hours.text = '0';
                }
              }),
              icon: Icon(showHours ? Icons.remove_circle_outline : Icons.add_circle_outline),
              label: Text(showHours ? 'Stunden ausblenden' : 'Stunden hinzufügen'),
            ),
            const SizedBox(height: 8),
            if (quickOptions.isNotEmpty) ...[
              Text('Schnellauswahl', style: Theme.of(sheetContext).textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 5, children: [
                for (final total in quickOptions)
                  ActionChip(label: Text(quickDurationLabel(total)),
                    onPressed: () => update(() {
                      hours.text = (total ~/ 3600).toString();
                      minutes.text = ((total % 3600) ~/ 60).toString();
                      seconds.text = (total % 60).toString();
                      showHours = total >= 3600;
                      error = null;
                    })),
              ]),
            ],
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(error!, style: TextStyle(
                color: Theme.of(sheetContext).colorScheme.error)),
            ],
            const SizedBox(height: 20),
            Row(children: [
              OutlinedButton(
                onPressed: () {
                  output.clear();
                  Navigator.pop(sheetContext);
                },
                child: const Text('Leeren'),
              ),
              const SizedBox(width: 12),
              Expanded(child: FilledButton(
                onPressed: () {
                  final h = int.tryParse(hours.text.trim());
                  final m = int.tryParse(minutes.text.trim());
                  final s = int.tryParse(seconds.text.trim());
                  if (h == null || m == null || s == null || h < 0 || m < 0 ||
                      s < 0 || s > 59 || h > 9999 || h * 3600 + m * 60 + s > 35999999) {
                    update(() => error = 'Gültige Zahlen eingeben (Sekunden: 0–59).');
                    return;
                  }
                  output.text = formatHms(h * 3600 + m * 60 + s);
                  Navigator.pop(sheetContext);
                },
                child: const Text('Übernehmen'),
              )),
            ]),
          ]),
        )),
      )),
    ),
  );
}

IconData sportIcon(String sport) {
  switch (sport) {
    case 'Laufen': return Icons.directions_run_rounded;
    case 'Radfahren': return Icons.directions_bike_rounded;
    case 'Schwimmen': return Icons.pool_rounded;
    case 'Fitness':
    case 'Krafttraining': return Icons.fitness_center_rounded;
    case 'Yoga': return Icons.self_improvement_rounded;
    case 'Calisthenics': return Icons.fitness_center_rounded;
    case 'Wandern': return Icons.hiking_rounded;
    case 'Fußball': return Icons.sports_soccer_rounded;
    default: return Icons.sports_rounded;
  }
}

class SectionHeading extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionHeading({super.key, required this.title, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => Padding(
    // Gleicher Abstand zum Inhalt und dieselbe Überschriftenhöhe – auch ohne
    // Aktionsbutton (dessen Material-Mindesthöhe sonst die Zeile vergrößert).
    padding: const EdgeInsets.only(bottom: 12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(children: [
        Expanded(child: Text(title, style: const TextStyle(
          fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -.4))),
        if (action != null) TextButton(onPressed: onAction,
          child: Text(action!, style: const TextStyle(fontWeight: FontWeight.w700))),
      ]),
    ),
  );
}

class WhiteCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const WhiteCard({super.key, required this.child,
    this.padding = const EdgeInsets.all(18)});
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(color: cardColor,
      borderRadius: BorderRadius.circular(20), border: Border.all(color: border)),
    child: child,
  );
}

class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? action;
  final VoidCallback? onAction;
  const EmptyHint({super.key, required this.icon, required this.title,
    required this.subtitle, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => WhiteCard(child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 22),
    child: Column(children: [
      Container(width: 52, height: 52, decoration: BoxDecoration(color: surface, shape: BoxShape.circle),
        child: Icon(icon, color: muted, size: 26)),
      const SizedBox(height: 12),
      Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(subtitle, textAlign: TextAlign.center,
        style: TextStyle(color: muted, height: 1.45)),
      if (action != null) ...[
        const SizedBox(height: 12),
        TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ]),
  ));
}

class SportBubble extends StatelessWidget {
  final String sport;
  const SportBubble({super.key, required this.sport});
  @override
  Widget build(BuildContext context) => Container(
    width: 44, height: 44,
    decoration: BoxDecoration(color: softBlue, borderRadius: BorderRadius.circular(13)),
    child: Icon(sportIcon(sport), color: ink, size: 22),
  );
}

/// Owns form controllers for exactly as long as their dialog/sheet is mounted.
/// Disposing them immediately after Navigator.pop() can be too early because
/// the dismissal animation still uses the text fields.
class RouteControllers extends StatefulWidget {
  final List<TextEditingController> controllers;
  final Widget child;
  const RouteControllers({super.key, required this.controllers, required this.child});

  @override
  State<RouteControllers> createState() => _RouteControllersState();
}

class _RouteControllersState extends State<RouteControllers> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
