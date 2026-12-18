# Karto für PC und Android: Plan

Stand 18.12.2026. Noch nichts umgesetzt, gebaut wird nach Freigabe. Dieser Plan löst [windows-linux.md](windows-linux.md) ab. Gestaltung nach den Regeln in [PLAN.md](https://github.com/derechtemilan/karto/blob/0b1339c/PLAN.md).

## Ziel

Karto läuft auf Windows und Android, öffnet dieselben Dateien wie auf Mac und iPhone und gleicht sich mit ihnen ab. Der PC bekommt den Umfang der Mac-App, Android den der iPhone-App. Mac und iPhone bleiben, wie sie sind.

| Etappe | Ergebnis | PC | Android |
| --- | --- | --- | --- |
| 0 | Kern und Kartenanzeige laufen, offene Technikfragen sind beantwortet | ✓ | ✓ |
| 1 | Prototyp: importieren und lernen | ✓ | ✓ |
| | **Entscheidung: weiter, anders oder aufhören** | | |
| 2 | Voller Umfang ohne Sync und KI | wie Mac | wie iPhone |
| 3 | Sync mit Mac und iPhone | ✓ | ✓ |
| 4 | Was nur ein System braucht | Agent, Ablage | Widgets, Laden im Hintergrund |
| 5 | Veröffentlichen | Installer, Updates | Play Store |

Für Windows und Linux zusammen rechnete der alte Plan mit 10 bis 17 Stunden Arbeitszeit des Agenten, ohne Tests, Bauzeiten und Zertifikate. Android kommt dazu und wird nach Etappe 0 geschätzt.

## Entscheidungen

| Frage | Vorschlag | Grund |
| --- | --- | --- |
| Technik | Tauri 2: Rust-Programm mit Web-Oberfläche | Läuft auf Windows und Android. `KartoCore` ist Rust und lässt sich direkt einbinden |
| Oberfläche | Svelte mit TypeScript | Schlank, Karten sind ohnehin HTML |
| Ersatzweg für Android | Kotlin mit Jetpack Compose auf demselben Kern | Nur, wenn sich der Prototyp auf einem echten Handy nicht gut genug anfühlt |
| Ort | Ordner `Cross/` in diesem Repo | Texte, Symbole und Testdaten liegen schon hier |
| Windows | Windows 11, x64 | ARM erst bei Bedarf |
| Android | ab Android 10, nur 64 Bit | Auf 32 Bit passt die Zeitrechnung des Kerns nicht |
| Linux | später | Tauri kann es. Erst Windows und Android fertig machen |
| Lizenz | AGPL-3.0-or-later, `KartoCore` bleibt MIT | Wie Mac und iPhone |

Der wichtigste Nachteil: Neue Funktionen müssen dann in SwiftUI und in Svelte gebaut werden. Regeln, die überall gelten, gehören deshalb in den Kern statt in die Oberfläche.

## Was wir übernehmen

| Teil | Heute | Auf PC und Android |
| --- | --- | --- |
| Lernplanung, Suche, Bearbeiten, Import, Export, Statistik, Zusammenführen | `KartoCore` | derselbe Kern, ohne die C-Schicht |
| Kartenanzeige | HTML und MathJax in WebKit, `CardRenderer.swift`, `WebHost.swift` | HTML und MathJax bleiben, der Rahmen wird neu |
| Sync-Ablauf | `SyncRun.swift`, `SyncCloud.swift` | nach Rust übertragen, Format in der Cloud bleibt |
| Archiv, Termine, Lernzeit | `Archive.swift`, `Exams.swift`, `StudyTime.swift` | nach Rust übertragen, Datenformat bleibt |
| Texte | rund 1.000 Einträge in `Localizable.xcstrings` | Skript erzeugt die Sprachdateien. Eine Quelle für alle Apps |
| Farben und Symbole | Farben im Asset-Katalog, MingCute | CSS-Variablen und SVG |
| Fenster, Listen, Editor, Wallet, Diagramme | SwiftUI | **neu** |

## Aufbau

```
Cross/
  src-tauri/   Rust: Sammlung, Dateien, Netz, Sync, Programme
  ui/shared/   Kartenanzeige, Lernen, Statistik, Texte, Farben
  ui/desktop/  Seitenleiste, Kartenliste, Editor, Agent
  ui/mobile/   Wallet, Tableiste, Suche, Konto
```

- **Rust** hält die Sammlung offen und macht alles mit Dateien und Netz. Lange Arbeiten laufen im Hintergrund, melden Fortschritt und lassen sich abbrechen. Beides kann der Kern schon.
- **Die Oberfläche** ruft wenige, klar benannte Befehle auf, etwa „nächste Karte“ oder „antworten“. Sie bekommt keinen freien Zugriff auf Dateien oder Programme.
- **Karten sind fremder Code.** Importierte Stapel können eigenes JavaScript enthalten. Sie laufen in einem abgeschotteten Rahmen ohne Zugriff auf Rust-Befehle und sehen nur die Medien der Sammlung. Der Rahmen meldet nur Höhe, getippte Antwort und Tasten.
- **Daten** liegen unter `%APPDATA%\Karto` und auf Android im privaten Speicher der App. `KARTO_HOME` gilt auch am PC.

## Etappe 0: Grundlage

Diese Etappe klärt alles, was den Plan kippen kann.

### Kern

`KartoCore` wird bisher nur für Mac und iPhone gebaut. Im Code fallen diese Stellen auf:

| Stelle | Problem | Lösung |
| --- | --- | --- |
| `clock.rs`, `local_offset` | `localtime_r` und `tm_gmtoff` gibt es auf Windows nicht | eigener Windows-Weg. Sommerzeit und Tageswechsel testen |
| `files/store.rs`, `free_space` | `statvfs` nur auf Unix | Windows-Abfrage für freien Platz |
| `files/store.rs`, `flush` und `sync` | `fsync` nur auf Unix. Windows verlangt zum Sichern eine zum Schreiben geöffnete Datei | Datei auf Windows mit Schreibrecht öffnen |
| `sync/media.rs` | liest Dateiangaben über Unix | Windows-Weg |
| `files/store.rs`, `clone_file` | schnelles Klonen nur bei Apple | nichts zu tun, kopiert sonst Seite für Seite. Tempo messen |

Dazu kommen die Ziele `x86_64-pc-windows-msvc`, `aarch64-linux-android` und `x86_64-linux-android`, das letzte für den Emulator.

### Automatische Prüfung

GitHub Actions baut und testet Kern und App auf Windows und baut die Android-App. Im Repo gibt es noch keine solche Prüfung. Auf dem Mac allein lässt sich Windows nicht zuverlässig prüfen.

### Offene Technikfragen

1. Laufen abgeschottete Karten mit MathJax, Ton und Video in WebView2 (Windows) und in der Android-WebView?
2. Sehen neue Google-Clients im selben Google-Projekt denselben versteckten App-Ordner wie Mac und iPhone? **Davon hängt der ganze Sync ab.**
3. Rechnet FSRS auf Intel und ARM gleich? Kleine Abweichungen in der letzten Stelle sind erlaubt, andere Fälligkeiten nicht.
4. Wie schnell ist der Kern auf einem Mittelklasse-Handy?

**Fertig, wenn:** beide Systeme dieselbe Testsammlung öffnen, die Tests des Kerns auf Windows bestehen und alle vier Fragen beantwortet sind.

## Etappe 1: Prototyp

**Gemeinsam**
- `.apkg` und `.colpkg` importieren, mit derselben Vorprüfung wie bisher
- Lernen: aufdecken, bewerten, widerrufen, markieren, aussetzen, Ton, getippte Antworten, Lücken, Bild abdecken
- Hell und dunkel, Deutsch und Englisch

**PC**
- Seitenleiste mit Stapeln und Zahlen
- Lernen nur mit der Tastatur möglich

**Android**
- Startseite mit Wallet, Lernansicht, Zurück-Geste
- Dateien über die Systemauswahl und über „Öffnen mit“. Android gibt dabei oft keinen Dateipfad heraus, Karto kopiert die Datei deshalb erst in den eigenen Speicher
- Beendet Android die App mitten in der Runde, ist keine Antwort verloren

**Fertig, wenn:**
- 1.000 gleiche Antworten auf Mac, Windows und Android dieselben Fälligkeiten ergeben (Zufallsstreuung ausgeschaltet)
- auf dem Testhandy Wallet und Kartenwechsel ohne sichtbares Ruckeln laufen
- du auf beiden Geräten eine Runde gelernt hast

### Entscheidung

| Ergebnis | Nächster Schritt |
| --- | --- |
| Beide gut | weiter wie geplant |
| PC gut, Android ruckelt oder fühlt sich fremd an | Android-Oberfläche in Kotlin, Kern und Sync in Rust bleiben |
| Beide nicht gut | aufhören oder Technik neu wählen |

## Etappe 2: Voller Umfang

| Bereich | PC | Android |
| --- | --- | --- |
| Suche | Kartenliste mit Suchsprache, Auswahl und Sammelaktionen | Text und Schlagwörter, wie auf dem iPhone |
| Bearbeiten | Editor mit Lücken, Formeln, Medien, Bild abdecken, Notiztypen | nicht in der ersten Version |
| Stapel | Optionen, Verschieben, Archiv, Mehrfachauswahl | Archiv, wichtigste Einstellungen |
| Lernen | Termine, Lernzeit, zusätzliche Runden | Termine, Lernzeit |
| Statistik | ja | ja |
| Dateien | Import, Export, CSV, Sicherungen, Übernahme aus `%APPDATA%\Anki2` | Import und Export von Paketen |
| Bedienung | Befehlspalette, Kürzel mit Strg statt ⌘ | Wischen, Vibration, Schriftgröße des Systems |
| Konto | freiwillig, vorhandenes Konto, Löschen möglich | ebenso |

Auf Android gelten die Gewohnheiten des Systems. Liquid Glass bauen wir nicht nach.

**Fertig, wenn:** jede Zeile der Tabelle geht, die Liste am PC mit 50.000 Karten flüssig scrollt und beide Apps mit Bildschirmvorleser bedienbar sind.

## Etappe 3: Sync

Der Ablauf aus `SyncRun.swift` wird einmal in Rust geschrieben und gilt für beide Systeme. Mac und iPhone brauchen dafür keine Änderung.

- **Nur Google Drive.** Für iCloud ist auf beiden Systemen kein Weg vorgesehen. Wer iCloud nutzt, stellt Mac und iPhone auf Drive um. Das sagt die App beim Einrichten.
- **Zwei neue Google-Clients.** Der jetzige ist vom Typ „iOS“. Am PC läuft die Anmeldung im normalen Browser und kommt über eine lokale Adresse zurück. Auf Android läuft sie über die Google-Dienste des Geräts. Handys ohne Google-Dienste bleiben vorerst ohne Sync.
- **Format genau treffen.** Stände heißen `sammlung-<Nummer>-<Gerät>-<Vorgänger>.karto`, werden nie überschrieben und beginnen entpackt mit `KARTO1`. Apples `.zlib` schreibt reines Deflate ohne zlib-Kopf, die Rust-Bibliothek muss passend eingestellt sein.
- **Windows sperrt offene Dateien.** Sammlung und Server-Kopie müssen geschlossen sein, bevor sie ersetzt werden.
- **Mediennamen.** Windows verbietet Zeichen wie `:` und `?` und unterscheidet nicht zwischen Groß und Klein. Solche Dateien dürfen weder verschwinden noch einander überschreiben.
- **Karten zuerst, Bilder danach**, wie auf dem iPhone. Auf Android fragt Karto vor großen Mengen im Mobilfunknetz.

Vor dem ersten Abgleich entsteht eine Sicherung.

**Fertig, wenn:** die Fälle aus `Tests/SyncTests.swift` auch hier bestehen und 1.000 zufällige Abläufe zwischen Mac, PC und Android, auch mit Abbrüchen, keine Antwort verlieren. Erst danach kommt eine echte Sammlung dran.

## Etappe 4: Was nur ein System braucht

### PC: Agent und Ablage
- Claude, Gemini, Grok Build und Codex mit eigenem Login. Angeboten wird nur, was es für Windows gibt. Das prüfen wir je Anbieter.
- Suchorte, Installation und Anmeldung brauchen eigene Einträge. Heute stehen dort Homebrew und zsh.
- Gemini bekommt den ganzen Auftrag heute als Startparameter, bis 800.000 Byte. Windows erlaubt rund 32.000 Zeichen. Geht es nicht über Eingabe oder Datei, bleibt Gemini dort aus.
- Die Regeln bleiben: keine Werkzeuge für den Agenten, Änderungen mit Freigabe und Widerrufen.
- Ablage: Text aus PDF, PowerPoint und `.docx`, PDF-Anzeige mit PDF.js.

### Android
- Drei Widgets wie auf dem iPhone: übrige Karten, Analyse, beides. Sie sind nativ in Kotlin, weil Tauri keine Widgets kann, und lesen nur die fertigen Zahlen.
- Bilder laden im Hintergrund weiter, mit Fortschritt in einer Mitteilung. Nach einem Abbruch fehlen nur die restlichen Dateien.

**Fertig, wenn:** jeder angebotene Anbieter einen Auftrag mit Umlauten und 100.000 Zeichen besteht, die Widgets nach einem Tageswechsel stimmen und ein abgebrochener Download weitergeht.

## Etappe 5: Veröffentlichen

### PC
- Installer und Updates über GitHub Releases. Eingesetzt wird nur, was mit unserem Schlüssel signiert ist. Der Schlüssel liegt nicht im Repo.
- Ohne Zertifikat warnt Windows beim Installieren. Kosten und Anbieter klären wir vorher.
- **Mac-Updates nicht stören.** Der Mac sucht im neuesten Release nach einer `.dmg` und hält sich für aktuell, wenn keine darin liegt. Reine PC-Versionen dürfen auf GitHub deshalb nicht als „Latest“ gelten.

### Android
- Play-Konto anlegen, einmalig 25 $. Neue private Konten brauchten zuletzt einen geschlossenen Test mit 12 Personen über 14 Tage. Vor dem Start prüfen.
- Store-Texte, Bilder, Angaben zur Datensicherheit und ein Weg zum Löschen des Kontos, auch im Web
- Native Bibliotheken müssen mit Speicherseiten von 16 KB laufen
- Signaturschlüssel sicher ablegen, nicht im Repo
- Zusätzlich eine APK auf GitHub? Erst nach dem Play-Start entscheiden

README, Website und Datenschutz werden für beide angepasst.

**Fertig, wenn:** Installation, Update und Deinstallation auf frischen Geräten klappen und ein Update die Sammlung erhält.

## Was in der ersten Version fehlt

Linux, iCloud, Diktat, Texterkennung und altes `.doc`. Auf Android außerdem Editor, Agent und Ablage.

## Risiken

| Risiko | Gegenmittel |
| --- | --- |
| Android fühlt sich nach Webseite an | Prüfung auf echtem Handy in Etappe 1, sonst Kotlin |
| Neue Google-Clients sehen den alten Ordner nicht | Klärung in Etappe 0, vor jeder Arbeit am Sync |
| Sync beschädigt den Lernstand | Sicherung vorab, Zufallstests, echte Sammlung zuletzt |
| Fremde Karten greifen auf die App zu | Abgeschotteter Rahmen, Test mit bösartiger Karte |
| Doppelte Pflege neben SwiftUI | Gemeinsame Texte und Testdaten, Regeln in den Kern |
| Kaum jemand nutzt es | Interesse vor Etappe 2 über die Website abfragen |

## Offene Entscheidungen

| Frage | Vorschlag | Nötig vor |
| --- | --- | --- |
| Tauri für beide Systeme? | ja, mit Kotlin als Ersatzweg | Etappe 0 |
| Linux erst später? | ja | Etappe 0 |
| Welche Testgeräte? | ein Windows-11-Rechner und ein Android-Handy der Mittelklasse | Etappe 1 |
| Sync nur über Google Drive? | ja | Etappe 3 |
| Windows-Zertifikat kaufen? | nach dem Prototyp entscheiden | Etappe 5 |
| Play-Konto privat oder als Firma? | zuerst aktuelle Regeln prüfen | Etappe 5 |
