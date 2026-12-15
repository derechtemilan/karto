# Etappe 1: Trennschicht

Gemessen am 15.12.2026 auf einem iPhone 14 Pro, Release. Je drei Durchgänge im Wechsel mit dem Maßstab, jeder Wert je Durchgang aus zehn Läufen, beim Antworten aus 60. „mittel“ sind 4.000 Karten, „gross“ 50.000.

**Bestanden: kein Wert über der Grenze.**

| Sammlung | Weg | Maßstab | Neu | Unterschied | Längster Lauf alt/neu | |
| --- | --- | --- | --- | --- | --- | --- |
| mittel | Sammlung einlesen | 50,7 ms | 47,5 ms | -6 % | 56 / 58 | ok |
| mittel | Speicher beim Einlesen | 43,9 MB | 44,1 MB | +1 % | 44 / 44 | ok |
| mittel | Öffnen | 2,9 ms | 2,8 ms | -1 % | 5 / 3 | ok |
| mittel | Stapel laden | 0,7 ms | 0,7 ms | +1 % | 1 / 1 | ok |
| mittel | Lernen starten | 6,8 ms | 6,9 ms | +1 % | 19 / 10 | ok |
| mittel | Antwort zeigen | 0,1 ms | 0,1 ms | +0 % | 0 / 0 | ok |
| mittel | Bewerten bis nächste Karte | 1,4 ms | 1,4 ms | +6 % | 3 / 4 | ok |
| mittel | Widerrufen | 1,4 ms | 1,4 ms | +4 % | 3 / 4 | ok |
| mittel | Speicher beim Lernen | 49,4 MB | 49,4 MB | +0 % | 49 / 50 | ok |
| mittel | Suche alles | 1,5 ms | 1,5 ms | +0 % | 2 / 2 | ok |
| mittel | Suche Wort | 0,8 ms | 0,8 ms | -1 % | 2 / 2 | ok |
| mittel | Suche Stapel | 0,5 ms | 0,5 ms | +0 % | 1 / 1 | ok |
| mittel | Suche heute fällig | 0,5 ms | 0,5 ms | -2 % | 1 / 1 | ok |
| mittel | Statistik | 5,6 ms | 5,6 ms | +0 % | 71 / 52 | ok |
| mittel | Widgets | 10,8 ms | 10,9 ms | +1 % | 52 / 75 | ok |
| mittel | Speicher bei der Statistik | 50,0 MB | 50,1 MB | +0 % | 50 / 50 | ok |
| mittel | Sync, erstes Mal | 537,8 ms | 525,9 ms | -2 % | 546 / 550 | ok |
| mittel | Sync, kleine Änderung | 440,9 ms | 440,5 ms | -0 % | 450 / 482 | ok |
| gross | Sammlung einlesen | 282,7 ms | 257,4 ms | -9 % | 318 / 342 | ok |
| gross | Speicher beim Einlesen | 74,7 MB | 74,8 MB | +0 % | 75 / 75 | ok |
| gross | Öffnen | 10,8 ms | 10,7 ms | -0 % | 11 / 11 | ok |
| gross | Stapel laden | 8,2 ms | 8,2 ms | -0 % | 9 / 8 | ok |
| gross | Lernen starten | 6,6 ms | 6,3 ms | -4 % | 16 / 17 | ok |
| gross | Antwort zeigen | 0,1 ms | 0,1 ms | +0 % | 0 / 0 | ok |
| gross | Bewerten bis nächste Karte | 9,2 ms | 9,2 ms | -0 % | 13 / 11 | ok |
| gross | Widerrufen | 9,0 ms | 9,1 ms | +1 % | 10 / 10 | ok |
| gross | Speicher beim Lernen | 81,1 MB | 81,2 MB | +0 % | 81 / 81 | ok |
| gross | Suche alles | 22,5 ms | 22,2 ms | -1 % | 25 / 25 | ok |
| gross | Suche Wort | 9,9 ms | 9,8 ms | -1 % | 11 / 11 | ok |
| gross | Suche Stapel | 0,8 ms | 0,8 ms | -1 % | 1 / 1 | ok |
| gross | Suche heute fällig | 7,5 ms | 7,4 ms | -1 % | 8 / 8 | ok |
| gross | Statistik | 67,1 ms | 66,8 ms | -0 % | 169 / 169 | ok |
| gross | Widgets | 129,8 ms | 128,0 ms | -1 % | 143 / 143 | ok |
| gross | Speicher bei der Statistik | 184,5 MB | 190,4 MB | +3 % | 191 / 191 | ok |
| gross | Sync, erstes Mal | 1698,5 ms | 1628,7 ms | -4 % | 1763 / 1639 | ok |
| gross | Sync, kleine Änderung | 859,2 ms | 743,0 ms | -14 % | 1097 / 758 | ok |

## Qualität

- Mac: 127 Tests, 108 ausgeführt und bestanden, 19 laufen nur auf Wunsch. In den Tests haben sich nur Typ- und Feldnamen geändert, keine Erwartungen.
- iPhone: 7 von 7 App-Tests bestanden.
- Lernablauf mit 50.000 Karten: alle 900 Antworten, 50.000 Karten und 133.375 Verlaufszeilen gleich. Bei den kleineren Sammlungen gab es so viele Unterschiede wie beim Maßstab gegen sich selbst.
- App-Größe unverändert, 77 MB samt Testpaket.

Geteilter Code importiert `AnkiCore` nicht mehr, nur noch der Ordner `App/Core/Anki`. Dort liegt bis Etappe 6 auch `SyncRun`, weil der Sync ganz über Ankis Kern läuft.

Nicht gemacht: ein automatischer Bildvergleich der Seiten. Die Oberfläche selbst wurde nicht verändert.
