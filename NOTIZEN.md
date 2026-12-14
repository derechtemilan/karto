# Notizen für die nächste Runde

Gesammelt am 14.12.2026. Der Umbauplan dazu steht in [PLAN.md](PLAN.md).

## 1. Hover und Verständlichkeit
- Im Lernmodus ist unklar, was die Zahlen oben rechts (z. B. 17, 3, 0) und der Pfeil bedeuten.
- Gewünscht: Hover-Zustände, die erklären, was etwas ist oder tut.
- Übliche Tastenkürzel beim Hover einblenden, auch in der Bewertungsleiste.
- Idee: Zahlen beim Hover als „17 neu“, „3 lernen“, „0 fällig“, Pfeil als „Letzte Antwort widerrufen“ mit Tastenkürzel. Alle Symbolknöpfe der App durchgehen.

## 2. Importierte HTML-Karten nicht abschneiden
- Karten mit eigenem HTML-Design wirken in der Lernansicht abgeschnitten.
- Im Screenshot sichtbar: dunkle Fläche endet links und rechts hart vor dem braunen Fensterhintergrund, dazu die Karte als Kasten mit eigenem Hintergrund und viel Leerraum.
- Der Streifen links und rechts sollte im letzten Build behoben sein (Screenshot zeigt den Stand davor), noch nicht in der App geprüft.
- Offen: Soll der Hintergrund der Karte die ganze Lernansicht füllen, statt in einem Kasten zu sitzen?

## 3. Sidebar eigenständiger, Vorbild Claude-App
- Großzügigere Zeilen, Symbol und Text ruhig in Grau, dezente graue Auswahl statt Akzentfarbe.
- Einklappbare Abschnitte mit kleinem Pfeil neben dem Titel.
- Aktionen erst beim Hover in der Zeile (Plus, drei Punkte).
- Konto als feste Zeile ganz unten.

## 4. Vollumfängliche KI-Oberfläche
Vorbild: Einstellungen von T3 Code (Screenshot „Settings / Providers“).

### Einstellungen für den Agenten
- Eigener Einstellungsbereich mit Navigation links, Suche und Gruppen statt eines kleinen Einstellungsfensters.
- Anbieter: Liste links mit Logo, Version, Anmeldestatus und Schalter, Details rechts. Im Vorbild: Codex, Claude, Grok Build, Gemini, dazu „Anbieter hinzufügen“.
- Details je Anbieter: Status, Anzeigename, Installation, Konto und Anmeldung, Pfad zum Programm, „Zuletzt geprüft“ mit Aktualisieren.

### Seitenpanel
- Direkt am Eingabefeld einstellbar (vom Nutzer genannt): Modell, Reasoning-Stufe „etc.“.
- Vorschläge für das „etc.“: Anbieter, Kontext (Stapel, Auswahl, alle Karten), Dateien und Bilder anhängen.
- Vorschläge für eine vollständige Oberfläche: Antwort läuft live mit, Stopp, Verlauf mit mehreren Chats, Erneut versuchen, Verbrauch. Änderungen weiter erst nach Freigabe.

### Offen für die Planung
- Welche Anbieter zuerst? Heute ist nur Claude Code angebunden.
- Nur lokal installierte Programme mit eigenem Login oder auch API-Schlüssel?
- Das Vorbild nutzt Punkt-Trennungen und Beschreibungstexte unter Einträgen. Karto soll beides vermeiden, also Aufbau übernehmen, Texte weglassen.

## 5. Agent-Panel klar vom Inhalt trennen
- Wunsch im Wortlaut: „Übergänge sind so fließend beim Panel, das ist doof“.
- Teilweise erledigt durch die Absturz-Korrektur: feste Spalte mit Trennlinie, eigene Flächenfarbe fehlt noch.
- Im Screenshot sichtbar: Panel und Inhalt haben dieselbe Hintergrundfarbe und keine Trennlinie, man erkennt nicht, wo das Panel beginnt.
- Die braune Titelleiste endet hart an der Panelkante, darüber schweben die Knöpfe ohne Bezug.
- Idee: feine Trennlinie über die volle Höhe, Panel mit eigener Flächenfarbe, Titelleiste in derselben Farbe wie der Inhalt darunter.
- Falls auch die Einblend-Animation gemeint ist: kürzer machen oder weglassen.

## 6. Überlaufmenü der Titelleiste (Pfeil »)
- Das Agent-Symbol ist dort zu groß und dunkelblau statt grün, der Text „Agent“ steht versetzt zu „Befehle“ und „Neue Karte“.
- Das Menü erscheint, wenn oben der Platz ausgeht. Ziel: Symbol in Standardgröße und -farbe, und das Menü im Normalfall gar nicht erst nötig.

## 7. Design insgesamt anheben (Priorität)
Urteil des Nutzers: „gerade leider purer Slop“. Vorbilder: Claude-Nutzungskarte (Anteilsbalken und Flächendiagramm) und Contribution Graph von Kibo UI.
Hilfen: Skills `frontend-design` und `better-ui`. `api-and-interface-design` behandelt Programmierschnittstellen, nicht Oberflächen.

### Vergleich mit den Vorbildern
| Thema | Karto heute | Vorbild | Ziel |
| --- | --- | --- | --- |
| Statistik, Aufbau | Vier große Zahlen, darunter fünf Diagramme mit gleichem Gewicht | Eine Aussage pro Karte: Zahl, Aufteilung, Verlauf | Eine Hauptkarte, der Rest kleiner und untergeordnet |
| Statistik, Zusammenhang | Zahlen und Diagramme stehen getrennt | Balken, Legende mit Werten und Verlauf teilen Farben | Gleiche Daten, gleiche Farben, Legende trägt die Werte |
| Umschalten | Stapel und Zeitraum nur oben in der Titelleiste | Umschalter direkt in der Karte | „Nach Art“ und „Nach Stapel“ in der Karte |
| Diagramme | Standardachsen, keine Details beim Hover | Ruhige Linien, wenige Beschriftungen | Eigene Achsen, Tageswert beim Hover |
| Aktivität | 26 Wochen, breite Rechtecke, keine Monate, keine Legende, keine Summe | Kleine Quadrate, Monate, Stufen, Jahressumme | Ganzes Jahr, Quadrate, fünf feste Stufen, Monate, Summe, Hover |
| Farben | Bräunliche Seitenleiste neben grünlich-schwarzem Inhalt | Ein durchgehender neutraler Grundton | Ein Grundton für Seitenleiste, Titelleiste und Inhalt |
| Heute | Riesige Zahl mit kleinem Label, austauschbar | | Nächste Karten und Aufwand in Minuten statt nur einer Zahl |
| Radien | Überall 12, auch verschachtelt | Außen größer als innen | Außenradius = Innenradius + Abstand |

Nicht übernehmen: Punkt-Trennungen und Erklärsätze aus der Nutzungskarte.

### Reihenfolge
1. Grundlagen: Farben, Schriftgrößen, Radien, Abstände, Hover-Zustände (Punkte 1, 5, 6)
2. Statistik und Aktivität als Maßstab für den Rest
3. Seitenleiste (Punkt 3), dann Heute und Befehlspalette
4. Lernansicht und HTML-Karten (Punkt 2)
5. KI-Oberfläche und Einstellungen (Punkt 4)

## 8. Neu gedacht als KI-App (Richtung vom 14.12.2026)
- Sidebar wie ein Chatverlauf, aber mit den eigenen Stapeln. Klick klappt darunter die Unterkapitel auf.
- Oben in der Sidebar: Importieren, Neue Karte, Analyse und Ähnliches.
- Agent überall über ein Sidepanel-Symbol oben rechts. Er kennt immer den Kontext und kann dort alles:
  offene Karte überarbeiten, im Menü Karten erstellen und sortieren, in den Einstellungen beim Anpassen helfen.
- Heller und dunkler Modus.
- Icons ohne Farbe, nur Schwarz oder Weiß, mit dünnem bis mittlerem Strich wie in der Claude-App.
- Überall auf MingCute setzen.

## 9. Icon-Geschmack
- Der Nutzer findet `user_3` und `home_7` deutlich schöner: offene Formen mit wenig Innenleben. Danach wählen.
