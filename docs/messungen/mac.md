# Mac: KartoCore mit Bearbeiten, Export, Statistik und Prüfung

Gemessen am 16.12.2026 am Mac (M2 Pro) auf Basis von [PLAN-KERN-MAC.md](https://github.com/derechtemilan/karto/blob/0b1339c/PLAN-KERN-MAC.md). `KartoCore` (`mac`, Commit `f38c13b`, 460 Rust-Tests bestanden) deckt jetzt auch den vollen Mac-Umfang ab: Notizen, Tags, Notiztypen, Medien, Bild abdecken, CSV, `.apkg`/Text-Export, volle Statistik, Optimieren, Datenbankprüfung und -reparatur, Momentaufnahme, Fortschritt und Abbrechen.

Die Mac-App spricht nur noch über `App/Core/EditingCore.swift` mit dem Kern. Dahinter stehen `AnkiEditing.swift` und `KartoEditing.swift`. Die Testapp „Karto Kern“ (`KartoKernMac`, Kennung `app.karto.kern.mac`) enthält keinen Code von Anki (27 MB statt 145 MB), Sync und Updates sind dort aus. Die veröffentlichte Mac-App bleibt bis nach dem Probebetrieb unverändert auf Ankis Kern.

## Qualität

Vergleich auf Kopien derselben künstlichen Testsammlungen mit 300 (`klein`), 4.000 (`mittel`) und 50.000 (`gross`) Karten (`Vergleich/Umfang.swift`, `Vergleich/Bearbeiten.swift`, `Vergleich/SyncZufall.swift`).

| Prüfung | Umfang | Abweichungen |
| --- | --- | --- |
| Bearbeiten, 4.000 Karten (`mittel`) | 914.049 | 0 |
| Bearbeiten, 300 Karten, 200 Runden, Saat 4242 (`klein`) | 286.530 | 0 |
| Widerrufen und Wiederholen | 696.489 | 0 |
| Textdateien (CSV-Import und Textexport) | 274.449 | 0 |
| Pakete in beide Richtungen (`.apkg`) | 173.292 | 0 |
| Datenbankprüfung und Reparatur, 23 Fälle | 28.316 | 0 |
| Statistik, Kartendetails, Optimieren | 887 | 0 |
| Stapel und Optionen | 80.653 | 0 |
| Kartenbild | 431 | 0 |
| Suche, Reihenfolge, Statistik und Widgets (`klein`) | 1.114 | 0 |
| Sync, beide mit KartoCore (`kk`) | 200 Abläufe | 0 Fehler |
| Sync, KartoCore und Anki (`ka`) | 8 Abläufe | 0 Fehler |
| Sync, Anki und KartoCore (`ak`) | 8 Abläufe, 152 Abgleiche, 12 Abbrüche, 15 untergegangene Stände | 0 Fehler |

Zusammen sind das **2.456.118 Einzelvergleiche** ohne ungeklärte Abweichung.

## Tempo am Mac

Gemessen mit `testTempoBearbeiten` (Stand `f38c13b`, Median aus 5 Läufen in ms, je Zelle Anki / KartoCore). Grenze wie bisher: höchstens 10 % und zugleich mehr als 5 ms langsamer als Anki. Kein Wert überschreitet die Grenze.

| Aktion | 4.000 Karten (`mittel`) | 50.000 Karten (`gross`) |
| --- | --- | --- |
| Datenbank prüfen | 97,1 / 28,7 | 1.360,6 / 379,1 |
| Paket mit Lernstand (`.apkg`) | 96,1 / 30,5 | 907,2 / 252,1 |
| Text mit 10.000 Zeilen importieren | 275,9 / 51,1 | 302,5 / 64,8 |
| Analyse (alle Stapel) | 16,0 / 6,8 | 90,4 / 23,0 |
| Text ausgeben | 4,6 / 2,3 | 56,4 / 28,7 |
| Optimieren | 133,8 / 19,3 | 257,9 / 190,4 |
| Feld im Notiztyp dazu | 10,3 / 7,2 | 136,6 / 123,0 |
| 1.000 Notizen speichern | 76,1 / 18,1 | 71,3 / 19,3 |
| 1.000 Notizen anlegen | 21,2 / 7,9 | 23,7 / 10,1 |
| 1.000 Notizen taggen | 2,4 / 2,8 | 2,3 / 2,7 |
| 200 Karten: Fälligkeit setzen | 1,4 / 1,9 | 2,7 / 3,1 |
| Eine Notiz speichern | 0,3 / 0,1 | 0,3 / 0,2 |
| Kartendetails | 0,1 / 0,1 | 0,4 / 0,4 |
| Vorschau | 0,4 / 0,2 | 0,4 / 0,2 |
| CSS ändern | 0,4 / 0,2 | 0,3 / 0,1 |

## App-Tests auf Mac und iPhone

| Suite | Kern | Ergebnis |
| --- | --- | --- |
| Mac (`KartoTests`, 208 Tests, 42 nur auf Wunsch) | Ankis Kern | 0 Fehler (401 s) |
| Mac (`KartoTests`, 208 Tests, 42 nur auf Wunsch) | KartoCore (`TEST_RUNNER_KARTO_KERN=karto`) | 0 Fehler (242 s) |
| iPhone (`KartoMobileTests`, 10 Tests, Simulator) | KartoCore (Multi-Plattform-Framework) | 0 Fehler (8,6 s) |
| iPhone-Gerätebau (`KartoMobile`, `generic/platform=iOS`) | KartoCore | gebaut ohne Fehler |
| Kern-Tests (`cargo test` in KartoCore) | KartoCore | 460 bestanden, 0 Fehler |

## Gewollte Unterschiede zu Anki

- KartoCore hält den Höchstabstand auch nach „Nochmal“ ein.
- Leere Karten zeigen einen Hinweis statt einer leeren Seite.
- Steht der Stapel in einer Spalte der Textdatei, gilt er. Mit Ankis Kern hielt die App ihn für ein Feld.
- Das Entfernen des Tags `::b` trifft auch `blank::b`.
- Vorlagen für Ankis Kartenliste bleiben beim Umbenennen eines Felds leer.
- Ein verlorener Notiztyp behält bei der Reparatur seine Kennung.

## Gefunden und behoben im Abschlusstest

- **Bild abdecken mit entfernten Feldern (`279c89f`, `f38c13b`):** Die vier Rollen (`Flächen`, `Bild`, `Überschrift`, `Rückseite`) werden nur dann über ihr Feld-`tag` zugeordnet, wenn alle vier `tag`-Werte `0..3` vorhanden sind; fehlt einer, fallen alle vier nach dem Alles-oder-Nichts-Prinzip auf die festen Plätze `0..3` zurück.
- **Textexport ohne unnötiges `fsync` (`279c89f`):** `textExport` schreibt weiter atomar per Umbenennen, wartet aber nicht auf die Platte (von 17 ms auf 2,3 ms bei 4.000 Karten).
- **Widget-Vergleich über Tageswechsel (`Vergleich/Umfang.swift`):** `testSuchen` ruft nach `open()` einmal `tree(at: .now)` auf, damit beide Kerne einen offenen Tageswechsel (`lastUnburied`) abschließen, bevor der Test neue Karten für heute zurückstellt.
- **iPhone-Projektdatei (`project.yml`):** Die reinen Mac-Dateien `App/Store/Editing.swift` und `App/Store/ShelfNaming.swift` aus dem iPhone-Ziel ausgeschlossen und `Mobile/Resources/Settings.bundle/Lizenzen.plist` auf den neuen Abhängigkeitsstand gebracht (50 Lizenztexte für 76 Bausteine).

## Lizenz und Ähnlichkeit

Alle neuen Module in `KartoCore` wurden im Reinraum nach `docs/ETAPPE-MAC.md` ohne Zugriff auf `vendor/anki` oder `Packages/AnkiCore` geschrieben. Sämtliche direkten und indirekten Rust-Abhängigkeiten stehen unter freizügigen Lizenzen (MIT, Apache-2.0, BSD, Zlib, Unicode-3.0, CC0/Unlicense).

Ähnlichkeitsprüfung (`scripts/aehnlichkeit.py`) über ganz `KartoCore/src` gegen `vendor/anki/rslib/src`:
- **Wörtlich gleich (ab 20 Elementen):** 16 Stellen, 342 von 196.667 Elementen (**0,2 %**).
- **Gleich gebaut, Namen egal (ab 40 Elementen):** 58 Stellen, 2.646 von 196.667 Elementen (**1,3 %**).
