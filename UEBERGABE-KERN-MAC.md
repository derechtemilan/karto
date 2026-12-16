# Übergabe: KartoCore auf dem Mac

Stand 16.12.2026, etwa 12:40 Uhr. Für den nächsten Agenten. Der Plan steht in `PLAN-KERN-MAC.md`, das Verhalten in KartoCore unter `docs/ETAPPE-MAC.md`.

**In einem Satz:** Der Kern und die Testapp sind gebaut, der Vergleich mit Anki ist fast überall ohne Abweichung. Es fehlen ein Nachtest, eine Klärung, der iPhone-Test und die Doku.

## Regeln

1. **Reinraum:** Wer Rust in KartoCore schreibt, darf Ankis Code nie gesehen haben: weder `vendor/anki` noch `Packages/AnkiCore`. Er arbeitet nur nach `docs/` in KartoCore.
   Wer Ankis Code liest, schreibt nur Swift, Vergleichstests und Verhalten. Auch Konflikte im Rust-Code löst ein Bau-Agent.
2. **Die echte App** wird erst nach Milans Ja umgestellt. Gleiches gilt für Veröffentlichen und Pushen.
3. **Milans offene Dateien** im Hauptordner (Branch `v1`) nicht anfassen.
4. Andere Sitzungen arbeiten an `main`. Vor dem Zusammenführen neu einholen.
5. Neue Texte in `L()` und in den Katalog, deutsch und englisch. Kein Sparkles-Symbol.

## Wo was liegt

| Was | Ort | Stand |
| --- | --- | --- |
| App | `Karto/.claude/worktrees/kern-mac`, Branch `kern-mac` | Version 1.3.2 aus `main` ist drin |
| Kern, gesammelt | `KartoCore/.arbeit/mac`, Branch `mac` | `279c89f`, enthält die letzte Korrektur. 460 Tests bestanden beim Stand davor, `92b1e4f` |
| Kern, Bau-Agent | `KartoCore/.arbeit/mac-a`, Branch `mac-a` | gleich wie `mac` |
| Übrige Branches | `mac-b`, `mac-c`, `mac-d` | ganz in `mac` enthalten, können weg |
| Ausgangsstand | Marke `mac-basis` in beiden Repos | |

Nichts davon ist gepusht.

## Was fertig ist

- **Schnittstelle:** Die Mac-App spricht nur noch über `App/Core/EditingCore.swift` mit dem Kern. Dahinter stehen `AnkiEditing.swift` und `KartoEditing.swift`.
- **Kern:** Notizen, Tags, Notiztypen, Medien, Bild abdecken, CSV, Pakete, volle Statistik, Optimieren, Datenbankprüfung, Momentaufnahme, Fortschritt und Abbrechen.
- **Testapp „Karto Kern“:** Ziel `KartoKernMac`, Kennung `app.karto.kern.mac`, 27 MB statt 145 MB, ohne Ankis Code. Sync und Updates sind aus. Beim ersten Start kopiert sie die echte Sammlung nach `Application Support/Karto Kern`. Bisher lief sie nur mit einer Testsammlung, dort von Hand geprüft: Karte anlegen, Feld hinzufügen, widerrufen, Analyse.
- **Umbau eines Notiztyps:** Ist Sync an, fragt die App vorher, gleicht ab und sichert.
- **Export und Optimieren** laufen auf einer Momentaufnahme und sperren die Sammlung nicht.

## Ergebnisse

Gemessen mit dem Kern `92b1e4f`. Testsammlungen: 300, 4.000 und 50.000 Karten.

| Prüfung | Vergleiche | Abweichungen |
| --- | --- | --- |
| Bearbeiten, 4.000 Karten | 914.049 | 0 |
| Bearbeiten, 300 Karten, Startwert 4242 | 286.530 | 48, alle beim Bild abdecken (Offen 1) |
| Widerrufen | 696.489 | 0 |
| Textdateien | 274.449 | 0 |
| Pakete in beide Richtungen | 173.292 | 0 |
| Datenbankprüfung, 23 Fälle | 28.316 | 0 |
| Statistik, Details, Optimieren | 887 | 0 |
| Stapel und Optionen / Kartenbild | 80.653 / 431 | 0 |
| Suche und Widgets | 1.114 | 8, nur Widget-Zahlen (Offen 2) |
| Sync, beide mit KartoCore | 200 Abläufe | 0 Fehler |
| Sync, KartoCore und Anki (`ka`) | 8 Abläufe | 0 Fehler |
| Sync, Anki und KartoCore (`ak`) | lief noch | offen |

**Tempo** mit 50.000 Karten, Anki / KartoCore in ms: Datenbank prüfen 1.275 / 384, Export mit Lernstand 816 / 258, CSV mit 10.000 Zeilen 280 / 57, Analyse 82 / 23, Feld im Notiztyp dazu 133 / 91, Optimieren 246 / 167. Über der Grenze liegt nur die Textausgabe bei 4.000 Karten: 4 / 17.

**Mac-Tests:** Mit Ankis Kern bestanden alle (187, davon 34 nur auf Wunsch), aber vor dem Einholen von 1.3.2. Mit KartoCore liefen 95 Tests, drei fielen durch: Der fehlende Notiztyp zum Eintippen ist inzwischen ergänzt, aber nicht nachgetestet. `testOwnMenus` und `testUsagePanel` bestanden einzeln mit beiden Kernen.

## Offen, in dieser Reihenfolge

1. **Letzte Korrektur nachtesten.** `279c89f` behebt zwei Dinge: `addOcclusion` scheiterte, wenn im Typ „Bild abdecken“ ein Feld entfernt wurde, und `textExport` wartete unnötig auf die Platte. In der App steckt sie noch nicht. `cargo test` im Kern, dann `kern-einsetzen.sh`, dann `testBearbeiten KARTO_NAMEN=klein KARTO_RUNDEN=200 KARTO_SAAT=4242` und `testTempoBearbeiten` wiederholen.
2. **Widget-Zahlen.** `testSuchen KARTO_NAMEN=klein` weicht um ein bis zwei Karten ab, nachdem der Test einen Suchstapel mit höchstens 20 Karten angelegt hat. Ursache unbekannt. Vermutung: Beide Kerne wählen bei Gleichstand andere Karten. Erst mit `KARTO_SELBST=1` (Anki gegen sich selbst) laufen lassen, dann mit dem Kern vor dem Umbau. In `etappe-7.md` war der Test ohne Abweichung.
3. **Sync `ak`** zu Ende laufen lassen.
4. **Alle Mac-Tests** auf dem jetzigen Stand, einmal mit Ankis Kern und einmal mit `TEST_RUNNER_KARTO_KERN=karto`.
5. **iPhone.** Das ganze Framework mit `scripts/kartocore.sh` bauen, bisher ist nur der macOS-Teil neu. Dann `KartoMobile` bauen und testen. Seit dem Umbau wurde die iPhone-App nicht gebaut.
6. **Doku:** Ergebnisse als `docs/messungen/mac.md`, dazu README, `PLAN-KERN.md`, `PLAN-WINDOWS-LINUX.md` und die Seite `/open-source` im Repo `Karto-Website`.
7. **Testapp** als Release neu bauen und Milan geben. Danach Probebetrieb.
8. **Umstieg** nur nach Milans Ja: Ziel `Karto` auf `KartoCore` und `KARTO_KERN` umstellen, mit Sicherung davor. Der Rückweg zur alten Version braucht noch einen eigenen Test.

## Gewollte Unterschiede zu Anki

- KartoCore hält den Höchstabstand auch nach „Nochmal“ ein.
- Leere Karten zeigen einen Hinweis statt einer leeren Seite.
- Steht der Stapel in einer Spalte der Textdatei, gilt er. Mit Ankis Kern hielt die App ihn für ein Feld.
- Das Entfernen des Tags `::b` trifft auch `blank::b`.
- Vorlagen für Ankis Kartenliste bleiben beim Umbenennen eines Felds leer.
- Ein verlorener Notiztyp behält bei der Reparatur seine Kennung.

## Nächste Idee: einfachere Lückentexte

Milan findet Lückentexte zu schwer zu bedienen. Vorgeschlagen, noch **nicht** entschieden oder gebaut: Hinweis im leeren Feld, Knopf „Lücke“ direkt am markierten Wort, farbige Lücken statt `{{c1::…}}`, Klick auf eine Lücke für Tipp, Zusammenfassen und Entfernen, automatischer Wechsel zum Typ „Lückentext“, Anzeige „3 Lücken, ergibt 3 Karten“. Gespeichert wird weiter Ankis Format, der Kern bleibt gleich. Der Editor steckt in `App/Views/FieldEditor.swift`, die Seite in `ComposeView.swift`. Empfohlen: erst den Kern abschließen, dann das als eigene Änderung.

## Befehle

Im Ordner `kern-mac`:

```bash
scripts/kern-mac/kern-einsetzen.sh
```

```bash
scripts/kern-mac/vergleich.sh testBearbeiten KARTO_NAMEN=klein KARTO_RUNDEN=200 KARTO_SAAT=4242
```

```bash
scripts/kern-mac/sync.sh kk 200 1 schnell
```

```bash
TEST_RUNNER_KARTO_KERN=karto xcodebuild test -project Karto.xcodeproj -scheme Karto -derivedDataPath build.noindex -destination 'platform=macOS,arch=arm64'
```

Kerntests in `KartoCore/.arbeit/mac`, vorher `export PATH="/opt/homebrew/opt/rustup/bin:$PATH"`: `cargo test`.

Immer nur einen Lauf von `xcodebuild` gleichzeitig, unter Last fallen Tests der Oberfläche durch. Der Platz auf der Platte ist knapp: Jeder `target`-Ordner wird rund 10 GB groß.
