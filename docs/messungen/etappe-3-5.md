# Etappe 3 bis 5: Lernumfang, Suche, Statistik, Dateien

Gemessen am 15.12.2026. Die orange Fassung „Karto Kern“ enthält Ankis Kern nicht mehr, auch nicht als Rückfall. Es fehlt nur der Sync (Etappe 6).

**Offen: die Messung auf dem iPhone 14 Pro.** Das Gerät war nicht da. Tempo steht hier für den Mac und den Simulator. Der Simulator taugt für den Vergleich beider Fassungen, nicht für absolute Zeiten am Gerät.

## Tempo am Mac

Median in ms, je Zelle Anki / KartoCore.

| | 4.000 Karten | 50.000 Karten |
| --- | --- | --- |
| Öffnen und Schließen | 0,5 / 0,9 | 0,3 / 0,7 |
| Suche alles | 1,8 / 3,4 | 28,1 / 13,7 |
| Suche Wort | 0,9 / 1,1 | 11,9 / 10,2 |
| Suche Stapel | 0,5 / 0,6 | 1,0 / 0,5 |
| Suche heute fällig | 0,6 / 1,0 | 9,0 / 5,4 |
| Statistik | 7,0 / 2,9 | 69,1 / 20,6 |
| Acht Tage für Widgets | 6,3 / 0,7 | 71,7 / 5,5 |
| Stapel anlegen | 0,1 / 0,1 | 0,1 / 0,1 |
| Stapel umbenennen | 0,2 / 0,1 | 0,1 / 0,3 |
| 200 Karten zurücksetzen | 1,4 / 2,0 | 1,9 / 2,4 |
| 200 Karten verschieben und zurück | 2,1 / 1,9 | 3,1 / 5,3 |
| 10 Karten anlegen | 0,4 / 0,2 | 0,5 / 0,5 |
| Zusätzliche Runde | 1,7 / 1,3 | 2,9 / 2,5 |
| Zielquote ändern | 8,5 / 7,5 | 156,8 / 129,1 |
| Sicherung | 13,3 / 13,8 | 95,1 / 52,9 |
| Sammlung einlesen | 23,7 / 18,8 | 574,0 / 232,2 |
| Sammlung ausgeben | 17,9 / 12,6 | 81,4 / 48,4 |

Nichts ist um mehr als 10 % und zugleich 5 ms langsamer. Andere Programme liefen mit, einzelne Werte schwanken deshalb. Die Sicherung lag in drei Läufen mit 50.000 Karten bei 37 bis 46 ms gegen 39 bis 51 ms bei Anki.

## Tempo im Simulator, 50.000 Karten

Beide Fassungen als Debug-Bau der App, der Kern jeweils optimiert. Median in ms.

| | Anki | KartoCore |
| --- | --- | --- |
| Öffnen | 13,7 | 7,4 |
| Sammlung einlesen | 323 | 284 |
| Stapel laden | 10,5 | 1,3 |
| Lernen starten | 8,0 | 6,1 |
| Bewerten bis zur nächsten Karte | 12,1 | 2,1 |
| Widerrufen | 12,0 | 2,4 |
| Suche alles | 29,1 | 14,4 |
| Suche heute fällig | 9,1 | 5,7 |
| Statistik | 71,6 | 22,4 |
| Widgets | 143,9 | 30,5 |
| Speicher beim Lernen (MB) | 54,7 | 70,2 |
| Speicher beim Einlesen (MB) | 81,5 | 100,5 |
| Speicher bei der Statistik (MB) | 89,9 | 70,7 |

Zwei Speicherwerte liegen über der Grenze von 10 %. Ob das am Gerät auch so ist, zeigt die Messung dort; in Etappe 2 war der Speicher am iPhone gleich.

## Qualität

Beide Kerne führen dieselbe Arbeit auf Kopien derselben Sammlung aus, danach wird verglichen, was sie anzeigen und was in der Datei steht (`Vergleich/Umfang.swift`, `Vergleich/Gleichschritt.swift`). Anki gegen sich selbst verglichen ergibt null Abweichungen, der Vergleich misst also keine Zufälle mit.

| Was | Umfang | Abweichungen |
| --- | --- | --- |
| Schritt für Schritt lernen, mit Übungsrunden | 28.479 Antworten: 2.620 (300 Karten, 90 Tage), 13.859 (4.000 Karten, 40 Tage), 12.000 (50.000 Karten, 12 Tage) | 0 |
| 1.000 zufällige Änderungen: Stapel, Optionen, Limits, Runden, Zurücksetzen, Verschieben, Löschen, Anlegen, Gruppen widerrufen | 9.361.875 Vergleiche in der Datei | 0 |
| Widerrufen und Wiederholen von 12 Arten großer Änderungen | 640.937 | 0 |
| Suche (über 200 Anfragen), Reihenfolge, Statistik, Widget-Zahlen | 2.200 | 0 |
| Import von 8 Paketen in 64 Varianten, ganze Sammlung in beide Richtungen, alter Stand 11, Sicherung | 868.716 | 0 |
| Karten zeigen: Bedingungen, Lücken, Bild abdecken, Töne, Vorlesen, Furigana, Tippen | 431 | 0 |

Zufällige Reihenfolgen und zufällig ausgewählte Karten zählen nicht, dort wird nur die Anzahl verglichen. Tage, an denen zwei Lernkarten in derselben Sekunde fällig sind (50), wurden wie in Etappe 2 neu angesetzt.

Der Kern hat 256 eigene Tests, dazu 300 zufällig beschädigte Pakete: Abgelehnte Dateien lassen die Sammlung unverändert.

**Geteilte Tests der App:** Prüfungstermine mit Schlussrunde (8), Archiv, alle Stapeloptionen, Limits und Lernrunde (4) bestehen mit beiden Kernen. Die Tests der iPhone-App bestehen im Simulator in beiden Fassungen (je 7). Die ganze Mac-Testreihe: 146 Tests, 29 übersprungen, keiner gescheitert.

## Was absichtlich anders ist

- Ein leerer Hinweis in einer Lücke (`{{c1::Wort::}}`) zeigt `[...]` statt `[]`.
- Leere Karten erklärt Karto mit einem eigenen Satz, ohne Link auf Ankis Handbuch. Auch dort, wo bisher nur eine leere Seite kam.
- Vorlesestellen ohne Text entfallen, Tonmarken werden nicht mit vorgelesen.
- `?` in Dateinamen wird kodiert, damit das Bild erscheint.
- Die Vorschau vor dem Import zählt die Karten je Stapel. Bisher stand dort immer 0, deshalb fehlte die Liste der Stapel. Die heutige App hat den Fehler noch.
- Werden Gedächtniswerte für viele Karten auf einmal berechnet, kann die siebte Stelle der Stabilität abweichen (620,0286 gegen 620,0287 Tage).
- Der Stapel für zusätzliche Runden heißt „Zusätzliche Runde“.

## Lizenz

- `cargo deny`: nur freie Lizenzen. Neu sind `zip` (MIT), `zstd` (BSD-3), `sha1`, `regex`, `unicode-normalization` (MIT/Apache) und `html-escape` (MIT).
- Im Programm der orangen App findet sich keine Spur von Ankis Kern. Das prüft `strings` auf Namen aus Ankis Code.
- Ähnlichkeit (`scripts/aehnlichkeit.py`): wörtlich gleich 152 von 111.188 Wörtern (0,1 %), sieben kurze Stellen. Gleich gebaut ohne Namen 1,6 %.
- Notiztypen und CSS einer neuen Sammlung sind eigene Texte. Das ersetzt nicht die rechtliche Prüfung vor der Veröffentlichung.
