# SpeechFlow

A native macOS menu-bar dictation app that transcribes your speech **fully on-device**
and types it into whatever app has focus. It links directly against the sherpa-onnx C
API (no Python, no subprocess, no Electron) using the Moonshine-base model.

## Install

```sh
brew tap noisyqubits/noisyqubits
brew install --cask noisyqubits/noisyqubits/speechflow
open -a SpeechFlow
```

On first launch SpeechFlow downloads the speech model (~370 MB) once into
`~/Library/Application Support/SpeechFlow`; everything runs offline afterwards.

> Requires Apple Silicon (arm64) and macOS 13+. The app is self-signed, not
> notarized — if macOS blocks the first launch, right-click the app → **Open**, or
> allow it under System Settings → Privacy & Security.

## Use it

- **Double-tap Right ⇧ Shift** → start listening (toggle). A floating overlay shows the live transcript.
- **Double-tap Right ⇧ Shift again** → stop; the final transcript is typed into the focused app.
- **Press Esc while active** → cancel the current utterance (types nothing).

The menu-bar item shows live status, including whether Accessibility is granted.

## Permissions

First use requires two macOS permissions (System Settings → Privacy & Security):

- **Microphone** — to capture audio.
- **Accessibility** — for the global hotkey and to type into other apps.

The app detects when either is missing and guides you; grant Accessibility and it
starts working without a relaunch.

## Debug window

A developer window (status panel, audio level meter, live event feed, and manual
Start/Stop buttons) is available from the menu bar (**Open Debug Window…**) or by
launching with `SPEECHFLOW_DEBUG=1`. It's the fastest way to see Accessibility /
Microphone / model state and whether keystrokes and audio are reaching the app. A
diagnostic log is written to `~/Library/Application Support/SpeechFlow/speechflow.log`.

## Architecture

```
Right ⇧ double-tap (NSEvent monitors)  →  AVAudioEngine (→16kHz mono PCM)
   →  sherpa-onnx Moonshine  →  live overlay (partials)
   →  stop  →  Unicode CGEvents typed into the active app
```

Moonshine is a non-streaming model, so "streaming" is emulated: the growing audio
buffer is re-decoded ~1.6×/sec to drive the live overlay, then decoded once more on
stop for the final text.

## Build from source

The app links the sherpa-onnx static libraries. Build them once, then build the app:

```sh
SHERPA_VERSION=v1.13.4 scripts/build-sherpa.sh ./sherpa   # ~10-15 min
SHERPA_ROOT="$PWD/sherpa" ./build.sh                       # produces SpeechFlow.app
open SpeechFlow.app
```

`build.sh` defaults `SHERPA_ROOT` to a sibling `../sherpa-onnx` checkout for local
development. Releases are built by `.github/workflows/release.yml` on tag push.

## Source layout

- `Sources/App` — entry point, menu bar, coordinator, logging
- `Sources/Audio` — AVAudioEngine capture + 16 kHz conversion
- `Sources/STT` — sherpa-onnx recognizer wrapper, model locator, first-run downloader
- `Sources/Typing` — Unicode keyboard injection
- `Sources/Overlay` — floating live-transcript panel + debug window
- `Sources/Hotkey` — global double-tap Right Shift hotkey (NSEvent monitors)

## License

MIT — see [LICENSE](LICENSE).
