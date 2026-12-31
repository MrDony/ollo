# Ollo

**A local-first screenshot capture app for macOS.**

Ollo is a native macOS application built with Swift and SwiftUI. It aims to make capturing, organizing, and searching screenshots of your work easier.

## Install

Needs macOS 14 or newer, on Apple silicon or Intel. Pick either way.

**In Terminal** (opens without a security warning):

```bash
curl -fsSL https://raw.githubusercontent.com/MrDony/ollo/main/scripts/install.sh | bash
```

For a particular version, end the line with `| bash -s 0.1.0`.

**By download:** get the `.dmg` of the version you want from
[Releases](https://github.com/MrDony/ollo/releases), open it and drag Ollo to
Applications. Ollo is not notarized by Apple, so the first time macOS refuses to open it:
go to System Settings > Privacy & Security and choose **Open Anyway**. The Terminal
installer skips this check, because files fetched by `curl` are not marked as downloaded.
Use it only if you trust this repository.

Then open Ollo (⌥Space). The first capture asks for Screen Recording permission: turn it
on, then quit and reopen Ollo. Updates are installed the same way and keep the permission.

To remove it, quit Ollo and delete `Ollo.app`. Screenshots stay in
`~/Library/Application Support/Ollo`.

What changed in each version: [CHANGELOG.md](CHANGELOG.md).

## Current Features

- **Capture the current display** using Apple's ScreenCaptureKit framework.
- **Capture a specific application window** from a picker of available windows.
- **Filter system UI windows** such as Control Centre and Notification Centre from the window picker.
- **Save screenshots locally** as PNG files.
- **Avoid filename collisions** with timestamp-based filenames and unique suffixes.
- **Configurable settings** loaded from a bundled JSON file.
- **Native macOS interface** built with SwiftUI.

## Tech Stack

- Swift 6
- SwiftUI
- ScreenCaptureKit
- CoreGraphics
- ImageIO
- Swift Package Manager

## Permissions

macOS requires screen-capture permission before Ollo can capture displays or windows.

If capture fails, open:

**System Settings → Privacy & Security → Screen & System Audio Recording**

Enable permission for the application or terminal environment used to run it, then restart the process if necessary.

## Screenshot Storage

Screenshots are saved locally under:

```text
~/Library/Application Support/Ollo/Screenshots/
```

The app name, storage directory, filename prefix, timestamp format, and capture-related messages are configured in:

```text
Sources/Ollo/Resources/app.json
```

## Project Structure

```text
Sources/Ollo/
├── App/
│   ├── OlloApp.swift
│   └── AppConfig.swift
├── Models/
│   └── CaptureAction.swift
├── Services/
│   └── ScreenshotService.swift
├── Views/
│   ├── ContentView.swift
│   ├── Theme/          colours, shared components, the background wave
│   └── Components/
│       ├── CaptureActionRow.swift
│       └── WindowPickerView.swift
└── Resources/
    └── app.json
```

## Roadmap

Built: region capture, display and window capture, screenshot library with search, text search, menu bar icon, configurable shortcuts, editor, rename and Trash, settings, AI access (CLI and MCP), `Ollo.app` packaging.

Not built yet:

- [ ] Notes, tags and project organisation.

## Development

Build after making changes:

```bash
swift build
```

Run the app:

```bash
swift run Ollo
```

## License

[MIT](LICENSE)

## Building Ollo.app

`swift run Ollo` is fine for development. For daily use, build a real app that starts
without a terminal:

```bash
scripts/make-signing-cert.sh      # once: a free, local signing certificate
scripts/build-app.sh --install    # builds and copies it to ~/Applications/Ollo.app
```

Building needs Xcode. Why the certificate: macOS ties the Screen Recording permission to
the app's signature. An ad-hoc signature changes on every build, so the permission would
reset each time. Signed with the same certificate, rebuilds keep it.

The first capture asks macOS for Screen Recording permission for `Ollo`. After you turn it
on, quit and reopen Ollo.

### Releasing a version

1. Set the number in `VERSION` and describe it under the same number in `CHANGELOG.md`.
2. `scripts/package.sh` builds `dist/` for both chip types.
3. Commit, then `git tag v0.1.0 && git push origin v0.1.0` (with the new number).
4. On GitHub, draft a release for that tag and attach the three files in `dist/`.

Always release from a Mac holding the same "Ollo Local Signing" certificate, and keep a
backup of it (Keychain Access > export). A different certificate makes every user grant
Screen Recording again.

## Settings

⌘S opens Settings; everything works from the keyboard (↑↓ move, ↵ change or act, ← to the side bar).
Quality, format (PNG or JPG), show cursor, screenshot folder (↵ chooses, ⌘⌫ resets), shortcuts, launch at login, menu bar icon, AI access, blocked apps and the AI activity log.

### Shortcuts

⌥Space opens Ollo and ⇧⌘1 captures the screen. To change one, select it in Settings, press ↵ and then the new keys (⌘⌫ goes back to the default). A shortcut needs ⌃ or ⌥, ⌘ with ⇧, ⌘Space, or a function key.

Using Raycast, Alfred or Spotlight on ⌥Space? macOS does not report that another app has the same keys, so both may open: pick a different shortcut in one of them.

### Look

Near-black with two violet glows that travel round the window's edge, a faint grid and a soft wave along the bottom. All of it holds still until you change screen, then it travels to its new place with a short ripple. With Reduce Motion it jumps there instead. The app icon is rendered by `scripts/make-icon.swift`.

## Menu bar

Ollo's icon in the menu bar shows that it is running, and opens the launcher, the library and Settings, captures the screen, or quits. It can be switched off in Settings.

### AI activity log

Settings → AI activity log lists what AI programs asked for, newest first: when, which program, what, and how it went. → filters to captures or failures, ↵ shows the selected screenshot in Finder and ⌘O shows the log file.

## Adjusting a region

After dragging, the selection can still be changed: drag inside it to move it, drag an edge or corner to resize, use the arrow keys to nudge it (⇧ moves 10), or ⌥ with arrows to resize. Dragging outside starts a new selection. ↵ captures.

## Editing screenshots

In the library, press ⌘E on a screenshot. It opens in its own window:

| Key | Does |
|---|---|
| R / O / L / A / T / C | Box, circle, line, arrow, text, crop |
| ⇧ while drawing | Square, perfect circle, or a line at a multiple of 45° |
| 1–6 | Colour, of the next mark or the selected one |
| [ ] | Smaller / larger line and text (S, M, L, XL) |
| ↑↓←→ | Nudge the selected mark (⇧ moves further) |
| ↵ | Edit the selected label |
| ⌘D / ⌫ | Duplicate / delete the selected mark |
| ⌘R | Rotate 90° |
| ⌘Z / ⇧⌘Z | Undo / redo |
| X | Reset the crop |
| ⌘S | Save: asks whether to overwrite the original (which then goes to the Trash) or make a copy |
| ⇧⌘S | Save a copy next to the original (`name edited.png`) |
| ⌘C | Copy the edited image |
| ⌘W / Esc | Back to the library (Esc deselects first; asks if there are unsaved changes) |

Click a mark to select it. Drag it to move it, or drag its handles to resize it: eight on a box, both ends of an arrow, one on a label. Click a selected label again to change its words. The crop can be moved and resized after it is drawn.



## Library

The search box (⌘F) matches file names and the text inside screenshots. Text is read on this Mac with Apple's Vision framework and kept in `~/Library/Application Support/Ollo/text-index.json`, readable only by you. ⌘T copies the selected screenshot's text. ⌘+, ⌘- and ⌘0 zoom the preview. Edited copies are listed under their original.

In the library, ⌘N renames the selected screenshot and ⌘⌫ moves it to the Trash (never a permanent delete).

## AI access

Ollo can take screenshots for AI tools on this Mac. Everything stays local: requests go
over a private socket in `~/Library/Application Support/Ollo/`. The first request from
each program shows a permission prompt (Allow once, Always allow, Deny). Programs you
allow permanently are listed under Settings (`⌘S`), where you can revoke them.

The prompt starts on Deny and ignores input for its first second. Approvals are kept in
your Keychain, where other programs cannot add themselves. Because Ollo is not signed with
an Apple developer account, they are forgotten when Ollo is updated, and you are asked
again. A script's approval also ends when the script changes.

`⇧⌘2` captures the last area you selected again. `⌘D` in the launcher turns on a
3-second delay, so you can open a menu first; Ollo hides and counts down. In the editor,
**N** places numbered steps and **M** highlights.

**Send to AI** (`⌘↵` in the library or editor) hands your AI tool the screenshot you are
looking at, with your marks on it. Then ask it to look at your Ollo screenshot. The copy
is offered for ten minutes, and the program still needs your permission to fetch it.

In the editor, **Hide secrets** (`⇧⌘H`) covers emails, keys and card numbers it can read.
It can miss some, so check before you share. **Blur** softens; use **Cover** for passwords.
The untouched original stays in your library, or in the Trash if you save over it.

If Ollo is not running, `ollo-cli` starts it (when `Ollo.app` is in `~/Applications` or
`/Applications`). From a terminal:

```bash
swift build
.build/debug/ollo-cli list-windows
.build/debug/ollo-cli capture window --app Chrome --title GitHub
.build/debug/ollo-cli capture display
.build/debug/ollo-cli capture region --x 0 --y 0 --width 800 --height 400
```

Every command prints one line of JSON. Failures carry a `code`, a `message` and a `hint`
telling the caller what to do. Windows on other desktops and minimized windows are listed
and can usually be captured.

### What AI programs cannot see

- **Blocked apps.** Password managers (1Password, Bitwarden, LastPass, Dashlane, KeePassXC,
  Enpass), Keychain Access and Passwords are blocked by default. They are left out of window
  lists, refused as capture targets, and cut out of full-display and region captures, so a
  password manager open on screen does not leak into a screenshot. Add more apps under
  Settings (`⌘S`), by name or bundle ID.
- **The menu bar and Dock** are not offered as targets.
- **Activity log.** Every request is recorded in
  `~/Library/Application Support/Ollo/ai-activity.jsonl` (who asked, what, and the result),
  readable only by you. Settings has a button that shows it in Finder. Images are not stored
  in the log, only where they were saved.

### When a capture fails

Every failure carries a `code`, a `message` and a `hint`. What each code means, and what to
do:

| Code | Meaning | What to do |
|---|---|---|
| `ollo_not_running` | Ollo is off and could not be started. | Install `Ollo.app` in `~/Applications` (`scripts/build-app.sh --install`) or start it. |
| `consent_pending` | The permission prompt is waiting for you. | Answer it on the Mac, then retry. Choose **Always allow** to stop being asked. |
| `consent_denied` | You denied the request. | Nothing. Retrying right away is refused for 30 seconds. |
| `screen_recording_denied` | macOS has not granted Ollo Screen Recording. | System Settings > Privacy & Security > Screen & System Audio Recording > turn **Ollo** on, then restart Ollo. macOS also asks again from time to time ("Continue to Allow"); an unattended capture fails until you answer. |
| `not_found` | No window or display matches. | Run `list-windows` / `list-displays` for current ids. Window ids change when a window is closed and reopened. |
| `ambiguous_target` | Several windows match. | The message lists them as `id = app: title`. Capture by `--window-id`. |
| `target_blocked` | The app is on the blocked list. | Intended. Change the list in Settings (`⌘S`). |
| `invalid_region` | The region is empty or outside the display. | Use points from the display's top-left corner, inside its size from `list-displays`. |
| `blank_capture` | The window rendered nothing. | Helper windows, protected content (some video) and windows that are not drawn come back empty. Bring the window on screen and retry. |
| `capture_failed` | macOS refused the capture. The message ends with its error code. | Retry once. If it persists, bring the window to the current desktop and un-minimize it. |
| `invalid_request` | The request is malformed. | Run `ollo-cli --help`. |

Keeping windows capturable:

- **Other desktops and minimized windows** are listed (`is_on_screen: false`) and in testing
  were captured at full size. They are not guaranteed: one app window on another desktop
  failed with `capture_failed` (macOS error -3811) while its siblings worked. If a capture
  fails, bring the window to the current desktop.
- **Browser tabs:** a window shows one tab, and that is what gets captured. Background tabs
  are not drawn, so they cannot be captured. Switch to the tab first.
- **The Mac must be awake and unlocked.** Apple reports that ScreenCaptureKit cannot capture
  while the display sleeps. This has not been tested here.
- **Untitled helper windows** (autofill popups, toolbars) are not listed.
- **The menu bar and the Dock** are not available to AI programs.
- **Windows in other apps' full-screen spaces** are listed like any other off-screen window.

### Claude Code (MCP)

`ollo-cli mcp` is a local MCP server over stdio. Register it with the full path to the
copy inside the app:

```bash
claude mcp add ollo -- ~/Applications/Ollo.app/Contents/MacOS/ollo-cli mcp
```

It exposes `list_windows`, `list_displays`, `capture_window`, `capture_display` and
`capture_region`. Captures are returned as images, resized to 1568 px on the longest side
unless `max_dimension` says otherwise.

