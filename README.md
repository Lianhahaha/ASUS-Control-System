# ASUS Control System

**A centralized control center for ASUS laptops on Arch Linux.**

One native desktop app for the settings that are usually scattered across
`asusctl`, `rog-control-center`, and KDE System Settings: keyboard RGB,
display refresh rate, performance profiles, battery charge limits, GPU mode,
and system telemetry.

Built with **Rust + Tauri 2** on the backend and **Elm** on the frontend.
Targets Arch Linux and Arch-based distributions running **KDE Plasma Wayland**.
Hardware capabilities are detected at runtime, so controls that are not
available on a particular model are hidden or disabled instead of failing at
click time.

> Status: M0 (live probe), M1 (Display & Appearance), and M2 (keyboard RGB)
> are implemented, along with live profile switching and the kernel charge
> limit. The GPU toggle is intentionally read-only until M3. See
> [`PLAN.md`](PLAN.md) for the architecture and roadmap.

## Design

A settings panel in the green-grey of a TUF chassis, with gold marking whatever
is currently on. Each sidebar item is its own page, each page is plain rows of
settings, and the keyboard preview plays the effect that is actually running.
The rules are in [`DESIGN.md`](DESIGN.md).

The TUF emblem identifies the hardware this tool targets. ASUS and TUF
are trademarks of ASUSTeK Computer Inc.; this project is not affiliated with
ASUS.

---

## Why Arch Linux

Arch-based systems are where ASUS laptop control is both powerful and
fragmented:

- `asusctl` / `asusd` are packaged and current, but they are CLI-first.
- Display refresh, scaling, and brightness live in KDE System Settings.
- Battery charge limits and GPU mode live in firmware interfaces with their
  own quirks.
- `rog-control-center` covers some of this, but not the KDE display workflow.

This project is the missing single window: **Arch Linux first**, no Windows
assumptions, no cloud dependency, and no root prompts for normal changes.

## Features

- **Keyboard RGB** — effect, brightness, speed, direction, colour swatches, and
  R/G/B sliders, with a **3D model of the TUF A15 keyboard** that plays the
  running effect. Drag it to turn it and scroll to zoom; keys you type go down on the model. Only
  the settings the effect responds to are shown.
- **Display & Appearance** — refresh rate, resolution, scale, screen
  brightness, desktop wallpaper, lock-screen wallpaper, and night light, plus a
  switch to keep the screen from dimming or turning off when idle.
- **Live wallpapers** — play an mp4, webm, mkv, mov or m4v video as the desktop
  wallpaper. The app installs a small Plasma wallpaper plugin
  (`plasma/live-wallpaper`) the first time you pick one, keeps your videos in
  `~/.local/share/wallpapers`, and switching back to a picture restores your
  previous wallpaper. It plays without sound and uses the graphics chip, so it
  costs battery.
- **Themes** — five colour themes and six accents for the app itself, remembered
  between launches, plus KDE's global theme, colour scheme, Plasma style, icons,
  and cursor.
- **Modes & profile automation** — switch to Gaming, Battery, or Silent from a
  table that shows what each one changes, plus separate profile choices for
  plugged in and on battery.
- **Power & battery** — live performance-profile switching, kernel charge
  limit (60/80/100%), and battery health.
- **System health** — CPU/GPU temperature with a two-minute chart, fan RPM, and
  battery power draw, refreshed in the background.
- **Memory & storage** — live RAM and swap usage, a dropdown of where the RAM
  went (helper processes and compressed swap counted with their app), plus
  used/free space for mounted volumes.
- **Live state sync** — external changes from Fn keys, `asusctl`, or KDE's
  brightness controls are polled back into the UI without needing a manual
  refresh.
- **GPU** — current internal/hybrid/dGPU mode is reported; switching is
  explicitly read-only in this build because it requires a reboot.
- **Overview** — the controls you change most, the modes, and live readings.
- **System** — the laptop's specs (processor, graphics, memory, drive, network
  adapters, BIOS and battery), kernel, daemon version, and service status.
- **Capability-driven UI** — probe the machine at startup and render only what
  actually works.
- **Keyboard shortcuts** — `Ctrl+1` to `Ctrl+8` open the pages in sidebar order;
  `Ctrl+O` opens Overview and `Ctrl+D` opens Display.
- **Live slider path** — brightness and RGB writes reuse a cached D-Bus
  connection and metadata, so a drag is one round trip per input event instead
  of reconnecting and re-discovering the display every time.

Fan curves, per-key RGB, and similar model-specific features are shown only
when the hardware and `asusd` expose them.

## Requirements

- Arch Linux or an Arch-based distribution.
- `asusctl` / `asusd` with the D-Bus service running (tested with 6.5+).
- **KDE Plasma Wayland** for the display integration. Other sessions are
  detected and display controls are marked unavailable.
- KDE Plasma 6 with `kscreen-doctor`, PowerDevil, and the
  `plasma-apply-*` helpers (normally installed with Plasma).
- Build dependencies:
  `rust`, `cargo`, `cargo-tauri`, `elm-compiler`, `webkit2gtk-4.1`, `gtk3`,
  `libsoup3`, `kdialog`, `qt6-tools`, and `base-devel`.

```bash
sudo pacman -S rust cargo tauri-cli elm-compiler webkit2gtk-4.1 \
  gtk3 libsoup3 kdialog qt6-tools base-devel
```

## Install locally

```bash
./scripts/install-local.sh
```

The script compiles the optimized Elm UI, builds a release binary, installs it
to `~/.local/bin`, installs the icon and desktop entry under
`~/.local/share`, and refreshes the KDE application database. After that,
search for **ASUS Control System** in the application launcher or KRunner.

No root is required for the install.

## Build and run

```bash
# compile the Elm UI and launch the app
./scripts/dev.sh

# or run the steps separately
./scripts/build-ui.sh
cargo tauri dev

# rebuild the Elm UI whenever a source file changes
./scripts/watch-ui.sh
```

## Architecture

```
ui/                 Elm frontend
  src/              Main (shell, update), Model, Types, Decode, Api
  src/Page/         one module per page
  src/Ui.elm        shared controls
  css/              tokens, controls, shell, pages
  keyboard-3d.js    WebGL keyboard model
  index.html        mount point
  bridge.js         small Tauri IPC bridge
src-tauri/          Rust backend
  src/providers/    ASUS D-Bus, KDE display, system/battery
  src/commands.rs   typed IPC commands
scripts/            build, watch, install, icon, and keyboard artwork helpers
```

- **No root prompts.** Writes go through the running `asusd` D-Bus service,
  which grants the `wheel`/`users` groups access.
- **No shell injection.** The frontend can only send a typed command enum;
  Rust validates and executes it.
- **One owner per setting.** `asusd` owns platform profiles; the app detects
  `power-profiles-daemon` and warns about the conflict.
- **Elm, not JS/TS/React.** The UI is one enforced state machine. JavaScript is
  limited to the bridge at the webview boundary and the keyboard model, which
  Elm drives through attributes.

## Compatibility

ASUS laptop control is model-dependent. The app probes the available `asusd`
interfaces and only shows supported controls. Currently the display provider is
KDE Wayland-specific; the architecture leaves room for other sessions later.

## Roadmap

- **M0** Foundation: Tauri + Elm shell, capability probe, read-only overview.
- **M1 — done.** Display & Appearance: refresh, resolution, scale, brightness,
  wallpaper, lock screen, themes, and night light.
- **M2 — done.** Keyboard RGB: effects, colours, brightness.
- **M3 — in progress.** Profile and charge-limit writes are shipped; the dGPU
  toggle remains.
- **M4** Polish: presets, tray, Arch packaging (local installer already ships).
- **M5** Extras: audio, network, sensors.

## Contributing

Issues and pull requests are welcome. Please include your ASUS model, `asusctl`
version, desktop session, and the output of `asusctl info` when reporting a
hardware compatibility problem.

## Disclaimer

This project is not affiliated with ASUS. Hardware settings can affect
battery, thermal, and GPU behavior; use them at your own risk.

## License

TBD.
