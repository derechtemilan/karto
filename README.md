# Karto

Offene, native Lernkarten-App für Mac und iPhone – voll kompatibel mit Anki-Dateien (`.apkg` und `.colpkg`). SwiftUI-Oberfläche auf unserem eigenen, schnellen Open-Source-Lernkern [KartoCore](https://github.com/derechtemilan/KartoCore) (Rust, MIT).

[Website](https://hellokarto.app) | [Download](https://hellokarto.app/download) | [Vergleich mit Anki](https://hellokarto.app/karto-vs-anki) | [KI-Agent](https://hellokarto.app/ki-agent) | [Open Source und Benchmarks](https://hellokarto.app/open-source) | [Release auf GitHub](https://github.com/derechtemilan/karto/releases/latest)

English: [Website](https://hellokarto.app/en) | [Download](https://hellokarto.app/en/download) | [Karto vs Anki](https://hellokarto.app/en/karto-vs-anki) | [AI agent](https://hellokarto.app/en/ai-agent) | [Open source](https://hellokarto.app/en/open-source)

![Heute mit Agent](docs/heute.png)

![Vorschlag des Agenten](docs/agent.png)

## KartoCore

Karto läuft auf [KartoCore](https://github.com/derechtemilan/KartoCore) – unserem eigenen, von Grund auf in Rust geschriebenen Lernkern unter der MIT-Lizenz:

- **Schnell, auch bei 50.000 Karten:** Auf dem Mac prüft KartoCore die Datenbank in 379 ms, exportiert Pakete mit Lernstand in 252 ms, importiert 10.000 CSV-Zeilen in 65 ms und berechnet die komplette Analyse in 23 ms. Auf dem iPhone lädt er Stapel rund 9× schneller und bewertet rund 6× schneller; die Statistik braucht 85 statt 188 MB Speicher.
- **Direkter Sync ohne Server:** Sammlungen werden direkt Datei gegen Datei über dein eigenes iCloud oder Google Drive zusammengeführt.
- **Volle Dateikompatibilität:** FSRS, `.apkg`, `.colpkg`, Notiztypen, Lücken, Formeln und Bild abdecken funktionieren direkt ohne Umwandlung. Alle Details und Messreihen stehen in `docs/messungen/` und auf [hellokarto.app/open-source](https://hellokarto.app/open-source).

## Aufbau

Links stehen die Stapel wie ein Chatverlauf, ein Klick zeigt die Übersicht des Stapels. In der Mitte liegt der Inhalt, rechts kommt mit ⌘J der Agent dazu. Er kennt die offene Karte, den Stapel oder die Einstellungen und schlägt Passendes vor.

## Funktionen

- Lernen mit FSRS, Widerrufen, Markierungen, Ton, Sprachausgabe und getippten Antworten
- Stapel, Tags, Suchsyntax, Sammelaktionen
- Editor mit Lücken, Formeln und Medien, dazu Bild abdecken
- Import von `.apkg`, `.colpkg` und CSV, Export als `.apkg`, `.colpkg` und Text
- Statistik, Stapeloptionen, Notiztypen, zusätzliche Lernrunden, Datenbankprüfung und -reparatur
- Agent über lokal installierte Programme mit eigenem Login: Claude, Gemini über Antigravity, Grok Build und Codex. Antworten laufen live mit, Text, PDF und Bilder lassen sich anhängen. Änderungen an der offenen Karte gelten sofort und lassen sich zurücknehmen, alles andere wartet auf die Freigabe. Siehe [KI-Agent](https://hellokarto.app/ki-agent).
- Bestehende Anki-Sammlungen übernehmen, mit Lernstand, Statistik und Einstellungen. [Vergleich mit Anki](https://hellokarto.app/karto-vs-anki)
- Prüfungstermin je Stapel: verteilt neue Karten auf die Tage und plant eine Schlussrunde
- Lernzeit mit Pause. Angefangene Zeit bleibt beim Verlassen stehen
- Mehrere Stapel markieren (⇧ oder ⌘) und zusammen verschieben, archivieren, löschen oder einem Profil zuweisen
- Ablage je Stapel für PDF, PowerPoint, Word, Text und Bilder. Der Agent liest passende Seiten mit und nennt die Quelle. Die Dateien bleiben auf dem Mac und gehen nicht in den Sync.
- Heller und dunkler Modus
- Deutsch und Englisch, nach der Systemsprache

Konto: Anmeldung mit E-Mail und Passwort oder mit Google über Supabase, freiwillig. Löschen lässt es sich in den Einstellungen, Karten und Lernstand bleiben dabei auf dem Gerät.

Sync: In den Einstellungen unter „Sync“ an- und ausschaltbar, anfangs aus. Speicherort ist das eigene iCloud oder Google Drive, Karto betreibt keinen Server. Abgeglichen werden Karten, Stapel, Optionen, Lernstand und alle Antworten, also auch die Statistik, auf Wunsch auch Bilder und Audio. Der Ablauf steht in `App/Store/SyncRun.swift`, das Zusammenführen erledigt KartoCore direkt auf Mac und iPhone. Für Google Drive nutzt Karto einen eigenen OAuth-Client (`GoogleDrive.clientID`) mit Zugriff nur auf den versteckten App-Ordner.

## iPhone

`Mobile/` ist die iPhone-App zum Lernen: Stapel, Lernansicht mit Liquid Glass, Statistik, Suche, Anmeldung und die wichtigsten Einstellungen. Lernsitzung, Kartenanzeige, Konto und KartoCore teilt sie sich mit dem Mac. Sie braucht iOS 26.

Karten kommen als `.apkg` oder `.colpkg` aufs iPhone, per AirDrop oder über Dateien. Mit Sync zeigen Mac und iPhone dasselbe, auch Archiv und Prüfungstermine.

Archivierte Stapel zählen nirgends mit. Archivieren: Titel einer Karte gedrückt halten, in der Liste nach links wischen oder im Menü des Stapels. Zum Archiv führt der Knopf ganz unten auf der Startseite.

Prüfungstermin und Lernzeit stehen auf der Seite eines Stapels, die Lernzeit auch im Menü beim Lernen. Die Lernzeit gilt nur auf diesem iPhone.

Sind viele Bilder und Töne neu, gleicht Karto erst die Karten ab und lädt die Dateien danach, zuerst für Karten, die heute dran sind, das Archiv zuletzt (`SyncRun.fetchMedia`). Auf dem iPhone läuft das über `Mobile/BackgroundLoad.swift` auch im Hintergrund weiter. Nach einem Abbruch fehlen nur die Dateien, die noch nicht da waren.

`Widget/` enthält drei Widgets für den Home-Bildschirm: übrige Karten, Analyse und beides zusammen. Die App hinterlegt ihre Zahlen im gemeinsamen Ordner `group.app.karto`, samt den Zahlen der nächsten Tage.

Vor dem Bauen `./scripts/kartocore.sh` ausführen, das baut KartoCore für Mac, iOS und Simulator aus dem Nachbarordner. `./scripts/lizenzen.py` schreibt danach die Lizenztexte für die iOS-Einstellungen neu. Im Schema `KartoMobile` bauen. Für ein echtes iPhone `Mobile/Team.xcconfig` mit `DEVELOPMENT_TEAM = …` anlegen.

## Bauen

Benötigt macOS 15, Xcode und `brew install xcodegen rustup`.

```bash
./scripts/kartocore.sh   # baut KartoCore aus dem Nachbarordner
./scripts/build.sh       # baut die Mac-App und legt sie in den Programme-Ordner
```

Icons: `scripts/import-icons.py` übernimmt MingCute-Symbole.

Tests: `xcodebuild test -project Karto.xcodeproj -scheme Karto` (mit `TEST_RUNNER_KARTO_KERN=karto` gegen KartoCore), für das iPhone `-scheme KartoMobile` mit einem Simulator als Ziel.

Veröffentlichen: `./scripts/publish.sh 1.1 "- Neue Ablage"` setzt die Version, baut und notarisiert die DMG und stellt sie als Release auf GitHub. Karto sucht dort bei jedem Start und danach jede Stunde und über „Nach Updates suchen“ im Profilmenü. Gefundene Updates lädt es von selbst und zeigt über dem Profil ein Banner, ein Klick startet neu. Eingesetzt wird nur, was mit demselben Developer-ID-Zertifikat signiert ist. Die Seite zum Laden ist [hellokarto.app/download](https://hellokarto.app/download).

Texte: Der deutsche Text ist der Schlüssel, die Übersetzung steht in `App/Resources/Localizable.xcstrings`. Neue Texte brauchen dort einen englischen Eintrag, im Code stehen sie in `L("…")`, wenn sie als String weitergereicht werden.

`KARTO_HOME=/pfad` startet mit einer separaten Sammlung. Mit dem Argument `-syncEnabled NO` bleibt der Sync dabei aus.

## Lizenz

Beide Apps (Mac und iPhone) sind Open Source unter der **AGPL-3.0-or-later**. Unser eigener Lernkern [KartoCore](https://github.com/derechtemilan/KartoCore) liegt in einem eigenen Repository unter der **MIT-Lizenz**.

Wesentliche freie Komponenten Dritter: [fsrs-rs](https://github.com/open-spaced-repetition/fsrs-rs) (BSD-3-Clause), [SQLite](https://www.sqlite.org/copyright.html) (Public Domain), [rusqlite](https://github.com/rusqlite/rusqlite) (MIT), [MathJax](https://www.mathjax.org) (Apache-2.0), Icons von [MingCute](https://github.com/Richard9394/MingCute) (Apache-2.0) und die Schrift [Lora](https://github.com/cyrealtype/Lora-Cyrillic) (OFL-1.1).

Karto enthält keinen Code von Anki und steht in keiner Verbindung zu Anki. Weil alle eigenen Bestandteile bei uns liegen, dürfen wir die iPhone-App zusätzlich über den App Store anbieten; wer Code beisteuert, muss dem zustimmen.
