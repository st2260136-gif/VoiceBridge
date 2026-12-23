# Install VoiceBridge 1.3.1 for macOS

Install VoiceBridge on the Mac with the microphone you speak into. Leave the remote computer unchanged. The app runs on macOS 14 or later on Apple silicon and Intel Macs. It cannot run on a Windows or HarmonyOS controller.

## Before you start

- Install ToDesk at `/Applications/ToDesk.app` and enable clipboard sharing.
- Enable Doubao Input Method on the local Mac. Test the two shortcuts in a local document first. Hold Left Option for push-to-talk, or tap Right Option to start and stop.
- Download [VoiceBridge-1.3.1-EN.zip](https://github.com/st2260136-gif/VoiceBridge/releases/download/v1.3.1/VoiceBridge-1.3.1-EN.zip). The automatic GitHub source archives do not contain the compiled app.

## Install and authorize

1. Extract the full ZIP in a local folder outside iCloud Drive. Open Terminal in the extracted folder containing `install.command` and `SHA256SUMS`.
2. Run the following commands in order. Stop if either fails.

   ```sh
   /bin/zsh ./install.command --check
   /bin/zsh ./install.command install
   ```

   The installer checks the package and copies the app to `~/Applications/VoiceBridge.app`. It does not overwrite an existing installation or launch the app. No administrator privileges or developer tools are needed for this step.

3. In Finder, press **Shift-Command-G**, enter `~/Applications/VoiceBridge.app`, and open it. The app is ad hoc signed and has not been notarized by Apple. Checksums help detect changed files but do not identify the publisher. Open the app only if you trust the source and your device policy allows it.
4. Under **System Settings → Privacy & Security**, grant VoiceBridge access in both **Accessibility** and **Input Monitoring**. If needed, use the plus button and Shift-Command-G to select the installed app. Quit and reopen VoiceBridge if prompted. Doubao handles microphone access.
5. Look for the waveform icon in the menu bar. VoiceBridge tries to register as a login item on first launch. You can turn this off in the menu.

## Choose a remote window

The VoiceBridge interface is in Chinese. Open the waveform menu. The first three rows show status, the last action, and the target. The next command opens the window selector. Choose the exact title of your remote desktop window or type it manually, then use the default Save button. Avoid the ToDesk dashboard, chat, settings, and file transfer windows.

Only one window title can be configured. If the title changes, select it again. Avoid concurrent sessions with the same title. VoiceBridge waits for a target before enabling its keyboard listeners.

Below the window selector, the menu offers pause or resume, launch at login, clipboard delay (the submenu with times in seconds), permissions, and quit.

## Test with a blank remote document

Start in windowed mode. Click a blank text document on the remote machine and wait a second. Do not press Return or paste manually.

1. Hold Left Option, wait for the floating panel, say a short phrase, then release.
2. Once that phrase appears, tap Right Option, say a different phrase, then tap Right Option again.
3. Verify that both phrases appear in order, once each, without a new line.
4. Try a third phrase and press Esc during the countdown. Repeat while switching away from the remote window. Neither pending paste should go through.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| No floating panel | Check the target title, pause state, both permissions, and the local Doubao shortcuts. Try windowed mode. |
| The previous phrase appears | Check ToDesk clipboard sharing. Increase the delay from 1.2 seconds to 2 or 3 seconds, then try a fresh phrase. |
| The panel closes but nothing appears | Check the remote cursor and the last action in the menu. Clicks, a window change, or a clipboard change may cancel a paste. VoiceBridge has no delivery receipt and does not retry. |
| A shortcut conflicts with another app | Pause VoiceBridge in the waveform menu while using other Option shortcuts. |
| Verification reports Finder information | Extract the original ZIP again in a local temporary directory outside cloud storage. Do not bypass an integrity failure. |

## Privacy and removal

VoiceBridge uses the clipboard, so the dictated text replaces its previous contents and may remain in clipboard history. Avoid sensitive fields, terminals, and forms that submit automatically. The app does not determine which remote control has focus.

VoiceBridge stores the target title and preferences locally. The current status file at `~/Library/Caches/local.voicebridge.todesk.state` contains status flags and the last result, without the transcript. VoiceBridge does not record audio or make network requests. Doubao and ToDesk process data according to their own settings.

To uninstall, turn off launch at login, quit VoiceBridge, remove the installed app, and revoke only its Accessibility and Input Monitoring permissions. Leave Doubao and ToDesk unchanged.
