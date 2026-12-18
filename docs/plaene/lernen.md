# Interaktiv lernen mit KI: Plan

Stand 16.12.2026. Etappe 1 und 3 sind umgesetzt und veröffentlicht, Etappe 2, 4 und 5 warten auf Freigabe. Gestaltung nach den Regeln in [PLAN.md](https://github.com/derechtemilan/karto/blob/0b1339c/PLAN.md).

## Ziel

Du antwortest frei, getippt oder gesprochen. Der Agent kennt deine Karte und deine Folien, sagt dir, was stimmt und was fehlt, und fragt nach. Ein Prüfungstermin sorgt dafür, dass du rechtzeitig durch bist.

| Etappe | Ergebnis | Braucht KI |
| --- | --- | --- |
| 1 | Prüfungstermin und Timer | nein |
| 2 | Antwort prüfen | ja |
| 3 | Ablage mit Folien | ja |
| 4 | Freihändig lernen | optional |
| 5 | Abfragen im Gespräch | ja |

Jede Etappe ist für sich nutzbar. 4 und 5 bauen auf 2 auf, 5 auch auf 3.

## Etappe 1: Prüfungstermin und Timer

### Termin
- In der Stapelübersicht „Prüfung festlegen“: Datum und welche Kapitel dazugehören.
- Danach steht dort: „Klausur in 18 Tagen“, neue Karten pro Tag, ungefähre Minuten pro Tag.
- „Heute“ zeigt die nächste Prüfung zuerst.
- Karto verteilt die neuen Karten auf die Tage bis zur Schlussrunde und rechnet täglich neu. Wer einen Tag auslässt, bekommt die Karten auf die übrigen Tage verteilt.
- Die Schlussrunde füllt die letzten Tage, Vorschlag drei. Jede gelernte Karte kommt noch einmal dran, die unsichersten zuerst.
- Reicht die Zeit nicht, sagt Karto das gleich beim Festlegen und bietet an, Kapitel wegzulassen.
- Nach der Prüfung läuft der Stapel normal weiter.

### Timer
- Lernzeit vor dem Start wählen: 15, 25, 45 Minuten oder frei. Ohne Auswahl bleibt alles wie heute.
- Beim Lernen läuft die Restzeit oben mit. Ist sie um, darfst du die offene Karte fertig machen, dann kommt der Abschluss mit „Weiterlernen“.
- Menüs und Dialoge halten die Zeit an.

### Technik
- Termine liegen in der Konfiguration der Sammlung. Der vorhandene Sync nimmt sie mit.
- Die Tagesmenge setzt Ankis Limit „nur heute“, das Karto schon kennt. Es verfällt von selbst, die Stapeloptionen bleiben unberührt.
- Zu beachten: Limits von Ober- und Unterstapeln greifen ineinander. Karto muss sie für alle gewählten Kapitel passend setzen. Selbst gesetzte Tageslimits haben Vorrang.
- Die Schlussrunde ist ein Auswahlstapel von Anki, sortiert nach Abrufwahrscheinlichkeit. Antworten zählen normal für FSRS. Fälligkeiten werden nicht von Hand verschoben, das würde den Lernstand verfälschen.

**Fertig, wenn:** ein Test mit 200 Karten und 14 Tagen alle Karten rechtzeitig einführt, auch nach zwei ausgelassenen Tagen und mit Unterstapeln.

## Etappe 2: Antwort prüfen

### Ablauf
1. Unter der Frage steht ein ruhiges Textfeld mit Mikrofon. Einschalten lässt sich das je Stapel.
2. Return deckt die Rückseite sofort auf, auch wenn die Prüfung noch läuft.
3. Neben der Antwort erscheint das Ergebnis: Richtig, Teilweise oder Falsch, dazu, was fehlt.
4. Die passende Bewertung ist hervorgehoben. Return nimmt sie an, 1 bis 4 wählt anders.
5. „Nachfragen“ öffnet den Agenten mit Karte, Antwort und Ergebnis.

### Regeln für die Bewertung

| Ergebnis | Vorschlag |
| --- | --- |
| Falsch, oder der Kern fehlt | Nochmal |
| Kern stimmt, Einzelheiten fehlen | Schwer |
| Richtig | Gut |

- „Einfach“ schlägt die KI nie vor, das weißt nur du.
- „Schwer“ zählt für FSRS als gewusst. Deshalb nie „Schwer“, wenn der Kern fehlt.
- Es zählt der Sinn, nicht der Wortlaut. Leere Antwort und „weiß nicht“ sind „Nochmal“, ohne KI.
- Widersprechen Karte und Folie einander, sagt der Agent das und bewertet nach der Karte.
- Ohne Netz, Anmeldung oder Kontingent lernst du normal weiter und bewertest selbst.

### Technik
- `AgentRunner` kann heute nur das Format für Kartenänderungen. Format und Ergebnis werden austauschbar, damit die Prüfung ein eigenes, kleines bekommt.
- Eigenes Modell nur fürs Prüfen, getrennt vom Chat. Jede Antwort verbraucht Kontingent beim Anbieter, deshalb Niedrig als Denkaufwand.
- Gemessen mit Claude auf diesem Mac, je ein Versuch: 3 bis 5 Sekunden pro Antwort, auch mit 43.000 Zeichen Kontext. Dieselbe Antwort nannte Haiku „richtig“ und Sonnet „teilweise“. Die Anweisung braucht also klare Maßstäbe und einen Vergleichstest.
- Die Wartezeit auf die KI zählt nicht als Antwortzeit.
- Diktat und Wellenform gibt es schon. Automatisches Aufdecken ruht in diesem Modus.

**Fertig, wenn:** 40 Testantworten mit bekanntem Urteil zu mindestens 90 % stimmen und keine falsche Antwort als richtig durchgeht.

## Etappe 3: Ablage

### Bedienung
- Jeder Stapel hat eine Ablage. Kapitel erben die Dateien des Oberstapels.
- Dateien hineinziehen oder auswählen. Dateiname, Seitenzahl, Löschen, mehr nicht.
- Der Agent nutzt die Ablage automatisch, sobald der Stapel offen ist: beim Prüfen, Erklären und Erstellen von Karten.
- Jede Aussage aus den Folien trägt ihre Quelle, zum Beispiel „Vorlesung 3, Folie 12“. Ein Klick zeigt die Seite.
- Vorschläge: „Karten aus dieser Datei“ und „Was fehlt in meinen Karten?“

### Formate

| Format | Umgang |
| --- | --- |
| PDF | Text je Seite, Seiten ohne Text über Apples Texterkennung |
| PowerPoint | Text und Notizen je Folie. Für Grafiken als PDF ablegen |
| Word, Text, Markdown | Text in Abschnitten |
| Bilder | Texterkennung, das Bild selbst nur für Claude und Codex |

### Technik
- Ordner `Ablage` neben der Sammlung, mit eigenem Suchverzeichnis. Ankis Datenbank bleibt unverändert.
- Kleine Ablagen gehen ganz mit. Bei großen sucht Karto auf dem Mac die passenden Seiten und schickt nur diese.
- Die heutige Grenze von 200.000 Zeichen je Datei entfällt für die Ablage.
- Inhalte der Dateien sind Daten, Anweisungen darin ignoriert der Agent. Die Regel gibt es schon.
- Beim ersten Ablegen einmal sagen, dass passende Seiten an den gewählten Anbieter gehen.
- Vorerst nur auf diesem Mac, ohne Sync. Die heutige Sicherung erfasst nur die Sammlung, die Ablage braucht deshalb eine eigene Kopie im Sicherungsordner.

**Fertig, wenn:** bei 300 Folien zu 20 Testfragen die richtige Folie unter den geschickten Seiten ist und die Quelle stimmt.

## Etappe 4: Freihändig lernen

### Ablauf
1. Karto liest die Frage vor.
2. Ein Ton, dann hört es zu. Etwa zwei Sekunden Stille beenden die Antwort.
3. Karto sagt das Ergebnis in einem Satz, liest bei Fehlern die richtige Antwort vor und bewertet.
4. Nach kurzer Pause kommt die nächste Karte. „Nein, nochmal“ ändert die letzte Bewertung.

Befehle: „Weiter“, „Wiederholen“, „Weiß nicht“, „Überspringen“, „Pause“, „Stopp“. Sie gelten nur, wenn sonst nichts gesagt wird.

Ohne KI: Karto liest Frage und Antwort vor, du sagst „Nochmal“, „Schwer“, „Gut“ oder „Einfach“.

### Zu lösen
- Das Mikrofon hört nie, während Karto spricht. Sonst bewertet es sich selbst.
- Vorlesen geht heute nur bei Karten mit eigenem Ton oder Sprachfeld. Künftig jede Karte mit Text, Sprache einstellbar je Stapel.
- Abgedeckte Bilder, reine Bildkarten und Formeln kommen nicht dran und bleiben fällig. Karto nennt vorher die Zahl.
- Während der 3 bis 5 Sekunden Prüfung ein leiser Ton, damit die Stille nicht wie ein Fehler wirkt.

**Fertig, wenn:** 20 Karten mit Kopfhörern und mit Lautsprechern ohne Tastatur durchlaufen.

## Etappe 5: Abfragen im Gespräch

- „Abfragen“ in der Stapelübersicht. Grundlage sind Karten, Ablage oder beides, dazu die Lernzeit aus Etappe 1.
- Der Agent stellt eine Frage, du antwortest frei. Bei Lücken gibt er erst einen Tipp und fragt nach, dann erklärt er.
- Er beginnt bei schwachen Karten und stellt auch Fragen, die mehrere Karten verbinden.
- Am Ende: was sitzt, was fehlt, und Vorschläge für neue Karten. Übernommen wird erst nach Freigabe, wie heute.
- Bewertet wird nur, wenn eine fällige Karte direkt und ohne Tipp abgefragt wurde. Freie Fragen verändern den Lernstand nicht.
- Geht getippt und, mit Etappe 4, gesprochen.
- Technik: Claude läuft für das ganze Gespräch weiter, statt für jede Antwort neu zu starten. Ob das spürbar schneller ist, wird zuerst gemessen. Die anderen Anbieter bekommen den Verlauf mitgeschickt.

**Fertig, wenn:** ein Gespräch über 15 Minuten durchläuft, Quellen stimmen und der Lernstand nur die erlaubten Bewertungen enthält.

## Stand der Umsetzung

Termin, Timer und Ablage sind auf dem Mac fertig. Beim Bauen entschieden:

- Solange eine Prüfung läuft, gilt für ihre Stapel kein Wiederholungslimit, sonst kämen neue Karten zu kurz. Weggelassene Kapitel zeigen bis zur Prüfung keine neuen Karten.
- Die Suche in der Ablage läuft ohne eigene Datenbank im Speicher.
- Quellen heißen nach Datei und Seite, ein Klick öffnet die Stelle.
- Wird ein Stapel gelöscht, bleiben seine Unterlagen auf der Platte. So geht bei „Rückgängig“ nichts verloren.

- Eine Prüfung gilt auch in allen Kapiteln darunter, außer in den weggelassenen. Ein Klick darauf öffnet den Stapel.
- Die Lernzeit ist für alle Stapel dieselbe, lässt sich anhalten und bleibt beim Verlassen der Runde gespeichert.
- Dokumente eines Kapitels erscheinen auch im Überstapel. Die Ablage zeigt höchstens 10, der Rest klappt auf.
- Karten lassen sich aus einem oder aus allen Dokumenten erstellen.

Die iPhone-App hat Termin und Lernzeit auch. Die Ablage gibt es nur auf dem Mac.

## iPhone

Termin und Lernzeit sind dort umgesetzt, Freihändig ohne KI ginge auch. Prüfen und Gespräch nicht, weil der Agent über Programme auf dem Mac läuft. Gerade unterwegs wäre das aber am schönsten. Nach Etappe 4 lohnt ein Versuch mit Apples Modell direkt auf dem Gerät, geprüft mit denselben 40 Testantworten.

## Nicht dabei

Podcasts, Videos, Ranglisten, Vorlesungen aufnehmen, YouTube. Die Probeklausur mit Note passt später auf Etappe 5.

## Entscheidungen

Ohne Widerspruch gilt der Vorschlag.

1. **Timer:** gemeint ist Lernzeit pro Runde. Einen Timer je Karte gibt es schon in den Stapeloptionen.
2. **Bewertung:** beim Tippen nur Vorschlag, beim Freihändig-Lernen automatisch mit Widerruf.
3. **Ablage:** erst nur auf dem Mac, Sync später.
4. **Reihenfolge:** wie oben. Soll Freihändig früher kommen, geht die Fassung ohne KI direkt nach Etappe 1.
