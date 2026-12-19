<div align="center">

<img src="assets/icon.png" width="128" alt="Guardian icon">

# GUARDIAN

**Lock your Mac's keyboard and trackpad. Keep the screen alive. Unlock with your fingerprint.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-00f0ff?style=flat-square&labelColor=0e0e1a)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-ff2bd6?style=flat-square&labelColor=0e0e1a)
![Touch ID](https://img.shields.io/badge/unlock-Touch%20ID-fcee0a?style=flat-square&labelColor=0e0e1a)
![MIT](https://img.shields.io/badge/license-MIT-6b6f8a?style=flat-square&labelColor=0e0e1a)

<table>
<tr>
<td align="center"><img src="assets/ready.png" alt="Guardian, ready to lock"><br><sub><b>UNLOCKED</b>: click the lock or press the shortcut</sub></td>
<td align="center"><img src="assets/locked.png" alt="Guardian, locked"><br><sub><b>LOCKED</b>: everything blocked, Touch ID to unlock</sub></td>
</tr>
</table>

</div>

---

## Why

The built-in lock (⌃⌘Q) hides your screen. Guardian doesn't. Your downloads, builds, renders and video calls keep running in plain view while **every key, click, scroll and gesture is blocked**. Only your fingerprint gets back in.

Good for: cleaning the keyboard, a curious cat or toddler, a long job you want to watch, a demo you don't want to bump.

## Features

| | |
|---|---|
| **Full lock** | Blocks keyboard, trackpad, clicks, scroll and gestures. The screen stays fully visible. One mode, no fiddling. |
| **Touch ID unlock** | Any key press or click while locked opens the Touch ID prompt. "Stay Locked" dismisses it. |
| **Password fallback** | Only if Touch ID is unavailable or locked out (5 bad fingers). The lock can never become permanent. |
| **Stays awake** | Locking starts an [Amphetamine](https://apps.apple.com/app/amphetamine/id937984704) session (display sleep and screen saver prevented) and ends it on unlock. Falls back to a native power assertion if Amphetamine isn't installed. |
| **Sleep/wake safe** | The lock is re-armed with the same mode after the Mac wakes. |
| **Your colour** | The accent colour is yours to pick from the dot in the window corner. |
| **Tiny UI** | One window: a big lock, the shortcut, and Launch on startup. Static, so it uses no CPU when idle. The menu-bar padlock matches your other menu-bar icons while unlocked (open, white or black). It swings shut and turns red when you lock. |
| **Private by design** | No network code, no updater, no telemetry. Key codes are compared, never stored. |

## Install

**Homebrew** (macOS 14+, Apple Silicon):

```bash
brew tap ThamerHussain/guardian https://github.com/ThamerHussain/guardian
brew install --cask ThamerHussain/guardian/guardian
```

(Homebrew only accepts the short name `brew install --cask guardian` once you have run `brew trust ThamerHussain/guardian`.)

Guardian is not notarized, so macOS blocks the first launch. Right-click it in Applications and choose **Open** (or allow it in System Settings → Privacy & Security). Or download `Guardian.dmg` from the [releases](https://github.com/ThamerHussain/guardian/releases) page and drag it to Applications.

## Build from source

Requires macOS 14+, Apple Silicon, and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/ThamerHussain/guardian.git
cd guardian
./build.sh                                   # -> build/Guardian.app (ad-hoc signed unless you add .signing-identity)
cp -R build/Guardian.app /Applications/
open /Applications/Guardian.app
```

Or build an installer (a `.dmg` with Guardian and an Applications shortcut):

```bash
GUARDIAN_ADHOC=1 ./build.sh --dmg    # -> build/Guardian.dmg, ad-hoc signed, safe to share
./build.sh --dmg                     # same, but signed with your own certificate if .signing-identity exists
```

The app is not notarized, so on another Mac the first launch needs right-click → Open.

First run:

1. Click **Grant** next to Accessibility and switch Guardian on (System Settings → Privacy & Security → Accessibility). Guardian adds itself to the list, so there is no need to add it with the + button. The window shows "Permission granted" when done.
2. Allow the **Amphetamine** automation prompt the first time you lock (optional).
3. Flip **Launch on startup** so it's ready after every restart.

> Keep a way out the first time: holding the **power button** force-restarts the Mac and always restores input.

## Use

| Action | How |
|---|---|
| Lock | Click the lock in the window, press the shortcut (default `⌃⌥⌘Z`), or use the menu bar |
| Unlock | Press any key or click, then touch the sensor |
| Change the shortcut | **Change** next to Shortcut (conflicts are rejected, the old shortcut is kept) |

## How it works

```
hotkey ─▶ CGEventTap swallows keyboard + pointer events ─▶ KeepAwake (Amphetamine / IOPM)
   ▲                         │
   │                  any key / click
   │                         ▼
 unlock ◀── Touch ID (LocalAuthentication, Secure Enclave) ── password fallback
```

Touch ID runs in the Secure Enclave, so it works even though the event tap is blocking all HID input.

## Things to know

- A lock never survives a restart. Boot always starts unlocked.
- Nothing runs on the login screen, so it can't lock input before you log in.
- Touch ID needs your password after a restart and after 48 hours without unlocking. The prompt then falls back to the password.
- Closing the lid still sleeps the Mac unless you're on an external display and power.
- External mice are blocked too.

## Troubleshooting

| Problem | Fix |
|---|---|
| A permission light stays red after granting | Quit and reopen Guardian. Still red: remove Guardian in System Settings → Privacy & Security, then add it again. |
| Permissions vanish after you rebuild | Ad-hoc signatures change on every build. Keep them by signing with your own Apple Development certificate: put its name or hash in a file called `.signing-identity` next to `build.sh` (git-ignored; list yours with `security find-identity -v -p codesigning`). Otherwise run `tccutil reset Accessibility local.guardian.app` and `tccutil reset ListenEvent local.guardian.app`, then grant both again. |
| Hotkey does nothing | macOS or another app may own the combination. Press **Change** and pick another. |
| Locked and the prompt won't appear | Force restart with the power button. Input is restored at boot. |

## Security notes

- Needs **Accessibility** (and, only if macOS refuses without it, Input Monitoring) and runs unsandboxed (an active event tap can't be sandboxed). Read the source before granting it, and build it yourself rather than running a binary from somewhere else.
- The app is not notarized. It is ad-hoc signed unless you provide your own certificate in `.signing-identity`.
- This is a convenience lock, not a defence against someone with physical access: the power button still restarts the Mac.

## Project layout

```
Sources/
  InputBlocker.swift           the event tap that drops keyboard and trackpad input
  LockController.swift         lock / unlock flow, keep-awake, re-arm after sleep
  UnlockAuthenticator.swift    Touch ID, with a password fallback
  KeepAwake.swift              Amphetamine session or a system power assertion
  GlobalHotKey.swift           the global shortcut
  Access.swift                 Accessibility permission (Input Monitoring as a fallback)
  LoginItem.swift              launch on startup
  AppSettings.swift            saved colour and shortcut
  Shortcut.swift, GuardState.swift   small value types (unit-tested)
  AppController.swift          app delegate: wiring, sleep/wake, alerts
  StatusMenu.swift, MenuBarIcon.swift   menu-bar icon and menu
  SettingsWindowController.swift, SettingsModel.swift, Theme.swift   the window
scripts/make_icon.swift        draws the app icon
scripts/create_dmg.sh          builds the installer (use ./build.sh --dmg)
scripts/test.sh                runs Tests/main.swift against the real sources
```

Self-test of the lock on your own Mac (blocks input for the given seconds, then releases by itself):

```bash
GUARDIAN_SELFTEST=6 build/Guardian.app/Contents/MacOS/Guardian
```

## License

MIT. See [`LICENSE`](LICENSE).
