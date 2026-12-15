# Etappe 2: Prototyp mit KartoCore

Gemessen am 15.12.2026 auf einem iPhone 14 Pro, Release, gleicher Aufbau wie in Etappe 1.

## Tempo

**Was `KartoCore` übernimmt, ist überall mindestens so schnell wie vorher. Bei 50.000 Karten dauert eine Antwort bis zur nächsten Karte 1,1 statt 9,9 ms.**

| Sammlung | Weg | Maßstab | Neu | Unterschied | Längster Lauf alt/neu | |
| --- | --- | --- | --- | --- | --- | --- |
| mittel | Sammlung einlesen | 73,5 ms | 64,1 ms | -13 % | 79 / 66 | ok |
| mittel | Speicher beim Einlesen | 42,5 MB | 42,9 MB | +1 % | 45 / 43 | ok |
| mittel | Öffnen | 3,3 ms | 3,6 ms | +9 % | 6 / 6 | ok |
| mittel | Stapel laden | 0,8 ms | 0,1 ms | -82 % | 1 / 0 | ok |
| mittel | Lernen starten | 8,1 ms | 7,2 ms | -11 % | 14 / 10 | ok |
| mittel | Antwort zeigen | 0,1 ms | 0,1 ms | +11 % | 0 / 0 | ok |
| mittel | Bewerten bis nächste Karte | 1,5 ms | 0,5 ms | -70 % | 4 / 1 | ok |
| mittel | Widerrufen | 1,5 ms | 0,5 ms | -68 % | 4 / 1 | ok |
| mittel | Speicher beim Lernen | 47,9 MB | 47,7 MB | -0 % | 50 / 48 | ok |
| mittel | Suche alles | 1,6 ms | 4,4 ms | +166 % | 2 / 10 | ok |
| mittel | Suche Wort | 0,9 ms | 3,6 ms | +315 % | 1 / 6 | ok |
| mittel | Suche Stapel | 0,5 ms | 2,9 ms | +486 % | 1 / 4 | ok |
| mittel | Suche heute fällig | 0,5 ms | 2,9 ms | +458 % | 1 / 4 | ok |
| mittel | Statistik | 5,9 ms | 9,0 ms | +52 % | 54 / 66 | ok |
| mittel | Widgets | 11,8 ms | 9,9 ms | -15 % | 91 / 97 | ok |
| mittel | Speicher bei der Statistik | 49,0 MB | 47,9 MB | -2 % | 51 / 48 | ok |
| gross | Sammlung einlesen | 320,1 ms | 291,9 ms | -9 % | 1041 / 308 | ok |
| gross | Speicher beim Einlesen | 74,7 MB | 73,6 MB | -1 % | 75 / 74 | ok |
| gross | Öffnen | 11,4 ms | 7,4 ms | -35 % | 16 / 8 | ok |
| gross | Stapel laden | 8,7 ms | 0,7 ms | -92 % | 11 / 1 | ok |
| gross | Lernen starten | 7,5 ms | 6,5 ms | -13 % | 17 / 12 | ok |
| gross | Antwort zeigen | 0,1 ms | 0,1 ms | +0 % | 0 / 0 | ok |
| gross | Bewerten bis nächste Karte | 9,9 ms | 1,1 ms | -89 % | 14 / 3 | ok |
| gross | Widerrufen | 9,8 ms | 1,1 ms | -89 % | 11 / 1 | ok |
| gross | Speicher beim Lernen | 81,3 MB | 78,9 MB | -3 % | 81 / 79 | ok |
| gross | Suche alles | 24,5 ms | 29,9 ms | +22 % | 28 / 40 | zu langsam |
| gross | Suche Wort | 10,8 ms | 16,1 ms | +49 % | 12 / 17 | zu langsam |
| gross | Suche Stapel | 0,9 ms | 4,0 ms | +362 % | 1 / 5 | ok |
| gross | Suche heute fällig | 8,2 ms | 13,4 ms | +64 % | 8 / 14 | zu langsam |
| gross | Statistik | 73,4 ms | 79,8 ms | +9 % | 196 / 200 | ok |
| gross | Widgets | 140,0 ms | 87,9 ms | -37 % | 143 / 92 | ok |
| gross | Speicher bei der Statistik | 181,2 MB | 179,3 MB | -1 % | 187 / 187 | ok |

Die drei Werte über der Grenze sind Suchen. Dafür springt im Prototyp noch Ankis Kern ein: `KartoCore` schließt die Sammlung, Ankis Kern sucht, `KartoCore` öffnet sie wieder. Das entfällt mit Etappe 4. Über denselben Umweg laufen Statistik, Widgets, Import und Stapeloptionen. Sync ist in der Testfassung ausgeschaltet und nicht gemessen.

## Qualität

Beide Kerne lernen dieselbe Sammlung im selben Moment, über viele nachgestellte Tage (`Vergleich/Gleichschritt.swift`). Dabei wechseln alle Reihenfolgen, FSRS an und aus, Lernschritte, Limits, ruhigere Wochentage, Problemkarten und Auswahlstapel. Dazwischen wird widerrufen, wiederholt, markiert, zurückgestellt und ausgesetzt, mit Denkpausen.

**37.743 Antworten, keine einzige Abweichung.** Die kleine Sammlung lief zweimal, weil 300 Karten in einem Lauf keine 10.000 Antworten hergeben.

| | 300 Karten, 400 Tage | 300 Karten, 750 Tage | 4.000 Karten, 40 Tage | 50.000 Karten, 12 Tage |
| --- | --- | --- | --- | --- |
| Antworten gegeben | 6.285 | 7.286 | 13.983 | 10.189 |
| **Tage mit Abweichung** | 0 | 0 | 0 | 0 |
| Tage nach Gleichstand neu angesetzt | 89 | 104 | 0 | 3 |
| Nächste Karte | 7.428 / 7.428 | 8.856 / 8.856 | 14.860 / 14.860 | 10.703 / 10.703 |
| Knöpfe | 6.622 / 6.622 | 7.682 / 7.682 | 14.716 / 14.716 | 10.691 / 10.691 |
| Kartendaten | 6.622 / 6.622 | 7.682 / 7.682 | 14.716 / 14.716 | 10.691 / 10.691 |
| Kartenbild | 1.743 / 1.743 | 2.176 / 2.176 | 3.021 / 3.021 | 2.151 / 2.151 |
| Stapelzahlen | 8.520 / 8.520 | 13.297 / 13.297 | 5.590 / 5.590 | 12.245 / 12.245 |
| Zahlen für später | 800 / 800 | 1.500 / 1.500 | 80 / 80 | 24 / 24 |
| Karten in der Datei | 120.000 / 120.000 | 225.000 / 225.000 | 160.000 / 160.000 | 600.000 / 600.000 |
| Antworten in der Datei | 1.623.371 / 1.623.371 | 4.099.187 / 4.099.187 | 703.617 / 703.617 | 1.657.816 / 1.657.816 |
| Notizen in der Datei | 92.400 / 92.400 | 173.250 / 173.250 | 123.120 / 123.120 | 461.544 / 461.544 |
| Stapel in der Datei | 3.197 / 3.197 | 5.841 / 5.841 | 1.037 / 1.037 | 2.421 / 2.421 |

Die Zahlen sind gleich / verglichen. „Gleichstand“: Zwei Lernkarten sind in derselben Sekunde fällig. Welche Anki zuerst zeigt, hängt davon ab, wie SQLite die Tabelle durchläuft. Für den Lernplan ist das ohne Bedeutung. Der Tag wird dann neu angesetzt.

Ankis Datenbankprüfung meldet bei den Dateien von `KartoCore` nichts, was sie nicht auch bei Ankis eigenen meldet.

Auf dem iPhone bestehen 7 von 7 App-Tests mit `KartoCore`. Der Kern selbst hat 93 Tests.

Mac: 127 Tests, 103 bestanden, 23 laufen nur auf Wunsch, einer ist gescheitert: `testArchiveSurvivesNewerSettingsElsewhere`. Er wackelt auch ohne den Umbau. Je 60 Läufe gleichzeitig: Maßstab 3-mal gescheitert, neue Fassung 2-mal. Archivierte Stapel können nach dem Sync selten wieder aktiv sein, das steckt schon in der jetzigen App.

## Was der Vergleich gefunden hat

Alle Abweichungen der ersten Läufe hatten eine klare Ursache, fast immer eine Lücke oder einen Fehler in unserer Beschreibung des Verhaltens. Beispiele: Widerrufen stellt auch die Änderungszeit wieder her, Markieren baut die Warteschlange nicht neu auf, und eine beantwortete Lernkarte wird noch mit dem alten Zeitpunkt einsortiert. Das Letzte fiel erst auf, als zwischen den Antworten echte Zeit verging. Alle Punkte stehen in `docs/VERHALTEN.md` im Repo KartoCore.

## Lizenz

- `fsrs` 6.6.2 (BSD-3) zieht `priority-queue` nach, und das steht unter LGPL oder MPL. Gebraucht wird es nur für eine Simulation, die Karto nicht nutzt. `KartoCore` ersetzt es durch 79 eigene Zeilen. `cargo deny` findet danach nur freie Lizenzen.
- Ähnlichkeit mit Ankis Kern (`scripts/aehnlichkeit.py`): eine wörtlich gleiche Stelle mit 21 von 43.682 Wörtern, eine Einzeiler-Abfrage. Gleich gebaut, wenn man alle Namen weglässt: 2,3 %, kurze übliche Muster. Das ersetzt nicht die Prüfung vor der Veröffentlichung.

## Grenzen des Prototyps

- Die App enthält noch Ankis Kern und darf deshalb **nicht** in den App Store. Sie ist nur für das eigene Gerät.
- Nach einem Umweg über Ankis Kern lässt sich die letzte Antwort nicht mehr widerrufen, zum Beispiel wenn man mitten im Lernen die App verlässt.
- Nicht verglichen: Auswahlstapel ohne gezählte Antworten, Karten ohne gespeicherte Gedächtniswerte aus alten Sammlungen, Sommerzeit auf dem Gerät, eine echte Sammlung.
- Alle Testkarten sind erfunden und einfach gebaut. Ungewöhnliche Vorlagen kommen in Etappe 3.

## Entscheidung

Die Bedingungen aus dem Plan sind erfüllt: Zahlen, Reihenfolge, Fälligkeiten und Gedächtniswerte stimmen überein, Anki öffnet und prüft die Dateien ohne Fehler, und beim Lernen hält die Tempogrenze. **Aus technischer Sicht spricht alles fürs Weitermachen mit Etappe 3.** Die Entscheidung liegt bei Milan.
