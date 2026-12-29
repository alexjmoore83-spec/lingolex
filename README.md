<div align="center">

<img src="docs/icon.png" width="148" alt="Lingolex app icon">

# Lingolex

**Speak freely. We'll follow.**
A private, on-device multilingual voice studio powered by [tinyasr](https://github.com/dkaraush/tinyasr).

[![Live web app](https://img.shields.io/badge/live%20web%20app-alexjmoore83--spec.github.io%2Flingolex-6d5efc)](https://alexjmoore83-spec.github.io/lingolex/)
[![Download for macOS](https://img.shields.io/badge/download-macOS%20(Apple%20Silicon)-ff6b5e)](../../releases/latest)
[![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-2ea44f)](LICENSE)

[**Open the web app**](https://alexjmoore83-spec.github.io/lingolex/) · [**Download the macOS app**](../../releases/latest) · [How it works](#how-it-works) · [Build from source](#build-from-source)

</div>

![Lingolex — live transcription in the browser and on the Mac](docs/screenshot-hero.png)

Lingolex turns speech into clean, editable, timestamped text in seconds. Talk into your microphone or drop in an audio or video file, and Lingolex writes it down — auto-detecting the language as you speak and following you if you switch languages mid-sentence. Speech recognition and language identification run **entirely on your device**: no accounts, no servers, no uploads, no telemetry.

It ships in two forms built from the same codebase:

| | Live web app | Native macOS app |
|---|---|---|
| **Get it** | [alexjmoore83-spec.github.io/lingolex](https://alexjmoore83-spec.github.io/lingolex/) | [`Lingolex-1.0.0-arm64.dmg`](../../releases/latest) |
| **Runs on** | Modern desktop browsers (Chrome, Edge, Safari, Firefox with WebAssembly + threads) | Apple Silicon Mac, macOS 14 Sonoma or later |
| **Engine** | tinyasr compiled to WebAssembly, running in browser threads | tinyasr compiled as a native static library, running on CPU cores |
| **Languages** | 38 model packs · 100 language variants · 75 languages detected automatically | 7 packs bundled · 26 voices · 13 languages detected automatically |
| **Models** | Downloaded on demand from Hugging Face, then cached for offline use | Bundled inside the app (~236 MB) — zero network access |
| **Install** | Nothing to install — on iPhone/iPad: open in Safari → **Add to Home Screen** (see [below](#use-on-iphone-or-ipad--no-app-needed)); also a PWA | Drag to Applications and open |

## Highlights

- **Live transcription with language auto-detection.** tinyasr's `tinylid` listens while you speak, shows what it hears and how sure it is, and swaps the recognition model when you change languages — including replaying the take in the new language.
- **Private by design.** Audio never leaves your device. The native app makes no network requests at all; the web app only fetches static assets and model packs, then works offline.
- **Files as well as voices.** Drop an audio or video file anywhere on the window, or upload one. On macOS the recording can be saved back out as a 16 kHz WAV.
- **Click any word to replay it.** Every word carries word-level timestamps; click a word in the transcript to hear the audio from that moment. SRT and VTT exports use the same timing data.
- **Edit, copy, save.** Fix a typo in edit mode, copy the text, or save it as plain text, Markdown, SRT, VTT or JSON in one click.
- **A library that stays yours.** Finished transcripts are saved locally (up to 24) so you can reopen them after quitting. Audio is not stored in the library.
- **Light and dark themes**, remembered between visits, with an animated aurora backdrop and a reactive voice orb.
- **Keyboard first.** `Space` start/stop · `⌘O` open file · `⌘K` language · `⌘E` edit · `⌘C` copy · `⌘S` save · `⌘⌫` clear · `Esc` cancel.
- **English, Persian, Spanish, French, Turkish, Russian, Chinese, Arabic, Azerbaijani, German** and dozens more — the bundled macOS packs cover all ten, and the web app covers 75+ languages for auto-detection.

## Screenshots

| Web app — file transcript | macOS — listening live |
|---|---|
| ![Web app transcribing a French audio file](docs/screenshot-web.png) | ![macOS app recording live with live language detection](docs/screenshot-live.png) |

| macOS — transcript, light | macOS — transcript, dark |
|---|---|
| ![Light theme transcript with player and word timings](docs/screenshot-transcript.png) | ![Dark theme transcript in German](docs/screenshot-dark.png) |

| Pick a language | Library | Help & shortcuts |
|---|---|---|
| ![Language picker](docs/screenshot-languages.png) | ![Recent transcripts drawer](docs/screenshot-library.png) | ![Help and shortcuts](docs/screenshot-help.png) |

<div align="center">
<img src="docs/icon.png" width="112" alt="Lingolex icon">
</div>

## The web app

**Live:** <https://alexjmoore83-spec.github.io/lingolex/>

The web app is a static site in [`web/`](web/) with no build step. GitHub Pages serves it through [`pages.yml`](.github/workflows/pages.yml) on every push to `main`.

- **Engine:** tinyasr compiled to WebAssembly (`web/assets/engine/tinyasr*.wasm`) and driven from a worker. The page picks the best build the browser supports (multi-threaded and/or relaxed SIMD) and runs on as many threads as the device offers.
- **Cross-origin isolation on a static host:** `SharedArrayBuffer` needs COOP/COEP headers, which GitHub Pages cannot send. [`web/sw.js`](web/sw.js) registers a service worker that adds those headers to same-origin responses, then reloads once.
- **Models:** small base files (`tinylid`, `silero_vad`, `tinypar`) ship with the site. The 38 language packs are fetched on first use from [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) and kept in Cache Storage, so a pack you have used keeps working offline. Pass `?models=<base-url>` (or set `window.LINGOLEX_MODEL_BASE`) to serve packs from your own host.
- **Language coverage:** 38 packs, 100 language variants, 75 languages for auto-detection — including all ten of English, Persian, Spanish, French, Turkish, Russian, Chinese, Arabic, Azerbaijani and German.
- **Export:** TXT, Markdown, SRT, VTT, JSON — plus copy to clipboard and an installable PWA manifest.
- **iPhone & iPad:** nothing to install — open the live site in Safari, choose **Add to Home Screen**, and it launches full-screen like an app (steps [below](#use-on-iphone-or-ipad--no-app-needed)).

### Use on iPhone or iPad — no app needed

Lingolex runs entirely in Safari, so iPhone and iPad users can use it like an app without installing anything from the App Store:

1. **Open <https://alexjmoore83-spec.github.io/lingolex/> in Safari** — not the in-app browser inside Instagram, WhatsApp, Facebook or Telegram (those can't run the engine; tap "Open in Safari" first).
2. **Tap Share (□↑) → Add to Home Screen → Add.** Lingolex gets its own icon and opens full-screen like a native app (the site ships a standalone web-app manifest and a 180 px Home Screen icon).
3. **Tap the orb, allow the microphone and speak.** The language is detected automatically, or pick one by hand.
4. **Tap the orb again to stop, then Save transcript** as TXT, Markdown, SRT, VTT or JSON, or copy it.

**Privacy on iPhone:** audio is processed on the device inside the browser tab and never leaves it; recordings, transcripts and history stay in Safari on that iPhone — not on GitHub and not on any server. History lives in the browser profile, so on a shared phone clear it from the Library when you are done.

**Good to know:** the first visit and the first use of each language download a small pack (~30–38 MB, cached for offline use afterwards); a recent iPhone with iOS 16 or later is recommended. On iPad the same steps work from Safari's Share menu.

Run it locally with any static server, for example:

```bash
cd web && python3 -m http.server 8765
# open http://localhost:8765/
```

> The service worker requires a secure context: `localhost` and HTTPS qualify.

## The macOS app

**Download:** [`Lingolex-1.0.0-arm64.dmg`](../../releases/latest) · Apple Silicon (arm64) · macOS 14+ · ~234 MB compressed

### Install

1. Open the DMG and drag **Lingolex** onto the Applications folder.
2. Open Lingolex from Applications. The app is signed ad-hoc (there is no paid Developer ID), so the first launch needs **right-click → Open → Open** once.
3. That's it — no downloads, no model setup. The engine and all seven model packs are inside the bundle and the first window is ready to record.

If you copy the app with a tool that does not preserve macOS metadata and Gatekeeper reports it as damaged, clear the quarantine flag once:

```bash
xattr -dr com.apple.quarantine /Applications/Lingolex.app
```

### What is inside

- 7 model packs, 26 voices, 233.5 MB compressed: `en-ru-uk`, `en-es-it-pt`, `fr-de`, `tr-az`, `zh`, `ar`, `fa` — covering 13 auto-detected languages (English, Russian, Ukrainian, Spanish, Italian, Portuguese, French, German, Turkish, Azerbaijani, Chinese, Arabic, Persian).
- Microphone recording through `AVAudioEngine` with live level metering, voice activity detection and a rolling speech buffer, or file transcription by drag-and-drop / `⌘O` (WAV, M4A, MP3, AIFF, FLAC, CAF and anything else AVFoundation can decode).
- Word-level timestamps with click-to-replay, a player for the loaded file, edit mode, copy, clear, and save as TXT / Markdown / SRT / VTT / JSON, plus **Save recording as WAV**.
- Recent transcripts library (last 24), light/dark theme, and a system menu bar with shortcuts.

**Where it keeps data:** transcripts in `~/Library/Application Support/Lingolex/history.json`, preferences in the standard `app.lingolex.mac` defaults domain, and — web app only — models in the browser's Cache Storage. Audio is only written when you explicitly save a WAV.

## How it works

```
                      ┌────────────────────────── tinyasr (Rust, C ABI) ──────────────────────────┐
                      │  fbank → encoder/decoder (INT4)  ·  tinylid (language ID)  ·  tinypar      │
                      └───────────────────────────────────────────────────────────────────────────┘
                            ▲                                                       ▲
          WebAssembly + threads                                              static library
                            │                                                       │
        ┌───────────────────┴───────────────────┐               ┌───────────────────┴───────────────────┐
        │ web/  (static site, no build step)    │               │ native/  (SwiftUI + AppKit, arm64)    │
        │  app.js      state, LID schedule, UI  │               │  Store.swift    state machine, LID    │
        │  sw.js       COOP/COEP + offline cache│               │  Engine.swift   packs (LRU=2), live   │
        │  index.html  worker glue + WASM ABI   │               │  AudioIO.swift  mic, decode, WAV, play│
        │  styles.css  paper + ink themes       │               │  Views*.swift   SwiftUI interface     │
        │  models.json 38 packs / 75 LID langs  │               │  Resources/     models.json, 7 packs  │
        └───────────────────────────────────────┘               └───────────────────────────────────────┘
```

- **Language detection (`tinylid`).** While speech is arriving, the engine asks tinyasr's language identifier for its top guesses (top 5, excluding "other", capped at 30 s). Votes are taken at 1, 2, 5, 10 and 20 seconds of speech and every 10 s after that, with confidence thresholds 0.85 / 0.75 / 0.6 / 0.6 / 0.6. The confirmed language only moves when the new leader clears 0.8 and leads by at least 0.4 — so it follows a real language switch without flapping on short phrases. The web and native implementations share the same rules (`LID_MOVE = 0.4`).
- **Speech-only filtering.** Before language voting and transcription, a small energy VAD trims 30 ms frames below the clip's noise floor + 12 dB (and −55 dBFS) and pads 200 ms around speech, so silence and hiss don't skew a vote.
- **Live streaming.** Microphone audio is decoded to 16 kHz mono and fed to a tinyasr streaming session. Recognized words are committed with timestamps; open words refresh in place. When the confirmed language changes, the current take is replayed through the newly selected pack so no words are lost.
- **Model management.** The web fetches packs from Hugging Face on demand and caches them; the native engine holds at most two packs in memory (LRU) and reads them from the app bundle with zlib.
- **Native build.** No Xcode project: [`scripts/build-native.sh`](scripts/build-native.sh) compiles `bridge.c` with `clang`, every Swift source with `swiftc` (Swift 5 mode, `-target arm64-apple-macos14.0`), links the vendored `libtinyasr.a` plus zlib/AVFoundation/AppKit/SwiftUI/UniformTypeIdentifiers/CoreText, writes `Info.plist`, stages fonts and models, and ad-hoc signs the bundle.
- **Words → exports.** Each document keeps paragraphs of words with `start`/`end` times. TXT and Markdown are plain prose; SRT and VTT are built from the same word timings; JSON carries the full structured document (`app`, `schema`, `language`, `duration`, `edited`, `paragraphs[].words[]`, `stats`, `engine` attribution).

## Repository layout

```
.
├── web/                      Static web app (deployed to GitHub Pages as-is)
│   ├── index.html            Markup + tinyasr WebAssembly worker glue
│   ├── app.js                UI state, recording, LID schedule, exports
│   ├── styles.css            Paper (light) and ink (dark) themes, aurora, orb
│   ├── sw.js                 Service worker: COOP/COEP headers + offline cache
│   ├── models.json           Web catalogue: 38 packs, 75 LID languages
│   ├── manifest.webmanifest
│   └── assets/
│       ├── engine/           tinyasr WebAssembly builds (threads, relaxed SIMD)
│       ├── models/           Base assets: tinylid, silero_vad, tinypar
│       ├── fonts/            Instrument Serif, Manrope, JetBrains Mono (OFL)
│       └── brand/            App icon source and raster sizes, favicons
├── native/
│   ├── Sources/              Native app and CLI sources
│   │   ├── LingolexApp.swift App entry, window, menus, key monitor, root view
│   │   ├── Store.swift       AppModel: state machine, live flow, exports, history
│   │   ├── Engine.swift      tinyasr wrapper: packs, LID, live sessions, files
│   │   ├── AudioIO.swift     Microphone capture, decoding, WAV, playback
│   │   ├── Models.swift      models.json registry, languages, documents/export
│   │   ├── Theme.swift       Colours, typography, shared styles
│   │   ├── Views.swift       Control panel, aurora, orb, language card
│   │   ├── ViewsTranscript.swift  Transcript panel, player, stats, footer
│   │   ├── ViewsModals.swift Language picker, library drawer, help, toast
│   │   ├── TranscriptView.swift   Text view with word highlight and edit mode
│   │   ├── Automation.swift  Env-gated scripted UI test driver
│   │   ├── Bridge.h bridge.c Small zlib/sysctl C helpers
│   │   └── CLI/main.swift    lingolex-cli self-test tool
│   ├── Resources/            Native models.json, AppIcon.icns, BrandIcon, Fonts
│   └── build/                (git-ignored) build output and staged resources
├── third_party/tinyasr/      Vendored tinyasr (commit 39021c5), GPL-3.0-or-later
├── scripts/build-native.sh   One-script native build
├── .github/workflows/pages.yml  Build-free Pages deployment
├── docs/                     Icon and screenshots used in this README
└── LICENSE                   GNU GPL-3.0-or-later
```

## Build from source

### Native macOS app and CLI

Requirements: Apple Silicon Mac with macOS 14+, Xcode command line tools (`swiftc`, `clang`, `xcrun`), and Rust (stable, edition 2024 — tested with 1.94). If you use rustup and `cargo` is not on your `PATH`, run `source "$HOME/.cargo/env"` first.

```bash
# 1. Build tinyasr as a static library (byte-for-byte the same command used for the release)
cd third_party/tinyasr
cargo build --release --features c-api --target-dir ../../native/build/rust
cd ../..

# 2. Build the app bundle → native/build/Lingolex.app, and the CLI → native/build/bin/lingolex-cli
./scripts/build-native.sh all        # or "cli" for the command-line tool only
```

The build script looks for the seven model packs in `$LINGOLEX_MODELS_DIR`, then `~/tinyasr-ref/models`, then `native/Resources/Models`; any pack it cannot find is downloaded from Hugging Face into `native/build/Resources/Models` and copied into the app. To refresh models later, run with `LINGOLEX_REFRESH_MODELS=1`.

Optional — package the result as a DMG:

```bash
STAGE=$(mktemp -d)
ditto native/build/Lingolex.app "$STAGE/Lingolex.app"
ln -s /Applications "$STAGE/Applications"
cp LICENSE "$STAGE/LICENSE"
hdiutil create -volname "Lingolex 1.0.0" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ dist/Lingolex-1.0.0-arm64.dmg
rm -rf "$STAGE"
```

CLI self-test (uses the same engine code as the app):

```bash
native/build/bin/lingolex-cli --resources native/build/Resources --export srt --out out.srt clip.m4a
native/build/bin/lingolex-cli --resources native/build/Resources --lang fr clip.m4a   # force a language
```

### Web app

There is nothing to compile: edit files in `web/` and serve them.

```bash
node --check web/app.js && node --check web/sw.js
cd web && python3 -m http.server 8765
```

A push touching `web/**` (or the workflow file) triggers [`.github/workflows/pages.yml`](.github/workflows/pages.yml), which validates the JavaScript and deploys `web/` to GitHub Pages. In a fork, set **Settings → Pages → Source** to **GitHub Actions** once.

### Developer notes

The native target contains an env-gated test harness that is completely inert in normal use:

- `LINGOLEX_SCRIPT` + `LINGOLEX_OUT_DIR` — run a semicolon-separated UI script (`file:<path>`, `pick:<pack>,<lang>`, `history`, `openhistory:<i>`, `delhistory:<i>`, `theme`, `dump[:json|srt|…]`, `quit`, …) and write `state_<n>.json` dumps for assertions.
- `LINGOLEX_SIMULATE_MIC=<wav>` — feed a 48 kHz WAV file to the live microphone path instead of the hardware input.
- `LINGOLEX_EXPORT_DIR=<dir>` — write exports there instead of showing the save panels.

## Privacy

- **Native app:** zero network code. Audio, transcripts and preferences stay on your Mac.
- **Web app:** audio is processed in the tab and never uploaded. The page loads its own static assets from GitHub Pages and model packs from `huggingface.co/TelegramMessenger/TinyASR`; after first download they are served from the browser cache. No analytics, cookies or third-party scripts.

## Credits, attribution and license

Lingolex is free software, released under the **GNU General Public License v3.0 or later** — see [`LICENSE`](LICENSE). Because it links against and adapts [tinyasr](https://github.com/dkaraush/tinyasr), it is distributed under the same license, and the complete corresponding source is this repository.

- **tinyasr** — speech recognition, language identification and model format by Daniel Kharaush ([dkaraush/tinyasr](https://github.com/dkaraush/tinyasr)), GPL-3.0-or-later. Vendored at commit `8bdecc4d2bdd3eb53f3c7961372f8b102ea86dd0` in [`third_party/tinyasr/`](third_party/tinyasr/); its license is included there and at the repository root. Upstream also grants an [additional permission under GPLv3 §7](third_party/tinyasr/LICENSE-EXCEPTION.md) allowing distribution through app stores (such as the Apple App Store) even where the store's terms or technical measures would otherwise conflict with the GPL — provided the GPL is complied with in all other respects (Corresponding Source and license text provided to recipients, no further restrictions). The web engine's worker protocol follows tinyasr's reference web page.
- **Speech models** — the quantized `.tzf` packs and base models are distributed by the tinyasr project via [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) on Hugging Face under GPL-3.0-or-later.
- **Fonts** — Instrument Serif (© The Instrument Serif Project Authors), Manrope (© The Manrope Project Authors), JetBrains Mono (© The JetBrains Mono Project Authors), all under the SIL Open Font License 1.1; license texts are in [`web/assets/fonts/`](web/assets/fonts/).
- **Design, interface and native port** — original work for Lingolex, including the app icon, illustrations, SwiftUI shell and export formats.

If you reuse or redistribute Lingolex (or a modified version), keep these notices and make the source available under GPL-3.0-or-later.
