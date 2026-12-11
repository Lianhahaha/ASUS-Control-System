# Asus Control Center — scope & build plan

> Working title. A single Rust + Tauri 2 desktop app that centralizes the
> settings that currently live across `asusctl`, KDE System Settings, and
> `rog-control-center` on this ASUS TUF laptop.

Status: **planning only — no code yet**
Target machine verified: 2026-12-09

---

## 1. Vision

One window for the things I actually change on this laptop:

- Keyboard RGB colour / effect / brightness
- Display refresh rate, resolution, scaling, screen brightness
- Performance profile (Quiet / Balanced / Performance)
- Battery charge limit and battery health
- GPU mode (internal vs NVIDIA)
- A quiet dashboard for temps, fans, and battery state

It should feel like a native system panel: open it, change the thing, close it.
No terminal, no remembering which app owns which setting, no root prompts.

**Design principles**

1. **One source of truth per setting** — never write the same value from two
   competing daemons (see the PPD conflict in §10).
2. **No root** — all privileged work goes through the already-running `asusd`
   D-Bus service, which grants the `wheel`/`users` groups access.
3. **Capability-driven UI** — probe the machine at startup; hide or disable what
   it cannot do instead of failing at click time.
4. **Reversible and explicit** — destructive changes (GPU off, charge limit)
   are confirmed; display changes get a "keep this?" revert window.
5. **Fast and maintainable UI** — Tauri 2 shell with an Elm frontend: one
   enforced state machine, compiled output, no JS/TS/React application code,
   and subscriptions that keep the UI in sync with D-Bus events. Visual
   discipline follows the Winux project.

---

## 2. Reference environment

The project is developed on an ASUS laptop running an Arch-based distribution
with KDE Plasma Wayland. The exact model is intentionally omitted; capabilities
are detected at runtime so the app can adapt to other ASUS machines.

| Item | Value |
| --- | --- |
| OS | Arch-based Linux |
| Session | KDE Plasma, Wayland |
| Control stack | `asusctl` 6.5+, `asusd` D-Bus, `power-profiles-daemon` |
| Display stack | KDE KScreen + PowerDevil |
| Build deps | Rust, `cargo-tauri` 2.x, Elm 0.19.1, webkit2gtk-4.1, libsoup3, gtk3 |

### Capability matrix

| Feature | Status | Backing API |
| --- | --- | --- |
| Aura RGB mode / colour / speed | Detected | `xyz.ljones.Aura` |
| Keyboard backlight brightness | Detected | `Aura.Brightness` |
| Per-key RGB | Model-dependent | hidden when the keyboard is not per-key |
| Performance profile | Detected | `xyz.ljones.Platform.PlatformProfile` |
| AC / battery profile automation | Detected | `PlatformProfileOnAc`, `PlatformProfileOnBattery` |
| EPP tuning | Detected | `ProfileQuietEpp`, `ProfileBalancedEpp`, `ProfilePerformanceEpp` |
| Battery charge presets (60/80/100) | Detected | `AsusArmoury.CurrentValue` |
| Custom charge threshold | Detected | `Platform.ChargeControlEndThreshold` |
| dGPU disable / enable | Detected | `AsusArmoury` + `ApplyQueuedGpuValue` |
| Fan curves | Model-dependent | hidden when `xyz.ljones.FanCurves` is absent |
| Display modes / refresh | KDE Wayland | `kscreen-doctor -j` + atomic apply |
| Screen brightness | KDE Wayland | `org.kde.ScreenBrightness.Display.SetBrightness` |
| DPMS on/off | KDE Wayland | `kscreen-doctor --dpms` |
| Night light | Verify | KWin `NightLight`; config + reconfigure may be required |
| Audio devices / volume | v2 | `wpctl` / `pactl` (PipeWire) |
| Wi-Fi / Bluetooth / airplane | v2 | `nmcli`, `bluetoothctl`, `rfkill` |
| Touchpad toggle | Verify | KWin `InputDeviceManager` or a KDE shortcut |
| Thermals / fan RPM / battery health | Read-only | `hwmon` + `/sys/class/power_supply` |

> Note: `asusctl leds get` currently reports "Off" while D-Bus and sysfs report
> brightness 2. The D-Bus `Aura.Brightness` value is the one we will treat as
> authoritative; re-verify in M0.

---

## 3. Scope

### v1 — "the four things I actually change" (must ship)

1. **Keyboard RGB**
   - Effect picker (Static, Breathe, Rainbow Cycle, Rainbow Wave, Pulse)
   - Colour pickers (primary, secondary where the effect uses it)
   - Speed (low / med / high) and direction where applicable
   - Brightness Off / Low / Med / High
   - Live preview through D-Bus, no apply button

2. **Display**
   - Refresh rate selector (all modes reported by the panel)
   - Resolution selector
   - Scale selector (including fractional on Wayland)
   - Screen brightness slider (PowerDevil, 0–100%)
   - Quick battery/gaming refresh preset
   - Apply/revert safety window for mode changes

3. **Power & battery**
   - Profile: Quiet / Balanced / Performance (live)
   - Separate AC and battery profile preference
   - Charge limit: 60 / 80 / 100 presets, custom % if the threshold path works
   - Battery percentage, health, cycle count, AC state

4. **GPU**
   - Show current mode (internal / hybrid / dGPU)
   - Toggle dGPU disable with a clear "requires logout" confirmation

5. **Overview dashboard**
   - Model, kernel, asusctl/daemon version
   - CPU / GPU temp, fan RPM, battery, current profile, refresh rate
   - Capability badges for anything unsupported

### v1.1 — polish (should)

- Presets: **Gaming**, **Battery**, **Silent** (profile + internal-display
  refresh + RGB; only Battery changes the charge limit)
- System tray with quick profile / refresh / RGB-off actions
- Live D-Bus `PropertiesChanged` sync instead of 3 s polling (future optimization)
- Preset/profile preferences persist in asusd; no duplicate app-local config
- Single-instance behaviour

### v2 — "centralize more" (could)

- Audio output device + volume
- Wi-Fi / Bluetooth / airplane mode
- Night light controls (if KWin exposes a reliable path)
- Touchpad toggle
- Sensors page with graphs
- Autostart / "apply on AC" rules for refresh rate

### Explicitly out of scope

- Firmware features the machine does not expose (fan curves, per-key RGB, and
  similar controls are hidden by capability detection)
- Overclocking / undervolting
- BIOS / firmware updates
- Windows-only Armoury Crate features
- Non-KDE display configuration in v1 (design allows a provider later)
- Running as root or shipping a privileged helper

---

## 4. UX outline

```
┌─────────────────────────────────────────────────────────────┐
│  Asus Control Center       ASUS laptop · KDE Wayland · ●    │
├──────────────┬──────────────────────────────────────────────┤
│  Overview    │  Keyboard RGB                                │
│  Keyboard    │  ┌────────────────────────────────────────┐  │
│  Display     │  │  effect chips · colour · speed · bright│  │
│  Power       │  └────────────────────────────────────────┘  │
│  GPU         │                                              │
│  System      │  Display                                     │
│  Settings    │  refresh · resolution · scale · brightness   │
└──────────────┴──────────────────────────────────────────────┘
```

- Left rail navigation, content panel, sticky status header.
- Values update live; no "Save" button for hardware settings.
- Unsupported features render as disabled rows with a short reason
  ("Not supported by this device").
- Display changes show a 15-second "Keep these settings?" toast with revert.
- Toasts for errors carry the underlying D-Bus error in a details expander.

---

## 5. Architecture

```
Tauri 2 shell
├── ui/                       Elm 0.19.1 frontend
│   ├── elm.json
│   ├── index.html            mounts Elm + ~40-line Tauri bridge
│   ├── src/
│   │   ├── Main.elm          entry, Msg/Model/update/view
│   │   ├── Types.elm         snapshot + command model
│   │   ├── Api.elm           ports: commands out, state in
│   │   ├── Decode.elm        JSON decoders for the Rust snapshot
│   │   ├── Components/       panels and reusable controls
│   │   └── View/             shell + pages
│   └── ui.js                 generated output (not committed)
└── src-tauri/                Rust backend
    ├── src/main.rs           entry point
    ├── src/lib.rs            Tauri setup, tray, window
    ├── src/commands.rs       typed IPC: snapshot(), execute(command)
    ├── src/state.rs          cached snapshot + broadcast events
    ├── src/capability.rs     startup probe → feature flags
    ├── src/error.rs          AppError → serializable payload
    └── src/providers/
        ├── asus/
        │   ├── platform.rs   profile, EPP, charge threshold
        │   ├── aura.rs       modes, colours, brightness
        │   └── armoury.rs    charge mode, dGPU
        ├── display/
        │   ├── kscreen.rs    parse `-j`, build atomic apply command
        │   ├── brightness.rs PowerDevil D-Bus
        │   └── dpms.rs       kscreen --dpms
        ├── system/
        │   ├── battery.rs    /sys/class/power_supply
        │   └── sensors.rs    hwmon temps / fans
        └── audio.rs, network.rs   (v2)
```

**Rust crates:** `tauri`, `zbus` (system + session), `serde`, `serde_json`,
`thiserror`, `tracing`, `tokio`, `toml`, `dirs`.

**Frontend rationale (chosen: Elm 0.19.1)**

- The Elm Architecture (`Model` / `Msg` / `update` / `view`) is a single,
  enforced state machine — exactly the "sync" property we need when D-Bus
  pushes changes from outside the app.
- No runtime exceptions and exhaustive case checking: if it compiles, every
  state is handled. The compiler's error messages are unusually good for
  maintenance and fixes.
- Compiles to a small JavaScript artifact with no framework runtime; startup
  stays close to a plain page.
- No TypeScript, JavaScript, or React in the application source. The only JS
  is a generated `ui.js` plus a ~40-line bridge that exists because the Tauri
  webview boundary requires it.
- Trade-offs: ports add some boilerplate, the ecosystem is small, and the
  compiler release cadence is slow. Mitigate by keeping the bridge tiny,
  putting all hardware parsing/tests in Rust, and using manual decoders with
  unit tests.
- Build: `elm make ui/src/Main.elm --output=ui/ui.js --optimize`; `entr`
  rebuilds on change. Tauri loads `ui/index.html` via `frontendDist`.

**IPC model**

- `get_snapshot() -> Snapshot` — one typed object with system info, feature
  flags, and current values.
- `execute(command: Command) -> Snapshot` — all writes go through one typed
  enum; response is the reconciled snapshot.
- Event `state-changed` — pushed on D-Bus `PropertiesChanged`, so the UI is
  never stale.
- No generic shell execution exposed to the frontend. The frontend can only
  send known commands.

**Live-slider performance**

- Cache the system and session D-Bus connections instead of reconnecting for
  each input event.
- Cache the PowerDevil display path and `MaxBrightness`; a brightness drag is
  then one `SetBrightness` call per event.
- Serialize Aura and brightness writes so concurrent input events cannot
  interleave out of order.
- Use `Html.Lazy` for wallpaper, theme, and status cards so slider updates do
  not diff the entire page.

**Privilege model**

- System bus → `xyz.ljones.Asusd` (allowed for `wheel`/`users`; no polkit, no
  sudo).
- Session bus → PowerDevil brightness, KWin night light.
- CLI helpers → `kscreen-doctor` for output configuration only (parsed, never
  interpolated raw). No shell; call with `std::process::Command` argument
  vectors.
- Nothing writes sysfs directly.

---

## 6. Integration map (verified)

### Aura (keyboard)

- Object: `/xyz/ljones/aura/tuf`, interface `xyz.ljones.Aura`
- Properties: `LedMode` (u32), `LedModeData` as
  `(zone:u32, mode:u32, colour1:(u8,u8,u8), colour2:(u8,u8,u8), speed:String, direction:String)`,
  `Brightness` (u32, 0–3), `SupportedBasicModes`, `AllModeData`
- Verified mode IDs from `aura_tuf.ron` + `AllModeData`:
  `0 Static · 1 Breathe · 2 RainbowCycle · 3 RainbowWave · 9 Pulse`
- Write order: `LedMode`, then `LedModeData`, then `Brightness` as needed.

### Platform (profiles)

- Object: `/xyz/ljones`, interface `xyz.ljones.Platform`
- `PlatformProfile` u32, choices `[2, 0, 1]`; **verified in M0**: current = 1 =
  **Performance**, on AC = 1, on battery = 2 = **Quiet**. Mapping:
  `0 Balanced · 1 Performance · 2 Quiet`.
- Also: `PlatformProfileOnAc`, `PlatformProfileOnBattery`,
  `Profile*Epp`, `ChargeControlEndThreshold`, `DisableNvidiaPowerdOnBattery`.

### Armoury (battery + GPU)

- `/xyz/ljones/asus_armoury/charge_mode` → `CurrentValue` 0/1/2.
  **Verified in M0:** current = 1 = **80%**; possible values map to
  `0 100% · 1 80% · 2 60%`.
- **Important:** the firmware charge mode and the kernel
  `ChargeControlEndThreshold` are separate controls. **Verified in M3:** writing
  the firmware `ChargeMode` returns `org.freedesktop.DBus.Error.NotSupported`
  (read-only on this daemon). The kernel threshold is writable and is the
  control the app exposes, with a range of 20–100%.
- `/xyz/ljones/asus_armoury/dgpu_disable` → `CurrentValue` 0/1,
  `QueuedGpuValue` + `ApplyQueuedGpuValue()`. Requires logout/reboot.

### Display

- Read: `kscreen-doctor -j` (stable JSON: outputs, modes with id/name/refresh/size).
- Write: one atomic call, e.g.
  `kscreen-doctor output.<name>.mode.<id> output.<name>.scale.1 output.<name>.enable`.
- Brightness: session bus `org.kde.ScreenBrightness`; discover the display
  object from `DisplaysDBusNames` (the path can be `display0`, `display1`, …),
  then call `SetBrightness(index: i32, value: u32)` with a value scaled to
  `MaxBrightness`.
- DPMS: `kscreen-doctor --dpms off|on` (planned).

### Appearance (KDE)

- Wallpaper: `plasma-apply-wallpaperimage <path>`.
- Lock screen: `kscreenlockerrc` →
  `[Greeter] WallpaperPlugin=org.kde.image` and
  `[Greeter][Wallpaper][org.kde.image][General] Image=<path>` via
  `kwriteconfig6`.
- Global theme: `plasma-apply-lookandfeel --list` / `--apply <id>`.
- Colour schemes / Plasma style / cursors:
  `plasma-apply-colorscheme`, `plasma-apply-desktoptheme`,
  `plasma-apply-cursortheme` (each supports a list flag).
- Icon theme: `kdeglobals [Icons] Theme=<name>` + `kbuildsycoca6` and a KWin
  reconfigure.
- Night light: `kwinrc [NightColor] Active` + `NightTemperature`, then
  `qdbus6 org.kde.KWin /KWin reconfigure`.
- Enumeration: CLI list flags for colour schemes, Plasma styles, and cursors;
  icon themes from `/usr/share/icons/*/index.theme`.
- Wallpaper thumbnails are served to the webview through Tauri's asset
  protocol, scoped to the user's home and system wallpaper directories.

### System

- Battery: `/sys/class/power_supply/BAT1/*` (capacity, status, health, cycles).
  **Verified in M0:** this EC exposes `charge_full` / `charge_full_design`
  instead of `energy_*`; health reads 100%.
- Temps/fans: `hwmon` — `k10temp` (CPU), `amdgpu`, `nvme`, `asus` (fans),
  `BAT1`.

---

## 7. Safety & failure handling

| Action | Guard |
| --- | --- |
| Display mode / refresh change | 15 s revert dialog; restore previous config on timeout or crash |
| dGPU disable | Modal explaining logout/reboot; only enabled on AC |
| Charge limit | Explain that it persists in firmware/EC; confirm |
| RGB / brightness / profile | Immediate, no confirmation |
| Daemon missing / old | Show a blocking banner with install/start hint; read-only mode |
| D-Bus permission denied | Explain group requirement (`wheel`/`users`); never prompt for root |
| Unsupported feature | Disabled control + reason, not an error toast |
| Command failure | Surface typed error + retry; keep old snapshot |

---

## 8. Milestones

### M0 — Foundation & capability probe — **complete (2026-12-09)**
- [x] Scaffold Tauri 2 + Elm app in this directory.
- [x] Implement `zbus` connection to `xyz.ljones.Asusd` and a startup probe.
- [x] Read-only Overview page with real values (profile, aura, charge, display,
  battery).
- [x] Confirm profile enum mapping, aura modes, charge-mode semantics, battery
  health source.
- [x] Live probe test (`cargo test -- --ignored --nocapture`) and a visual
  window check.
- **Exit:** app launches, shows accurate live state, `cargo test` green.

### M1 — Display & Appearance — **implemented (2026-12-09)**
- [x] `kscreen-doctor -j` parser + typed output model.
- [x] Refresh / resolution / scale controls with atomic apply.
- [x] PowerDevil brightness slider (dynamic display path discovery).
- [x] Desktop wallpaper picker (library + file dialog).
- [x] Lock-screen wallpaper picker (applies at next lock).
- [x] Global theme, colour scheme, Plasma style, icon theme, cursor theme.
- [x] Night light toggle + temperature.
- [ ] Revert-on-timeout safety flow (deferred; applying the current mode is a
  safe no-op and was round-trip tested).
- **Exit:** display controls and appearance changes are wired and tested; the
  Overview layout has had a visual pass, and the Display & Appearance page has
  a compile/decode pass with a final visual pass still pending.

### M2 — Keyboard RGB — **implemented (2026-12-09)**
- [x] Effect chips, colour pickers, speed/direction, brightness.
- [x] Write via Aura D-Bus (verified live round-trip test; original colour
  restored after the test).
- [ ] Live `PropertiesChanged` reconciliation (the bridge already listens for
  `state-changed`; the daemon event source is next).
- [ ] Persist last colours.
- **Exit:** every supported mode is settable and survives external changes.

### M3 — Power, battery, GPU — **partially complete (2026-12-09)**
- [x] Performance-profile switching via `PlatformProfile` (round-trip tested).
- [x] Kernel charge limit via `ChargeControlEndThreshold` (round-trip tested;
  firmware `ChargeMode` is read-only and shown as information only).
- [x] Battery health panel.
- [ ] dGPU toggle with confirmation/reboot messaging (card is explicitly
  read-only until this lands).
- [ ] AC/battery profile preference editing.
- **Exit:** all writes reflected by `asusctl`/sysfs and after reboot.

### M4 — Polish & package
- [x] Local user installer: binary, icon set, `.desktop`, KDE cache refresh.
- [x] TUF-inspired gold shell: badge, rail navigation, segmented controls,
  battery matrix, service grid, and a 3D swipeable RGB keyboard that follows
  the active colour and cycles effects.
- [x] Cached D-Bus live-slider path and lazy card rendering.
- [x] Presets (Gaming / Battery / Silent) and AC/battery profile automation.
- [x] Live health/state polling every few seconds.
- [ ] Tray and single instance.
- [ ] Error/empty/loading states, light/dark support.
- [ ] Arch packaging: PKGBUILD.
- **Exit:** installable package launches from the app menu.

### M5 — Extras (optional)
- Audio, Wi-Fi/Bluetooth/airplane, night light, touchpad, sensors graphs.

---

## 9. Testing

- **Unit:** kscreen JSON → model, mode-id selection, Aura struct encode/decode,
  colour hex ↔ RGB, charge-mode mapping, command builders.
- **Elm:** decoder tests against Rust-produced snapshot fixtures, and
  `update()` tests for state transitions (loading → ready → error, optimistic
  change → reconciled event). Elm's exhaustiveness checks cover the rest.
- **Appearance:** unit tests for colour-scheme/cursor list parsing and file
  URL conversion; an ignored live round-trip re-applies the current themes,
  swaps and restores wallpaper, and re-applies the current display mode/scale.
- **Live path:** ignored round-trips for RGB colour/effect writes, brightness,
  display refresh, night light, profile, charge limit, profile preferences,
  and a full Battery preset verify the real daemon and restore the original
  state. `get_live_state` is covered by a live read test.
- **UI:** visual checks on the target; synthetic mouse drags are unreliable
  for WebKit range inputs, so a final manual drag check is part of QA.
- **Integration (ignored by default, run on target):** snapshot probe against
  asusd, one profile round-trip, one display round-trip.
- **Manual QA matrix:** 144/60 Hz, scale change, brightness min/max, every RGB
  mode, brightness 0–3, profile × AC/battery, charge 60/80/100, dGPU off/on,
  suspend/resume, external monitor, KDE session restart, daemon stopped.
- **Regression:** app must never leave the panel at an unusable mode if it is
  killed during a display change.

---

## 10. Risks & open decisions

| Risk | Impact | Mitigation |
| --- | --- | --- |
| `asusctl` 6.5 D-Bus API is new and may change | High | Feature-detect interfaces; pin minimum 6.5; keep CLI fallback |
| `power-profiles-daemon` also writes `platform_profile` | High | Pick one owner (see decision D3) |
| KDE-only display provider | Medium | Isolate behind `display` trait; add X11/wlroots later |
| Display change black-screens or resets layout | Medium | Atomic kscreen call + revert timer + saved previous config |
| Charge limit has two mechanisms (ChargeMode vs kernel threshold) | Medium | Resolved in M3: firmware mode is read-only; the app exposes the writable kernel threshold |
| dGPU disable can break graphics until reboot | Medium | Confirmation, AC-only, clear instructions |
| `asusctl leds get` disagrees with sysfs/D-Bus | Low | Trust D-Bus; verify in M0 |
| Fan curves may be absent on some models | Low | Detect the interface; show unsupported instead of faking it |
| Packaging for other distros | Low | v1 targets Arch-based systems; portable build later |
| Appearance provider is KDE-specific | Medium | Isolated in `providers/appearance.rs`; other desktop providers can be added later |
| Asset protocol serves local images to the webview | Low | Scope limited to `$HOME`, system wallpapers, and backgrounds; no remote content |
| Elm 0.19.1 is stable but slow-moving; ports add boilerplate | Medium | Keep the bridge ~40 lines; put all hardware logic/tests in Rust; pin the compiler; avoid exotic Elm packages |

### Decisions (locked 2026-12-09)

- **D1 — v1 scope:** core four + read-only dashboard (RGB, display, power,
  GPU, overview). Audio/network move to v2.
- **D2 — frontend:** **Elm 0.19.1** — enforced The Elm Architecture, no
  JS/TS/React application source, compile-time exhaustiveness, small compiled
  output, subscriptions for live Tauri/D-Bus sync. A ~40-line JS bridge is the
  only glue at the webview boundary.
- **D3 — power ownership:** **asusd is the source of truth.** The app writes
  `xyz.ljones.Platform` directly and detects PPD at startup, showing a
  one-time warning that PPD may override profile changes.
- **D4 — name/branding:** open. Working name "Asus Control Center"; revisit
  before packaging.
- **D5 — packaging:** local build first; AUR packaging deferred until M4.

---

## 11. First implementation slice (when approved)

1. Scaffold Tauri 2 + Elm 0.19.1, app id
   `io.github.lianhahaha.asus-control-center`.
2. Add `zbus` and a `probe()` that returns the capability matrix above.
3. Build the read-only Overview page from a real `Snapshot`.
4. Add a hidden diagnostics panel that dumps raw D-Bus values for verification.
5. Lock the profile/charge/aura mappings with tests, then start M1.

---

## Appendix — probe commands used

```bash
cat /etc/os-release; uname -r; cat /sys/class/dmi/id/product_name
asusctl info; asusctl profile get; asusctl leds get
busctl --system tree xyz.ljones.Asusd
busctl --system introspect xyz.ljones.Asusd /xyz/ljones
busctl --system introspect xyz.ljones.Asusd /xyz/ljones/aura/tuf
busctl --system call xyz.ljones.Asusd / org.freedesktop.DBus.ObjectManager GetManagedObjects
kscreen-doctor -j
busctl --user introspect org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0
```
