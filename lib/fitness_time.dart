/// Ein einheitliches Zeitformat für eingegebene Trainingszeiten: hh:mm:ss.
/// Stunden dürfen bei Summen auch mehr als zwei Stellen haben.
String formatHms(int totalSeconds) {
  final value = totalSeconds < 0 ? 0 : totalSeconds;
  final hours = (value ~/ 3600).toString().padLeft(2, '0');
  final minutes = ((value % 3600) ~/ 60).toString().padLeft(2, '0');
  final seconds = (value % 60).toString().padLeft(2, '0');
  return '$hours:$minutes:$seconds';
}

/// Kompakte Anzeige: unter einer Stunde mm:ss, ansonsten hh:mm:ss.
/// Die Eingabe und Speicherung bleiben unabhängig davon sekundengenau.
String formatCompactTime(int totalSeconds) {
  final seconds = totalSeconds < 0 ? 0 : totalSeconds;
  if (seconds >= 3600) return formatHms(seconds);
  final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$remainder';
}

/// Akzeptiert ausschließlich hh:mm:ss, z.B. 00:01:30 oder 02:05:00.
/// null bedeutet ungültige Eingabe (nicht etwa eine Zeit von 0 Sekunden).
int? parseHms(String input) {
  final match = RegExp(r'^(\d{2,}):([0-5]\d):([0-5]\d)$')
      .firstMatch(input.trim());
  if (match == null) return null;
  final hours = int.tryParse(match.group(1)!);
  if (hours == null || hours > 9999) return null;
  return hours * 3600 + int.parse(match.group(2)!) * 60 +
      int.parse(match.group(3)!);
}

/// Frühere Zeitrekorde speichern freie Einheiten (standardmäßig "min").
/// Neue Zeitrekorde werden immer in Sekunden mit unit="s" gespeichert.
int storedRecordSeconds(double value, String unit) {
  final normalized = unit.trim().toLowerCase();
  final factor = switch (normalized) {
    'h' || 'std' || 'std.' || 'stunden' => 3600,
    'min' || 'min.' || 'minute' || 'minuten' => 60,
    'ms' => 0, // gesonderte Millisekunden-Umrechnung unten
    _ => 1,
  };
  return normalized == 'ms' ? (value / 1000).round() : (value * factor).round();
}
