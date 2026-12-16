# Eigener Kern für das iPhone: Plan

Stand 16.12.2026. Etappe 0 bis 6 sind umgesetzt, Ergebnisse in `docs/messungen/`. Alle sind auf Mac und iPhone gemessen, kein Wert liegt über der Grenze. Von Etappe 7 ist die Umstellung der iPhone-App fertig. Inzwischen ist KartoCore nach `PLAN-KERN-MAC.md` auch auf den vollen Mac-Umfang erweitert und als Testapp „Karto Kern“ geprüft (`docs/messungen/mac.md`). Keine Rechtsberatung.

## Ziel

Karto kommt in den App Store, ohne Anki-Code in der iPhone-App. Aussehen, Funktionen und Lernplanung bleiben gleich, das Tempo mindestens auch. Der Mac behält Ankis Kern und bleibt AGPL.

## Ausgangslage

**Unser jetziger Kern ist Ankis Code.** Der Vergleich von `vendor/anki` mit dem letzten Original-Commit (`507e4ba65`) zeigt:

| Teil | Herkunft |
| --- | --- |
| `rslib`, rund 78.000 Zeilen Rust | Anki, von uns kamen 64 Zeilen für den Sync-Server dazu |
| `ankicore-ffi`, Brücke zu Swift | von uns, hängt aber direkt an `rslib` |
| `*.pb.swift` im Paket `AnkiCore` | aus Ankis `.proto`-Dateien erzeugt |
| Oberfläche, Lernansicht, Widgets, Cloud-Anbindung | von uns |

Unser Fork ist also weiter AGPL. Für die iPhone-App müssen die ersten drei Zeilen weg.

**Betroffen:** Das iPhone-Ziel hat mit den geteilten Dateien rund 5.700 Zeilen Swift. 25 Dateien importieren `AnkiCore`, zusammen rufen sie rund 70 Kern-Funktionen auf. Ein Teil davon dient nur dem Mac.

## Entscheidungen

| Frage | Vorschlag |
| --- | --- |
| Sprache | Rust, Name `KartoCore`. Dieselbe Sprache wie `fsrs-rs`, später auch auf dem Mac nutzbar |
| Ort | Eigenes Repo, ohne `vendor/anki` und ohne Ankis `.proto`-Dateien |
| Lizenz von `KartoCore` | MIT |
| Lizenz der iPhone-App und der geteilten Dateien | AGPL-3.0-or-later wie der Mac (Entscheidung vom 16.12.2026). In den App Store dürfen wir sie trotzdem bringen, weil der Code uns allein gehört |
| Datenbank | Ankis Dateiformat bleibt. So funktionieren Import, Export, Sicherungen und der Abgleich mit dem Mac weiter |
| Sync | Das Format in der Cloud bleibt. Der Mac braucht dafür keine Änderung |

Die Lizenz kannst du nur für deinen eigenen Code wählen. Kommen fremde Beiträge dazu, brauchst du deren Zustimmung.

## Fertige Bausteine mit offener Lizenz

Alles, was es frei gibt, übernehmen wir, statt es nachzubauen. Geprüft in den Paketen, die schon auf diesem Mac liegen:

| Aufgabe | Baustein | Lizenz |
| --- | --- | --- |
| Lernalgorithmus | `fsrs` 6.6.2, dieselbe Version wie in unserem Kern | BSD-3-Clause |
| Datenbank | `rusqlite` mit SQLite | MIT, SQLite ist gemeinfrei |
| Anki-Pakete entpacken | `zip`, `zstd` | MIT, BSD-3-Clause |
| Binärfelder lesen und schreiben | `prost`, mit eigener Beschreibung der Felder | Apache-2.0 |
| Zufall | `rand` | MIT oder Apache-2.0 |
| Formeln | MathJax, schon eingebaut | Apache-2.0 |

- `swift-fsrs` (MIT) wäre die Alternative in Swift. `fsrs` passt besser, weil exakt dieselbe Rechnung läuft wie heute.
- `fsrs` zieht `priority-queue` nach (LGPL oder MPL). `KartoCore` ersetzt es durch eigenen Code, gebraucht wird es nur für eine Simulation, die Karto nicht nutzt.
- `fsrs` liefert nur die Gedächtnisrechnung. Lernschritte, Tageslimits, Reihenfolge, Streuung und Widerrufen bauen wir selbst.
- Ein Prüfschritt (`cargo-deny`) lässt nur freigegebene Lizenzen zu, auch bei indirekten Abhängigkeiten.
- Die Hinweise der Lizenzen stehen in der App unter „Über Karto“.

## Arbeiten mit Ankis Code

Ankis Code darf gelesen werden, um unseren zu **validieren** und das **Tempo zu halten**. Er ist Prüfmaßstab, nicht Vorlage. Wer Ankis Code umschreibt, bleibt sehr wahrscheinlich an die AGPL gebunden, auch in Rust und mit anderen Namen. Deshalb zwei getrennte Rollen:

| | Bauen | Prüfen |
| --- | --- | --- |
| Sieht Ankis Code | nein | ja |
| Arbeitet mit | Beschreibung in eigenen Worten, Ankis Handbuch, Testfälle | `vendor/anki`, Vergleichstests, Messungen |
| Liefert | Code in `KartoCore` | Befunde als Verhalten oder Messwert, nie als Code |

- **Erlaubter Befund:** „Nach 22 Uhr zählt die Lernkarte schon zum nächsten Tag, unsere nicht. Beispiel: …“ oder „Nach jeder Antwort wird die ganze Warteschlange neu geladen, das kostet 40 ms“.
- **Nicht erlaubt:** Codeausschnitte, übernommene SQL-Abfragen, Namen und Aufteilung interner Funktionen.
- Gebaut wird in neuen Sitzungen mit dem leeren Repo. Die Sitzung, die diesen Plan schrieb, hat Ankis Code gelesen und übernimmt deshalb nur das Prüfen.
- Vor der Veröffentlichung vergleicht ein Werkzeug beide Codebasen auf Ähnlichkeiten. Auffällige Stellen werden neu geschrieben.
- `HERKUNFT.md` im neuen Repo hält fest, woraus jeder Teil entstanden ist.

**Restrisiko:** KI-Modelle können Ankis Code aus dem Training kennen. Trennung und Ähnlichkeitsprüfung senken das Risiko, schließen es aber nicht aus.

## Tempo

Was den heutigen Kern schnell macht, gilt als Anforderung, der Weg dorthin ist frei:

1. Die Warteschlange liegt im Speicher. Eine Antwort ändert nur den einen Eintrag, neu aufgebaut wird erst nach anderen Änderungen oder am nächsten Tag.
2. Die Datenbank bleibt offen, schreibt gebündelt und nutzt vorbereitete Abfragen und Indizes.
3. Lange Arbeiten laufen nicht auf dem Hauptthread.

An drei Stellen können wir besser werden:

| Heute | Neu |
| --- | --- |
| Statistik lädt Karten und Antworten in den Speicher und berechnet alle Diagramme | Nur die Werte berechnen, die das iPhone zeigt |
| Die Widgets rufen den Stapelbaum achtmal ab, einmal je Tag | Alle acht Tage in einem Durchgang |
| Für den Sync startet ein Server auf dem iPhone | Beide Dateien direkt zusammenführen |

**Ausgangswerte:** Auf dem Mac gibt es Messungen mit 3.780 Karten: Suche über alles 20 ms, beim zweiten Mal 3 ms, Karte rendern 6 ms. Für das iPhone fehlen Werte, sie entstehen in Etappe 0.

**Grenze:** Auf demselben iPhone darf kein gemessener Weg mehr als 10 % langsamer sein als heute, mit 4.000 und mit 50.000 Karten. Geprüft wird das nach jeder Etappe.

## Etappen

Bis Etappe 6 bleibt die jetzige iPhone-App benutzbar. Jede Etappe endet mit dem Vergleich unten und ihrer eigenen Prüfung.

### Nach jeder Etappe: Vergleich mit der aktuellen App

Die aktuelle App-Version mit Ankis Kern ist der Maßstab. Sie wird in Etappe 0 als eigener Git-Stand festgehalten. Erscheint zwischendurch eine neue Version, wird sie der neue Maßstab und einmal frisch gemessen.

Beide Fassungen laufen als Release auf demselben iPhone, mit denselben Testsammlungen und Abläufen:

| | Gemessen wird | Bestanden, wenn |
| --- | --- | --- |
| **Tempo** | Start, Stapel öffnen, nächste Karte, antworten, widerrufen, suchen, Statistik, Import, Sync | höchstens 10 % langsamer als die aktuelle App |
| **Speicher** | Spitze beim Lernen, bei der Statistik und beim Import, dazu die Größe der App | höchstens 10 % mehr |
| **Lernplanung** | Reihenfolge, Zahlen, Fälligkeiten, Gedächtniswerte | gleich, zufällige Streuung im selben erlaubten Bereich |
| **Anzeige** | Bildvergleich der wichtigsten Seiten und Testkarten, hell und dunkel | keine sichtbare Abweichung |
| **Daten** | Karten, Antworten und Medien vorher und nachher, Ankis Datenbankprüfung | nichts verloren, keine Fehler |

- Je Messung zehn Läufe im Wechsel zwischen beiden Fassungen, es zählt der Median und der langsamste Lauf. Das iPhone ist dabei geladen und nicht heiß.
- Unterschiede unter 5 ms zählen nicht als langsamer, die merkt niemand.
- Geprüft wird, was bis dahin fertig ist, und alles aus früheren Etappen noch einmal.
- Zusätzlich zählt der Vergleich mit der vorigen Etappe, damit sich kleine Verluste nicht aufsummieren.
- Ein Skript startet alles und schreibt die Ergebnisse nach `docs/messungen/etappe-N.md`.
- Zum Schluss lernst du selbst kurz mit einer Kopie deiner Sammlung. Ob es sich gleich anfühlt, misst kein Skript.

**Nicht bestanden heißt: Die nächste Etappe beginnt nicht.** Erst wird behoben oder du entscheidest ausdrücklich, dass die Abweichung in Ordnung ist.

### Etappe 0: Maßstab

- Testsammlungen erzeugen: klein, 4.000 und 50.000 Karten, dazu Sonderfälle wie Unterstapel, Auswahlstapel, Zeitumstellung und alte Anki-Dateien. Keine echten Karten im Repo.
- Ankis Kern spielt feste Abläufe durch und speichert die Ergebnisse als Vergleichsdaten.
- Tempo und Speicher auf einem echten iPhone messen: Start, Stapel öffnen, antworten, suchen, Statistik, Import, Sync.
- Den Stand der aktuellen App als Maßstab festhalten und das Skript für den Vergleich nach jeder Etappe bauen.
- Das Vergleichswerkzeug bindet Ankis Kern ein. Es liegt deshalb im Karto-Repo und wird nie ausgeliefert.
- Parallel bei Ankitects nach einer Ausnahme oder bezahlten Lizenz fragen. Eine Zusage würde den Umbau ersparen.

**Fertig, wenn:** zwei Läufe mit Ankis Kern dieselben Vergleichsdaten ergeben, die aktuelle App gegen sich selbst besteht und die Messwerte in `docs/messungen/etappe-0.md` stehen.

### Etappe 1: Trennschicht in Swift

- Eigene Swift-Typen für Karte, Stapel, Optionen, Statistik und Antwort ersetzen die `Anki_…`-Typen in den geteilten Dateien.
- Eine Schnittstelle `LearningCore` beschreibt, was die App vom Kern braucht. Vorerst steckt überall noch Ankis Kern dahinter.
- Alles, was nur der Mac braucht, wandert aus den geteilten Dateien heraus.

**Fertig, wenn:** kein geteilter Code mehr `AnkiCore` importiert, außer dem Adapter, und alle Tests auf Mac und iPhone unverändert bestehen.

### Etappe 2: Prototyp und Entscheidung

- `KartoCore` öffnet eine Sammlung, zeigt Stapel mit Zahlen, liefert die nächste Karte und speichert Antworten mit FSRS.
- Lernschritte, Tageslimits, Tageswechsel und Widerrufen gehören dazu.
- Verglichen wird mit Ankis Kern über 10.000 Antworten je Testsammlung.

**Fertig, wenn:**
- Zahlen, Reihenfolge, Fälligkeiten und Gedächtniswerte übereinstimmen. Zufällige Streuung ist dabei ausgeschaltet, mit Streuung liegt jeder Wert im selben erlaubten Bereich.
- Anki die gespeicherte Sammlung ohne Fehler öffnet und prüft.
- Die Tempogrenze hält.

**Hier fällt die Entscheidung.** Bleiben Abweichungen, die sich nicht erklären oder beheben lassen, stoppen wir. Bis dahin ist nur die Trennschicht in der App, und die nützt auch so.

### Etappe 3: Voller Lernumfang

- Alle Reihenfolgen, Zurückstellen, Problemkarten, Markieren, Aussetzen, Löschen, „Von vorn lernen“
- Ruhigere Tage, Höchstintervall und die übrigen Stapeloptionen, auch die Planung ohne FSRS für übernommene Stapel
- Zusätzliche Lernrunden, Prüfungstermin und Schlussrunde
- Kartenvorlagen mit Bedingungen, Lücken, Bild abdecken, Ton, Sprachausgabe und getippten Antworten

**Fertig, wenn:** alle Abläufe aus `MobileTests` und den geteilten Tests mit `KartoCore` bestehen und gerenderte Testkarten denselben Inhalt zeigen.

### Etappe 4: Suche, Statistik, Archiv, Widgets

- Suche nach Text, Stapel, Tag und Status, dazu Verknüpfungen mit „und“, „oder“ und „nicht“. Ankis seltenere Suchbefehle melden verständlich, dass es sie auf dem iPhone nicht gibt. Eine Suche in einem übernommenen Auswahlstapel bleibt erhalten.
- Statistik, Serie, Vorschau der nächsten zwei Wochen und Widgets

**Fertig, wenn:** die Zahlen auf allen Testsammlungen mit Ankis Kern übereinstimmen.

### Etappe 5: Import, Export, Sicherung

- `.apkg` und `.colpkg` lesen, alte und neue Fassung. Neuere Dateien sind mehr als ZIP und SQLite: Die Sammlung ist mit Zstandard gepackt, Einstellungen liegen binär darin.
- `.colpkg` schreiben, dazu Sicherungen und Zurückholen
- Unbekannte Felder unverändert behalten, damit nichts verloren geht, wenn Anki sein Format erweitert
- „Beispiel laden“ legt Stapel, Notizen und Karten an. Mehr Anlegen braucht das iPhone nicht
- Beschädigte und manipulierte Dateien ablehnen, ohne die Sammlung anzufassen

**Fertig, wenn:** Hin- und Rückweg über Anki für Karten, Lernstand, Statistik, Optionen und Medien verlustfrei ist.

### Etappe 6: Sync

Heute legt Karto die Sammlung als Datei in iCloud oder Google Drive und führt sie über Ankis Sync-Server auf dem Gerät zusammen. Künftig vergleicht `KartoCore` beide Dateien direkt, nach denselben Regeln. Speicherort, Dateiaufbau und Dateinamen in der Cloud bleiben, wie sie sind.

- Die neuere Änderung gewinnt je Karte, Notiz und Stapel. Antworten beider Seiten bleiben alle erhalten, Löschungen werden übertragen.
- Nach jedem Abgleich muss der Mac mit Ankis Kern weiterarbeiten können. Dafür müssen auch Ankis Änderungszähler stimmen.
- Archiv, Prüfungstermine und doppelte IDs behandelt `SyncRun` schon heute selbst, das bleibt.
- Medien kommen als eigener Schritt nach den Karten.

**Das ist der riskanteste Teil, denn Fehler kosten Lernstand.** Vor jedem ersten Abgleich mit dem neuen Kern entsteht eine Sicherung.

**Fertig, wenn:** alle vorhandenen Sync-Tests mit Mac (Anki) gegen iPhone (`KartoCore`) bestehen, dazu 1.000 zufällige Abläufe mit zwei Geräten und Abbrüchen mittendrin, ohne eine verlorene Antwort.

### Etappe 7: Umstellen und veröffentlichen

1. ~~Zwei Wochen Probelauf~~ Ersetzt durch Simulation (Entscheidung vom 16.12.2026): beide Kerne lernen dieselbe komplexe Sammlung mit 100.000 Karten, mehrere zufällige Abläufe über je 40 Lerntage mit Pausen. Echte Zufallsauswahl prüft ein Chi-Quadrat-Test (`Vergleich/Zufallsprobe.swift`). Ergebnis in `docs/messungen/etappe-7.md`.
2. Erledigt: `AnkiCore` ist aus dem iPhone-Ziel. Im fertigen Programm nennen nur Dateinamen und eigene Hinweistexte Anki. Beim ersten Öffnen nach der Umstellung entsteht eine Sicherung.
3. Ähnlichkeitsprüfung der beiden Codebasen, dann ein kurzer Blick von jemandem mit Lizenzwissen.
4. Lizenzhinweise, README und Website anpassen. „Enthält Anki“ verschwindet auf dem iPhone, „Kompatibel mit Anki-Dateien“ und der Hinweis auf die fehlende Verbindung zu Anki bleiben.
5. Einreichen.

## Was auf dem iPhone nicht neu gebaut wird

Diese Funktionen braucht nur der Mac: Karten und Notiztypen bearbeiten, CSV, Datenbankprüfung, Optimieren der FSRS-Werte, Übernahme eines ganzen Anki-Profils. Auf dem iPhone bleiben sie weg; im Kern sind sie inzwischen für den Mac ergänzt (`PLAN-KERN-MAC.md`, Messungen in `docs/messungen/mac.md`). Auf dem Mac optimierte Werte kommen über den Sync mit und gelten auch auf dem iPhone.

## Risiken

| Risiko | Gegenmittel |
| --- | --- |
| Lernplanung weicht in Sonderfällen ab | Vergleich mit Ankis Kern, Entscheidung nach Etappe 2 |
| Sync beschädigt den Lernstand | Sicherung vorab, Zufallstests, kein Umstellen vor Etappe 7 |
| Anki ändert sein Dateiformat | Unbekannte Felder behalten, Vergleichstests bei jedem Anki-Update |
| Neuer Code ähnelt Ankis zu stark | Getrennte Rollen, Ähnlichkeitsprüfung, `HERKUNFT.md` |
| Zwei Kerne pflegen | Gemeinsame Tests. Später kann auch der Mac auf `KartoCore` wechseln |

## Offene Entscheidungen

1. Entschieden am 16.12.2026: Die iPhone-App wird offen unter AGPL-3.0-or-later, `KartoCore` unter MIT.
2. Wer schreibt Ankitects an? Ein Entwurf lässt sich hier vorbereiten, abschicken musst du ihn.
