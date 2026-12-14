# Karto

Native Lernkarten-App für den Mac, kompatibel mit Anki. SwiftUI-Oberfläche auf Ankis Rust-Kern (`rslib`).

![Heute mit Agent](docs/heute.png)

![Vorschlag des Agenten](docs/agent.png)

## Aufbau

Links stehen die Stapel wie ein Chatverlauf, ein Klick beginnt sofort mit den Karten. In der Mitte liegt der Inhalt, rechts kommt mit ⌘J der Agent dazu. Er kennt die offene Karte, den Stapel oder die Einstellungen und schlägt Passendes vor.

## Funktionen

- Lernen mit FSRS, Widerrufen, Markierungen, Ton, Sprachausgabe und getippten Antworten
- Stapel, Tags, Ankis Suchsyntax, Sammelaktionen
- Editor mit Lücken, Formeln und Medien, dazu Bild abdecken
- Import von `.apkg`, `.colpkg` und CSV, Export als `.apkg`, `.colpkg` und Text
- Statistik, Stapeloptionen, Notiztypen, zusätzliche Lernrunden
- Agent über lokal installierte Programme mit eigenem Login: Claude Code, vorbereitet für Grok. Antworten laufen live mit, Text, PDF und Bilder lassen sich anhängen. Änderungen werden erst nach Freigabe übernommen, Kartenänderungen lassen sich in einem Schritt widerrufen.
- Heller und dunkler Modus

Konto und Synchronisierung sind in dieser Version nur eine Demo.

## Bauen

Benötigt macOS 15, Xcode und `brew install xcodegen rustup protobuf swift-protobuf`.

```bash
./scripts/bootstrap.sh   # baut Ankis Kern, einmalig und nach Kern-Updates
./scripts/build.sh       # baut die App nach build/Build/Products/Debug
```

Icons: `scripts/import-icons.py` übernimmt MingCute-Symbole.

Tests: `xcodebuild test -project Karto.xcodeproj -scheme Karto` und `swift test` in `Packages/AnkiCore`.

`KARTO_HOME=/pfad` startet mit einer separaten Sammlung.

## Lizenz

AGPL-3.0-or-later. Enthält Code von [Anki](https://github.com/ankitects/anki) (AGPL-3.0), [MathJax](https://www.mathjax.org) (Apache-2.0) und Icons von [MingCute](https://github.com/Richard9394/MingCute) (Apache-2.0). Karto steht in keiner Verbindung zu Anki.
