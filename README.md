<div align="center">

<img src=".github/screenshots/logo.gif" alt="yasbelestia" width="520">

# yasbelestia

**A [Caelestia](https://github.com/caelestia-dots/shell)-style shell for Windows, built on [YASB](https://github.com/amnweb/yasb) 3.0**

A thin frame around your screen, panels that grow out of it, and colours taken from your wallpaper.

[![YASB](https://img.shields.io/badge/YASB-3.0%20alpha-8aadf4?style=for-the-badge&logo=qt&logoColor=white)](https://github.com/amnweb/yasb)
[![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078d4?style=for-the-badge&logo=windows11&logoColor=white)](https://www.microsoft.com/windows)
[![GlazeWM](https://img.shields.io/badge/GlazeWM-tiling-a6da95?style=for-the-badge)](https://github.com/glzr-io/glazewm)
[![matugen](https://img.shields.io/badge/matugen-Material%20You-f5a97f?style=for-the-badge)](https://github.com/InioX/matugen)
[![License: MIT](https://img.shields.io/badge/License-MIT-eed49f?style=for-the-badge)](LICENSE)

![Desktop](.github/screenshots/desktop.png)

</div>

This is a personal derivative of [yasbelestia](https://github.com/AshbornXS/yasbelestia), originally created by [AshbornXS](https://github.com/AshbornXS), and maintained by [prettycation](https://github.com/prettycation). It keeps GlazeWM as its only supported tiling window manager and removes the built-in launcher.

## ✨ Features

- 🖼️ **Frame** – four bars drawn as one frame with rounded inner corners, on the main screen or on every screen.
- 🧩 **Workspaces** – [GlazeWM](https://github.com/glzr-io/glazewm) workspaces as pills; the active one shows its
  windows' icons. While GlazeWM is disconnected, Windows' virtual desktops can be shown instead.
  The control above the workspaces indicates the focused container's split direction and opens controls for
  start, exit, reload, pause, horizontal/vertical splits, floating, fullscreen and editing GlazeWM's keybindings.
  Set `GLAZEWM_CONFIG_PATH` if you use a custom GlazeWM config path.
- 📌 **App bar** – your favourite apps, then the other open ones, one icon per app with a dot for its windows, under
  the workspaces; right-click one, or the active window, for its details.
- 🪟 **Active window** – icon and title, with a live thumbnail on hover.
- 🔊 **Status pill** – sound and microphone, network, Bluetooth (hidden without an adapter), battery and
  notifications, each with its own panel.
- 📊 **Dashboard** – hover the top edge for an overview, media with synced lyrics ([lrclib](https://lrclib.net)),
  performance graphs with your disks' space and health, and the weather.
- 🎛️ **Right edge** – notification toasts, a volume/brightness OSD, a session menu and a utilities panel with a control
  centre like Windows' quick settings (tiles and the battery), updates (WinGet, Scoop and the theme, with a scrollable list),
  power mode and a Pomodoro timer.
- 📅 **Agenda** – the clock's calendar keeps your events, with times, repeats, reminders and colours, shows Google's or
  any calendar from its iCal link, imports and exports `.ics` files, and puts a dot on the clock before an event.
- 📝 **Notes and tasks** – hover the top edge's right end: quick notes to pin or edit in place, and tasks to tick
  off, shared with the Notes and Todo addons.
- 🌄 **Wallpapers** – a picker for pictures in your folders or a [Wallpaper Engine](https://www.wallpaperengine.io)
  playlist, drawn on the screen over the bottom bar: angled slices, a grid, a wall or a honeycomb, with favourites, a
  search, colour filters, shuffling, YASB's transitions and [Wallhaven](https://wallhaven.cc)'s pictures.
- 🎨 **Dynamic colours** – [matugen](https://github.com/InioX/matugen) turns the wallpaper into a Material You scheme
  for the bar and, when installed, [tacky-borders](https://github.com/lukeyou05/tacky-borders), independently of GlazeWM. Native GlazeWM border settings are not modified.
- 🤖 **Claude usage** – your Claude plan limits on the dashboard, from Claude Code's sign-in.

## 📸 Screenshots

These are upstream screenshots; some show the original layout before this fork was simplified.

| Dashboard | Media |
|---|---|
| ![Dashboard](.github/screenshots/dashboard.png) | ![Media](.github/screenshots/media.png) |
| **Performance** | **Weather** |
| ![Performance](.github/screenshots/performance.png) | ![Weather](.github/screenshots/weather.png) |
| **Utilities** | **Wallpapers** |
| ![Utilities](.github/screenshots/utilities.png) | ![Wallpapers](.github/screenshots/wallpapers.png) |
| **Notes** | **Tasks** |
| ![Notes](.github/screenshots/notes.png) | ![Tasks](.github/screenshots/tasks.png) |
| **Welcome** | **Settings** |
| ![Welcome](.github/screenshots/welcome.gif) | ![Settings](.github/screenshots/settings.png) |

| Small player | Tray | Sound |
|---|---|---|
| ![Small player](.github/screenshots/player.png) | ![Tray](.github/screenshots/systray.png) | ![Sound](.github/screenshots/sound.png) |
| **Network** | **Notifications** | **Clock** |
| ![Network](.github/screenshots/network.png) | ![Notifications](.github/screenshots/notifications.png) | ![Clock](.github/screenshots/clock.png) |

![Power menu](.github/screenshots/power.png)

## 📦 Requirements

- YASB 3.0 (the QML rewrite, alpha)
- GlazeWM for tiling and workspaces (optional Windows virtual desktop fallback when disconnected)
- Fonts: [Rubik](https://fonts.google.com/specimen/Rubik) and [Material Symbols Rounded](https://fonts.google.com/icons),
  downloaded from Google's repositories and installed in Windows for your user on the first start, without
  administrator rights
- Windows' "Automatically hide the taskbar" on, as the frame takes the taskbar's place (the guide turns it on)
- matugen – `cargo install matugen` (looked up on the `PATH`, then in `~/.cargo/bin`)
- Optional: Wallpaper Engine, tacky-borders, Claude Code signed in for the Claude card, and
  [PawnIO](https://pawnio.eu) for the temperatures, clocks and voltages (see below)

## 🚀 Install

```powershell
yasbc addons install https://github.com/prettycation/yasbelestia
```

It replaces your config folder, which YASB first saves as a ZIP file in `~\.config\yasb-backups`, and restarts YASB.
YASB warns first, as the theme isn't in YASB's reviewed addons. The bars appear on the main screen, and the welcome
guide opens. The fork uses its own addon ID, `prettycation.yasbelestia`, but keeps the existing
yasbelestia data directory so settings, notes, wallpapers, and the agenda survive the change.
Update from the utilities panel (checks this repository's default branch and asks before backing up
and replacing the config), or, if installed with the CLI, run `yasbc addons update prettycation.yasbelestia`.

Or with git, after backing up `~\.config\yasb`:

```powershell
git clone https://github.com/prettycation/yasbelestia "$env:USERPROFILE\.config\yasb"
yasbc reload
```

For a Git checkout, use `git pull` instead of the panel's theme installer if you want to retain the checkout.

### Package updates

The utilities panel uses YASB's Scoop and WinGet version checks every four hours, with Windows Update disabled.
WinGet entries must have matching package ID and installed version in its local installation tracking catalog;
catalog-less or version-mismatched entries are excluded. Scoop takes priority when its installed package
ID, suffix, or shortcut name matches WinGet's ID or display name, including held or up-to-date Scoop apps.
WinGet's private tracking schema may change; an unreadable catalog fails closed.
This cannot distinguish a manual install later explicitly upgraded through WinGet from an original WinGet install.

Scoop updates use the installed bucket's current manifest and installed manifest to check `admin`,
and always use `sudo scoop update` for the `noportable` bucket or global applications (with `--global`).
Other Scoop applications use ordinary `scoop update`. Ambiguous or unresolved manifests and missing
`sudo` are skipped, not silently updated without elevation. Update all uses the filtered list in one terminal.

## 👋 First start

A welcome guide opens on the first start. It checks what the theme needs, picks the settings, shows where things are
and offers the extras. The settings come in sections:

- **Weather & time**: the place, the units and the clock.
- **Colours & wallpaper**: dark or light, the colour scheme, where the wallpapers come from, the picker's layout and
  YASB's transition.
- **Apps & taskbar**: what the app bar holds and Windows' taskbar, shown, hiding itself or hidden while YASB runs.
- **Workspaces**: window icons, empty workspaces and the optional virtual desktop fallback.
- **General**: the screens the frame is on, how long notification pop-ups stay, the screen recorder and YASB's update
  check.
- **Shortcuts**: the wallpapers, the session menu and the dashboard.

After an update it shows what changed instead. The bar menu opens the guide, its settings and the changes again.
The settings (the colour scheme included), notes, tasks and what the theme remembers are kept in YASB's data folder,
`%LOCALAPPDATA%\YASB\data`, so updates of the theme keep them.

The version is `version` in [manifest.json](manifest.json) and the notes are in [changelog.json](changelog.json): for a
new release, raise the one and add an entry to the other.

## ⌨️ Usage

| Where / key | What |
|---|---|
| Top edge, middle | Dashboard |
| Top edge, right end | Notes and tasks (click in the panel to type) |
| Right edge, middle | Volume and brightness |
| Right edge, bottom | Utilities |
| `Alt+Shift+U` | Session menu |
| `Alt+B` | Wallpaper picker, on the screen under the pointer |
| Right-click a bar | Bar menu, with the welcome guide and what's new |

The shortcuts change in the guide's settings, under Shortcuts, where the dashboard can have one too.

## 🌄 Wallpapers

The guide's settings pick the source, the folder, the layout (slices, grid, wall or honeycomb) and the transition, both
also in the picker. Or set
`source` at the top of [FrameWallpapers.qml](widgets/FrameWallpapers/FrameWallpapers.qml):

| `source` | Shows |
|---|---|
| `auto` (default) | Wallpaper Engine when it is installed, folders otherwise |
| `folders` | Pictures in `folders` (your Pictures folder when empty) |
| `wallpaperengine` | The Wallpaper Engine playlist named in `playlist` (`YASB`; every wallpaper until it exists) |

Arrows or the wheel move, Enter or a click on the picked one sets it, F or a right-click makes it a favourite, F2
renames and Delete (twice) moves your own picture files to the Recycle Bin. The globe searches Wallhaven (safe for
work only), with filters for category, sorting, ratio and smallest size under the tune button; a picture you set or save
goes to a `Wallhaven` folder in the wallpaper folder.

## 🌡️ Sensors

Windows only gives the processor's sensors to administrators. With [PawnIO](https://pawnio.eu) installed
(`winget install namazso.PawnIO`), the guide's extras, or

```powershell
& "$env:USERPROFILE\.config\yasb\widgets\FrameDashboard\sensors.ps1" -Install
```

ask for administrator rights once, download [LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor)'s
library (a pinned release, checked by its SHA256), copy it and the script to `%ProgramFiles%\yasbelestia` and register
a startup task that runs the script as SYSTEM. It writes the temperature, clock, voltage and power of the CPU (Intel or
AMD), the GPU (NVIDIA, AMD or Intel) and each disk's temperature and wear to `sensors.json` there for the dashboard, every two seconds; it opens no port.
`-Uninstall` removes both. Without it the dashboard shows what YASB reads: the CPU's clock, the GPU's temperature
and power, and an NVIDIA card's clock.

## 🎨 Colours

[FrameWallpaperSync](widgets/FrameWallpaperSync/FrameWallpaperSync.qml) watches Windows' wallpaper (Wallpaper Engine
sets it to a picture of what it shows) and runs [matugen/apply.ps1](matugen/apply.ps1):

| Template | Writes |
|---|---|
| `yasb-theme.template` | `themes/matugen.qml` |
| `tacky-colors.template` | the colour lines of `~\.config\tacky-borders\config.yaml` |

Edit the templates, not their output. The scheme variant and dark/light mode are picked in the guide's settings and
kept with the other settings. To colour more apps, add a `matugen/local.ps1`; `apply.ps1` runs it with matugen's
path, the picture, the mode and the scheme, and git ignores it.

## 🗂️ Layout

```
config.yaml   bars and which widgets they hold
layouts/      the frame, its shared popout and edge drawers, the bar menu
themes/       matugen.qml, generated from the wallpaper
widgets/      one folder per widget; Frame* are this theme's
matugen/      templates and apply.ps1
```

Each widget's options are the properties at the top of its QML file.

## 💜 Credits

- [AshbornXS](https://github.com/AshbornXS), the original author of [yasbelestia](https://github.com/AshbornXS/yasbelestia) (MIT).
- [Caelestia](https://github.com/caelestia-dots/shell), the design this follows
- [YASB](https://github.com/amnweb/yasb) by amnweb: `FrameMenu.qml` is based on its bar menu, and from its
  [addons](https://github.com/amnweb/yasb-addons), `HistoryGraph.qml` comes from hwmonitor, `PomodoroTimer.qml` from
  pomodoro, `claude-usage.ps1` from Claude Usage, `AgendaStore.qml` and `agenda.js` from Agenda, and `NotesStore.qml`
  and `TodoStore.qml` from Notes and Todo, which keep the same files, so those addons' widgets show the same notes and
  tasks
- [skwd-wall](https://github.com/liixini/skwd-wall) by liixini (MIT): the idea of the wallpaper picker's slices,
  favourites and Wallhaven search
- [Drives](https://github.com/avodahrwx/yasb-addons-drives) by avodahrwx (MIT): `drives.ps1` and the disks' warning
  levels
- [Rubik](https://github.com/googlefonts/rubik) (SIL Open Font License 1.1) and
  [Material Symbols](https://github.com/google/material-design-icons) (Apache License 2.0), both by Google
- [LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor) (Mozilla Public License 2.0),
  whose library the sensors use, downloaded when they're installed

## 📄 License

Distributed under the MIT License. The original copyright notice (Copyright (c) 2026 AshbornXS) and license are retained in [LICENSE](LICENSE).
