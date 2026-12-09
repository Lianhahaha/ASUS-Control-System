# ASUS Control System

**A centralized control center for ASUS laptops on Arch Linux.**

One native desktop app for the settings that are currently scattered across
`asusctl`, `rog-control-center`, and KDE System Settings: keyboard RGB,
display refresh rate, performance profiles, battery charge limits, GPU mode,
and system telemetry.

Built with **Rust + Tauri 2** on the backend and **Elm** on the frontend.
Designed and verified on Arch-based distributions (CachyOS, EndeavourOS,
Manjaro, Arch Linux) running **KDE Plasma Wayland**.

> Status: M0 (live probe) and M2 (keyboard RGB) implemented. The feature set
> below is the committed v1 scope; see [`PLAN.md`](PLAN.md) for the full
> architecture, integration map, milestones, and risks.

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
assumptions, no cloud dependency, no root prompts for normal changes.

## Verified target

| Item | Value |
| --- | --- |
| Laptop | ASUS TUF Gaming A15 **FA506IC** |
| OS | CachyOS (Arch-based), kernel 7.3.8 |
| Session | KDE Plasma, Wayland |
| Panel | 1920x1080, 144 Hz (60 Hz available) |
| Keyboard | Aura TUF, single zone, 5 effects, 4 brightness levels |
| Daemon | `asusctl` 6.5.0 / `asusd.service` |

Feature detection is part of the design, so the app hides or disables anything
the current machine does not support instead of failing at click time.

## Planned v1 features

- **Keyboard RGB** — effect, colours, speed, direction, brightness.
- **Display** — refresh rate, resolution, scale, screen brightness, DPMS,
  with a 15-second revert guard for mode changes.
- **Power & battery** — Quiet / Balanced / Performance, AC/battery preferences,
  charge limit presets, battery health.
- **GPU** — internal/hybrid/dGPU toggle with a clear logout warning.
- **Overview** — model, kernel, daemon version, temps, fans, battery, current
  profile and refresh rate.

Deliberately out of scope for v1: fan-curve editing (not exposed by the
FA506IC), per-key RGB (hardware is single-zone), and overclocking.

## Design constraints

- **No root prompts.** Privileged work goes through the already-running
  `asusd` D-Bus service, which grants the `wheel`/`users` groups access.
- **No shell injection.** The frontend can only send a typed command enum;
  Rust validates and executes it.
- **One owner per setting.** `asusd` owns platform profiles; the app detects
  `power-profiles-daemon` and warns about the conflict.
- **Capability-driven UI.** Probe at startup, then render only what works.
- **Elm, not JS/TS/React.** The UI is one enforced state machine. Only a small
  generated artifact and a ~40-line IPC bridge touch JavaScript, because the
  webview boundary requires it.

## Repository layout

```
ui/                 Elm frontend (source)
  elm.json
  index.html        mount point + Tauri bridge
  src/              Main.elm, Types, Decode, Api, Components, View
src-tauri/          Rust backend
  src/providers/    asus, display, system integrations
  src/commands.rs   typed IPC
scripts/            build/watch helpers (no JS toolchain)
```

## Build

Prerequisites (Arch):

```bash
sudo pacman -S rust cargo tauri-cli elm-compiler webkit2gtk-4.1 \
  gtk3 libsoup3 base-devel
```

Development:

```bash
# compile the Elm UI and launch the app
./scripts/dev.sh

# or run the steps separately
./scripts/build-ui.sh
cargo tauri dev

# rebuild the Elm UI whenever a source file changes
./scripts/watch-ui.sh
```

Packaging work (PKGBUILD, `.desktop`, icons) lands in M4.

## Roadmap

- **M0** Foundation: Tauri + Elm shell, capability probe, read-only overview.
- **M1** Display: refresh/resolution/scale/brightness + revert guard.
- **M2** Keyboard RGB: all supported effects and brightness.
- **M3** Power/battery/GPU: profiles, charge limit, dGPU toggle.
- **M4** Polish: presets, tray, packaging.
- **M5** Extras: audio, network, night light, sensors.

## License

TBD.
