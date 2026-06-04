# Scratchpad

A minimal macOS menubar app for keeping a quick markdown scratchpad. No Xcode required — built with a single shell script.

## Features

- **Global hotkey** — press `⌥Space` from any app to instantly show or hide the scratchpad
- **5 independent notes** — switch between notes with `Cmd+1` through `Cmd+5`; each note is saved as a separate `.md` file
- **Auto-save** — changes are written to disk one second after you stop typing; the file is also flushed when the window is hidden
- **Font size** — `Cmd+=` to increase, `Cmd+-` to decrease; persisted across launches
- **Plain text** — no rich text, no smart quotes, no autocorrect
- **Floating window** — stays above other windows and follows you across Spaces
- **Runs as a menubar accessory** — no Dock icon; quit from the menubar menu
- **Launch at Login** — toggle from the menubar menu
- **VoiceOver accessible** — all focus transitions and note switches are announced via NSAccessibility

## Requirements

- macOS 13 Ventura or later
- Xcode Command Line Tools (`xcode-select --install`)

## Build & Run

```bash
git clone https://github.com/radcan1/Scratchpad.git
cd Scratchpad
bash build.sh
open build/Scratchpad.app
```

The app appears as `✎` in your menubar.

## Note Files

Each note is saved to your Documents folder:

| Shortcut | File |
|----------|------|
| `Cmd+1`  | `~/Documents/Scratchpad1.md` |
| `Cmd+2`  | `~/Documents/Scratchpad2.md` |
| `Cmd+3`  | `~/Documents/Scratchpad3.md` |
| `Cmd+4`  | `~/Documents/Scratchpad4.md` |
| `Cmd+5`  | `~/Documents/Scratchpad5.md` |

## Keyboard Shortcuts

| Shortcut | Action |
|----------|--------|
| `⌥Space` | Show / hide the scratchpad (global) |
| `Cmd+1–5` | Switch to note 1–5 |
| `Cmd+=` | Increase font size |
| `Cmd+-` | Decrease font size |
| `Escape` | Hide the scratchpad |
| `Cmd+Z` / `Cmd+Shift+Z` | Undo / Redo |
| `Cmd+A` | Select all |
| `Cmd+X/C/V` | Cut / Copy / Paste |

## Project Structure

```
Scratchpad/
├── Sources/
│   ├── main.swift                    # Entry point
│   ├── AppDelegate.swift             # Menubar, hotkey wiring, launch-at-login
│   ├── HotkeyMonitor.swift           # Global ⌥Space hotkey via Carbon
│   ├── ScratchpadWindowController.swift  # Window, text view, note switching
│   └── FileStore.swift               # Per-note read/write to Documents folder
├── Resources/
│   └── Info.plist                    # Bundle metadata
└── build.sh                          # Single-command build script
```

## License

MIT
