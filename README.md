# Gargantua OS

A dark, black-hole themed desktop for **Debian Testing + Hyprland**. It is not a distribution: it is a complete desktop shell and settings suite, written from scratch, that turns a plain Hyprland install into a polished, consistent system.

<p align="center">
  <img src="docs/desktop.png" width="48%" alt="Desktop with the Dynamic Island and dock">
  <img src="docs/settings.png" width="48%" alt="Settings app">
</p>
<p align="center">
  <img src="docs/overview.png" width="48%" alt="Hot-corner overview">
  <img src="docs/launcher.png" width="48%" alt="Launcher">
</p>

## Highlights

| Component | What it does | Built with |
|---|---|---|
| **Settings app** | Full control panel: power & sleep, performance, users & security (fingerprint), appearance, network & VPN, display & sound, input, desktop shell | Python 3 (PySide6) + QML |
| **Dynamic Island** | A notch-style panel: clock, battery, network, notifications, music, quick actions, mic/camera indicators | Quickshell (QML) |
| **Overview (hot corner)** | Point at a screen corner to see every workspace, jump between them, drag windows across workspaces and close them | Quickshell, Hyprland IPC |
| **Launcher** | Full-screen glass app grid with search and paging | Quickshell |
| **Alt+Tab wheel** | A radial window switcher | Quickshell |
| **Quick menu** | Side panel with network, volume and shortcuts | Quickshell, PipeWire |
| **Dock** | macOS-style dock, toggled from Settings | nwg-dock-hyprland, themed CSS |
| **Language popup** | Dims the screen and shows EN / FA with an animated highlight when the keyboard layout changes | Python daemon + Quickshell |
| **File manager** | A themed file manager that follows the system palette | Python + QML |
| **Login theme** | SDDM and Plymouth themes | QML, Plymouth script |

## Design notes

- **Privileged actions are isolated.** The Settings app never runs as root. Changes that need privileges go through a single `pkexec` helper with a polkit action, and passwords are passed over stdin, never on a command line.
- **Everything is reversible.** Each installer takes an `undo` argument and keeps backups of any file it edits (`hyprland.lua`, `hyprpaper.conf`, `hyprlock.conf`, the island's `shell.qml`).
- **Runtime changes work with Hyprland's Lua configuration.** Settings tries the classic `hyprctl keyword` and falls back to `hyprctl eval` with generated Lua, so the same code runs on old and new Hyprland.
- **Small, dependency-light modules.** The backend is plain Python standard library; each settings page has its own module (`gappear.py`, `gdisplay.py`, `gnet.py`, `ginput.py`, `gusers.py`, `gperf.py`, ...).
- **Tested offscreen.** The test suite and UI click-through tests run under Qt's offscreen platform with stubbed system tools.

## Repository layout

| Folder | Contents |
|---|---|
| `home/` | files that belong in the home folder (`~/.config/...`, `~/.local/...`), with the same relative paths |
| `system/` | files outside the home folder: login theme, polkit action, root helper |
| `docs/` | screenshots and notes |

## Install

> Review the files first. They change your desktop configuration.

```bash
git clone https://github.com/Sam-haseli-2007/gargantua-os
cd gargantua-os
cp -r home/. ~/                          # user files
sudo cp -r system/. /                    # login theme, polkit action, helper
```

Requirements: Debian Testing, Hyprland, Quickshell, Python 3 with PySide6, and (optionally) hypridle, hyprlock, hyprpaper, brightnessctl, fprintd, nwg-dock-hyprland.

A single-command installer is planned.

## Status

Developed and used daily on an HP EliteBook 840 G5. Some parts depend on the exact Hyprland and Quickshell versions; Hyprland is expected to use the Lua configuration. Bug reports and pull requests are welcome.

## Credits

Built on [Hyprland](https://hyprland.org), [Quickshell](https://quickshell.org) and [nwg-dock-hyprland](https://github.com/nwg-piotr/nwg-dock-hyprland).

## License

[MIT](LICENSE)