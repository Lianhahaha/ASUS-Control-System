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
        error: None,
    })
}
