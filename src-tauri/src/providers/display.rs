use std::process::Command;

use serde::Deserialize;

use crate::error::AppError;
use crate::model::{DisplayMode, DisplayOutput, DisplayState};

#[derive(Debug, Deserialize)]
struct KscreenRoot {
    outputs: Vec<KscreenOutput>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct KscreenOutput {
    name: String,
    enabled: bool,
    connected: bool,
    current_mode_id: String,
    scale: f64,
    rotation: i32,
    modes: Vec<KscreenMode>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct KscreenMode {
    id: String,
    name: String,
    refresh_rate: f64,
    size: KscreenSize,
}

#[derive(Debug, Deserialize)]
struct KscreenSize {
    width: u32,
    height: u32,
}

pub fn read() -> Result<DisplayState, AppError> {
    let output = Command::new("kscreen-doctor").arg("-j").output()?;
    if !output.status.success() {
        return Err(AppError::new(format!(
            "kscreen-doctor failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )));
    }

    let root: KscreenRoot = serde_json::from_slice(&output.stdout)?;
    let outputs = root
        .outputs
        .into_iter()
        .map(|output| {
            let current_mode = output
                .modes
                .iter()
                .find(|mode| mode.id == output.current_mode_id)
                .map(|mode| mode.name.clone())
                .unwrap_or_else(|| {
                    if output.enabled {
                        "unknown".to_string()
                    } else {
                        "off".to_string()
                    }
                });

            DisplayOutput {
                name: output.name,
                enabled: output.enabled,
                connected: output.connected,
                current_mode,
                scale: output.scale,
                rotation: output.rotation,
                modes: output
                    .modes
                    .into_iter()
                    .map(|mode| DisplayMode {
                        id: mode.id,
                        name: mode.name,
                        width: mode.size.width,
                        height: mode.size.height,
                        refresh: mode.refresh_rate,
                    })
                    .collect(),
            }
        })
        .collect();

    Ok(DisplayState {
        outputs,
        brightness: read_brightness_percent(),
        error: None,
    })
}

pub fn set_mode(output: &str, mode_id: &str) -> Result<(), AppError> {
    validate_output(output)?;
    validate_mode_id(mode_id)?;
    run_kscreen(&format!("output.{output}.mode.{mode_id}"))
}

pub fn set_scale(output: &str, scale: f64) -> Result<(), AppError> {
    validate_output(output)?;
    if !(0.5..=4.0).contains(&scale) {
        return Err(AppError::new("display scale must be between 0.5 and 4.0"));
    }
    run_kscreen(&format!("output.{output}.scale.{scale}"))
}

pub fn set_brightness(percent: u32) -> Result<(), AppError> {
    let path = brightness_display_path()
        .ok_or_else(|| AppError::new("PowerDevil brightness is unavailable"))?;
    let max = busctl_get_at(&path, "MaxBrightness")
        .ok_or_else(|| AppError::new("PowerDevil brightness is unavailable"))?;
    if max == 0 {
        return Err(AppError::new("PowerDevil reported a zero brightness range"));
    }

    let value = (u64::from(percent.min(100)) * u64::from(max) / 100) as u32;
    let output = Command::new("busctl")
        .args([
            "--user",
            "call",
            "org.kde.ScreenBrightness",
            &path,
            "org.kde.ScreenBrightness.Display",
            "SetBrightness",
            "iu",
            "0",
            &value.to_string(),
        ])
        .output()?;

    if !output.status.success() {
        return Err(AppError::new(format!(
            "setting brightness failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )));
    }
    Ok(())
}

fn read_brightness_percent() -> Option<u32> {
    let path = brightness_display_path()?;
    let current = busctl_get_at(&path, "Brightness")?;
    let max = busctl_get_at(&path, "MaxBrightness")?;
    if max == 0 {
        None
    } else {
        Some((u64::from(current) * 100 / u64::from(max)) as u32)
    }
}

fn brightness_display_path() -> Option<String> {
    let output = Command::new("busctl")
        .args([
            "--user",
            "get-property",
            "org.kde.ScreenBrightness",
            "/org/kde/ScreenBrightness",
            "org.kde.ScreenBrightness",
            "DisplaysDBusNames",
        ])
        .output()
        .ok()?;

    if output.status.success() {
        let text = String::from_utf8_lossy(&output.stdout);
        if let Some(name) = text.split('"').nth(1) {
            if !name.is_empty() {
                return Some(format!("/org/kde/ScreenBrightness/{name}"));
            }
        }
    }

    (0..4).find_map(|index| {
        let path = format!("/org/kde/ScreenBrightness/display{index}");
        busctl_get_at(&path, "Brightness").map(|_| path)
    })
}

fn busctl_get_at(path: &str, property: &str) -> Option<u32> {
    let output = Command::new("busctl")
        .args([
            "--user",
            "get-property",
            "org.kde.ScreenBrightness",
            path,
            "org.kde.ScreenBrightness.Display",
            property,
        ])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    String::from_utf8_lossy(&output.stdout)
        .split_whitespace()
        .last()?
        .parse()
        .ok()
}

fn run_kscreen(argument: &str) -> Result<(), AppError> {
    let output = Command::new("kscreen-doctor").arg(argument).output()?;
    if !output.status.success() {
        return Err(AppError::new(format!(
            "kscreen-doctor failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )));
    }
    Ok(())
}

fn validate_output(output: &str) -> Result<(), AppError> {
    if output.is_empty()
        || !output
            .chars()
            .all(|ch| ch.is_ascii_alphanumeric() || matches!(ch, '-' | '_'))
    {
        return Err(AppError::new("invalid display output"));
    }
    Ok(())
}

fn validate_mode_id(mode_id: &str) -> Result<(), AppError> {
    if mode_id.is_empty()
        || !mode_id
            .chars()
            .all(|ch| ch.is_ascii_alphanumeric() || matches!(ch, '.' | '_' | '@' | '-'))
    {
        return Err(AppError::new("invalid display mode"));
    }
    Ok(())
}
