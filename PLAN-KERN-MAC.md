# KartoCore für den Mac: Plan

Stand 16.12.2026. Nur ein Plan, es ist nichts gebaut. Er setzt `PLAN-KERN.md` aus `main` fort. Keine Rechtsberatung.

## Ziel

Die Mac-App läuft auf KartoCore statt auf Ankis Kern.

- **Qualität:** gleiche Ergebnisse wie Anki, geprüft Schritt für Schritt auf Kopien derselben Sammlung.
- **Tempo:** nirgends spürbar langsamer, deutlich schneller dort, wo man heute wartet.
- **Daten:** Das Dateiformat bleibt. Sync, Sicherungen und der Rückweg zu Ankis Kern funktionieren weiter.

## Kurzfassung

| | |
| --- | --- |
| Schon fertig | Lernen, Suche, Stapel, Optionen, Import, Sicherung, Sync. Läuft auf dem iPhone und ist gegen Anki geprüft |
| Fehlt | Karten und Notiztypen bearbeiten, volle Statistik, CSV, Export, Optimieren, Datenbankprüfung, Übernahme aus Anki |
| Aufwand | **Gut 1,5 Stunden** bis zur Testapp „Karto Kern“, nur das Reparieren der Datenbank fehlt dort noch, mit fünf parallelen Bau-Agenten. Danach noch etwa 1 Stunde Feinschliff während deines Probebetriebs |
| Größtes Risiko | Notiztypen ändern: Das schreibt viele Karten um und kann beim Sync eine Entscheidung erzwingen |

Der erste Entwurf lag bei 4 bis 5 Stunden, weil die Etappen nacheinander liefen. Jetzt überlappen sie, und was die Testapp nicht braucht, kommt danach. Der Vergleich mit Anki ist auf Milans Wunsch kürzer, prüft aber weiter jeden Bereich.

## Ausgangslage

**Wo die Teile liegen**

| Was | Stand |
| --- | --- |
| Karto, `main` | neuester Stand, enthält `kern` und `v1`, ist veröffentlicht |
| Karto, Hauptordner auf `v1` | 43 Commits dahinter. Dort liegt „Mehr lernen“ noch nicht eingecheckt: `App/Store/Study.swift` und `Tests/MoreStudyTests.swift` |
| KartoCore, `main` | neuester Stand, enthält Sync und Import, ist veröffentlicht |

**Was die App direkt von Anki benutzt:** 21 Dateien außerhalb von `App/Core`. Die meisten Stellen haben `TransferSheets`, `AgentStore`, `NoteSheets`, `NoteTypesSheet`, `ComposeView`, `StatsView` und `AnkiTransfer`. Alle laufen über `library.client`, `perform` oder `performSlow` in `App/Core/Anki/AnkiAccess.swift`. Mit einem anderen Kern stürzt die App dort ab, weil der Typ fest erzwungen wird (`as!`).

**Was KartoCore noch fehlt**

| Bereich | Funktionen |
| --- | --- |
| Notizen | anlegen mit beliebigem Typ und Tags, ändern, prüfen (leer, doppelt, Lücken), Tags setzen und entfernen, Vorgaben für neue Karten, löschen nach Notiz |
| Karten | Fälligkeit setzen, Suchstapel neu aufbauen und leeren, Details mit Verlauf |
| Medien | Datei hinzufügen, Bild abdecken samt eigenem Typ |
| Notiztypen | vollständig lesen, ändern, anlegen, kopieren, löschen, Vorschau ohne Speichern |
| Auswertung | Kartenbestand, Tageszeit, Abstände, Vorschau 30 Tage |
| Lernplanung | Werte aus dem eigenen Verlauf berechnen |
| Dateien | CSV lesen und schreiben, `.apkg` schreiben, ganzes Anki-Profil übernehmen |
| Wartung | Datenbank prüfen und reparieren |

**Was wir wiederverwenden:** Widerrufen über `Edit`, Paket schreiben (`files/package.rs`), Prüfsummen und Text (`plain.rs`), Tags (`tags.rs`), Kartenbild (`render/`), Verlauf gesammelt lesen (`memory.rs`), Suchstapel füllen und leeren (`filtered.rs`, `noteops.rs`), Suche nach Profil. Die Optimierung steckt im Paket `fsrs`, das schon eingebaut ist.

## Tempo heute und Ziele

Ankis Kern, gemessen am 16.12.2026 auf diesem Mac (M2 Pro) mit Kopien der Testsammlungen. Median aus 2 bis 50 Läufen in ms, ein Durchgang, andere Programme liefen mit. Die Ziele sind Vorgaben, noch keine Messwerte.

| Aktion | 4.000 Karten | 50.000 Karten | Ziel bei 50.000 |
| --- | --- | --- | --- |
| Datenbank prüfen | 100 | 1.317 | unter 400 |
| Export `.apkg` mit Lernstand | 73 | 755 | unter 400 |
| CSV mit 10.000 Zeilen importieren | 182 | 211 | unter 120 |
| Feld im Notiztyp dazu (26.924 Notizen) | 9 | 139 | unter 100 |
| Analyse: alles und 6 Stapel | 13 | 78 | unter 30 |
| Export als Text | 4 | 55 | unter 40 |
| Lernwerte optimieren (97.048 Wiederholungen) | 117 | 252 | gleich |
| 1.000 Notizen speichern | 18 | 19 | unter 15 |
| 1.000 Notizen anlegen | 11 | 14 | unter 14 |
| 1.000 Notizen taggen | 2,5 | 2,3 | gleich |
| 200 Karten: Fälligkeit setzen | 1,3 | 2,6 | gleich |
| Eine Notiz speichern, Kartendetails, Vorschau, CSS ändern | unter 0,3 | unter 0,3 | gleich |

**Was das heißt:** Beim einzelnen Bearbeiten ist Anki schon so schnell, dass niemand einen Unterschied merkt. Gewinnen lässt sich an drei Stellen:

1. **Lange Arbeiten** aus der Tabelle oben.
2. **Neu laden nach jeder Änderung.** Die App liest danach alle Stapel neu, auch beim automatischen Sichern einer Notiz. Auf dem iPhone 14 Pro dauert das mit 50.000 Karten bei Anki 9,9 ms, bei KartoCore 0,8 ms. Beim Bewerten sind es 10,3 gegen 1,5 ms.
3. **Viele kleine Aufrufe.** `noteIDs(for:)` und `usualType` fragen Karte für Karte. Ein Sammelaufruf ersetzt sie.

**Grenze wie bisher:** Ein Wert fällt durch, wenn er mehr als 10 % und zugleich mehr als 5 ms langsamer ist als Anki. Ein verfehltes Ziel hält den Umstieg nicht auf, ein Wert über der Grenze schon.

## Entscheidungen im Bau

| Frage | Festlegung |
| --- | --- |
| Schnittstelle | Neues Protokoll `EditingCore` für alles, was nur der Mac braucht, mit eigenen Swift-Typen. `LearningCore` und die iPhone-App bleiben, wie sie sind |
| Reihenfolge | Erst läuft die App über `EditingCore` mit **Ankis** Kern weiter. Dann kommt KartoCore dahinter. So vergleichen dieselben Tests beide Kerne |
| Notiztypen | Der Kern bekommt nur die Änderungen und mischt sie in die gespeicherten Daten. Felder, die Karto nicht kennt, bleiben erhalten |
| Testen | Eigene App „Karto Kern“ für den Mac, mit eigener Kennung, eigenem Ordner und einer Kopie der Sammlung. Sync ist dort aus |
| Umstieg | Erst nach deinem Ja, mit Sicherung davor |

### Wer was darf

KartoCore steht unter MIT, Ankis Code unter AGPL. Deshalb bleiben die Rollen getrennt:

- **Bauen:** frische Agenten ohne Zugriff auf `vendor/anki` und `Packages/AnkiCore`. Sie arbeiten nur nach `docs/` in KartoCore.
- **Prüfen:** Diese Sitzung hat Ankis Code gelesen. Sie schreibt Verhalten, Vergleichstests und den Swift-Teil, aber **keine Zeile Rust** in KartoCore. Abweichungen meldet sie nur als Verhalten.
- Ein Agent, der aus dieser Sitzung abgezweigt wird, kennt alles Gelesene und darf deshalb nicht bauen.
- Dieser Plan enthält nur Verhalten und darf den Bau-Agenten vorliegen.

## Etappen

Wann was läuft, steht unter „Reihenfolge und Zeit“.

### 0. Fundament

- Neuer Branch `kern-mac` aus `main`, in beiden Repos und in eigenen Ordnern. Veröffentlicht wird nichts ohne dein Ja.
- „Mehr lernen“ aus dem Hauptordner vorher sichern und an `LearningCore` anpassen, sonst kollidiert es später mit Etappe 1.
- Stand markieren (`mac-basis`), damit jede Messung denselben Vergleich hat.
- Neue Messungen und Testsammlungen ergänzen: viele Felder, viele Vorlagen, Bild abdecken, 30.000 Notizen in einem Typ, beschädigte Dateien.
- `docs/ETAPPE-MAC.md` in KartoCore: das Verhalten aus diesem Plan, mit Beispielen und erwarteten Werten.

**Fertig, wenn:** beide Branches bauen, „Mehr lernen“ enthalten ist und die Tabelle oben per Skript wiederholbar ist.

### 1. Schnittstelle in der App

- `EditingCore` anlegen und mit Ankis Kern erfüllen.
- Alle 21 Dateien umstellen. Danach kennt nur noch `App/Core/Anki` Ankis Typen.
- Auch `AnkiTransfer` umstellen. Es öffnet eine zweite Sammlung neben der eigenen.
- `library.client` entfernen. Bleibt eine Stelle übrig, meldet sie der Compiler.

**Fertig, wenn:** außerhalb des Adapters nichts mehr `Anki_` benutzt und alle Mac-Tests unverändert bestehen. Dieser Schritt ist auch ohne den Rest nützlich.

### 2. Gemeinsame Grundlage im Kern

Das brauchen mehrere Bereiche, deshalb zuerst und von einem Agenten:

- `Edit` um Notiztypen, Felder, Vorlagen und Tags erweitern. Felder und Vorlagen haben einen Schlüssel aus zwei Teilen.
- Karten für eine Notiz erzeugen, an einer einzigen Stelle für Anlegen, Ändern, CSV und Prüfung.
- Sammelweise schreiben: vorbereitete Befehle und Kennungen im Block statt einer Abfrage je Zeile.
- Jede Änderung meldet, was sie betrifft: Text, Karten, Stapel, Typen oder Tags. Danach richten sich Zwischenspeicher und Neuladen.

**Fertig, wenn:** die vorhandenen Tests bestehen und Widerrufen für alle neuen Tabellen jede Zeile genau wiederherstellt.

### 3. Vier Bereiche parallel

Jeder Agent hat eigene Dateien und einen eigenen Arbeitsordner. Gemeinsame Dateien wie `api.rs` führt einer am Ende zusammen.

| | Inhalt | Neue Dateien |
| --- | --- | --- |
| **A** Notizen | Anlegen, Ändern, Prüfen, Tags, Vorgaben, Fälligkeit, Suchstapel, Medien, Bild abdecken | `notes/` |
| **B** Notiztypen | Lesen, Ändern, Anlegen, Löschen, Vorschau ohne Speichern | `types/` |
| **C** Dateien | CSV, Text, `.apkg`, Übernahme eines Profils | `files/csv.rs`, `files/export.rs` |
| **D** Zahlen | Volle Statistik, Kartendetails, Optimieren, Datenbankprüfung | `figures/`, `check.rs` |

Nebenher schreibe ich `KartoLearningCore+Editing.swift` und die Vergleichstests.

**Fertig, wenn:** jeder Bereich eigene Tests hat und `EditingCore` mit KartoCore vollständig ist.

### 4. Vergleich mit Anki

Beide Kerne bekommen dieselben Schritte, danach wird jede Zeile der Datei verglichen. `Vergleich/Umfang.swift` wird dafür erweitert.

| Prüfung | Umfang |
| --- | --- |
| Zufällige Änderungen an Notizen, Tags, Typen, Fälligkeit | 200 Runden je Sammlung |
| Widerrufen und Wiederholen nach jeder Art von Änderung | Datei danach gleich wie vorher |
| CSV mit allen Trennzeichen, Kopfzeilen, Anführungszeichen, Doppelten | 25 Dateien |
| `.apkg`: Anki liest unseres, wir lesen Ankis | alle Optionen, beide Richtungen |
| Statistik | alle Zahlen, 20 Suchen |
| Optimieren | gleiche Eingabe, gleiche Werte |
| Datenbankprüfung | 15 gezielt beschädigte Sammlungen |
| Sync nach jeder Art von Änderung | Mac gegen iPhone, 200 zufällige Abläufe |
| Nach jeder Runde | Ankis eigene Prüfung findet nichts |

**Fertig, wenn:** keine ungeklärte Abweichung bleibt. Gewollte Unterschiede stehen einzeln im Bericht.

### 5. Tempo in der App

- **Gezielt neu laden:** Ändert sich nur Text, bleiben Stapelzahlen und Warteschlange stehen.
- **Analyse in einem Aufruf:** Karten und Verlauf einmal lesen und auf alle Stapel verteilen, statt bis zu siebenmal.
- **Sammelaufrufe** für Karten und Notizen in Listen.
- **Vorschau:** Vorlagen nur neu zerlegen, wenn sie sich geändert haben.
- **Lange Arbeiten blockieren nicht:** Export und Optimieren laufen auf einer Momentaufnahme der Datei, mit Fortschritt und Abbrechen.

**Fertig, wenn:** kein Wert über der Grenze liegt und `SpeedTests` beim Seitenwechsel keine längere Pause zeigt als heute.

### 6. Umstieg und dein Probebetrieb

1. „Karto Kern“ auf einer Kopie deiner echten Sammlung. Du benutzt sie ein paar Tage.
2. Nach deinem Ja bekommt die richtige App den neuen Kern.
3. Beim ersten Start: einmal synchronisieren, dann sichern, dann öffnen. Schlägt das Öffnen fehl, bleibt die Datei unverändert.
4. Ankis Kern bleibt nur für Vergleichstests im Repo, nicht mehr in der App.
5. README, Lizenzhinweise, `PLAN-KERN.md` und die Seite `/open-source` anpassen.

**Rückweg:** Die alte Version öffnet dieselbe Datei weiter, denn das Format bleibt gleich. Das wird mit einem Test abgesichert, nicht nur angenommen.

## Fallstricke

### Daten und Sync

Eine Abweichung ist gewollt und bleibt: KartoCore hält den Höchstabstand auch nach „Nochmal“ ein, Anki nicht.

| Fallstrick | Was passiert | Gegenmittel |
| --- | --- | --- |
| **Aufbau eines Notiztyps ändern** | Felder oder Vorlagen hinzufügen, löschen oder umsortieren, ein anderes Sortierfeld und das Löschen eines Typs markieren die Sammlung als umgebaut. Beim nächsten Sync gewinnt dann eine Seite ganz, die andere verliert ihre Änderungen | Vorher synchronisieren und sichern, dann klar warnen. Genau dieselben Fälle markieren wie Anki. Umbenennen, CSS und Vorlagentext lösen es nicht aus |
| **Reparatur markiert ebenfalls** | Auch die Datenbankprüfung löst in mehreren Fällen diese Entscheidung aus | Gleicher Weg: erst Sync, dann prüfen |
| **Unbekannte Felder gehen verloren** | Schreibt der Kern nur, was er kennt, verschwinden Einstellungen anderer Programme | Gespeicherte Daten ändern statt neu bauen. Test mit erfundenen Zusatzfeldern |
| **Löschungen nicht vermerkt** | Gelöschte Karten kommen über den Sync zurück | Jede gelöschte Karte und Notiz eintragen, in der Dateiprüfung vergleichen |
| **Zufall und Uhr** | Zufällige Positionen und Zeiten machen Vergleiche wertlos | Uhr im Test festhalten, bei Zufall nur Anzahl und Grenzen vergleichen |

### Karten und Notizen

| Regel | Folge, wenn sie fehlt |
| --- | --- |
| Wird eine Vorderseite leer, bleibt die vorhandene Karte trotzdem bestehen | Lernstand gelöscht |
| Eine Notiz behält immer mindestens eine Karte | Notiz ohne Karte, unsichtbar |
| Neue Karten einer alten Notiz gehen in deren Stapel, wenn alle ihre Karten im selben liegen. Sonst gilt der Stapel der Vorlage, dann der zuletzt benutzte, dann der erste | Karten tauchen im falschen Stapel auf |
| Suchstapel sind nie Ziel für neue Karten | Karten verlieren ihren Heimatstapel |
| Lücke 3 ist Karte 3, auch wenn 1 und 2 fehlen. Höchste Nummer ist 499 | Lernstand hängt an der falschen Lücke |
| Eine unveränderte Notiz wird nicht geschrieben | Unnötiger Sync bei jedem automatischen Sichern |
| Sortierfeld und Prüfsumme bei jeder Änderung neu berechnen | Suche und Erkennung von Doppelten falsch |
| Umlaute vereinheitlichen, aber nur wenn die Einstellung an ist. Tabulator und Zeilenumbruch bleiben | Text verändert sich still. Die jetzige Funktion zum Anlegen ist hier zu prüfen |
| Tags: vorhandene Schreibweise übernehmen, sortieren, Doppelte entfernen | Derselbe Tag in zwei Schreibweisen |
| Bei FSRS behalten neue Karten beim Setzen der Fälligkeit das Intervall 0. Jede Änderung kommt in den Verlauf | Falsche nächste Abstände |

### Notiztypen

- Felder und Vorlagen werden über ihren alten Platz zugeordnet, nicht über den Namen. Sonst wandert Inhalt beim Umbenennen ins falsche Feld.
- Umbenannte und gelöschte Felder auch in allen Vorlagen anpassen. Verliert eine Vorderseite ihr letztes Feld, kommt das erste verbliebene hinein.
- Prüfen: mindestens ein Feld und eine Vorlage, gültige Namen, keine zwei gleichen Vorderseiten, jede Vorderseite mit Feld, Lückentypen mit Lücke auf beiden Seiten.
- Karten entstehen nur neu, wenn eine Vorlage dazukommt oder sich eine Vorderseite ändert.
- Beim Löschen eines Typs verschwinden Notizen, Karten und gemerkte Vorgaben. Ein anderer Typ wird der aktuelle.
- **Widerrufen** hält alle geänderten Zeilen im Speicher. Bei 50.000 Notizen messen. Wird es zu viel, kommen große Schritte in eine Datei neben der Sammlung.

### Dateien

- **CSV:** Byte-Marke am Anfang, Kopfzeilen mit `#`, alte Zeile `tags:`, Zeilenumbruch in Anführungszeichen, Zeilen mit unterschiedlich vielen Spalten. Ohne HTML wird der Text geschützt und Umbrüche werden zu `<br>`.
- **Doppelte:** erst über die eindeutige Kennung, sonst über das erste Feld im selben Typ. Je nach Einstellung wird aktualisiert, behalten oder doppelt angelegt. Ein Treffer mit anderem Typ wird nicht überschrieben.
- **Export ohne Lernstand:** Karten zurücksetzen, Markierungen, Tageszähler und die Tags `leech` und `marked` entfernen, Suchstapel in normale Stapel umwandeln.
- **Export schreibt zuerst daneben** und ersetzt die Zieldatei erst am Ende. Bricht er ab, bleibt die alte erhalten.
- **Medien:** gleicher Name mit anderem Inhalt bekommt einen neuen Namen, gleicher Inhalt wird nicht doppelt abgelegt. Lange und verbotene Namen kürzen.
- **Übernahme aus Anki:** immer eine Kopie samt `-wal`. Anki darf dabei nicht offen sein, ältere Formate werden angehoben.

### App und Technik

- **Eine Sperre für alles.** KartoCore hält die Datei exklusiv offen, eine zweite Leseverbindung geht nicht. Deshalb die Momentaufnahme in Etappe 5. Auf demselben Laufwerk ist sie ein Klon.
- **Export der ganzen Sammlung** verlangt beim eigenen Kern eine geschlossene Datei. Auch das löst die Momentaufnahme.
- **Schritte des Agenten** fassen viele Änderungen zu einem Widerrufen zusammen. Nach 30 Schritten ist der Anfang weg. Deshalb nach jedem Teil zusammenfassen, nicht erst am Ende.
- **Namen fürs Widerrufen** stehen in der App. Jeder neue Schritt braucht einen Text in `L()` und im Katalog, auf Deutsch und Englisch.
- **Fehlertexte** kommen bisher teils von Anki. Die Datenbankprüfung braucht eigene Sätze.
- **Bewertete Karte wird gelöscht oder geändert,** während eine Lernrunde läuft: Warteschlange danach neu aufbauen.
- **Statistik:** Ankis Zeiträume und Tagesgrenzen gelten, nicht der Kalendertag. Pausierte Karten zählen im Bestand extra.

## Reihenfolge und Zeit

**Bis zur Testapp: gut 1,5 Stunden**

| Minute | Ich | Bau-Agenten |
| --- | --- | --- |
| 0 bis 15 | Branches, Verhalten aufschreiben, alle Aufrufe mit Ein- und Ausgabe festlegen | – |
| 15 bis 35 | App auf `EditingCore` umstellen | Einer baut die Grundlage. **C** (CSV lesen, Export) und **D** (Zahlen) starten sofort, sie brauchen sie kaum |
| 35 bis 75 | App fertig umstellen, Vergleichstests schreiben | **A** und **B** bauen auf der Grundlage, **C** und **D** werden fertig |
| 60 bis 90 | Jeden Bereich vergleichen, sobald er fertig ist | Abweichungen sofort beheben |
| 90 bis 100 | Tempo messen, Testapp bauen | – |

**Was die Zeit spart**

- Die Aufrufe stehen zuerst fest. So entstehen App und Kern gleichzeitig.
- Verglichen wird Bereich für Bereich, nicht erst am Ende.
- Der Vergleich nutzt weniger Runden und Dateien. Seltene Sonderfälle können dadurch später auffallen, deshalb zählt der Probebetrieb mehr. Widerrufen, Notiztypen und Sync bleiben in jedem Fall dabei, dort ginge sonst Lernstand verloren.

**Was danach kommt, etwa 1 Stunde**

- Gezieltes Neuladen, Sammelaufrufe, Momentaufnahme mit Fortschritt und Abbrechen. Export und Optimieren laufen in der Testapp, sperren den Kern aber so lange.
- Reparieren in der Datenbankprüfung. Die Testapp findet Fehler, behebt sie aber noch nicht.
- README, Lizenzhinweise und Website.

Die richtige App stellt erst um, wenn auch das fertig ist, jede Prüfung aus Etappe 4 besteht und kein Wert über der Tempogrenze liegt.

**Unsicher ist der Vergleich.** Beim iPhone kamen dort die meisten Nachbesserungen. Findet er viel, werden daraus eher 2,5 Stunden. Dann verschiebt sich die Testapp, weiter gekürzt wird nicht.

## Offen für dich

| Frage | Vorschlag |
| --- | --- |
| Bleibt die Mac-App unter AGPL? | Ja, wie die iPhone-App. Ohne Ankis Code wäre es aber keine Pflicht mehr, solange der übrige Code dir allein gehört |
| Windows und Linux | `PLAN-WINDOWS-LINUX.md` setzt noch auf Ankis Kern. Nach dem Umstieg besser auch dort KartoCore, dann gibt es nur einen Kern zu pflegen |
| Warnung vor dem Umbau eines Notiztyps | Nur zeigen, wenn Sync an ist |
