# Etappe 0: Maßstab

Gemessen am 15.12.2026 auf einem iPhone 14 Pro, Release, Stand `kern-basis` (Version 1.2 mit Ankis Kern). Zeiten in Millisekunden, Median aus zehn Läufen, beim Antworten aus 60.

| Weg | 4.000 Karten | 50.000 Karten |
| --- | --- | --- |
| Sammlung einlesen | 44,7 | 353,9 |
| Speicher beim Einlesen (MB) | 43,7 | 75,3 |
| Öffnen | 6,4 | 12,2 |
| Stapel laden | 0,7 | 9,4 |
| Lernen starten | 9,1 | 7,6 |
| Antwort zeigen | 0,1 | 0,1 |
| Bewerten bis nächste Karte | 1,5 | 10,3 |
| Widerrufen | 1,4 | 10,1 |
| Speicher beim Lernen (MB) | 49,2 | 82,1 |
| Suche alles | 1,4 | 24,1 |
| Suche Wort | 0,8 | 10,5 |
| Suche Stapel | 0,5 | 0,9 |
| Suche heute fällig | 0,5 | 7,8 |
| Statistik | 5,5 | – |
| Widgets | 10,7 | – |
| Speicher bei der Statistik (MB) | 49,2 | – |
| Sync, erstes Mal | 538,2 | – |
| Sync, kleine Änderung | 462,1 | – |

## Lernablauf

Ankis Kern gegen sich selbst, gleicher Ablauf zweimal hintereinander auf dem Mac:

- 50.000 Karten, 900 Antworten: alles gleich.
- 4.000 Karten, 817 Antworten: 18 Karten in anderer Reihenfolge, 10 Karten mit anderem Stand.
- 300 Karten, 157 Antworten: 3 Karten in anderer Reihenfolge.

Der Grund sind Lernschritte: Wann eine Karte wiederkommt, hängt an der Sekunde der Antwort. Für Etappe 2 lernen deshalb beide Kerne im selben Moment, siehe `Vergleich/Gleichschritt.swift`.

## Testsammlungen

Erzeugt mit `Vergleich/Testsammlung.swift` aus festen Startwerten: 300, 4.000 und 50.000 Karten mit zusammen rund 144.000 Antworten über 400 Tage, zwei Profile, Ober- und Unterstapel, einfache, doppelseitige und Lückenkarten. Keine echten Karten.

Nicht abgedeckt: alte Anki-Dateien und die Zeitumstellung. Beides gehört zu Etappe 5 und zu den Tests von `KartoCore`.
