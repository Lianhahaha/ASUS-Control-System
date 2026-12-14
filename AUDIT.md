# Code audit — 2026-12-11

## Scope and method

Reviewed every tracked source/tooling file:

- Rust: `src-tauri/src/main.rs`, `lib.rs`, `commands.rs`, `error.rs`, `model.rs`, `providers/{dbus,asus,display,appearance,system,mod}.rs`
- Elm: `ui/src/{Main,Types,Decode,Api}.elm`
- Bridge/UI: `ui/bridge.js`, `ui/index.html`, `ui/styles.css`, `ui/elm.json`, `ui/assets/tuf-gaming.svg`, `ui/assets/tuf-mark.svg`
- Tooling/config: `scripts/*.sh`, `scripts/make-icon.py`, `src-tauri/Cargo.toml`, `src-tauri/tauri.conf.json`, `src-tauri/capabilities/default.json`
- Docs: `README.md`, `PLAN.md`

The requested `github` skill is not installed in this environment. The audit was
performed manually, with two independent reviewer agents plus static tooling.

## Automated checks

| Check | Result |
| --- | --- |
| `cargo fmt --check` | clean |
| `cargo clippy --all-targets -- -W clippy::all` | clean |
| `cargo test` (unit) | 10 passed, 0 failed |
| `elm make` | clean |
| `bash -n scripts/*.sh` | all clean |
| `shellcheck scripts/*.sh` | clean |
| JSON parse (`tauri.conf.json`, capabilities, `elm.json`) | clean |
| `python3 -m py_compile scripts/make-icon.py` | clean |

### Live hardware round-trips (run serially, restore original state)

Passed: snapshot probe, profile switch, kernel charge limit, Aura colour,
Aura effect (Breathe), Pulse (mode 10), brightness, wallpaper swap,
appearance/theme re-apply, display refresh 144↔60, night light on/off,
live-state read, AC/battery profile preferences, and a full Battery preset
round-trip with restore. The live-state read also checks memory and storage
telemetry.

## Findings

### Critical / high — fixed

| # | Area | Finding | Fix |
| --- | --- | --- | --- |
| 1 | Aura | `LedModeData` was encoded `(zone, mode, …)`; asusd expects `(mode, zone, …)`. Every effect change was rejected. | Corrected tuple order and added effect round-trip tests. |
| 2 | Aura | UI sourced modes from `AllModeData`, which contains unsupported mode 9 and omits Pulse 10. Pulse sent 9 → `incorrect type`. | UI now uses `SupportedBasicModes`; Pulse mapped to 10. |
| 3 | Aura/profile/charge/night light | Controls waited on a full snapshot (wallpaper/theme/display re-read); rapid taps queued and felt dead. | Optimistic updates + dedicated live commands. |
| 4 | Async runtime | `get_snapshot` and theme/wallpaper/display commands performed blocking process work inside async Tauri commands. | Moved to `spawn_blocking` via a `blocking` helper. |
| 5 | Input validation | Aura accepted arbitrary mode/speed/direction/brightness and forwarded them to asusd. | Validate against `SupportedBasicModes`, `SupportedBrightness`, and allowed speed/direction values. |
| 6 | Keyboard | Global `o`/`d` shortcuts fired while a `<select>` was focused, hijacking text input. | Shortcuts now require `Ctrl`. |
| 7 | Testing | No test covered actual mode changes, display refresh, night light, or Pulse. | Added live round-trips with restore. |
| 8 | Error recovery | A failed optimistic live command left the UI showing the wrong value. | Bridge now refreshes the snapshot before reporting the error. |
| 9 | Dead code | Unused Elm helpers remained after earlier UI iterations. | Removed `chip`, `badge`, and the unused hex parser helpers. |

### Medium — open / recommended

| # | Area | Finding | Recommendation |
| --- | --- | --- | --- |
| 1 | Snapshot latency | `appearance::read()` still runs `plasma-apply-* --list` commands and scans wallpapers on every snapshot. | Cache theme/wallpaper lists with a TTL or split `get_snapshot` into fast state + list endpoint. |
| 2 | D-Bus resilience | Cached system/session connections and brightness metadata never recover if asusd/PowerDevil restarts. | Add connection reset/retry and a short TTL for brightness metadata. |
| 3 | Timeouts | Aura/brightness writes hold async mutexes without a timeout; a wedged daemon can queue all later writes. | Wrap D-Bus calls/lock acquisition in `tokio::time::timeout`. |
| 4 | Lock screen | Two `kwriteconfig6` writes are not atomic; a failure after the first leaves a partial lock config. | Write `Image` first or roll back on failure. |
| 5 | Silent helper failures | `qdbus6 reconfigure` and `kbuildsycoca6` results are ignored after theme/night-light changes. | Check status and surface a warning/error. |
| 6 | Web security | `csp` is `null` and the asset protocol allows all of `$HOME/**`. | Add a CSP and restrict asset globs to image extensions/wallpaper roots. |
| 7 | Portability | Aura object path (`/xyz/ljones/aura/tuf`) and Armoury paths are hardcoded. | Discover objects via `ObjectManager` instead of assuming TUF paths. |
| 8 | Brightness max | UI labels keyboard brightness `/ 3` even though `SupportedBrightness` can differ. | Expose max brightness in `AuraState` and use it in the UI. |
| 9 | Error reconciliation | Optimistic live actions keep their optimistic state if the backend rejects the write; only the error banner changes. | Refresh the snapshot automatically after a live-command error. |
| 10 | Snapshot size | Every snapshot includes all wallpapers plus all theme lists. | Cache/split so routine refreshes stay small. |
| 11 | Dead API surface | Several full-snapshot commands and Elm API helpers are unused (`set_profile`, `set_charge_limit`, `set_night_light`, `set_brightness`, `setAura` full, etc.). | Remove or document as fallback APIs. |
| 12 | Docs | README/PLAN no longer contain screenshots after the redesign. | Capture a clean screenshot when the desktop is idle. |

### Low — open / recommended

- Window default height is 900 px; on 768p panels it may exceed the visible area.
- `parse_star_names` treats any line containing “current” as current; a theme named “Current…” could be mislabeled.
- `list_icon_themes` may include the `default` symlink as a selectable theme.
- `set_scale` formats `1.0` as `1`; kscreen accepts it, but one-decimal formatting is safer.
- `make-icon.py` fallback depends on a specific DejaVu font path.
- `PPD` conflict is surfaced as a warning only; it can still override profile changes.
- Full theme switching can reset the Plasma layout; a confirmation would be safer.

## Independent reviewer follow-up

Two independent reviewers (Rust backend and Elm/JS/scripts) audited the tree at
commit `f32c289`. Their findings were triaged; the table records what changed.
The matrix below reflects the initial audit and is superseded here where noted.

### Additional critical/high findings fixed

| Area | Finding | Status |
| --- | --- | --- |
| asusd absence | `Proxy::new` does not contact the bus; missing asusd/objects produced fake `Ok` state, a fake “connected” UI, and fake profile/charge/RGB cards. | **FIXED** — `NameHasOwner` check plus required core reads; Aura/Armoury reads now fail closed. |
| Elm change handlers | Resolution `<select>`, all theme `<select>`s, and the night-light slider decoded the DOM event object as a string, so they never fired. | **FIXED** — all four sites use `Html.Events.targetValue`. |
| Profile portability | `set_profile` rejected daemon-advertised profiles above 2; labels for Low Power/Custom were missing. | **FIXED** — validate against `PlatformProfileChoices`; labels added. |
| URL decoding | Elm required `current_wallpaper_url`, `lock_wallpaper_url`, and `preview_url`, which only the bridge injected. | **FIXED** — URL fields are optional in the decoders. |
| Error gating | Bridge errors waited on a full snapshot before being shown. | **FIXED** — show the error first, then a 2 s bounded best-effort refresh, then keep the error visible. |
| Clean build | A clean `tauri dev/build` could use a missing/stale `ui.js`. | **FIXED** — `beforeDevCommand`/`beforeBuildCommand` run the Elm build. |
| Dead event listener | `state-changed` was listened for but never emitted. | **REMOVED** — no false promise of live external sync. |
| Night-light default | Missing KWin key defaulted to 6500 K instead of the KWin default 4500 K. | **FIXED**. |
| Battery health | Energy/charge units could be mixed; UI used state-of-charge as a health fallback. | **FIXED** — pair units consistently; unknown health is shown as unknown. |
| MSRV | Declared Rust 1.77.2 while Tauri 2.13 requires 1.92. | **FIXED** — `rust-version = "1.92"`. |
| Input hardening | Option-like theme/wallpaper values and control characters were accepted; `kdialog` failures were treated as cancel. | **FIXED**. |
| KScreen parsing | One missing optional field failed the whole display probe. | **FIXED** — defaults per output/mode; disabled outputs report `off`. |

### Additional UI fixes

- Sidebar no longer claims “asusd connected” when the capability is false.
- Brightness slider is disabled with “unavailable” when PowerDevil cannot report.
- GPU card reflects `current`/`currentLabel` instead of always claiming dGPU enabled.
- Page changes reset scroll to the top.
- `touch-action: pan-y` allows vertical scrolling over the keyboard; keyboard
  swipe remains horizontal.
- Wallpaper placeholder is valid phrasing content inside the tile button.
- Night-light marker no longer captures pointer events.
- Added `:focus-visible` outlines for buttons, chips, segments, selects, ranges.

### Still open after follow-up

- Discover Aura/Armoury objects via `ObjectManager` instead of hardcoded TUF paths.
- Add D-Bus/subprocess timeouts and reconnectable cached connections.
- Display mode/scale keep-or-revert safety flow.
- Enforce the PPD conflict instead of only warning.
- CSP and asset-protocol scope hardening.
- Expose `SupportedBrightness` maximum in the UI.
- Serialize/coalesce live slider commands and add invoke timeouts.
- Cache/split expensive appearance enumeration.
- Add Elm decoder fixtures and accessibility labels/aria-live.
- Remove remaining dead full-snapshot APIs or wire them for reconciliation.
- Refresh screenshots and align PLAN/README with the implemented architecture.

## Function-by-function review

Legend: **OK** reviewed/no issue, **FIXED** changed in this audit,
**OPEN** documented above, **DEAD** unused, no runtime effect.

### Rust

#### `src-tauri/src/main.rs`
- `main` — OK.

#### `src-tauri/src/lib.rs`
- `run` — OK.

#### `src-tauri/src/error.rs`
- `AppError::new` — OK.
- `From<zbus::Error>` — OK.
- `From<std::io::Error>` — OK.
- `From<serde_json::Error>` — OK.
- `Serialize for AppError` — OK.

#### `src-tauri/src/providers/dbus.rs`
- `system` — OK; **OPEN** reconnect.
- `session` — OK; **OPEN** reconnect.

#### `src-tauri/src/providers/asus.rs`
- `Platform::version` — OK.
- `Platform::platform_profile` — OK.
- `Platform::set_platform_profile` — OK.
- `Platform::platform_profile_choices` — OK.
- `Platform::platform_profile_on_ac` — OK.
- `Platform::platform_profile_on_battery` — OK.
- `Platform::charge_control_end_threshold` — OK.
- `Platform::set_charge_control_end_threshold` — OK.
- `Aura::led_mode` — OK.
- `Aura::set_led_mode` — OK.
- `Aura::led_mode_data` — OK; **FIXED** destructuring uses mode first.
- `Aura::set_led_mode_data` — OK.
- `Aura::brightness` — OK.
- `Aura::set_brightness` — OK.
- `Aura::supported_basic_modes` — OK.
- `Aura::supported_brightness` — OK.
- `Armoury::name` — OK.
- `Armoury::current_value` — OK.
- `Armoury::possible_values` — OK.
- `aura_lock` — OK.
- `aura_limits` — OK; caches supported modes/max brightness.
- `read` — OK.
- `set_profile` — OK.
- `set_charge_limit` — OK.
- `set_aura` — **FIXED** tuple order, validation, lock.
- `aura_data` — **FIXED** `(mode, zone, …)`.
- `read_aura` — **FIXED** uses `SupportedBasicModes`.
- `read_armoury` — OK; **OPEN** hardcoded paths.
- `profile_label` — OK.
- `aura_mode_label` — **FIXED** Pulse 10.
- `armoury_label` — OK.

#### `src-tauri/src/providers/display.rs`
- `ScreenBrightness::displays_dbus_names` — OK.
- `BrightnessDisplay::set_brightness` — OK.
- `BrightnessDisplay::max_brightness` — OK.
- `brightness_info_cache` — OK.
- `brightness_lock` — OK.
- `brightness_info` — OK; **OPEN** stale path after daemon restart.
- `set_brightness_live` — OK; **OPEN** timeout.
- `read` — OK.
- `set_mode` — OK.
- `set_scale` — OK.
- `set_brightness` — **DEAD** full command unused.
- `read_brightness_percent` — OK.
- `brightness_display_path` — OK.
- `busctl_get_at` — OK.
- `run_kscreen` — OK.
- `validate_output` — OK.
- `validate_mode_id` — OK.

#### `src-tauri/src/providers/appearance.rs`
- `read` — OK; **OPEN** list latency.
- `set_wallpaper` — OK.
- `pick_wallpaper` — OK.
- `set_lock_wallpaper` — OK; **OPEN** non-atomic.
- `set_lookandfeel` — OK.
- `set_color_scheme` — OK.
- `set_desktop_theme` — OK.
- `set_cursor_theme` — OK.
- `set_icon_theme` — OK; **OPEN** ignored kbuildsycoca status.
- `set_night_light` — OK; **OPEN** ignored reconfigure status.
- `list_star_names` — OK.
- `parse_star_names` — OK; low false-positive risk.
- `list_cursor_themes` — OK.
- `parse_cursor_list` — OK.
- `list_lookandfeel` — OK.
- `lookandfeel_name` — OK.
- `list_icon_themes` — OK.
- `list_wallpapers` — OK.
- `collect_wallpapers` — OK.
- `wallpaper_roots` — OK.
- `read_current_wallpaper` — OK.
- `read_night_light` — OK.
- `read_config` — OK.
- `write_config` — OK.
- `run` — OK.
- `validate_image_path` — OK.
- `validate_token` — OK.
- `is_image` — OK.
- `file_url_to_path` — OK.
- `home` — OK.
- `parses_color_scheme_list` — OK.
- `parses_cursor_list` — OK.
- `converts_file_urls` — OK.

#### `src-tauri/src/providers/system.rs`
- `read_system_info` — OK.
- `read_battery` — OK.
- `ppd_active` — OK; low blocking-process note.
- `read_os_pretty` — OK.
- `read_trim` — OK.
- `read_u8` — OK.
- `read_u32` — OK.
- `read_f64` — OK.

#### `src-tauri/src/commands.rs`
- `blocking` — **FIXED** added.
- `get_snapshot` — **FIXED** blocking probes off runtime.
- `set_aura_live` — OK.
- `set_brightness_live` — OK.
- `set_night_light_live` — **FIXED** spawn_blocking.
- `set_profile` — **DEAD** full command unused.
- `set_profile_live` — OK.
- `set_charge_limit` — **DEAD** full command unused.
- `set_charge_limit_live` — OK.
- `set_wallpaper` — **FIXED** spawn_blocking.
- `pick_wallpaper` — **FIXED** uses helper.
- `set_lock_wallpaper` — **FIXED** spawn_blocking.
- `set_lookandfeel` — **FIXED** spawn_blocking.
- `set_color_scheme` — **FIXED** spawn_blocking.
- `set_desktop_theme` — **FIXED** spawn_blocking.
- `set_icon_theme` — **FIXED** spawn_blocking.
- `set_cursor_theme` — **FIXED** spawn_blocking.
- `set_night_light` — **FIXED** spawn_blocking.
- `set_display_mode` — **FIXED** spawn_blocking.
- `set_display_scale` — **FIXED** spawn_blocking.
- `set_brightness` — **DEAD** full command unused.
- `set_aura` — **DEAD** full command unused.
- `reads_live_snapshot` — OK (ignored live).
- `appearance_round_trip` — OK.
- `profile_round_trip` — OK.
- `charge_limit_round_trip` — OK.
- `display_refresh_round_trip` — OK.
- `night_light_round_trip` — OK.
- `aura_pulse_round_trip` — OK.
- `aura_effect_live_round_trip` — OK.
- `aura_colour_live_round_trip` — OK.
- `brightness_live_round_trip` — OK.
- `aura_round_trip` — OK.

### Elm

#### `ui/src/Main.elm`
- `init` — OK.
- `update` — **FIXED** optimistic/live cases; **OPEN** no automatic reconciliation after live errors.
- `scrollToSection` — OK; low 80 ms timing risk.
- `subscriptions` — OK.
- `keyDecoder` — **FIXED** Ctrl required.
- `main` — OK.
- `view` — OK.
- `viewSidebar` — OK.
- `sideNavButton` — OK.
- `sideNavAnchor` — OK.
- `sidebarStatus` — OK.
- `viewPageHeader` — OK.
- `pageTitle` — OK.
- `pageSubtitle` — OK.
- `samePage` — OK.
- `viewLoading` — OK.
- `viewError` — OK.
- `viewErrorBanner` — OK.
- `viewDashboard` — OK.
- `viewOverview` — OK.
- `viewDisplaySection` — OK.
- `displayCard` — OK.
- `monitorOutput` — OK.
- `currentModeOf` — OK.
- `refreshModes` — OK.
- `resolutionModes` — OK.
- `sameResolution` — OK.
- `uniqueBy` — OK.
- `refreshButton` — OK.
- `resolutionOption` — OK.
- `scaleButton` — OK.
- `brightnessPanel` — OK.
- `wallpaperCard` — OK.
- `lockWallpaperCard` — OK.
- `wallpaperPreview` — OK; low broken-image fallback.
- `wallpaperTile` — OK.
- `themeCard` — OK.
- `themeRow` — OK.
- `stringSelect` — OK; low current-not-in-list blank.
- `namedSelect` — OK; same.
- `nightLightCard` — OK.
- `appearanceError` — OK.
- `profileCard` — OK.
- `profileChoiceButton` — OK.
- `keyboardCard` — OK.
- `keyboardScene` — OK; swipe/arrow wiring.
- `keyboardLayout` — OK (visual layout).
- `keyboardRow` — OK.
- `cycleEffect` — OK.
- `batteryCard` — OK.
- `chargeCard` — OK.
- `chargeLimitButton` — OK.
- `gpuCard` — OK (read-only).
- `capabilityCard` — OK.
- `service` — OK.
- `warningsCard` — OK.
- `card` — OK.
- `row` — OK.
- `muted` — OK.
- `chips` — OK.
- `controlBlock` — OK.
- `chip` — removed (was dead).
- `badge` — removed (was dead).
- `availabilityClass` — OK.
- `colourSwatch` — OK.
- `rgbString` — OK.
- `channel` — OK.
- `formatPercent` — OK.
- `auraRequest` — OK.
- `auraModeButton` — OK.
- `speedButton` — OK.
- `directionButton` — OK.
- `brightnessButton` — OK.
- `brightnessLabel` — OK.
- `activeClass` — OK.
- `commitColour` — OK.
- `currentAura` — OK.
- `currentColour` — OK.
- `updateProfile` — OK.
- `updateChargeLimit` — OK.
- `updateAura` — OK.
- `updateAuraColour` — OK.
- `updateBrightness` — OK.
- `updateNightLight` — OK.
- `setChannel` — OK.
- `tupleFromList` — OK.
- `tupleToList` — OK.
- `sameTarget` — OK.
- `colourTab` — OK.
- `previewGradient` — OK.
- `rgbSliders` — OK.
- `rgbRow` — OK.
- `colourPresets` — OK.
- `presetSwatch` — OK.
- `hexOf` — OK.
- `hexByte` — OK.
- `hexDigit` — OK.
- `hexToRgb` — removed (was dead).
- `hexPair` — removed (was dead).
- `hexValue` — removed (was dead).

#### `ui/src/Types.elm`
- All type aliases — OK; fields align with Rust and bridge decoration.

#### `ui/src/Decode.elm`
- `snapshot` — OK.
- `systemInfo` — OK.
- `asusState` — OK.
- `profileState` — OK.
- `profileChoice` — OK.
- `auraState` — OK.
- `auraMode` — OK.
- `armouryAttr` — OK.
- `armouryOption` — OK.
- `displayState` — OK.
- `displayOutput` — OK.
- `displayMode` — OK.
- `appearanceState` — OK; requires bridge-injected URLs.
- `wallpaperItem` — OK.
- `namedId` — OK.
- `nightLightState` — OK.
- `batteryState` — OK.
- `capabilities` — OK.

#### `ui/src/Api.elm`
- `requestSnapshot` — OK.
- `setAura` — **DEAD** full.
- `setAuraLive` — OK.
- `auraValue` — OK.
- `setProfile` — **DEAD** full.
- `setChargeLimit` — **DEAD** full.
- `setChargeLimitLive` — OK.
- `setProfileLive` — OK.
- `setWallpaper` — OK.
- `setLockWallpaper` — OK.
- `pickWallpaper` — OK.
- `setLookandfeel` — OK.
- `setColorScheme` — OK.
- `setDesktopTheme` — OK.
- `setIconTheme` — OK.
- `setCursorTheme` — OK.
- `setNightLight` — **DEAD** full.
- `setDisplayMode` — OK.
- `setDisplayScale` — OK.
- `setBrightness` — **DEAD** full.
- `setBrightnessLive` — OK.
- `setNightLightLive` — OK.

#### `ui/bridge.js`
- `send` — OK.
- `assetUrl` — OK.
- `decorate` — OK.
- `snapshot` — OK.
- `fromElm.subscribe` handler — **FIXED** reconciles with a snapshot before reporting live errors.
- Live polling — polls asusd/display/battery/health every 3 s; **FIXED** to pause during edits and while the window is hidden.
- `getLiveState` — OK.
- `applyPreset` / `setProfileOnAc` / `setProfileOnBattery` — OK.
- `state-changed` listener — **REMOVED**; live sync now uses polling instead of an unimplemented backend event.

### Scripts / config
- `build-ui.sh` — OK.
- `dev.sh` — OK.
- `watch-ui.sh` — OK (requires `entr`).
- `install-local.sh` — OK; desktop categories validated.
- `uninstall-local.sh` — OK.
- `make-icon.py` — OK; low fallback-font risk.
- `tauri.conf.json` — OK; **OPEN** CSP/asset scope and window height.
- `capabilities/default.json` — OK.
- `Cargo.toml` — OK.
- `elm.json` — OK.

## Presets, health, and live-sync follow-up

Added after the original audit: presets (Gaming/Battery/Silent), AC/battery
profile automation, a health card with rolling temperature history, and live
state polling. Findings from reviewing those additions:

| Area | Finding | Status |
| --- | --- | --- |
| Preset display target | A preset changed the first KScreen output, which could be an external monitor. | **FIXED** — prefer `eDP`/`LVDS`, then an enabled connected output. |
| Preset charge side effects | Gaming and Silent forced the charge limit to 100/80. | **FIXED** — only Battery sets 80; the others leave the limit untouched. |
| Preset duplication | Battery and Silent were identical. | **FIXED** — Silent leaves the charge limit unchanged; copy updated. |
| Live polling vs. edits | The 3 s poll could overwrite an optimistic slider/profile change with an older snapshot. | **FIXED** — polling pauses for 2 s after any mutation. |
| Hidden window | Polling continued while the window was minimized, repeatedly spawning `kscreen-doctor`. | **FIXED** — polling stops while `document.hidden`. |
| Preset re-entry | Apply buttons stayed enabled during a preset run, allowing overlapping writes. | **FIXED** — buttons disable and show “Applying…”. |
| Health history | The card only showed instantaneous values. | **FIXED** — CPU/GPU sparklines keep the last 40 samples (about two minutes). |
| Decoder drift | New DTO field names were not covered by a test. | **FIXED** — JSON-shape test asserts the snake_case names the Elm decoder expects. |
| Display poll cost | Each poll spawns `kscreen-doctor -j`. | **OPEN** — acceptable at 3 s while visible; a KWin D-Bus signal would be cheaper. |
| Appearance sync | Theme/wallpaper/night-light changes made in System Settings are not part of the polled live state. | **OPEN** — appearance reads spawn subprocesses, so they remain manual-refresh. |
| Health sources | Fan RPM comes from the `asus` hwmon; some models expose no fan sensor and show `—`. Power is the battery charge/discharge magnitude, not wall draw. | **DOCUMENTED** — the label says “Battery power”; missing values render as `—`. |

## UI redesign (2026-12-14)

The UI described in the polish pass below was replaced; see `DESIGN.md`.
References to `ui/styles.css`, IBM Plex Sans, and view functions in `Main.elm`
in earlier sections describe the previous version.

| Finding | Change |
| --- | --- |
| Four of seven sidebar items scrolled Overview and never showed as selected. | Each item is a page. |
| Rainbow effects previewed as one solid colour beside a colour editor they ignore. | The preview plays the effect; unused settings are hidden. |
| Refresh replaced the whole page with a loading card. | The page stays visible while it reloads. |
| Errors could not be dismissed. | The error message has a dismiss button. |
| A battery that reports 0 cycles was shown as "0 cycles". | Shown as "Not reported". |

## UI polish pass

| Area | Finding | Status |
| --- | --- | --- |
| Battery meter | The segmented bar was filled from battery **health** instead of charge level, so an 83% battery appeared full. | **FIXED** — the smooth meter now uses `capacity` and shows health/cycles separately. |
| Icons | Sidebar and preset icons were rendered with `Html.node "svg"`, which creates HTML nodes without the SVG namespace, so they were invisible. | **FIXED** — added `elm/svg` and real `Svg.svg`/`Svg.path` nodes. |
| Typography | The UI fell back to system fonts, so headings lacked a consistent voice. | **FIXED** — bundled IBM Plex Sans (SIL OFL) at 400/500/600/700. |
| Sidebar | “Display & Appearance” wrapped to two lines; glyph icons were inconsistent. | **FIXED** — shorter one-line labels, inline SVG icons, a grouped health panel, and a clearer active state. |
| Keyboard controls | Speed/Direction/Brightness sat below the large colour editor. | **FIXED** — the frequently used controls now come before colour calibration. |
| Presets page | Preset cards were text-only and the Apply buttons stretched across wide cards. | **FIXED** — mode icons, structured effect lists, and compact outlined actions. |
| Colour editor | A 62 px solid colour block dominated the card. | **FIXED** — replaced with a slim colour strip, tighter tabs, and round swatches. |
| Motion | No reduced-motion handling. | **FIXED** — page fade and transitions are disabled under `prefers-reduced-motion`. |
| Decorative noise | Pulsing live dot, side-tab stripes, glows, gradient overlays, uppercase micro-labels, and striped placeholders read as template-generated filler. | **FIXED** — removed the pulse, stripe, and glow effects; flat cards and sentence-case labels; Impeccable reports zero findings. |
| Branding | The sidebar used a made-up badge and the launcher icon matched it. | **FIXED** — the sidebar and app icon now use paths from the official TUF Gaming wordmark. |

## Resource telemetry

Memory and storage are read from the kernel without spawning `df`:

- `/proc/meminfo` provides `MemTotal`, `MemAvailable` (falling back to
  `MemFree`), and swap totals.
- `/proc/self/mounts` is filtered to real filesystems (`ext*`, `btrfs`, `xfs`,
  `f2fs`, `vfat`, `exfat`, `ntfs`, `zfs`, and similar) and every mount is
  measured with `statvfs`.
- Volumes smaller than 1 GB are skipped, and mounts sharing a device are
  deduplicated, so btrfs subvolumes do not appear three times.
- Root and `/home` are ordered first, then other mounts.
- Both snapshot and live-state reads include resources; the 3 s poll keeps RAM
  and free-space figures current.

Known limits: network filesystems are only shown if their fstype is in the
allow-list, and btrfs subvolumes of the same device are represented once.

## Residual risks

1. Theme switching can reset the Plasma layout; the UI applies global themes immediately.
2. The app depends on KDE Plasma Wayland for display/appearance features.
3. asusd/PowerDevil D-Bus APIs can change between versions.
4. The public repository history still contains earlier hardware-specific docs;
   the current files are sanitized.
