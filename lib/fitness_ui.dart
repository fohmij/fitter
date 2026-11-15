import 'package:flutter/material.dart';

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
String formatSeconds(int secs) => secs % 60 == 0 ? '${secs ~/ 60} Min.' : '$secs Sek.';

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
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(children: [
      Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -.4))),
      if (action != null) TextButton(onPressed: onAction,
        child: Text(action!, style: const TextStyle(fontWeight: FontWeight.w700))),
    ]),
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
    child: Icon(sportIcon(sport), color: accent, size: 22),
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
