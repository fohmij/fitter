# AGENTS.md – Verbindlicher Entwicklungs- und Release-Workflow

Dieses Repository (`fohmij/fitter`) wird komplett mobil über GitHub entwickelt und ausgeliefert. Für **alle** zukünftigen Feature-, Änderungs- und Bugfix-Chats gilt verbindlich folgender 4-Schritte-Ablauf:

## 1. Feature-Abstimmung (max. 1 Rückfrage)
- Anforderungen kurz verstehen und bei Unklarheiten **maximal eine gebündelte Rückfrage** stellen.
- Sobald alles klar ist (oder die Rückfrage beantwortet wurde), ohne weitere Verzögerung direkt mit der Umsetzung starten.

## 2. Implementierung & Prüfung
- Änderungen sauber und minimal-invasiv umsetzen.
- Vor jedem Commit/Push `flutter analyze` und `flutter test` ausführen und alle gefundenen Fehler und Warnungen beheben.
- Falls das Flutter SDK in der aktuellen Umgebung nicht vorinstalliert ist, das passende Flutter SDK (`3.41.6`, siehe `.github/workflows/release.yml` und `.metadata`) berücksichtigen bzw. die Prüfung im CI/Build sicherstellen.

## 3. Versionierung & README
- Vor jedem Release die Version in `pubspec.yaml` (`version: X.Y.Z+N`) erhöhen:
  - **Patch (`+0.0.1`)** für Bugfixes und kleinere Anpassungen (z. B. `1.0.0+1` → `1.0.1+2`)
  - **Minor (`+0.1.0`)** für neue Features (z. B. `1.0.1+2` → `1.1.0+3`)
  - **Build-Nummer (`+N`)** immer um mindestens `1` erhöhen (erforderlich für saubere Android-Updates)
- `README.md` aktuell halten, falls sich Funktionen, Bedienung oder Download-Hinweise ändern.

## 4. Push, Release-Tag & Download-Link
- Alle Änderungen sauber auf `main` committen und pushen:
  ```bash
  git push origin main
  ```
- Passenden Release-Tag `vX.Y.Z` (entsprechend `pubspec.yaml`) erstellen und pushen:
  ```bash
  git tag vX.Y.Z
  git push origin vX.Y.Z
  ```
- Den automatisch gestarteten GitHub-Actions-Build mit `gh run watch` überwachen, bis er komplett grün durchläuft (bei Build-Fehlern sofort analysieren, beheben und neu releasen).
- Sicherstellen, dass im GitHub Release die enthaltenen Änderungen klar und verständlich auf Deutsch als Release-Notes stehen (z. B. direkt nach dem Build mit `gh release edit vX.Y.Z --notes "..."` eintragen/aktualisieren).
- Das erstellte GitHub Release prüfen:
  ```bash
  gh release view vX.Y.Z --json url,body,assets
  ```
- Am Ende der Antwort immer direkt beide Links mitschicken:
  - **Direkter APK-Download-Link** (`fitter-vX.Y.Z.apk` aus `assets[].url`)
  - **Link zur GitHub-Release-Seite** (`url`)

## Wichtige Projekt-Hinweise
- **Android-Signing:** Läuft automatisch in `.github/workflows/release.yml` über die Repository-Secrets (`KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`). Niemals `key.properties`, `*.jks` oder `*.keystore` committen.
- **Flutter-Version:** `3.41.6` (passend zu Gradle `8.14`, AGP `8.11.1`, Kotlin `2.2.20`).
- **APK-Dateiname:** `fitter-vX.Y.Z.apk`.
