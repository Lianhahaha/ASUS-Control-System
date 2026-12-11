# Code audit — 2026-12-11

## Scope and method

Reviewed every tracked source/tooling file:

- Rust: `src-tauri/src/main.rs`, `lib.rs`, `commands.rs`, `error.rs`, `model.rs`, `providers/{dbus,asus,display,appearance,system,mod}.rs`
- Elm: `ui/src/{Main,Types,Decode,Api}.elm`
- Bridge/UI: `ui/bridge.js`, `ui/index.html`, `ui/styles.css`, `ui/elm.json`, `ui/assets/tuf-badge.svg`
- Tooling/config: `scripts/*.sh`, `scripts/make-icon.py`, `src-tauri/Cargo.toml`, `src-tauri/tauri.conf.json`, `src-tauri/capabilities/default.json`
- Docs: `README.md`, `PLAN.md`

The requested `github` skill is not installed in this environment. The audit was
performed manually, with two independent reviewer agents plus static tooling.

## Automated checks

| Check | Result |
| --- | --- |
| `cargo fmt --check` | clean |
| `cargo clippy --all-targets -- -W clippy::all` | clean |
| `cargo test` (unit) | 3 passed, 0 failed |
| `elm make` | clean |
| `bash -n scripts/*.sh` | all clean |
| `shellcheck scripts/*.sh` | clean |
| JSON parse (`tauri.conf.json`, capabilities, `elm.json`) | clean |
| `python3 -m py_compile scripts/make-icon.py` | clean |

### Live hardware round-trips (run serially, restore original state)

Passed: snapshot probe, profile switch, kernel charge limit, Aura colour,
Aura effect (Breathe), Pulse (mode 10), brightness, wallpaper swap,
appearance/theme re-apply, display refresh 144↔60, night light on/off.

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
- `state-changed` listener — **DEAD** backend never emits it; harmless.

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

## Residual risks

1. Theme switching can reset the Plasma layout; the UI applies global themes immediately.
2. The app depends on KDE Plasma Wayland for display/appearance features.
3. asusd/PowerDevil D-Bus APIs can change between versions.
4. The public repository history still contains earlier hardware-specific docs;
   the current files are sanitized.
