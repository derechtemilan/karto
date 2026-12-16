# Notizen für die nächste Runde

Gesammelt am 14.12.2026 und seitdem umgesetzt, auch Runde 3. Die Notizen bleiben als Archiv stehen und beschreiben den Stand von damals. Was entschieden wurde, steht in [PLAN.md](PLAN.md).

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

---

# Runde 3 (gesammelt und umgesetzt am 14.12.2026)

Die Screenshots stammen aus einem Zwischenstand von 19:00 Uhr, nicht aus der letzten Version.

## 10. Anbieter in den Einstellungen
Vorbild: T3 Code.
- Richtige, farbige Logos statt der grauen MingCute-Zeichen (Claude orange, Gemini bunt, Grok und Codex in Originalform).
- Direkt Knöpfe zum Installieren und Anmelden, nicht nur ein Befehl zum Kopieren. Bei Angemeldeten: Konto wechseln und abmelden.
- Gesehen: Bei schmaler Breite wird „Im Agenten verwenden“ und der Pfad abgeschnitten, der Status bricht um.
- Codex und Gemini brauchen dafür erst eine echte Anbindung.

## 11. Menüs schließen schlecht
- Sie verschwinden erst nach einem festen Klick an anderer Stelle.
- Zuerst in der letzten Version nachstellen. Ziel: schließen beim ersten Klick, bei Esc, beim Scrollen und beim Fensterwechsel.

## 12. Kartenverwaltung: Aufteilung und Mauszeiger
- Standardaufteilung wie im zweiten Screenshot: Bearbeiten-Bereich nimmt etwa die Hälfte ein. Heute sind es feste 400 Punkt.
- Über der Trennlinie erscheint der normale Zeiger, der richtige erst beim Ziehen. Er muss schon beim Hover stimmen.

## 13. Modellauswahl
- Screenshot der Auswahl von T3 Code ohne eigenen Text, vermutlich als Vorbild gemeint: Anbieter links als Logos, Suche, Modelle mit voller Version („Claude Sonnet 5.5“) und Kürzel, Denkaufwand rechts daneben.

## 14. Reihenfolge in der Seitenleiste
- „Neue Karte“ steht ganz oben, der Nutzer klickt darauf, weil er eine Art Startseite erwartet.
- Idee: „Heute“ nach ganz oben, eventuell als „Start“. Danach Alle Karten und Analyse, dann die Aktionen Neue Karte, Suchen, Importieren. Er ist sich selbst noch nicht sicher.

## 15. Farbige Icons
- Vielleicht eigene bunte Icons wie in der Plugin-Liste der Vorlage, kleine farbige Kacheln.
- Widerspricht dem früheren Wunsch „nur Schwarz oder Weiß“. In der Planung klären, wo Farbe hinkommt. Idee: bunt für Stapel und Anbieter, neutral für Navigation und Knöpfe.

## 16. Icons, die nicht gefallen
- Menü für den Bezug des Agenten: Analyse, Alle Stapel, Stapel, Einstellungen.
- Unter den Antworten: Kopieren und Wiederholen, dazu die Tokens-Anzeige.

## 17. Dialog „Mehr lernen“
- Gefällt noch nicht: Apple-Auswahlpunkte, dicker Fokusrahmen, Zahlenfeld mit Pfeilen. Die anderen Dialoge haben dieselben Bausteine.

## 18. Änderungen des Agenten sofort sehen
- Nach dem Übernehmen soll die offene Karte direkt aktualisiert erscheinen.
- Ursache: Die Karte lädt zwar neu, springt dabei aber auf die Vorderseite. Geändert war hier die Rückseite, also sieht es aus, als wäre nichts passiert. Die Antwortseite muss offen bleiben oder sich aufdecken.
- Offen: Sollen Änderungen ganz ohne „Übernehmen“ sofort gelten, mit Widerrufen danach? Vorschlag: bei der offenen Karte ja, bei mehreren Karten und beim Löschen weiter erst fragen.

## 19. Kopfzeile beim Lernen
- Aufbau und Icons überzeugen noch nicht: drei Zahlen, Karten verwalten, Widerrufen, Mehr.
- Idee: Zahlen zu einer ruhigen Fortschrittsanzeige zusammenfassen, „Karten verwalten“ ins Menü.

## 20. Komplettes Anki übernehmen
- Das ganze Anki mit allen Stapeln, Lernstand, Medien und Einstellungen in einem Schritt kopieren.
- Auf diesem Mac liegt ein Anki-Profil. Idee: Karto findet es selbst, „Anki übernehmen“ auf der Startseite und beim Importieren, vorher Sicherung. Anki muss dabei geschlossen sein, das Original wird nur gelesen.
- Heute geht es nur über Umwege: in Anki die ganze Sammlung als .colpkg exportieren und in Karto importieren. Das ersetzt die Karto-Sammlung.
- Auswahl vor der Übernahme, alles standardmäßig an:
  - Karten, Stapel und Medien (immer dabei)
  - Lernstand: Fälligkeiten und Intervalle
  - Statistik: der gesamte Antwortverlauf, damit Analyse, Aktivität und Serie sofort stimmen
  - Einstellungen: Stapeloptionen mit Profilen, FSRS, Tagesbeginn, Vorauslernen
- Vorher zeigen, was gefunden wurde: Zahl der Stapel, Karten und Antworten.
- Nicht übertragbar: Add-ons, Ankis Aussehen und das AnkiWeb-Konto. Das vor der Übernahme kurz sagen.
- Stapeloptionen, die Karto noch nicht kennt, kommen trotzdem mit und gelten, sobald Punkt 25 fertig ist.
- Offen: ersetzen oder mit vorhandenen Karten zusammenführen.

## 21. Profil unten in der Seitenleiste
Vorbild: Zeile „Milan, Max“ mit rundem Bild und Pfeil in der Claude-App.
- Statt nur „Einstellungen“ eine Profilzeile: Bild, Name, rechts ein Pfeil.
- Klick öffnet ein eigenes Menü nach oben. Idee: Einstellungen, Darstellung hell und dunkel, Anki übernehmen, Sicherung, Konto.
- Offen: Was neben dem Namen steht. Das Konto ist noch Demo, also nichts anzeigen, was es nicht gibt. Idee: Name aus dem Mac-Profil, anpassbar.

## 22. Farbe der Seitenleiste
- Der Nutzer findet die Seitenleiste der Claude-App schöner, vor allem wegen der Farbe.
- In den Screenshots gemessen: Claude ist warm und leicht durchscheinend, um #37312F, unten #3B2E26, je nach Hintergrundbild. Karto ist flach und neutral, #292929. Der Inhalt ist bei beiden #1F1F1F.
- Claude hebt sich dadurch auch stärker vom Inhalt ab.
- Idee: warmer Ton mit echter Mac-Transparenz in der Seitenleiste, Inhalt und Agent bleiben neutral und deckend. Auch im hellen Modus prüfen.
- Ersetzt die Regel „ein neutraler Grundton, kein durchscheinendes Braun“ aus PLAN.md.

## 23. Dialog „Neue Karte“
- Der Nutzer will ihn cleaner und besser. Gleiche Baustelle wie Punkt 17, am besten alle Dialoge zusammen neu gestalten.
- Im Screenshot sichtbar:
  - Apple-Auswahlfelder für Stapel und Typ, der Stapelpfad ist abgeschnitten und zeigt den wichtigen Teil am Ende nicht.
  - Formatleiste steht neben den Auswahlfeldern statt bei den Textfeldern.
  - Große leere Vorschau dominiert, obwohl noch nichts geschrieben ist. Links viel Leerraum unter zwei kleinen Feldern.
  - „Hinzufügen“ ist gesperrt kaum lesbar.
- Idee: Textfelder groß und ruhig in der Mitte, Stapel und Typ als kleine Auswahl im eigenen Menüstil, Formatierung erst beim Tippen, Vorschau erst bei Inhalt oder auf Knopfdruck.
- Idee: „Mit Agent erstellen“ direkt im Dialog.
- Offen: Dialog behalten oder als eigene Seite in der Mitte, damit der Agent daneben offen bleiben kann. Vorschlag: eigene Seite.

## 24. Übersicht beim Klick auf einen Stapel
Vorbild: Stapelseite von Anki mit Neu, Lernen, Wiederholen und „Jetzt lernen“, nur cleaner und besser.
- Ein Klick links öffnet zuerst eine Übersicht des Stapels, nicht sofort die erste Karte. Ersetzt den Direktstart aus Runde 2.
- Aus dem Vorbild: Name, die drei Zahlen, Jetzt lernen, Einstellungen, benutzerdefiniertes Lernen, Beschreibung.
- Idee für den Aufbau:
  - Oben Name mit Pfad, darunter die drei Zahlen und die ungefähre Dauer.
  - Ein großer Knopf „Jetzt lernen“, Return startet. So bleibt es bei einem Klick und einer Taste.
  - Darunter die Kapitel mit ihren Zahlen, ein Klick öffnet das Kapitel.
  - Kleine Aktivität nur für diesen Stapel, Beschreibung nur, wenn es eine gibt.
  - „Mehr lernen“, „Karten verwalten“ und „Stapeloptionen“ ruhig daneben.
  - Nichts fällig: sagen, wann es weitergeht, und „Mehr lernen“ anbieten.
- Passt zu Punkt 19: „Karten verwalten“ kann dann aus der Leiste beim Lernen raus.
- Agent: Vorschläge für den ganzen Stapel, solange die Übersicht offen ist.
- Nach dem Lernen zurück auf die Übersicht statt auf die vorige Seite.

## 25. Stapeloptionen: voller Umfang wie Anki
Der Nutzer vermisst viele Einstellungen. Ziel: alles, was Anki kann, nur übersichtlicher.

| Bereich | Fehlt in Karto | Aufwand |
| --- | --- | --- |
| Tageshöchstwerte | Je Vorgabe, dieser Stapel oder nur heute. Neue Karten ignorieren das Wiederholungslimit. Limits auch für Unterstapel | Oberfläche |
| Neue Karten | Aufstiegsintervall, Intervall für „Einfach“ | Oberfläche |
| Fehlversuche | Mindestintervall | Oberfläche |
| Anzeigereihenfolge | Einsammeln, Sortieren, wann neue Karten, wann tagesübergreifendes Lernen, Reihenfolge der Wiederholungen | Oberfläche |
| Aufschieben | Neu, Wiederholung und Tagesübergreifend einzeln. Karto hat nur einen gemeinsamen Schalter | Oberfläche |
| Ruhigere Tage | Regler je Wochentag | Oberfläche |
| Erweitert | Leichtigkeitsgrad, Faktoren für Einfach, Schwer und allgemein, Intervall nach Fehlversuch, eigene Zeitplanung | Oberfläche, eigene Zeitplanung braucht mehr |
| Audio | Automatisches Abspielen je Stapel, Frage beim Wiederholen auslassen | Lernansicht anpassen |
| Timer | Höchste Antwortzeit, Timer anzeigen, bei Antwort anhalten | Lernansicht anpassen |
| Automatisches Aufdecken | Dauer für Frage und Antwort, auf Audio warten, Aktionen danach | Lernansicht anpassen |

- Schon da: Profile mit Kopieren, Limits je Profil, Lernschritte, Schritte nach Fehler, neue Karten der Reihe nach oder zufällig, FSRS mit Zielquote und Optimieren, Höchstintervall, Problemkarten, für Unterstapel übernehmen.
- Ankis Kern unterstützt alle Werte. Importierte Werte bleiben erhalten, aber Audio, Timer und Aufdecken werden beim Lernen noch ignoriert. Die Antwortzeit ist fest auf 60 Sekunden gedeckelt.
- Profile zusätzlich: umbenennen geht, löschen fehlt.
- Aufbau: eigene Seite statt Dialog, Bereiche links, Häufiges zuerst, Seltenes unter „Erweitert“. SM-2-Werte nur zeigen, wenn FSRS aus ist.
- Fragezeichen von Anki: kurze Erklärung erst beim Hover oder Klick, keine Dauertexte. Ein Knopf zum Zurücksetzen je Wert.
- Verständlichere Namen als bei Anki, zum Beispiel „Problemkarten“ statt „Lernbremse“.
- Der Agent soll alle diese Einstellungen auch ändern können.
- Wichtig für Punkt 20: Das Anki des Nutzers hat 221 Stapel mit einem Profil. Seitenleiste und Übernahme müssen damit flüssig bleiben.

## 26. Chat: größer, cleaner, Verbrauch sichtbar
Vergleich mit dem Chat der Claude-App, Maße aus den Screenshots geschätzt.

| | Karto | Claude-App | Ziel |
| --- | --- | --- | --- |
| Antworttext | 13 pt, Zeilen etwa 19 pt | etwa 14,5 pt, Zeilen etwa 21 pt | 14,5 pt mit mehr Zeilenabstand |
| Modell und Aufwand | 12 pt, dünn und klein | etwa 13,5 pt, Version dabei | „Sonnet 5.5“ kräftig, „Mittel“ grau |
| Seitenrand | 16 pt | deutlich größer | 20 bis 24 pt, je nach Breite |
| Nutzerblase | eng | mehr Innenabstand, rundere Ecken | übernehmen |
| Eingabefeld | abgesetzter Kasten mit Linie | größere, ruhige Fläche, unten klar getrennt | übernehmen |
| Listen | einfache Punkte | echte Listen mit Einzug | echtes Markdown |

- Cleaner: Im Moment stehen unter jeder Antwort Vorschlag, Status, Symbole, Tokens und vier Vorschlagsknöpfe. Tokens und Symbole erst beim Hover, Vorschläge kompakter oder nur im leeren Chat.
- Geänderte Karte als echte Karte zeigen statt als Fließtext. Im Screenshot ist die Tabelle zu einer unlesbaren Textzeile geworden.
- Knopf zum Springen ans Ende, wenn man hochgescrollt hat.
- Verbrauchskreis neben dem Modell wie in der Vorlage, je Anbieter und Modell:
  - Claude Code meldet bei jeder Antwort echte Werte mit: Anteil des 5-Stunden- und des Wochenlimits samt Zeitpunkt des Zurücksetzens. Ein zusätzlicher Aufruf ist nicht nötig.
  - Hover oder Klick zeigt die Einzelheiten, ab etwa 80 % warnend.
  - Ob Claude die Werte auch je Modell aufteilt, ist noch zu prüfen. Sonst gilt der Kreis für den Anbieter.
  - Grok: nach der Anmeldung prüfen. Anbieter ohne Angaben bekommen keinen Kreis, nichts schätzen.
- Gehört zusammen mit Punkt 13 (Modellauswahl), 16 (Icons) und 18 (Änderungen sofort sehen).

## 27. Knalligere Datenfarben
- Neu, Lernen und Fällig wirken zu blass.
- Geprüfte Vorschläge, auch bei Farbfehlsichtigkeit unterscheidbar:

| | Dunkel heute | Dunkel neu | Hell heute | Hell neu |
| --- | --- | --- | --- | --- |
| Neu | #4A90E2 | #2F8BFF | #2A6FC9 | #0A6CFF |
| Lernen | #D97A2B | #F56A00 | #C2570C | #E85D00 |
| Fällig | #1FA67A | #00B36B | #008A63 | #009A57 |

- Gilt überall, wo diese Farben vorkommen: Stapelübersicht, Heute, Lernleiste, Analyse und Aktivität. Danach die drei zusätzlichen Stapelfarben der Analyse neu abstimmen.
- Im Screenshot verschwindet der Punkt bei 0 fast. Idee: gedimmt in der eigenen Farbe statt grau.

## 28. Unterkapitel in der Seitenleiste weiß
- Namen der Unterkapitel in derselben weißen Schrift wie die Oberstapel, nicht grau. Die Ebene zeigt allein der Einzug. Zahlen und Pfeile bleiben grau.
- Beim Ansehen aufgefallen: Der Oberstapel zeigt 9, die sichtbaren Kapitel zusammen mindestens 18. Wahrscheinlich greift oben das Tageslimit. Das wirkt wie ein Rechenfehler. Prüfen und beim Hover erklären oder die Zahlen angleichen.

## Schon in der letzten Version behoben
- Durchscheinender Inhalt hinter der Kopfzeile bei „Alle Karten“.
- Anbieter-Symbol am Modell und unter den Antworten.
- Roter Mülleimer bei „Löschen“ in den Menüs.
