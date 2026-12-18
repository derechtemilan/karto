# Karto

English | [Deutsch](README.de.md)

Open-source, native flashcard app for Mac and iPhone, fully compatible with Anki files (`.apkg` and `.colpkg`). An AI agent turns your PDFs, slides and lecture notes into cards, and Karto schedules them up to your exam date. Built with SwiftUI on our own fast study engine, [KartoCore](https://github.com/derechtemilan/KartoCore) (Rust, MIT).

[Website](https://hellokarto.app/en) | [Download for Mac](https://hellokarto.app/en/download) | [Karto vs. Anki](https://hellokarto.app/en/karto-vs-anki) | [AI agent](https://hellokarto.app/en/ai-agent) | [Open source and benchmarks](https://hellokarto.app/en/open-source)

For Macs with Apple silicon, macOS 15 or later. Free, no account needed. The iPhone app is in beta: [join on TestFlight](https://testflight.apple.com/join/kaYXAeXu) (iOS 26 or later).

![A microeconomics deck in Karto with an exam in 12 days. On the right, the agent answers a question and names the page in the slides.](docs/deck-en.png)

<img src="docs/agent-en.png" width="357" alt="The agent suggests two new cards and one edit, with buttons to apply or discard them.">

## Features

- Study with FSRS, undo, flags, audio, text-to-speech and typed answers
- Decks, tags, search syntax and bulk actions
- Editor with cloze deletions, formulas and media, plus image occlusion
- Import `.apkg`, `.colpkg` and CSV, export `.apkg`, `.colpkg` and text
- Statistics, deck options, note types, extra study sessions, database check and repair
- AI agent through locally installed programs with your own login: Claude, Gemini via Antigravity, Grok Build and Codex. Replies stream live, and you can attach text, PDFs and images. Edits to the open card apply right away and can be undone, everything else waits for your approval. [More on the agent](https://hellokarto.app/en/ai-agent)
- Bring over existing Anki collections with progress, statistics and settings. [Karto and Anki compared](https://hellokarto.app/en/karto-vs-anki)
- Exam date per deck: spreads new cards over the days before it and plans one last round
- Study time with pause. Time you have started stays put when you leave
- Select several decks (⇧ or ⌘) to move, archive or delete them together or assign them to a profile
- Files per deck: PDF, PowerPoint, Word, text and images. The agent reads the relevant pages and names its source. The files stay on your Mac and are not synced
- Light and dark mode
- English and German, following your system language

### Layout

Decks are on the left, like a list of chats, and one click shows the deck's overview. The content sits in the middle, and ⌘J brings in the agent on the right. It knows the open card, deck or settings and makes suggestions to match.

### Account

Optional. Sign in with email and password or with Google, through Supabase. You can delete the account in the settings. Your cards and progress stay on your device.

### Sync

Off by default, switch it on in the settings under "Sync". Your data is stored in your own iCloud or Google Drive, Karto runs no server for it. Sync covers cards, decks, options, progress and every answer, so statistics too, and images and audio if you want. The process lives in `App/Store/SyncRun.swift`, and KartoCore does the merging directly on Mac and iPhone. For Google Drive, Karto uses its own OAuth client (`GoogleDrive.clientID`) with access to nothing but the hidden app folder.

## KartoCore

Karto runs on [KartoCore](https://github.com/derechtemilan/KartoCore), our own study engine, written from scratch in Rust and released under the MIT License:

- **Fast, even with 50,000 cards:** On the Mac, KartoCore checks the database in 379 ms, exports packages with progress in 252 ms, imports 10,000 CSV rows in 65 ms and calculates the full analytics in 23 ms. On the iPhone, it loads decks about 9× faster and grades about 6× faster than the Anki reference we measure against, and statistics take 85 instead of 188 MB of memory.
- **Direct sync without a server:** Collections are merged file against file through your own iCloud or Google Drive.
- **Full file compatibility:** FSRS, `.apkg`, `.colpkg`, note types, cloze deletions, formulas and image occlusion work directly, without conversion.

Test conditions and results are on [hellokarto.app/en/open-source](https://hellokarto.app/en/open-source), the raw logs in [`docs/messungen/`](docs/messungen) (in German).

## iPhone

`Mobile/` is the iPhone app for studying: decks, a study view with Liquid Glass, statistics, search, sign-in and the main settings. It shares the study session, card rendering, account and KartoCore with the Mac app. It requires iOS 26.

Cards get onto the iPhone as `.apkg` or `.colpkg`, via AirDrop or the Files app. With sync on, Mac and iPhone show the same content, including the archive and exam dates.

Archived decks are not counted anywhere. To archive, press and hold a card's title, swipe left in the list or use the deck's menu. The button at the very bottom of the home screen opens the archive.

Exam date and study time are on a deck's page, and study time is also in the menu while studying. Study time only applies to that iPhone.

If there are many new images and sounds, Karto syncs the cards first and loads the files afterwards, starting with cards due today and ending with the archive (`SyncRun.fetchMedia`). On the iPhone this continues in the background through `Mobile/BackgroundLoad.swift`. After an interruption, only the files that had not arrived yet are missing.

`Widget/` contains three Home Screen widgets: cards left, statistics, and both combined. The app stores its numbers in the shared folder `group.app.karto`, including those for the next few days.

Before building, run `./scripts/kartocore.sh`, which builds KartoCore for Mac, iOS and the simulator from the neighboring folder. Then `./scripts/lizenzen.py` rewrites the license texts for the iOS settings. Build with the `KartoMobile` scheme. For a real iPhone, create `Mobile/Team.xcconfig` with `DEVELOPMENT_TEAM = …`.

## Building

Requires macOS 15, Xcode and `brew install xcodegen rustup`. Put [KartoCore](https://github.com/derechtemilan/KartoCore) in a folder next to this repository.

```bash
./scripts/kartocore.sh   # builds KartoCore from the neighboring folder
./scripts/build.sh       # builds the Mac app and puts it in your Applications folder
```

Icons: `scripts/import-icons.py` imports MingCute icons.

Tests: `xcodebuild test -project Karto.xcodeproj -scheme Karto` (with `TEST_RUNNER_KARTO_KERN=karto` to test against KartoCore). For the iPhone, use `-scheme KartoMobile` with a simulator as the destination.

Releasing: `./scripts/publish.sh 1.1 "- New files section"` sets the version, builds and notarizes the DMG and publishes it as a GitHub release. Karto looks there on every launch, every hour after that, and when you choose to check for updates in the profile menu. It downloads updates by itself and shows a banner above the profile, and one click restarts the app. Only updates signed with the same Developer ID certificate are installed.

Texts: The German text is the key, and the translation is in `App/Resources/Localizable.xcstrings`. New texts need an English entry there. In code, wrap them in `L("…")` if they are passed on as a string.

`KARTO_HOME=/path` starts Karto with a separate collection. Add the argument `-syncEnabled NO` to keep sync off.

## License

Both apps (Mac and iPhone) are open source under **AGPL-3.0-or-later**. Our own study engine [KartoCore](https://github.com/derechtemilan/KartoCore) has its own repository and is released under the **MIT License**.

Main third-party components: [fsrs-rs](https://github.com/open-spaced-repetition/fsrs-rs) (BSD-3-Clause), [SQLite](https://www.sqlite.org/copyright.html) (public domain), [rusqlite](https://github.com/rusqlite/rusqlite) (MIT), [MathJax](https://www.mathjax.org) (Apache-2.0), icons from [MingCute](https://github.com/Richard9394/MingCute) (Apache-2.0) and the [Lora](https://github.com/cyrealtype/Lora-Cyrillic) typeface (OFL-1.1).

Karto contains no code from Anki and is not affiliated with Anki. Because we own all of our own components, we can also offer the iPhone app through the App Store. Anyone who contributes code has to agree to that.
