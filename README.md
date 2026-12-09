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

> Status: early development. The live hardware probe and keyboard RGB controls
> are implemented. Display, power/battery, and GPU controls are in progress.
> See [`PLAN.md`](PLAN.md) for the architecture and roadmap.

![ASUS Control System](docs/screenshot.png)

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

- **Keyboard RGB** — effect, colours, speed, direction, and brightness.
- **Display** — refresh rate, resolution, scale, screen brightness, and DPMS.
- **Power & battery** — performance profiles, AC/battery preferences, charge
  limits, and battery health.
- **GPU** — internal/hybrid/dGPU mode where the firmware exposes it.
- **Overview** — model, kernel, daemon version, temperatures, fans, battery,
  current profile, and display state.
- **Capability-driven UI** — probe the machine at startup and render only what
  actually works.

Fan curves, per-key RGB, and similar model-specific features are shown only
when the hardware and `asusd` expose them.

## Requirements

- Arch Linux or an Arch-based distribution.
- `asusctl` / `asusd` with the D-Bus service running (tested with 6.5+).
- **KDE Plasma Wayland** for the display integration. Other sessions are
  detected and display controls are marked unavailable.
- Build dependencies:
  `rust`, `cargo`, `cargo-tauri`, `elm-compiler`, `webkit2gtk-4.1`, `gtk3`,
  `libsoup3`, and `base-devel`.

```bash
sudo pacman -S rust cargo tauri-cli elm-compiler webkit2gtk-4.1 \
  gtk3 libsoup3 base-devel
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
  src/              Main, Types, Decode, Api
  index.html        mount point
  bridge.js         small Tauri IPC bridge
src-tauri/          Rust backend
  src/providers/    ASUS D-Bus, KDE display, system/battery
  src/commands.rs   typed IPC commands
scripts/            build, watch, install, and icon helpers
```

- **No root prompts.** Writes go through the running `asusd` D-Bus service,
  which grants the `wheel`/`users` groups access.
- **No shell injection.** The frontend can only send a typed command enum;
  Rust validates and executes it.
- **One owner per setting.** `asusd` owns platform profiles; the app detects
  `power-profiles-daemon` and warns about the conflict.
- **Elm, not JS/TS/React.** The UI is one enforced state machine. Only a small
  generated artifact and a bridge at the webview boundary touch JavaScript.

## Compatibility

ASUS laptop control is model-dependent. The app probes the available `asusd`
interfaces and only shows supported controls. Currently the display provider is
KDE Wayland-specific; the architecture leaves room for other sessions later.

## Roadmap

- **M0** Foundation: Tauri + Elm shell, capability probe, read-only overview.
- **M1** Display: refresh/resolution/scale/brightness + revert guard.
- **M2** Keyboard RGB: effects, colours, brightness.
- **M3** Power/battery/GPU: profiles, charge limit, dGPU toggle.
- **M4** Polish: presets, tray, Arch packaging.
- **M5** Extras: audio, network, night light, sensors.

## Contributing

Issues and pull requests are welcome. Please include your ASUS model, `asusctl`
version, desktop session, and the output of `asusctl info` when reporting a
hardware compatibility problem.

## Disclaimer

This project is not affiliated with ASUS. Hardware settings can affect
battery, thermal, and GPU behavior; use them at your own risk.

## License

TBD.
