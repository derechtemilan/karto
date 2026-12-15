# Karto

Native Lernkarten-App für den Mac, kompatibel mit Anki. SwiftUI-Oberfläche auf Ankis Rust-Kern (`rslib`).

![Heute mit Agent](docs/heute.png)

![Vorschlag des Agenten](docs/agent.png)

## Aufbau

Links stehen die Stapel wie ein Chatverlauf, ein Klick zeigt die Übersicht des Stapels. In der Mitte liegt der Inhalt, rechts kommt mit ⌘J der Agent dazu. Er kennt die offene Karte, den Stapel oder die Einstellungen und schlägt Passendes vor.

## Funktionen

- Lernen mit FSRS, Widerrufen, Markierungen, Ton, Sprachausgabe und getippten Antworten
- Stapel, Tags, Ankis Suchsyntax, Sammelaktionen
- Editor mit Lücken, Formeln und Medien, dazu Bild abdecken
- Import von `.apkg`, `.colpkg` und CSV, Export als `.apkg`, `.colpkg` und Text
- Statistik, Stapeloptionen, Notiztypen, zusätzliche Lernrunden
- Agent über lokal installierte Programme mit eigenem Login: Claude, Gemini über Antigravity, Grok Build und Codex. Antworten laufen live mit, Text, PDF und Bilder lassen sich anhängen. Änderungen an der offenen Karte gelten sofort und lassen sich zurücknehmen, alles andere wartet auf die Freigabe.
- Ganzes Anki übernehmen, mit Lernstand, Statistik und Einstellungen
- Alle Stapeloptionen von Anki
- Prüfungstermin je Stapel: verteilt neue Karten auf die Tage und plant eine Schlussrunde
- Lernzeit mit Pause. Angefangene Zeit bleibt beim Verlassen stehen
- Mehrere Stapel markieren (⇧ oder ⌘) und zusammen verschieben, archivieren, löschen oder einem Profil zuweisen
- Ablage je Stapel für PDF, PowerPoint, Word, Text und Bilder. Der Agent liest passende Seiten mit und nennt die Quelle. Die Dateien bleiben auf dem Mac und gehen nicht in den Sync.
- Heller und dunkler Modus

Konto: Anmeldung mit E-Mail und Passwort über Supabase, freiwillig.

Sync: In den Einstellungen unter „Sync“ an- und ausschaltbar, anfangs aus. Speicherort ist das eigene iCloud oder Google Drive, Karto betreibt keinen Server. Abgeglichen werden Karten, Stapel, Optionen, Lernstand und alle Antworten, also auch die Statistik, auf Wunsch auch Bilder und Audio. Zum Zusammenführen startet Karto kurz Ankis eigenen Sync-Server auf dem Gerät (`App/Store/SyncRun.swift`). Für Google Drive nutzt Karto einen eigenen OAuth-Client (`GoogleDrive.clientID`) mit Zugriff nur auf den versteckten App-Ordner.

## Bauen

Benötigt macOS 15, Xcode und `brew install xcodegen rustup protobuf swift-protobuf`.

```bash
./scripts/bootstrap.sh   # baut Ankis Kern, einmalig und nach Kern-Updates
./scripts/build.sh       # baut die App und legt sie in den Programme-Ordner
```

Icons: `scripts/import-icons.py` übernimmt MingCute-Symbole.

Tests: `xcodebuild test -project Karto.xcodeproj -scheme Karto` und `swift test` in `Packages/AnkiCore`.

Veröffentlichen: `./scripts/publish.sh 1.1 "- Neue Ablage"` setzt die Version, baut und notarisiert die DMG und stellt sie als Release auf GitHub. Karto sucht dort einmal am Tag und über „Nach Updates suchen“ im Profilmenü. Eingesetzt wird nur, was mit demselben Developer-ID-Zertifikat signiert ist.

`KARTO_HOME=/pfad` startet mit einer separaten Sammlung.

## Lizenz

AGPL-3.0-or-later. Enthält Code von [Anki](https://github.com/ankitects/anki) (AGPL-3.0), [MathJax](https://www.mathjax.org) (Apache-2.0) und Icons von [MingCute](https://github.com/Richard9394/MingCute) (Apache-2.0). Karto steht in keiner Verbindung zu Anki.
