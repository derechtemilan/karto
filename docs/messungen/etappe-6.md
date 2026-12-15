# Etappe 6: Sync

Gemessen am 15.12.2026. `KartoCore` führt die Sammlung direkt mit der Kopie aus der Cloud zusammen, ohne Ankis Sync-Server. Speicherort, Dateiaufbau und Dateinamen in der Cloud sind unverändert. Die orange App gleicht nur gegen einen Testordner ab, die echte Cloud bleibt bis Etappe 7 unberührt.

**Offen: die Messung auf dem iPhone 14 Pro.**

## Qualität

| Was | Umfang | Fehler |
| --- | --- | --- |
| Zufällige Abläufe, Mac mit Ankis Kern gegen iPhone mit KartoCore | 1.000 Abläufe, 8.059 Antworten, 18.994 Abgleiche, 1.732 abgebrochene Uploads, 1.417 untergegangene Stände | 0 |
| Dasselbe mit KartoCore auf beiden, ohne Pausen | 1.000 Abläufe, 8.062 Antworten | 0 |
| Alle Sync-Tests der App: Anki auf beiden, KartoCore auf dem iPhone, auf dem Mac, auf beiden | 48 Tests, 2 nur auf Wunsch | 0 |
| Eigener Zufallstest im Kern, mit drei Geräten und Abbruch zwischen beiden Dateien | 4.000 Abläufe | 0 |

Geprüft wird am Ende jedes Ablaufs (`Vergleich/SyncZufall.swift`): Jede gegebene Antwort steht auf beiden Geräten genau einmal im Verlauf. Jede Karte steht so da wie nach der letzten Änderung an ihr. Karten, Notizen, Stapel, Profile und Einstellungen sind gleich. Keine Karte ist ohne Notiz oder Stapel.

**Einschränkungen der ersten Zeile:** Zwischen zwei Schritten vergeht gut eine Sekunde, weil Ankis Kern Änderungen nicht feiner unterscheidet. Nicht verglichen werden dort die Farbe der Markierung und ein `+` am Namen, wenn beide Geräte ohne Netz einen gleichnamigen Stapel anlegen. Beides kann auf dem Mac abweichen, das ist schon mit Ankis Kern auf beiden Seiten so.

## Tempo im Simulator

Median in ms, je Zelle Anki / KartoCore.

| | 4.000 Karten | 50.000 Karten |
| --- | --- | --- |
| Sync, erstes Mal | 726 / 170 | 2.160 / 1.239 |
| Sync, kleine Änderung | 512 / 82 | 890 / 514 |

Darin steckt auch das Packen des neuen Stands. Das Zusammenführen allein dauert bei 50.000 Karten und 100 neuen Antworten auf dem Mac 30 ms.

## Im gemeinsamen Ablauf gefunden

- **Behoben:** Räumt ein Gerät alte Stände weg und sind die neuen auf dem anderen noch nicht zu sehen, wirkte die Cloud dort leer. Karto lud die Sammlung als neue hoch, danach passten beide nicht mehr zusammen und eine Seite wurde verworfen. Die veröffentlichte App hat den Fehler noch.
- **Behoben:** Korrekturen an Archiv und Terminen blieben liegen, wenn sie in dieselbe Millisekunde fielen wie das Ende des Abgleichs.
- **Nur mit Ankis Kern, offen:** Jedes Abholen erzeugt einen neuen Stand, den das andere Gerät wieder abholt. Das kostet Datenverkehr, sonst nichts. KartoCore lädt nur hoch, was es wirklich beiträgt.
- **Nur mit Ankis Kern auf beiden Seiten, offen:** In 7 von 140 Abläufen blieben auf dem Mac Karten ohne Stapel zurück, wenn ein Gerät den Stapel löschte und das andere Karten hineinlegte. KartoCore legt solche Karten in den Standardstapel.

## Lizenz

Den Kern-Code schrieb ein Agent nur nach `docs/ETAPPE-6.md` in KartoCore, ohne Ankis Quellcode zu öffnen. Ähnlichkeit (`scripts/aehnlichkeit.py`) des neuen Moduls `sync`: wörtlich gleich 0 Stellen, gleich gebaut ohne Namen 1,6 %. Neue Abhängigkeiten gibt es keine.
