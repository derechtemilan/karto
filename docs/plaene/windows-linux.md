# Karto für Windows und Linux: Plan

> Abgelöst durch [pc-android.md](pc-android.md) (18.12.2026). Bleibt als Nachschlagewerk für Linux.

Stand 16.12.2026. Noch nichts umgesetzt, gebaut wird nach Freigabe. Aktualisiert für `KartoCore` als gemeinsamen Kern (siehe [PLAN-KERN-MAC.md](https://github.com/derechtemilan/karto/blob/0b1339c/PLAN-KERN-MAC.md)). Gestaltung nach den Regeln in [PLAN.md](https://github.com/derechtemilan/karto/blob/0b1339c/PLAN.md).

## Ziel

Eine App für Windows und Linux, mit der man lernt, Karten verwaltet und mit Mac und iPhone abgleicht. Sie sieht aus wie Karto, benutzt aber die Gewohnheiten des jeweiligen Systems. Die Mac-App bleibt, wie sie ist.

| Etappe | Ergebnis | Meine Arbeitszeit, grob |
| --- | --- | --- |
| 0 | Kern und Fenster laufen auf beiden Systemen | 1 Stunde |
| 1 | Prototyp: importieren und lernen | 1 bis 3 Stunden |
| 2 | Karten verwalten, Statistik, Einstellungen | 3 bis 5 Stunden |
| 3 | Sync mit Mac und iPhone | 2 bis 3 Stunden |
| 4 | Agent und Ablage | 2 bis 3 Stunden |
| 5 | Installer, Updates, Veröffentlichung | 1 bis 2 Stunden |

Die Zeiten sind Schätzungen. Nicht enthalten sind Wartezeiten beim Bauen, deine Tests und die Beschaffung von Zertifikaten. **Nach Etappe 1 entscheidest du, ob es weitergeht.**

## Entscheidungen

| Frage | Vorschlag | Grund |
| --- | --- | --- |
| Technik | Tauri: Rust-Programm mit Web-Oberfläche | `KartoCore` ist Rust und lässt sich direkt einbinden. Eine Codebasis für beide Systeme |
| Oberfläche | Svelte mit TypeScript | Schlank, Karten sind ohnehin HTML |
| Kern | `KartoCore` (MIT, eigenes Repo) | Derselbe Kern wie auf iPhone und künftig auf dem Mac – nur ein Kern zu pflegen, kein Anki-Code und kein lokaler Sync-Server nötig |
| Ort | Ordner `Desktop/` in diesem Repo | Texte, Symbole und Testdaten liegen schon hier; `KartoCore` kommt als Rust-Abhängigkeit dazu |
| Lizenz | AGPL-3.0-or-later, wie Mac und iPhone | Einheitlich für alle Apps; `KartoCore` selbst bleibt MIT |
| Systeme | Windows 11 und Ubuntu ab 24.04, beide x64 | Andere Distributionen und ARM erst bei Bedarf |
| Pakete | Windows: Installer. Linux: AppImage und `.deb` | Flatpak später, dort kann der Agent fremde Programme nur eingeschränkt starten |

## Was sich übernehmen lässt

| Teil | Heute | Auf Windows und Linux |
| --- | --- | --- |
| Lernplanung, Bearbeiten, Suche, Import, Export, Statistik, Prüfung, Sync | `KartoCore` (Rust) | direkt als Rust-Crate nutzen, die C-Schicht entfällt |
| Kartenanzeige | HTML, MathJax, WebKit | HTML und MathJax bleiben, der Rahmen wird neu |
| Termine, Archiv, Sync-Ablauf | Swift, Daten im Anki-Format | Logik nach Rust übertragen, Datenformat bleibt |
| Texte | 916 Einträge in `Localizable.xcstrings` | Skript erzeugt daraus die Sprachdateien, eine Quelle für alle Apps |
| Symbole und Farben | MingCute, `Palette.swift` | SVG und CSS-Variablen |
| Fenster, Menüs, Listen, Editor, Diagramme | SwiftUI und AppKit | **neu** |

Der Mac-Code hat rund 11.700 Zeilen Swift.

## Aufbau

- **Rust-Seite:** hält die Sammlung offen und macht alles mit Dateien, Netz und fremden Programmen. Lange Arbeiten laufen im Hintergrund.
- **Web-Seite:** zeigt an und ruft wenige, klar benannte Befehle auf, etwa „nächste Karte“ oder „antworten“. Sie bekommt keinen freien Zugriff auf Dateien oder Programme.
- **Karten sind fremder Code.** Importierte Stapel können eigenes JavaScript enthalten. Karten laufen deshalb in einem abgeschotteten Rahmen ohne Zugriff auf Rust-Befehle. Der Rahmen meldet nur Höhe, getippte Antwort und Tasten.
- **Daten:** `%APPDATA%\Karto` und `~/.local/share/Karto`. `KARTO_HOME` gilt auch hier.

## Etappe 0: Grundlage

- `Desktop/` anlegen, `KartoCore` einbinden, leeres Fenster mit der Zahl der Stapel.
- GitHub Actions baut und testet bei jedem Stand auf Windows und Ubuntu. Auf dem Mac allein lässt sich beides nicht zuverlässig prüfen.
- Früh klären, weil es den Plan kippen kann:
  - Läuft die abgeschottete Kartenanzeige mit MathJax, Ton und Video in WebView2 (Windows) und WebKitGTK (Linux)?
  - Sieht ein neuer Google-Client vom Typ „Desktop“ im selben Google-Projekt denselben versteckten App-Ordner wie Mac und iPhone?

**Fertig, wenn:** beide Systeme dieselbe Testsammlung öffnen und beide Fragen beantwortet sind.

## Etappe 1: Prototyp

- `.apkg` und `.colpkg` importieren, mit derselben Vorprüfung wie auf dem Mac
- Seitenleiste mit Stapeln und Zahlen
- Lernen: aufdecken, bewerten, widerrufen, markieren, aussetzen, Ton, getippte Antworten, Lücken, Bild abdecken
- Hell und dunkel, Deutsch und Englisch

**Fertig, wenn:** 1.000 gleiche Antworten auf Mac, Windows und Linux dieselben Fälligkeiten und Gedächtniswerte ergeben (Zufallsstreuung ausgeschaltet) und du selbst eine Runde gelernt hast.

## Etappe 2: Voller Umfang ohne KI

- Kartenliste mit Suche, Auswahl und Sammelaktionen, Editor mit Formeln und Medien, Notiztypen
- Stapeloptionen, Statistik, Archiv, Prüfungstermine, Lernzeit, zusätzliche Runden
- CSV, Export, Sicherungen, Übernahme eines vorhandenen Anki-Profils aus `%APPDATA%\Anki2` und `~/.local/share/Anki2`
- Befehlspalette und Tastenkürzel mit Strg statt ⌘
- Anmeldung mit dem vorhandenen Konto

**Fertig, wenn:** jede Funktion aus der README vorhanden ist oder unter „Was fehlt“ steht, und die Liste mit 50.000 Karten flüssig scrollt.

## Etappe 3: Sync

Der Ablauf aus `SyncRun.swift` wird übertragen, das Format in der Cloud bleibt. Mac und iPhone brauchen dafür keine Änderung.

- **Nur Google Drive.** iCloud bietet dort keinen brauchbaren Zugang für Karto. Wer heute iCloud nutzt, stellt Mac und iPhone auf Drive um. Das sagt die App beim Einrichten.
- **Neuer Google-Client.** Der jetzige ist vom Typ „iOS“ und kommt über eine Apple-typische Adresse zurück. Am Desktop läuft die Anmeldung im normalen Browser und kommt über eine lokale Adresse zurück.
- **Packformat genau treffen.** Apples `.zlib` schreibt reines Deflate ohne zlib-Kopf. Eine übliche zlib-Bibliothek liest das nur mit der passenden Einstellung.
- **Windows sperrt offene Dateien.** Sammlung und Server-Kopie müssen geschlossen sein, bevor sie ersetzt werden.
- **Mediennamen:** Windows verbietet Zeichen wie `:` und `?` und unterscheidet nicht zwischen Groß und Klein. Solche Dateien dürfen weder verschwinden noch einander überschreiben.

Vor dem ersten Abgleich entsteht eine Sicherung.

**Fertig, wenn:** die Fälle aus `Tests/SyncTests.swift` auch hier bestehen und 1.000 zufällige Abläufe zwischen Mac und Desktop, auch mit Abbrüchen, keine Antwort verlieren.

## Etappe 4: Agent und Ablage

### Agent
- Claude, Gemini, Grok Build und Codex wie auf dem Mac, mit eigenem Login. Angeboten wird nur, was es für das jeweilige System gibt. Das prüfen wir je Anbieter.
- Suchorte, Installation und Anmeldung sind je System eigene Einträge. Heute stehen dort Homebrew und zsh.
- **Gemini braucht einen anderen Weg.** Karto übergibt den ganzen Auftrag heute als Startparameter, bis 800.000 Byte. Windows erlaubt für die Befehlszeile rund 32.000 Zeichen, Linux 128 KB je Parameter. Geht es nicht über Eingabe oder Datei, bleibt Gemini dort aus oder bekommt eine kleinere Grenze.
- Die Regeln bleiben: keine Werkzeuge für den Agenten, Änderungen mit Freigabe und Widerrufen.

### Ablage
- Text aus PDF und PowerPoint mit Rust-Bibliotheken, PDF-Anzeige mit PDF.js
- Word: `.docx` ja, altes `.doc` vorerst nicht
- Texterkennung für gescannte Seiten: Windows hat eine eingebaute, auf Linux bräuchte es Tesseract. Kommt erst nach der ersten Version.

**Fertig, wenn:** jeder angebotene Anbieter auf jedem System einen Auftrag mit Umlauten und 100.000 Zeichen besteht und eine Antwort die richtige Folie nennt.

## Etappe 5: Veröffentlichen

- Updates über GitHub Releases. Eingesetzt wird nur, was mit unserem eigenen Schlüssel signiert ist. Der Schlüssel liegt nicht im Repo.
- Windows-Programm signieren. Ohne Zertifikat warnt Windows beim Installieren. Kosten und Anbieter klären wir vorher.
- **Mac-Updates nicht verdecken.** Der Mac sucht im neuesten Release nach einer `.dmg` und hält sich für aktuell, wenn keine darin liegt. Reine Desktop-Versionen dürfen auf GitHub deshalb nicht als „Latest“ gelten, oder alle Systeme erscheinen immer gemeinsam.
- README, Website und Datenschutz anpassen

**Fertig, wenn:** Installation, Update und Deinstallation auf frischen Systemen klappen und die Sammlung dabei erhalten bleibt.

## Was in der ersten Version fehlt

Diktat, Texterkennung, iCloud, Liquid Glass, Widgets und altes `.doc`. Sprachausgabe hängt auf Linux davon ab, ob Stimmen installiert sind.

## Risiken

| Risiko | Gegenmittel |
| --- | --- |
| **Doppelte Pflege:** jede neue Funktion wird zweimal gebaut | Gemeinsame Texte und Testdaten. Neue Regeln möglichst im Kern statt in der Oberfläche |
| Linux-Anzeige ruckelt oder weicht ab | Prüfung in Etappe 0. Trägt WebKitGTK nicht, nehmen wir Electron oder starten nur mit Windows |
| Sync beschädigt den Lernstand | Sicherung vorab, Zufallstests, erst danach mit echter Sammlung |
| Fremde Karten greifen auf die App zu | Abgeschotteter Rahmen, eigener Test mit bösartiger Karte |
| Kaum jemand nutzt es | Nach Etappe 1 entscheiden, vorher Interesse über die Website abfragen |

## Reihenfolge zu anderen Vorhaben

Vorschlag: zuerst iPhone und Mac-Umstieg auf `KartoCore` abschließen. Danach nutzt auch der Desktop von Anfang an `KartoCore`, sodass es über alle Plattformen nur einen Kern zu pflegen gibt.

## Offene Entscheidungen

1. Windows und Linux zugleich, oder zuerst nur Windows? Vorschlag: bis Etappe 1 beide, dann nach Ergebnis.
2. Auf welchen Rechnern testest du? Gebraucht werden ein echtes Windows 11 und ein Ubuntu, notfalls als virtuelle Maschine.
3. Darf der Sync dort nur über Google Drive laufen? Vorschlag: ja.
4. Ein Windows-Zertifikat kaufen? Vorschlag: erst vor Etappe 5 entscheiden.
