# Rhythm – Flutter Fitness-MVP

Ein lokales Sporttagebuch mit minimalistischem Design in Rot, Weiß und Grau.

## Download (Android)

Die jeweils aktuellste signierte Android-APK steht über GitHub Releases zum Download bereit:

- **Neueste Version herunterladen:** https://github.com/fohmij/fitter/releases/latest

Lade dort die Datei `fitter-v*.apk` auf dein Android-Gerät herunter und installiere sie direkt.

## In ein bestehendes Flutter-Defaultprojekt einbauen

1. Die sechs Dart-Dateien aus dem Ordner `lib/` in den `lib/`-Ordner deines Flutter-Projekts kopieren (dabei `main.dart` ersetzen).
2. In deiner vorhandenen `pubspec.yaml` unter `dependencies:` ergänzen:

```yaml
dependencies:
  flutter:
    sdk: flutter
  flutter_localizations:
    sdk: flutter
  shared_preferences: ^2.5.3
```

Achtung: `dependencies:` und `flutter:` dürfen jeweils nur einmal in der bestehenden pubspec.yaml stehen. Bestehende Abhängigkeiten behalten.

3. Im Projektverzeichnis ausführen:

```bash
flutter pub get
flutter run
```

## Funktionen

- **Fortschritt** mit Wochenziel, aktiver/längster Streak, interaktiver Schritte-Karte (einstellbarer Start-Wochentag, Durchschnitt, Zeitraumziel und Resttage-Ø inkl./exkl. heute), Challenge-Timern, Gewichtseinträgen inkl. Verlaufsdiagramm, Leistungsentwicklung und persönlichen Rekorden.
- **Tracken** mit Wochen- und Monatsansicht sowie ausklappbarem Schnellaktions-Stapel (**Sport**, **Gewicht**, **Timer**, **KI**) direkt über den „Aktivität“-Button – inklusive lokalem Offline-KI-Assistenten über Google ML Kit GenAI (Gemini Nano) mit regelbasiertem Zugriff auf alle lokalen Trainings-, Schritt-, Gewichts-, Rekord-, Vorlagen- und Challenge-Daten sowie Aktivitäts- und Gewichtseinträgen per Freitext.
- **Workouts** erstellen und bearbeiten: „Neues Workout“ direkt oben, darunter alle Vorlagen nach Sportart in kompakten Karten gruppiert mit direktem `+`-Button zum Protokollieren.
- **Einstellungen** kompakt ausklappbar – inklusive wählbarer Startseite nach dem Appstart, Design-Auswahl, Backup/Wiederherstellung, Intervall-Timer, Schnellzeiten, Health Connect und Sportarten.
- Speicherung erfolgt **lokal auf dem Gerät** über `shared_preferences` (JSON).

## Grenzen dieses MVP

- Kein Cloud-Sync, Login, Export, Push-Benachrichtigungen oder Widget auf dem Homescreen.
- Die Gewichtsdiagramme zeigen nur gespeicherte Werte im gewählten Zeitraum, keine erfundenen Daten.
- Streaks beruhen auf Kalendertagen mit mindestens einer protokollierten Sporteinheit. Wenn heute noch nichts erfasst wurde, wird die Streak von gestern noch angezeigt.
- Rekorde werden manuell erfasst. Es gibt keine automatische Bestwert-Erkennung aus Trainings-Übungssätzen.
- Für produktiven Einsatz mit umfangreicher Historie, verlässlichen Backups und Datensynchronisierung wäre eine Datenbank wie Drift/SQLite und optional ein Sync-Backend sinnvoll. `shared_preferences` ist für einfache lokale Daten gedacht, nicht für kritische Datenhaltung.

## Dateien

- `lib/main.dart` – Einstieg und App-Konfiguration
- `lib/fitness_data.dart` – Modelle, Speicherung, Kennzahlen
- `lib/fitness_ui.dart` – Farben, Theme, gemeinsame UI-Komponenten
- `lib/fitness_forms.dart` – Eingabedialoge und Workout-Editor
- `lib/fitness_screens.dart` – vier Screens und Navigation
- `lib/weight_chart.dart` – CustomPainter-Gewichtskurve

**Hinweis:** Der Code wurde hier erstellt, aber nicht mit `flutter analyze` oder auf einem Emulator ausgeführt, da kein Flutter SDK in der Ausführungsumgebung installiert ist.
