# Karto

Native Lernkarten-App für den Mac, kompatibel mit Anki. SwiftUI-Oberfläche auf Ankis Rust-Kern (`rslib`).

## Funktionen

- Lernen mit FSRS, Widerrufen, Markierungen, Ton, Sprachausgabe und getippten Antworten
- Stapel, Tags, Ankis Suchsyntax, Sammelaktionen
- Editor mit Lücken, Formeln und Medien, dazu Bild abdecken
- Import von `.apkg`, `.colpkg` und CSV, Export als `.apkg`, `.colpkg` und Text
- Statistik, Stapeloptionen, Notiztypen, zusätzliche Lernrunden
- Agent über die lokal installierte Claude Code CLI. Änderungen werden erst nach Freigabe übernommen und lassen sich in einem Schritt widerrufen.

Konto und Synchronisierung sind in dieser Version nur eine Demo.

## Bauen

Benötigt macOS 15, Xcode und `brew install xcodegen rustup protobuf swift-protobuf`.

```bash
./scripts/bootstrap.sh   # baut Ankis Kern, einmalig und nach Kern-Updates
./scripts/build.sh       # baut die App nach build/Build/Products/Debug
```

Tests: `xcodebuild test -project Karto.xcodeproj -scheme Karto` und `swift test` in `Packages/AnkiCore`.

`KARTO_HOME=/pfad` startet mit einer separaten Sammlung.

## Lizenz

AGPL-3.0-or-later. Enthält Code von [Anki](https://github.com/ankitects/anki) (AGPL-3.0), [MathJax](https://www.mathjax.org) (Apache-2.0) und Icons von [MingCute](https://github.com/Richard9394/MingCute) (Apache-2.0). Karto steht in keiner Verbindung zu Anki.
