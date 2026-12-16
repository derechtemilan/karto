# Etappe 7: Belastungstest statt Probelauf

Gemessen am 16.12.2026 am Mac. Er ersetzt die zwei Wochen Probelauf auf einer echten Sammlung. Die iPhone-App läuft seitdem mit KartoCore.

**Sammlung „komplex“** (`Vergleich/Testsammlung.swift`, `KARTO_NUR=komplex`): 100.000 Karten aus 36.930 Notizen, 600 Stapel bis fünf Ebenen tief, zwölf Profile, 481.367 Antworten aus fünf Jahren. Dazu verschachtelte Lücken, Notizen mit sechs Karten, Japanisch, Arabisch, Formeln, ein Rückstand von Tausenden.

| Was | Umfang | Abweichungen |
| --- | --- | --- |
| Lernen, drei gewürfelte Abläufe über je 40 Lerntage mit Pausen bis drei Wochen | 142.089 Antworten, 149.945-mal nächste Karte | 0 |
| Abstände auf den Knöpfen | 149.610 | 174, siehe unten |
| Karten in der Datei nach jedem Lerntag | 12.000.000 | 1 (letzte Stelle) |
| Verlauf in der Datei nach jedem Lerntag | 60.617.581 | 0 |
| 150 zufällige Änderungen | 86.586.021 | 93 (letzte Stelle) |
| Widerrufen und Wiederholen | 22.313.677 | 0 |
| Import, Export, alte Dateien, Sicherung | 27.117.425 | 0 |
| Suche, Statistik, Widgets | 1.332 | 0 |
| Zufallsauswahl, Chi-Quadrat mit 3.000 Ziehungen (Grenze 98,4) | Auswahl 57,2, erste Karte 49,8 | bestanden, Anki 76,2 und 48,7 |
| Sync, neue zufällige Abläufe | 308 | 0 |

**Höchstabstand nach „Nochmal“:** Ohne Schritte nach einem Fehler und mit FSRS überschreitet Ankis Kern den eingestellten Höchstabstand, KartoCore hält ihn ein. Der Test prüft das bei jeder der 174 Stellen. Das bleibt so (Entscheidung von Milan, 16.12.2026).

**Gefunden und behoben** (KartoCore, Branch `import-tags`, `ec906f3`): Beim Import galt die Schreibweise der Schlagwörter aus dem Paket statt der vorhandenen. Außerdem stand `templates.usn` nach dem Heben alter Dateien auf −1 statt 0, ohne Folgen.

**Offen:** Sync-Tempo auf dem iPhone. Beim Sync kann eine Notiz `Wichtig` tragen, während die Liste `wichtig` führt. Das hat nur Folgen für die Anzeige des Schlagworts.
