use crate::error::AppError;
use crate::model::{
    AuraRequest, Capabilities, DisplayModeRequest, DisplayScaleRequest, DisplayState, LiveState,
    NightLightRequest, Snapshot,
};
use crate::providers::{appearance, asus, display, live_wallpaper, system};

async fn blocking<T, F>(work: F) -> Result<T, AppError>
where
    F: FnOnce() -> Result<T, AppError> + Send + 'static,
    T: Send + 'static,
{
    tauri::async_runtime::spawn_blocking(work)
        .await
        .map_err(|error| AppError::new(error.to_string()))?
}

#[tauri::command]
pub async fn get_snapshot() -> Result<Snapshot, AppError> {
    let system_info = system::read_system_info();
    let mut warnings = Vec::new();

    let asus_state = match asus::read().await {
        Ok(state) => Some(state),
        Err(error) => {
            warnings.push(format!("asusd is unavailable: {error}"));
            None
        }
    };

    let display_state = match blocking(display::read).await {
        Ok(state) => state,
        Err(error) => {
            warnings.push(format!("display probe failed: {error}"));
            DisplayState {
                outputs: Vec::new(),
                brightness: None,
                screen_off_when_idle: true,
                error: Some(error.to_string()),
            }
        }
    };

    let appearance_state = blocking(|| Ok::<_, AppError>(appearance::read())).await?;
    if let Some(error) = &appearance_state.error {
        warnings.push(format!("appearance probe failed: {error}"));
    }

    let battery = system::read_battery();
    let health = system::read_health();
    let resources = system::read_resources();
    let power_profiles_daemon = system::ppd_active();
    if power_profiles_daemon {
        warnings.push(
            "power-profiles-daemon is active and may override ASUS profile changes".to_string(),
        );
    }

    let aura = asus_state
        .as_ref()
        .and_then(|state| state.aura.as_ref())
        .is_some();

    let capabilities = Capabilities {
        asusd: asus_state.is_some(),
        aura,
        kscreen: display_state.error.is_none(),
        power_profiles_daemon,
        warnings,
    };

    Ok(Snapshot {
        system: system_info,
        hardware: system::read_hardware().clone(),
        asus: asus_state,
        display: display_state,
        appearance: appearance_state,
        battery,
        health,
        resources,
        capabilities,
    })
}

#[tauri::command]
pub async fn get_live_state() -> Result<LiveState, AppError> {
    let asus_state = asus::read().await.ok();
    let display_state = match blocking(display::read).await {
        Ok(state) => state,
        Err(error) => DisplayState {
            outputs: Vec::new(),
            brightness: None,
            screen_off_when_idle: true,
            error: Some(error.to_string()),
        },
    };
    let battery = system::read_battery();
    let health = system::read_health();
    let resources = system::read_resources();

    Ok(LiveState {
        asus: asus_state,
        display: display_state,
        battery,
        health,
        resources,
    })
}

#[tauri::command]
pub async fn set_aura_live(request: AuraRequest) -> Result<(), AppError> {
    asus::set_aura(request).await
}

#[tauri::command]
pub async fn set_brightness_live(percent: u32) -> Result<(), AppError> {
    display::set_brightness_live(percent).await
}

#[tauri::command]
pub async fn set_night_light_live(request: NightLightRequest) -> Result<(), AppError> {
    blocking(move || appearance::set_night_light(request.enabled, request.temperature)).await
}

#[tauri::command]
pub async fn set_profile(profile: u32) -> Result<Snapshot, AppError> {
    asus::set_profile(profile).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_profile_live(profile: u32) -> Result<(), AppError> {
    asus::set_profile(profile).await
}

#[tauri::command]
pub async fn set_charge_limit(percent: u8) -> Result<Snapshot, AppError> {
    asus::set_charge_limit(percent).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_charge_limit_live(percent: u8) -> Result<(), AppError> {
    asus::set_charge_limit(percent).await
}

#[tauri::command]
pub async fn set_profile_on_ac(profile: u32) -> Result<(), AppError> {
    asus::set_profile_on_ac(profile).await
}

#[tauri::command]
pub async fn set_profile_on_battery(profile: u32) -> Result<(), AppError> {
    asus::set_profile_on_battery(profile).await
}

struct PresetConfig {
    profile: &'static str,
    charge_limit: Option<u8>,
    aura_brightness: u32,
    highest_refresh: bool,
}

fn preset_config(name: &str) -> Option<PresetConfig> {
    Some(match name {
        "gaming" => PresetConfig {
            profile: "Performance",
            charge_limit: None,
            aura_brightness: 2,
            highest_refresh: true,
        },
        "battery" => PresetConfig {
            profile: "Quiet",
            charge_limit: Some(80),
            aura_brightness: 0,
            highest_refresh: false,
        },
        "silent" => PresetConfig {
            profile: "Quiet",
            charge_limit: None,
            aura_brightness: 0,
            highest_refresh: false,
        },
        _ => return None,
    })
}

#[tauri::command]
pub async fn apply_preset(name: String) -> Result<Snapshot, AppError> {
    let preset =
        preset_config(&name).ok_or_else(|| AppError::new(format!("unknown preset '{name}'")))?;
    let before = get_snapshot().await?;
    let asus_state = before
        .asus
        .as_ref()
        .ok_or_else(|| AppError::new("asusd is not available"))?;

    let mut warnings = Vec::new();

    if let Some(choice) = asus_state
        .profiles
        .choices
        .iter()
        .find(|choice| choice.label == preset.profile)
    {
        if asus_state.profiles.current != choice.value {
            if let Err(error) = asus::set_profile(choice.value).await {
                warnings.push(format!("profile: {error}"));
            }
        }
    } else {
        warnings.push(format!("profile '{}' is not offered", preset.profile));
    }

    if let Some(limit) = preset.charge_limit {
        if asus_state.charge_threshold != Some(limit) {
            if let Err(error) = asus::set_charge_limit(limit).await {
                warnings.push(format!("charge limit: {error}"));
            }
        }
    }

    if let Some(aura) = &asus_state.aura {
        if aura.brightness != preset.aura_brightness {
            let request = AuraRequest {
                mode: aura.mode,
                colour1: aura.colour1,
                colour2: aura.colour2,
                speed: aura.speed.clone(),
                direction: aura.direction.clone(),
                brightness: preset.aura_brightness,
            };
            if let Err(error) = asus::set_aura(request).await {
                warnings.push(format!("keyboard RGB: {error}"));
            }
        }
    }

    if let Some(output) = internal_output(&before.display.outputs) {
        if let Some(current) = output
            .modes
            .iter()
            .find(|mode| mode.name == output.current_mode)
        {
            let candidates: Vec<&crate::model::DisplayMode> = output
                .modes
                .iter()
                .filter(|mode| mode.width == current.width && mode.height == current.height)
                .collect();
            let target = if preset.highest_refresh {
                candidates.into_iter().max_by(|left, right| {
                    left.refresh
                        .partial_cmp(&right.refresh)
                        .unwrap_or(std::cmp::Ordering::Equal)
                })
            } else {
                candidates.into_iter().min_by(|left, right| {
                    (left.refresh - 60.0)
                        .abs()
                        .partial_cmp(&(right.refresh - 60.0).abs())
                        .unwrap_or(std::cmp::Ordering::Equal)
                })
            };

            if let Some(target) = target {
                if target.name != output.current_mode {
                    let output_name = output.name.clone();
                    let mode_id = target.id.clone();
                    if let Err(error) =
                        blocking(move || display::set_mode(&output_name, &mode_id)).await
                    {
                        warnings.push(format!("display refresh: {error}"));
                    }
                }
            } else {
                warnings.push("no alternate display mode for preset".to_string());
            }
        }
    } else {
        warnings.push("no display output for preset".to_string());
    }

    let mut after = get_snapshot().await?;
    if !warnings.is_empty() {
        after.capabilities.warnings.extend(warnings);
    }
    Ok(after)
}

fn internal_output(
    outputs: &[crate::model::DisplayOutput],
) -> Option<&crate::model::DisplayOutput> {
    outputs
        .iter()
        .find(|output| {
            output.connected && (output.name.starts_with("eDP") || output.name.starts_with("LVDS"))
        })
        .or_else(|| {
            outputs
                .iter()
                .find(|output| output.connected && output.enabled)
        })
        .or_else(|| outputs.first())
}

#[tauri::command]
pub async fn set_wallpaper(path: String) -> Result<Snapshot, AppError> {
    blocking(move || appearance::set_wallpaper(&path)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn pick_wallpaper() -> Result<Option<String>, AppError> {
    blocking(appearance::pick_wallpaper).await
}

#[tauri::command]
pub async fn set_live_wallpaper(path: String) -> Result<Snapshot, AppError> {
    blocking(move || live_wallpaper::apply(&path)).await?;
    get_snapshot().await
}

/// Start the ASUS service when it isn't running, then give the fresh state back.
#[tauri::command]
pub async fn start_asusd() -> Result<Snapshot, AppError> {
    blocking(asus::start_service).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn stop_live_wallpaper() -> Result<Snapshot, AppError> {
    blocking(live_wallpaper::stop).await?;
    get_snapshot().await
}

/// Ask for a video and add it to the library. The answer is its new path, or
/// nothing if the dialog was cancelled.
#[tauri::command]
pub async fn pick_live_wallpaper() -> Result<Option<String>, AppError> {
    blocking(|| match live_wallpaper::pick()? {
        Some(path) => live_wallpaper::add(&path).map(Some),
        None => Ok(None),
    })
    .await
}

#[tauri::command]
pub async fn set_lock_wallpaper(path: String) -> Result<Snapshot, AppError> {
    blocking(move || appearance::set_lock_wallpaper(&path)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_lookandfeel(id: String) -> Result<Snapshot, AppError> {
    blocking(move || appearance::set_lookandfeel(&id)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_color_scheme(name: String) -> Result<Snapshot, AppError> {
    blocking(move || appearance::set_color_scheme(&name)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_desktop_theme(name: String) -> Result<Snapshot, AppError> {
    blocking(move || appearance::set_desktop_theme(&name)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_icon_theme(name: String) -> Result<Snapshot, AppError> {
    blocking(move || appearance::set_icon_theme(&name)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_cursor_theme(name: String) -> Result<Snapshot, AppError> {
    blocking(move || appearance::set_cursor_theme(&name)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_night_light(request: NightLightRequest) -> Result<Snapshot, AppError> {
    blocking(move || appearance::set_night_light(request.enabled, request.temperature)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_screen_off_when_idle(enabled: bool) -> Result<Snapshot, AppError> {
    blocking(move || display::set_screen_off_when_idle(enabled)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_display_mode(request: DisplayModeRequest) -> Result<Snapshot, AppError> {
    blocking(move || display::set_mode(&request.output, &request.mode_id)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_display_scale(request: DisplayScaleRequest) -> Result<Snapshot, AppError> {
    blocking(move || display::set_scale(&request.output, request.scale)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_brightness(percent: u32) -> Result<Snapshot, AppError> {
    blocking(move || display::set_brightness(percent)).await?;
    get_snapshot().await
}

#[tauri::command]
pub async fn set_aura(request: AuraRequest) -> Result<Snapshot, AppError> {
    asus::set_aura(request).await?;
    get_snapshot().await
}

#[cfg(test)]
mod tests {
    use crate::model::{
        DisplayMode, DisplayOutput, DisplayState, LiveState, MemoryState, ResourcesState,
        StorageVolume, SystemHealth,
    };

    fn fake_output(name: &str, connected: bool) -> DisplayOutput {
        DisplayOutput {
            name: name.to_string(),
            enabled: connected,
            connected,
            current_mode: "1920x1080@144".to_string(),
            scale: 1.0,
            rotation: 0,
            modes: vec![DisplayMode {
                id: "mode".to_string(),
                name: "1920x1080@144".to_string(),
                width: 1920,
                height: 1080,
                refresh: 144.0,
            }],
        }
    }

    #[test]
    fn internal_output_prefers_the_laptop_panel() {
        let outputs = vec![
            fake_output("DP-1", true),
            fake_output("eDP-1", true),
            fake_output("HDMI-A-1", false),
        ];
        assert_eq!(
            super::internal_output(&outputs).map(|output| output.name.as_str()),
            Some("eDP-1")
        );

        let external_only = vec![fake_output("DP-1", true)];
        assert_eq!(
            super::internal_output(&external_only).map(|output| output.name.as_str()),
            Some("DP-1")
        );
    }

    #[test]
    fn preset_config_is_explicit_about_side_effects() {
        let gaming = super::preset_config("gaming").expect("gaming");
        assert_eq!(gaming.profile, "Performance");
        assert_eq!(gaming.charge_limit, None);
        assert_eq!(gaming.aura_brightness, 2);
        assert!(gaming.highest_refresh);

        let battery = super::preset_config("battery").expect("battery");
        assert_eq!(battery.profile, "Quiet");
        assert_eq!(battery.charge_limit, Some(80));
        assert_eq!(battery.aura_brightness, 0);
        assert!(!battery.highest_refresh);

        let silent = super::preset_config("silent").expect("silent");
        assert_eq!(silent.charge_limit, None);
        assert!(super::preset_config("turbo").is_none());
    }

    #[test]
    fn live_state_json_uses_the_names_the_ui_decodes() {
        let live = LiveState {
            asus: None,
            display: DisplayState {
                outputs: Vec::new(),
                brightness: None,
                screen_off_when_idle: true,
                error: None,
            },
            battery: None,
            health: SystemHealth {
                cpu_temp: Some(47.0),
                gpu_temp: None,
                fan_rpm: Some(2800),
                power_watts: Some(16.5),
            },
            resources: ResourcesState {
                top_memory: Vec::new(),
                graphics_bytes: 0,
                other_bytes: 0,
                memory: Some(MemoryState {
                    total_bytes: 17_179_869_184,
                    used_bytes: 8_589_934_592,
                    available_bytes: 8_589_934_592,
                    swap_total_bytes: 2_147_483_648,
                    swap_used_bytes: 0,
                }),
                storage: vec![StorageVolume {
                    name: "System".to_string(),
                    mount: "/".to_string(),
                    total_bytes: 536_870_912_000,
                    used_bytes: 214_748_364_800,
                    free_bytes: 322_122_547_200,
                }],
            },
        };
        let value = serde_json::to_value(live).expect("live state serializes");
        assert!(value.get("asus").is_some());
        assert!(value.get("display").is_some());
        assert!(value.get("battery").is_some());
        assert!(value.get("health").is_some());
        assert_eq!(value["health"]["cpu_temp"], 47.0);
        assert!(value["health"]["gpu_temp"].is_null());
        assert_eq!(value["health"]["fan_rpm"], 2800);
        assert_eq!(
            value["resources"]["memory"]["total_bytes"],
            17_179_869_184u64
        );
        assert_eq!(value["resources"]["storage"][0]["mount"], "/");
        assert_eq!(
            value["resources"]["storage"][0]["free_bytes"],
            322_122_547_200u64
        );
    }

    #[test]
    #[ignore = "requires an ASUS laptop with asusd and KDE Wayland"]
    fn reads_live_snapshot() {
        let snapshot = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot should be readable on the target machine");
        let json = serde_json::to_string_pretty(&snapshot).expect("snapshot should serialize");
        println!("{json}");
        assert!(!snapshot.system.product.is_empty());
    }

    #[test]
    #[ignore = "temporarily changes wallpaper and re-applies current themes; run explicitly"]
    fn appearance_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot()).expect("snapshot");
        let appearance = before.appearance.clone();

        tauri::async_runtime::block_on(super::set_lookandfeel(
            appearance.current_lookandfeel.clone(),
        ))
        .expect("look and feel");
        tauri::async_runtime::block_on(super::set_color_scheme(
            appearance.current_color_scheme.clone(),
        ))
        .expect("color scheme");
        tauri::async_runtime::block_on(super::set_desktop_theme(
            appearance.current_desktop_theme.clone(),
        ))
        .expect("desktop theme");
        tauri::async_runtime::block_on(super::set_cursor_theme(
            appearance.current_cursor_theme.clone(),
        ))
        .expect("cursor theme");
        tauri::async_runtime::block_on(super::set_icon_theme(
            appearance.current_icon_theme.clone(),
        ))
        .expect("icon theme");

        if let Some(output) = before.display.outputs.first() {
            if let Some(mode) = output
                .modes
                .iter()
                .find(|mode| mode.name == output.current_mode)
            {
                tauri::async_runtime::block_on(super::set_display_mode(
                    crate::model::DisplayModeRequest {
                        output: output.name.clone(),
                        mode_id: mode.id.clone(),
                    },
                ))
                .expect("display mode no-op");
            }

            tauri::async_runtime::block_on(super::set_display_scale(
                crate::model::DisplayScaleRequest {
                    output: output.name.clone(),
                    scale: output.scale,
                },
            ))
            .expect("display scale no-op");
        }

        if let Some(original) = appearance.current_wallpaper.clone() {
            if let Some(candidate) = appearance.wallpapers.iter().find(|wallpaper| {
                wallpaper.path != original && wallpaper.path.starts_with("/usr/share/wallpapers")
            }) {
                tauri::async_runtime::block_on(super::set_wallpaper(candidate.path.clone()))
                    .expect("set wallpaper");
                let after =
                    tauri::async_runtime::block_on(super::get_snapshot()).expect("snapshot after");
                assert_eq!(
                    after.appearance.current_wallpaper.as_deref(),
                    Some(candidate.path.as_str())
                );
                tauri::async_runtime::block_on(super::set_wallpaper(original))
                    .expect("restore wallpaper");
            }
        }

        if let Some(brightness) = before.display.brightness {
            tauri::async_runtime::block_on(super::set_brightness(brightness))
                .expect("brightness no-op");
        }
    }

    #[test]
    #[ignore = "requires the target hardware"]
    fn live_state_reads() {
        let state = tauri::async_runtime::block_on(super::get_live_state()).expect("live state");
        assert!(!state.display.outputs.is_empty());
        assert!(state.health.cpu_temp.is_some() || state.health.gpu_temp.is_some());
        assert!(state.resources.memory.is_some());
        assert!(!state.resources.storage.is_empty());
    }

    #[test]
    #[ignore = "applies and restores a full preset; run explicitly on the target machine"]
    fn preset_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot()).expect("snapshot");
        let asus_before = before.asus.clone().expect("asusd");
        let aura_before = asus_before.aura.clone().expect("aura");
        let output = super::internal_output(&before.display.outputs)
            .cloned()
            .expect("display");
        let mode_before = output
            .modes
            .iter()
            .find(|mode| mode.name == output.current_mode)
            .expect("current display mode")
            .clone();

        let result = tauri::async_runtime::block_on(super::apply_preset("battery".to_string()))
            .and_then(|snapshot| {
                let asus = snapshot.asus.as_ref().expect("asusd");
                let profile_ok = asus.profiles.current_label == "Quiet";
                let charge_ok = asus.charge_threshold == Some(80);
                let brightness_ok = asus.aura.as_ref().map(|aura| aura.brightness) == Some(0);
                let refresh_ok = super::internal_output(&snapshot.display.outputs)
                    .map(|output| output.current_mode.contains("@60"))
                    .unwrap_or(false);
                if profile_ok && charge_ok && brightness_ok && refresh_ok {
                    Ok(())
                } else {
                    Err(crate::error::AppError::new(format!(
                        "preset mismatch: profile={profile_ok} charge={charge_ok} brightness={brightness_ok} refresh={refresh_ok}"
                    )))
                }
            });

        let _ = tauri::async_runtime::block_on(super::set_profile(asus_before.profiles.current));
        let _ = tauri::async_runtime::block_on(super::set_charge_limit(
            asus_before.charge_threshold.unwrap_or(100),
        ));
        let _ = tauri::async_runtime::block_on(super::set_aura(super::AuraRequest {
            mode: aura_before.mode,
            colour1: aura_before.colour1,
            colour2: aura_before.colour2,
            speed: aura_before.speed,
            direction: aura_before.direction,
            brightness: aura_before.brightness,
        }));
        let _ = tauri::async_runtime::block_on(super::set_display_mode(
            crate::model::DisplayModeRequest {
                output: output.name,
                mode_id: mode_before.id,
            },
        ));

        result.expect("battery preset round trip");
    }

    #[test]
    #[ignore = "changes AC/battery profile preferences; run explicitly on the target machine"]
    fn profile_preferences_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .asus
            .expect("asusd")
            .profiles;
        let target_ac = if before.on_ac == 0 { 1 } else { 0 };
        let target_battery = if before.on_battery == 0 { 1 } else { 0 };

        let result = tauri::async_runtime::block_on(super::set_profile_on_ac(target_ac))
            .and_then(|_| {
                tauri::async_runtime::block_on(super::set_profile_on_battery(target_battery))
            })
            .and_then(|_| {
                let after = tauri::async_runtime::block_on(super::get_snapshot())
                    .expect("snapshot after")
                    .asus
                    .expect("asusd")
                    .profiles;
                if after.on_ac == target_ac && after.on_battery == target_battery {
                    Ok(())
                } else {
                    Err(crate::error::AppError::new(format!(
                        "expected {target_ac}/{target_battery}, got {}/{}",
                        after.on_ac, after.on_battery
                    )))
                }
            });

        let _ = tauri::async_runtime::block_on(super::set_profile_on_ac(before.on_ac));
        let _ = tauri::async_runtime::block_on(super::set_profile_on_battery(before.on_battery));
        result.expect("profile preference round trip");
    }

    #[test]
    #[ignore = "changes the ASUS performance profile; run explicitly on the target machine"]
    fn profile_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .asus
            .expect("asusd")
            .profiles
            .current;
        let target = if before == 0 { 1 } else { 0 };

        let result =
            tauri::async_runtime::block_on(super::set_profile(target)).and_then(|snapshot| {
                let after = snapshot.asus.expect("asusd").profiles.current;
                if after == target {
                    Ok(())
                } else {
                    Err(crate::error::AppError::new(format!(
                        "expected profile {target}, got {after}"
                    )))
                }
            });

        tauri::async_runtime::block_on(super::set_profile(before)).expect("restore profile");
        result.expect("profile round trip");
    }

    #[test]
    #[ignore = "changes the kernel charge threshold; run explicitly on the target machine"]
    fn charge_limit_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .asus
            .expect("asusd")
            .charge_threshold
            .unwrap_or(100);
        let target = if before == 80 { 100 } else { 80 };

        let result =
            tauri::async_runtime::block_on(super::set_charge_limit(target)).and_then(|snapshot| {
                let after = snapshot.asus.expect("asusd").charge_threshold.unwrap_or(0);
                if after == target {
                    Ok(())
                } else {
                    Err(crate::error::AppError::new(format!(
                        "expected charge limit {target}, got {after}"
                    )))
                }
            });

        tauri::async_runtime::block_on(super::set_charge_limit(before))
            .expect("restore charge limit");
        result.expect("charge limit round trip");
    }

    #[test]
    #[ignore = "switches the display refresh rate briefly; run explicitly on the target machine"]
    fn display_refresh_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot()).expect("snapshot");
        let output = super::internal_output(&before.display.outputs)
            .cloned()
            .expect("display output");
        let current = output
            .modes
            .iter()
            .find(|mode| mode.name == output.current_mode)
            .expect("current mode");
        let target = output
            .modes
            .iter()
            .find(|mode| {
                mode.width == current.width
                    && mode.height == current.height
                    && (mode.refresh - current.refresh).abs() > 5.0
            })
            .expect("alternate refresh rate");

        let result = tauri::async_runtime::block_on(super::set_display_mode(
            crate::model::DisplayModeRequest {
                output: output.name.clone(),
                mode_id: target.id.clone(),
            },
        ))
        .and_then(|snapshot| {
            let after = super::internal_output(&snapshot.display.outputs)
                .expect("display output after")
                .current_mode
                .clone();
            if after == target.name {
                Ok(())
            } else {
                Err(crate::error::AppError::new(format!(
                    "expected refresh mode {}, got {after}",
                    target.name
                )))
            }
        });

        tauri::async_runtime::block_on(super::set_display_mode(crate::model::DisplayModeRequest {
            output: output.name.clone(),
            mode_id: current.id.clone(),
        }))
        .expect("restore display refresh");
        result.expect("display refresh round trip");
    }

    #[test]
    #[ignore = "changes night-light state briefly; run explicitly on the target machine"]
    fn night_light_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .appearance
            .night_light;
        let target_enabled = !before.enabled;
        let target_temperature = if before.temperature == 5000 {
            4500
        } else {
            5000
        };

        let result = tauri::async_runtime::block_on(super::set_night_light(
            crate::model::NightLightRequest {
                enabled: target_enabled,
                temperature: target_temperature,
            },
        ))
        .and_then(|snapshot| {
            let after = snapshot.appearance.night_light;
            if after.enabled == target_enabled && after.temperature == target_temperature {
                Ok(())
            } else {
                Err(crate::error::AppError::new(format!(
                    "expected night light {target_enabled}/{target_temperature}, got {}/{}",
                    after.enabled, after.temperature
                )))
            }
        });

        tauri::async_runtime::block_on(super::set_night_light(crate::model::NightLightRequest {
            enabled: before.enabled,
            temperature: before.temperature,
        }))
        .expect("restore night light");
        result.expect("night light round trip");
    }

    #[test]
    #[ignore = "changes the desktop wallpaper briefly; run explicitly on the target machine"]
    fn live_wallpaper_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .appearance;
        assert!(
            before.current_live_wallpaper.is_none(),
            "start from a still wallpaper"
        );
        let Some(video) = before.live_wallpapers.first() else {
            return;
        };
        let path = video.path.clone();

        let result = tauri::async_runtime::block_on(super::set_live_wallpaper(path.clone()))
            .and_then(|snapshot| {
                if snapshot.appearance.current_live_wallpaper.as_deref() == Some(path.as_str()) {
                    Ok(())
                } else {
                    Err(crate::error::AppError::new(
                        "live wallpaper did not turn on",
                    ))
                }
            });

        let stopped = tauri::async_runtime::block_on(super::stop_live_wallpaper())
            .expect("stop live wallpaper");
        result.expect("live wallpaper round trip");
        assert!(stopped.appearance.current_live_wallpaper.is_none());
        assert_eq!(
            stopped.appearance.current_wallpaper,
            before.current_wallpaper
        );
    }

    #[test]
    #[ignore = "changes KDE idle settings briefly; run explicitly on the target machine"]
    fn screen_idle_round_trip() {
        let before = crate::providers::display::read_screen_off_when_idle();

        let result = tauri::async_runtime::block_on(super::set_screen_off_when_idle(!before))
            .and_then(|snapshot| {
                if snapshot.display.screen_off_when_idle == !before {
                    Ok(())
                } else {
                    Err(crate::error::AppError::new(format!(
                        "expected screen off when idle {}, got {}",
                        !before, snapshot.display.screen_off_when_idle
                    )))
                }
            });

        tauri::async_runtime::block_on(super::set_screen_off_when_idle(before))
            .expect("restore screen idle setting");
        result.expect("screen idle round trip");
    }

    #[test]
    #[ignore = "changes keyboard RGB; run explicitly on the target machine"]
    fn aura_pulse_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .asus
            .expect("asusd")
            .aura
            .expect("aura");
        let request = super::AuraRequest {
            mode: 10,
            colour1: before.colour1,
            colour2: before.colour2,
            speed: before.speed.clone(),
            direction: before.direction.clone(),
            brightness: before.brightness,
        };

        let result = tauri::async_runtime::block_on(super::set_aura_live(request)).and_then(|_| {
            let after = tauri::async_runtime::block_on(super::get_snapshot())
                .expect("snapshot after")
                .asus
                .expect("asusd")
                .aura
                .expect("aura");
            if after.mode == 10 {
                Ok(())
            } else {
                Err(crate::error::AppError::new(format!(
                    "expected Pulse (10), got {}",
                    after.mode
                )))
            }
        });

        let restore = super::AuraRequest {
            mode: before.mode,
            colour1: before.colour1,
            colour2: before.colour2,
            speed: before.speed,
            direction: before.direction,
            brightness: before.brightness,
        };
        tauri::async_runtime::block_on(super::set_aura(restore)).expect("restore original effect");
        result.expect("pulse round trip");
    }

    #[test]
    #[ignore = "changes keyboard RGB; run explicitly on the target machine"]
    fn aura_effect_live_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .asus
            .expect("asusd")
            .aura
            .expect("aura");
        let target = if before.mode == 1 { 0 } else { 1 };

        let request = super::AuraRequest {
            mode: target,
            colour1: before.colour1,
            colour2: before.colour2,
            speed: before.speed.clone(),
            direction: before.direction.clone(),
            brightness: before.brightness,
        };

        let result = tauri::async_runtime::block_on(super::set_aura_live(request)).and_then(|_| {
            let after = tauri::async_runtime::block_on(super::get_snapshot())
                .expect("snapshot after")
                .asus
                .expect("asusd")
                .aura
                .expect("aura");
            if after.mode == target {
                Ok(())
            } else {
                Err(crate::error::AppError::new(format!(
                    "expected mode {target}, got {}",
                    after.mode
                )))
            }
        });

        let restore = super::AuraRequest {
            mode: before.mode,
            colour1: before.colour1,
            colour2: before.colour2,
            speed: before.speed,
            direction: before.direction,
            brightness: before.brightness,
        };
        tauri::async_runtime::block_on(super::set_aura(restore)).expect("restore original effect");

        result.expect("effect live round trip");
    }

    #[test]
    #[ignore = "changes keyboard RGB; run explicitly on the target machine"]
    fn aura_colour_live_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .asus
            .expect("asusd")
            .aura
            .expect("aura");

        let request = super::AuraRequest {
            mode: before.mode,
            colour1: [0, 128, 255],
            colour2: before.colour2,
            speed: before.speed.clone(),
            direction: before.direction.clone(),
            brightness: before.brightness,
        };

        let result = tauri::async_runtime::block_on(super::set_aura_live(request)).and_then(|_| {
            let after = tauri::async_runtime::block_on(super::get_snapshot())
                .expect("snapshot after")
                .asus
                .expect("asusd")
                .aura
                .expect("aura");
            if after.colour1 == [0, 128, 255] {
                Ok(())
            } else {
                Err(crate::error::AppError::new(format!(
                    "expected [0, 128, 255], got {:?}",
                    after.colour1
                )))
            }
        });

        let restore = super::AuraRequest {
            mode: before.mode,
            colour1: before.colour1,
            colour2: before.colour2,
            speed: before.speed,
            direction: before.direction,
            brightness: before.brightness,
        };
        tauri::async_runtime::block_on(super::set_aura(restore)).expect("restore original RGB");

        result.expect("live aura colour");
    }

    #[test]
    #[ignore = "touches screen brightness; run explicitly on the target machine"]
    fn brightness_live_round_trip() {
        let snapshot = tauri::async_runtime::block_on(super::get_snapshot()).expect("snapshot");
        let current = snapshot.display.brightness.unwrap_or(50);
        let read = || {
            std::thread::sleep(std::time::Duration::from_millis(1500));
            crate::providers::display::read()
                .expect("display")
                .brightness
                .expect("brightness")
        };
        let set = |percent| {
            tauri::async_runtime::block_on(crate::providers::display::set_brightness_live(percent))
                .expect("set brightness")
        };

        // Down and back up: swapped D-Bus arguments used to send 0 every time.
        let target = if current >= 60 {
            current - 15
        } else {
            current + 15
        };
        set(target);
        let moved = read();
        set(current);
        let restored = read();
        assert!(
            moved.abs_diff(target) <= 1,
            "asked for {target}%, got {moved}%"
        );
        assert!(
            restored.abs_diff(current) <= 1,
            "asked for {current}%, got {restored}%"
        );
    }

    #[test]
    #[ignore = "changes keyboard RGB; run explicitly on the target machine"]
    fn aura_round_trip() {
        let before = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot")
            .asus
            .expect("asusd")
            .aura
            .expect("aura");

        let test_request = super::AuraRequest {
            mode: 0,
            colour1: [0, 128, 255],
            colour2: [before.colour2[0], before.colour2[1], before.colour2[2]],
            speed: before.speed.clone(),
            direction: before.direction.clone(),
            brightness: before.brightness,
        };

        let result = tauri::async_runtime::block_on(super::set_aura(test_request.clone()))
            .and_then(|snapshot| {
                let aura = snapshot.asus.expect("asusd").aura.expect("aura");
                if aura.colour1 == [0, 128, 255] {
                    Ok(())
                } else {
                    Err(crate::error::AppError::new(format!(
                        "expected [0, 128, 255], got {:?}",
                        aura.colour1
                    )))
                }
            });

        let restore = super::AuraRequest {
            mode: before.mode,
            colour1: before.colour1,
            colour2: before.colour2,
            speed: before.speed,
            direction: before.direction,
            brightness: before.brightness,
        };
        tauri::async_runtime::block_on(super::set_aura(restore)).expect("restore original RGB");

        result.expect("aura round trip");
    }
}
