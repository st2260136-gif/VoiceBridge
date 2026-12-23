# VoiceBridge

**Dictate on your Mac. Type in a remote ToDesk session.**

VoiceBridge is a macOS menu bar app for people who use Doubao Input Method over ToDesk. Speak into your Mac's microphone and the words appear in the remote text field, even when the remote computer can't access your microphone.

[Download for macOS](https://github.com/st2260136-gif/VoiceBridge/releases/download/v1.3.1/VoiceBridge-1.3.1-EN.zip) · [Installation guide](INSTALL.md) · [AI setup prompt](AI-Prompt.txt) · [Release notes](https://github.com/st2260136-gif/VoiceBridge/releases/tag/v1.3.1)

## Quick start

1. On the Mac at your desk, enable Doubao Input Method and ToDesk clipboard sharing. The remote computer needs no additional software.
2. [Install VoiceBridge](INSTALL.md) and grant Accessibility and Input Monitoring access.
3. Open the waveform menu. Choose the first command below the target name, select the full title of your ToDesk session, and save.
4. Click a text field in the remote window and dictate using either shortcut.

| Action | Shortcut |
| --- | --- |
| Push to talk | Hold **Left Option**. Start speaking when the floating panel appears. Release to finish. |
| Hands-free dictation | Tap **Right Option** to start. Tap it again to finish. |
| Cancel a pending paste | Press **Esc** or switch away from the session before the countdown ends. |

Wait until you see the words on the remote computer before starting the next phrase. VoiceBridge sends a single paste shortcut and never presses Return.

## Requirements

- A Mac running macOS 14 or later. The download includes Apple silicon and Intel builds.
- ToDesk installed at `/Applications/ToDesk.app`, with clipboard sharing enabled.
- Doubao Input Method configured for the two Option shortcuts above.

The English download includes an English installer, documentation, and setup prompt. The app menus and floating panel are in Chinese. The app uses an ad hoc signature and has not been notarized by Apple. You can also [build it from source](#build-from-source).

## How it works

VoiceBridge checks the active ToDesk window against the title you selected. A temporary local text field receives Doubao's transcription. Once the text settles, VoiceBridge returns focus to the original session, updates the clipboard, waits for ToDesk to sync, and sends Command-V once.

**The clipboard is shared.** Dictation replaces its contents and may remain in clipboard history even if you cancel during sync. VoiceBridge does not record audio, save transcripts, or make network requests. Doubao handles speech recognition and ToDesk handles clipboard transport under their respective settings.

VoiceBridge cannot inspect the remote cursor or confirm delivery. Test in a blank document first. Avoid passwords, terminals, auto-submit forms, and sessions with identical titles. If the previous phrase appears, see [Troubleshooting](INSTALL.md#troubleshooting).

## Build from source

Install the Xcode Command Line Tools, then run any one of these commands from the repository root. Each script writes to a temporary directory and leaves installed copies alone.

```sh
# Run the core logic tests
/bin/zsh test.sh

# Test and build a universal app. The last line shows its location.
/bin/zsh Source/build.sh

# Test, build, and package a distributable ZIP
/bin/zsh package.sh
```

Move the app to your personal Applications folder before launching it. macOS may ask for permissions again after a rebuild.

## Feedback

[Open an issue](https://github.com/st2260136-gif/VoiceBridge/issues) with your macOS version, chip, ToDesk and Doubao versions, window mode, shortcut, and steps to reproduce. Leave out device names, session IDs, transcripts, and private screenshots. Pull requests are welcome.

Both shortcuts were tested with live speech in windowed mode on version 1.3. Version 1.3.1 adds a configurable target window. Please verify it on your setup, especially in full screen.

## License

[MIT](LICENSE) © 2026 Betty Wu. VoiceBridge is an independent project with no affiliation with ToDesk or Doubao. Neither product is included in the download.
