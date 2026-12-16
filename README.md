# Karto

Native Lernkarten-App für den Mac, kompatibel mit Anki. SwiftUI-Oberfläche auf Ankis Rust-Kern (`rslib`).

[Website](https://hellokarto.app) | [Neueste Version laden](https://github.com/derechtemilan/karto/releases/latest)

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
- Deutsch und Englisch, nach der Systemsprache

Konto: Anmeldung mit E-Mail und Passwort oder mit Google über Supabase, freiwillig. Löschen lässt es sich in den Einstellungen, Karten und Lernstand bleiben dabei auf dem Gerät.

Sync: In den Einstellungen unter „Sync“ an- und ausschaltbar, anfangs aus. Speicherort ist das eigene iCloud oder Google Drive, Karto betreibt keinen Server. Abgeglichen werden Karten, Stapel, Optionen, Lernstand und alle Antworten, also auch die Statistik, auf Wunsch auch Bilder und Audio. Der Ablauf steht in `App/Store/SyncRun.swift`. Zum Zusammenführen startet der Mac kurz Ankis eigenen Sync-Server auf dem Gerät, auf dem iPhone erledigt das KartoCore. Für Google Drive nutzt Karto einen eigenen OAuth-Client (`GoogleDrive.clientID`) mit Zugriff nur auf den versteckten App-Ordner.

## iPhone

`Mobile/` ist eine eigene App nur zum Lernen: Stapel, Lernansicht mit Liquid Glass, Statistik, Suche, Anmeldung und die wichtigsten Einstellungen. Lernsitzung, Kartenanzeige und Konto teilt sie sich mit dem Mac. Der Lernkern ist Kartos eigener, KartoCore (MIT, eigenes Repo). Ankis Kern steckt nicht in der iPhone-App. Sie braucht iOS 26.

Karten kommen als `.apkg` oder `.colpkg` aufs iPhone, per AirDrop oder über Dateien. Mit Sync zeigen Mac und iPhone dasselbe, auch Archiv und Prüfungstermine.

Archivierte Stapel zählen nirgends mit. Archivieren: Titel einer Karte gedrückt halten, in der Liste nach links wischen oder im Menü des Stapels. Zum Archiv führt der Knopf ganz unten auf der Startseite.

Prüfungstermin und Lernzeit stehen auf der Seite eines Stapels, die Lernzeit auch im Menü beim Lernen. Die Lernzeit gilt nur auf diesem iPhone.

Sind viele Bilder und Töne neu, gleicht Karto erst die Karten ab und lädt die Dateien danach, zuerst für Karten, die heute dran sind, das Archiv zuletzt (`SyncRun.fetchMedia`). Auf dem iPhone läuft das über `Mobile/BackgroundLoad.swift` auch im Hintergrund weiter. Nach einem Abbruch fehlen nur die Dateien, die noch nicht da waren.

Anki überträgt Einstellungen nur als Ganzes, das zuletzt geänderte Gerät gewinnt. `SyncRun` führt Archiv und Termine deshalb nach jedem Abgleich einzeln zusammen.

`Widget/` enthält drei Widgets für den Home-Bildschirm: übrige Karten, Analyse und beides zusammen. Die App hinterlegt ihre Zahlen im gemeinsamen Ordner `group.app.karto`, samt den Zahlen der nächsten Tage.

Vor dem Bauen `./scripts/kartocore.sh` ausführen, das holt KartoCore aus dem Nachbarordner. `./scripts/lizenzen.py` schreibt danach die Lizenztexte für die iOS-Einstellungen neu. Im Schema `KartoMobile` bauen. `KartoKern` ist eine Testfassung mit orangem Icon, die daneben läuft und nur gegen einen Testordner abgleicht. Für ein echtes iPhone `Mobile/Team.xcconfig` mit `DEVELOPMENT_TEAM = …` anlegen.

## Bauen

Benötigt macOS 15, Xcode und `brew install xcodegen rustup protobuf swift-protobuf`.

```bash
./scripts/bootstrap.sh   # baut Ankis Kern, einmalig und nach Kern-Updates
./scripts/build.sh       # baut die App und legt sie in den Programme-Ordner
```

Icons: `scripts/import-icons.py` übernimmt MingCute-Symbole.

Tests: `xcodebuild test -project Karto.xcodeproj -scheme Karto` (mit `TEST_RUNNER_KARTO_KERN=karto` gegen KartoCore), für das iPhone `-scheme KartoMobile` mit einem Simulator als Ziel, und `swift test` in `Packages/AnkiCore`.

Mac-Testfassung mit KartoCore: Das Schema `KartoKernMac` baut „Karto Kern“ (`app.karto.kern.mac`) ohne Ankis Code, mit eigenem Datenordner (`Application Support/Karto Kern`) und abgeschaltetem Sync/Update zum Probebetrieb vor dem Umstieg (Messungen in `docs/messungen/mac.md`).

Veröffentlichen: `./scripts/publish.sh 1.1 "- Neue Ablage"` setzt die Version, baut und notarisiert die DMG und stellt sie als Release auf GitHub. Karto sucht dort bei jedem Start und danach jede Stunde und über „Nach Updates suchen“ im Profilmenü. Seit 1.2.1 lädt es ein gefundenes Update von selbst und zeigt über dem Profil ein Banner, ein Klick startet neu. Eingesetzt wird nur, was mit demselben Developer-ID-Zertifikat signiert ist.

Texte: Der deutsche Text ist der Schlüssel, die Übersetzung steht in `App/Resources/Localizable.xcstrings`. Neue Texte brauchen dort einen englischen Eintrag, im Code stehen sie in `L("…")`, wenn sie als String weitergereicht werden.

`KARTO_HOME=/pfad` startet mit einer separaten Sammlung. Mit dem Argument `-syncEnabled NO` bleibt der Sync dabei aus.

## Lizenz

Beide Apps stehen unter der AGPL-3.0-or-later. Den eigenen Lernkern [KartoCore](https://github.com/derechtemilan/KartoCore) gibt es in einem eigenen Repo unter der MIT-Lizenz; er steckt in der iPhone-App und in der Mac-Testfassung „Karto Kern“. Die veröffentlichte Mac-App enthält bis zum Umstieg noch Code von [Anki](https://github.com/ankitects/anki) (AGPL-3.0), dazu [MathJax](https://www.mathjax.org) (Apache-2.0), Icons von [MingCute](https://github.com/Richard9394/MingCute) (Apache-2.0) und die Schrift [Lora](https://github.com/cyrealtype/Lora-Cyrillic) (OFL-1.1). Die iPhone-App enthält keinen Code von Anki, deshalb dürfen wir sie als alleinige Rechteinhaber auch über den App Store anbieten. Wer Code beisteuert, muss dem zustimmen. Karto steht in keiner Verbindung zu Anki.
