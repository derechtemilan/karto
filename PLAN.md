# Karto als KI-App: Umbauplan

Plan vom 14.12.2026, Stand 16.12.2026. Fasst alle Wünsche aus `NOTIZEN.md` zusammen. Alle Etappen und Runde 3 sind umgesetzt, siehe [Stand der Umsetzung](#stand-der-umsetzung). Wo Runde 3 etwas anders entschieden hat, gilt Runde 3.

## Idee

Karto funktioniert wie eine KI-App, nur dass links statt Chats die eigenen Stapel stehen. In der Mitte liegt, woran man gerade arbeitet. Rechts kommt auf Knopfdruck der Agent dazu. Er weiß immer, was offen ist, und kann es ändern.

```
┌───────────────┬──────────────────────────────┬──────────────────┐
│ ● ● ●     [▯] │ Marketing Analytics I    [▯] │ Agent    [+] [▯] │
│ + Neue Karte  │                              │                  │
│ ⌕ Suchen      │                              │ Vorschläge zu    │
│ ⇩ Importieren │       offener Inhalt         │ dem, was offen   │
│ ▦ Heute       │                              │ ist              │
│ ▤ Analyse     │  Stapel, Karte, Analyse      │                  │
│               │  oder Einstellungen          │                  │
│ Stapel ⌄    + │                              │ ┌──────────────┐ │
│ Marketing  19 │                              │ │ Auftrag      │ │
│   01 Intro  4 │                              │ │ Kontext   ↑  │ │
│   02 Explor 6 │                              │ └──────────────┘ │
│ ⚙ Einstellung.│                              │ Sonnet  Mittel   │
└───────────────┴──────────────────────────────┴──────────────────┘
```

## Regeln für alles

- **Farben:** Neutrales Grau, Schwarz und Weiß. Farbe nur für Daten (neu, lernen, fällig), Fortschritt und Warnungen. Ein Grundton für Titelleiste und Inhalt, Sidebar und Agent leicht abgesetzt, dazwischen feine Linien. Kein durchscheinendes Braun mehr. In Runde 3 geändert: Die Seitenleiste ist warm und durchscheinend, Inhalt und Agent bleiben neutral.
- **Icons:** Nur MingCute, Linienstil, schwarz oder weiß, bei 17 Punkt mit etwa 1,4 Punkt Strich. Gefüllt nur für aktive Zustände. Apple-Symbole verschwinden aus der Oberfläche.
- **Hover:** Jeder Symbolknopf bekommt eine dezente Fläche und nach kurzer Zeit einen Hinweis mit Name und Tastenkürzel.
- **Radien:** Außen gleich innen plus Abstand, nicht überall 12.
- **Texte:** Keine Punkt-Trennungen, keine Erklärsätze unter Menüs.
- **Hell und dunkel:** gleichwertig, jede Ansicht wird in beiden geprüft.
- **Bewegung:** Panels öffnen direkt, ohne weiches Hineinfließen.

## Etappe 1: Grundgerüst

1. Neue Farben für hell und dunkel, Icon-Satz auf MingCute umstellen.
2. Eigenes Fenster mit drei Spalten statt Apples Standardleisten. Damit verschwinden auch die braune Titelleiste, das kaputte »-Menü und die Ursache des Absturzes.
3. Sidebar:
   - Oben Neue Karte, Suchen, Importieren, Heute, Alle Karten, Analyse.
   - Darunter die Stapel. Klick beginnt wie in Anki sofort mit den Karten und klappt die Unterkapitel auf. Die Kartenliste liegt unter „Karten verwalten“. Was offen war, bleibt beim nächsten Start offen.
   - Beim Hover in der Zeile drei Punkte für das Menü, sonst steht dort die Zahl bereiter Karten.
   - Abschnitte einklappbar, Tags anfangs zu, Einstellungen fest unten, Sidebar ausblendbar.
   - Verschieben per Drag-and-drop bleibt.

**Fertig, wenn:** alle heutigen Funktionen erreichbar sind, der Absturztest grün bleibt und hell und dunkel sauber aussehen.

## Etappe 2: Agent überall

1. Sidepanel-Symbol immer oben rechts, auch beim Lernen und in den Einstellungen. Tastenkürzel ⌘J.
2. Kontext und Vorschläge richten sich nach dem, was offen ist:

| Offen | Vorschläge | Kann ändern |
| --- | --- | --- |
| Karte beim Lernen | Überarbeiten, aufteilen, Eselsbrücke, erklären | diese Karte, neue Karten |
| Auswahl in der Liste | Überarbeiten, taggen, verschieben | die ausgewählten Karten |
| Stapel | Karten erstellen, Doppelte finden, in Kapitel sortieren | Karten und Unterstapel |
| Heute | Karten erstellen, Lernplan, Stapel ordnen | Karten und Stapel |
| Analyse | Schwächen zeigen, schwere Karten überarbeiten | schwierige Karten |
| Einstellungen | Lernpensum anpassen, dunkel stellen, FSRS einschalten | Einstellungen und Stapeloptionen |

3. Am Eingabefeld: Kontext, Modell und Denkaufwand, Senden und Stopp.
4. Antwort läuft live mit. Neuer Chat, Verlauf mehrerer Chats, Wiederholen, Verbrauch.
5. Dateien anhängen: erst Text und PDF, danach Bilder.
6. Änderungen weiterhin erst nach Freigabe, mit Sicherung. Kartenänderungen lassen sich in einem Schritt widerrufen. Bei App-Einstellungen zeigt der Agent alt und neu und bietet Zurücksetzen an.

**Fertig, wenn:** in jeder Zeile der Tabelle ein echter Auftrag durchläuft.

## Etappe 3: Einstellungen

1. Im Hauptfenster statt in einem eigenen kleinen Fenster: Darstellung, Lernen, Agent, Konto, Daten.
2. Agent mit Anbieterliste links und Details rechts: Logo, Version, Anmeldestatus, Schalter, Pfad, Standardmodell, erneut prüfen.
3. Zuerst Claude Code. Danach Grok, weil es auf diesem Mac schon installiert ist. Codex und Gemini fehlen hier und erscheinen als „Nicht installiert“.
4. Konto und Sync bleiben als Demo gekennzeichnet.

## Etappe 4: Lernen und HTML-Karten

1. Karte füllt die ganze Fläche statt in einem Kasten zu sitzen. Eigener Hintergrund der Karte läuft bis an den Rand.
2. Zahlen und Pfeil erklären sich beim Hover: „17 neu“, „3 lernen“, „0 fällig“, „Letzte Antwort widerrufen“.
3. Bewertungsleiste passt sich an, wenn der Agent offen ist.
4. Tastenkürzel beim Hover, ohne dass etwas verrutscht:

| Aktion | Kürzel |
| --- | --- |
| Antwort zeigen | Leertaste |
| Nochmal, Schwer, Gut, Einfach | 1, 2, 3, 4 |
| Gut | auch Leertaste oder Return |
| Letzte Antwort widerrufen | ⌘Z |
| Karte bearbeiten | ⌘E |
| Ton erneut abspielen | ⌘R |
| Lernen beenden | Esc |

## Etappe 5: Analyse und Heute

1. Aktivität nach dem Vorbild von Kibo UI: ganzes Jahr, kleine Quadrate, Monate, fünf Stufen mit Legende, Jahressumme, Tageswert beim Hover.
2. Analyse nach dem Vorbild der Claude-Nutzungskarte: eine Hauptkarte mit Zahl, Anteilsbalken, Legende mit Werten und Flächendiagramm, umschaltbar nach Art und nach Stapel. Die übrigen Diagramme kleiner darunter.
3. Heute: was als Nächstes dran ist und wie viele Minuten es etwa dauert, statt einer Riesenzahl.

## Etappe 6: Prüfen und abschließen

- Alle Ansichten hell und dunkel, schmal und breit, mit und ohne Agent.
- Offene Punkte aus V1: Tippen und Bilder im Editor, Agent im Panel, Release-Build.
- Durchgang mit `frontend-design` und `better-ui`.
- README und Screenshots aktualisieren.

## Abgleich mit den Wünschen

| Wunsch | Etappe |
| --- | --- |
| Hover-Zustände, Bedeutung der Zahlen | 1 und 4 |
| Übliche Tastenkürzel beim Hover zeigen | 1 und 4 |
| HTML-Karten nicht abschneiden | 4 |
| Sidebar wie Verlauf, Unterkapitel aufklappen | 1 |
| Importieren, Neue Karte, Analyse oben | 1 |
| Agent überall per Symbol, immer mit Kontext | 2 |
| Modell und Reasoning am Eingabefeld | 2 |
| Anbieter-Einstellungen wie T3 Code | 3 |
| Panel klar getrennt, keine fließenden Übergänge | 1 |
| Überlaufmenü mit falschem Agent-Symbol | 1 |
| Analyse und Aktivität wie die Vorbilder | 5 |
| Hell und dunkel | alle |
| Icons neutral, dünn, MingCute | 1 |
| Absturz | behoben, Neubau der App nötig |

## Entscheidungen

Ohne Widerspruch gilt jeweils der Vorschlag.

1. **Beim Lernen:** Sidebar bleibt stehen, damit man wie zwischen Chats wechseln kann. Geändert nach Rückmeldung, vorher war sie ausgeblendet.
2. **Anbieter:** Nur installierte Programme mit eigenem Login, keine API-Schlüssel in Karto.
3. **Grün:** Bleibt als Datenfarbe für „fällig“ und Fortschritt, verschwindet aus Icons, Auswahl und Knöpfen.
4. **Sicherungspunkt:** Vor Etappe 1 den jetzigen Stand committen. Bisher ist nichts committet, ein Rückweg fehlt also.

## Stand der Umsetzung

Etappen 1 bis 6 umgesetzt am 14.12.2026. Was danach noch offen war (Grok, Dialoge), kam mit Runde 3.

## Runde 3

Umgesetzt am 14.12.2026, alle Punkte 10 bis 28 aus `NOTIZEN.md`. Entschieden wurde dabei:

- Stapel haben keine bunten Symbole. Farbe tragen nur Daten und die Logos der Anbieter.
- Änderungen des Agenten an der offenen Karte gelten sofort, mit „Rückgängig“. Alles andere wartet auf die Freigabe.
- Anki-Übernahme: Behalten und ergänzen ist vorausgewählt, Ersetzen geht auch.
- Gemini läuft über Antigravity, Grok Build ist der gemeinsame Nachfolger von Grok und Cursor.
- `scripts/build.sh` legt die App in den Programme-Ordner, damit es nur eine gibt.

Claude, Gemini und Grok Build sind mit echten Aufträgen geprüft. Offen: Codex ist eingebaut, ein Durchlauf mit echten Aufträgen ist nicht festgehalten. Ankis „Benutzerdefinierte Zeitplanung“ per Skript bleibt erhalten, hat aber keine Oberfläche.

## Seitdem dazugekommen

Stand 16.12.2026, veröffentlicht ist Version 1.2.1.

- Konto über Supabase statt Demo, mit E-Mail oder Google
- Sync über das eigene iCloud oder Google Drive
- Prüfungstermin, Lernzeit und Ablage, siehe [PLAN-LERNEN.md](PLAN-LERNEN.md)
- iPhone-App mit Widgets, noch nicht veröffentlicht
- Deutsch und Englisch
- Updates aus der App heraus
