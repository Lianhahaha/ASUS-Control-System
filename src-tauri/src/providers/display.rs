use std::process::Command;
use std::sync::OnceLock;

use serde::Deserialize;
use tokio::sync::{Mutex, RwLock};
use zbus::Connection;

use crate::error::AppError;
use crate::model::{DisplayMode, DisplayOutput, DisplayState};
use crate::providers::{appearance, dbus};

#[zbus::proxy(
    interface = "org.kde.ScreenBrightness",
    default_service = "org.kde.ScreenBrightness",
    default_path = "/org/kde/ScreenBrightness"
)]
trait ScreenBrightness {
    #[zbus(property)]
    #[zbus(name = "DisplaysDBusNames")]
    fn displays_dbus_names(&self) -> zbus::Result<Vec<String>>;
}

#[zbus::proxy(
    interface = "org.kde.ScreenBrightness.Display",
    default_service = "org.kde.ScreenBrightness"
)]
trait BrightnessDisplay {
    #[zbus(name = "SetBrightness")]
    fn set_brightness(&self, brightness: i32, flags: u32) -> zbus::Result<()>;

    #[zbus(property)]
    #[zbus(name = "MaxBrightness")]
    fn max_brightness(&self) -> zbus::Result<i32>;
}

/// PowerDevil flag: don't pop up the on-screen brightness indicator.
const SUPPRESS_INDICATOR: u32 = 1;

static BRIGHTNESS_INFO: OnceLock<RwLock<Option<(String, u32)>>> = OnceLock::new();
static BRIGHTNESS_LOCK: OnceLock<Mutex<()>> = OnceLock::new();

fn brightness_info_cache() -> &'static RwLock<Option<(String, u32)>> {
    BRIGHTNESS_INFO.get_or_init(|| RwLock::new(None))
}

fn brightness_lock() -> &'static Mutex<()> {
    BRIGHTNESS_LOCK.get_or_init(|| Mutex::new(()))
}

async fn brightness_info(connection: &Connection) -> Result<(String, u32), AppError> {
    if let Some(info) = brightness_info_cache().read().await.clone() {
        return Ok(info);
    }

    let root = ScreenBrightnessProxy::new(connection).await?;
    let names = root.displays_dbus_names().await.unwrap_or_default();
    let name = names
        .first()
        .cloned()
        .unwrap_or_else(|| "display0".to_string());
    let path = format!("/org/kde/ScreenBrightness/{name}");
    let display = BrightnessDisplayProxy::builder(connection)
        .path(path.clone())
        .map_err(|error| AppError::new(error.to_string()))?
        .build()
        .await?;
    let max = display.max_brightness().await.unwrap_or(10000).max(1) as u32;

    let info = (path, max);
    *brightness_info_cache().write().await = Some(info.clone());
    Ok(info)
}

/// Fast session-bus path for dragging the brightness slider. The connection
/// and display metadata are cached so each input event is a single D-Bus call.
pub async fn set_brightness_live(percent: u32) -> Result<(), AppError> {
    let _guard = brightness_lock().lock().await;
    let connection = dbus::session().await?;
    let (path, max) = brightness_info(connection).await?;

    let display = BrightnessDisplayProxy::builder(connection)
        .path(path)
        .map_err(|error| AppError::new(error.to_string()))?
        .build()
        .await?;

    let value = brightness_value(percent, max);
    if let Err(error) = display.set_brightness(value, SUPPRESS_INDICATOR).await {
        *brightness_info_cache().write().await = None;
        return Err(AppError::from(error));
    }
    Ok(())
}

fn brightness_value(percent: u32, max: u32) -> i32 {
    (u64::from(percent.min(100)) * u64::from(max) / 100) as i32
}

#[derive(Debug, Deserialize)]
struct KscreenRoot {
    outputs: Vec<KscreenOutput>,
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct KscreenOutput {
    name: String,
    enabled: bool,
    connected: bool,
    current_mode_id: String,
    scale: f64,
    rotation: i32,
    modes: Vec<KscreenMode>,
}

#[derive(Debug, Default, Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct KscreenMode {
    id: String,
    name: String,
    refresh_rate: f64,
    size: KscreenSize,
}

#[derive(Debug, Default, Deserialize)]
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
        .filter(|output| !output.name.is_empty())
        .map(|output| {
            let current_mode = if !output.enabled {
                "off".to_string()
            } else {
                output
                    .modes
                    .iter()
                    .find(|mode| mode.id == output.current_mode_id)
                    .map(|mode| mode.name.clone())
                    .unwrap_or_else(|| "unknown".to_string())
            };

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
        screen_off_when_idle: read_screen_off_when_idle(),
        error: None,
    })
}

/// PowerDevil keeps a separate idle policy for each power state.
const POWER_STATES: [&str; 3] = ["AC", "Battery", "LowBattery"];

/// KDE turns the screen off when idle unless it has been told not to.
pub fn read_screen_off_when_idle() -> bool {
    POWER_STATES.iter().any(|state| {
        appearance::read_config(
            "powerdevilrc",
            &[state, "Display"],
            "TurnOffDisplayWhenIdle",
        )
        .map(|value| !value.eq_ignore_ascii_case("false"))
        .unwrap_or(true)
    })
}

/// Stops both the dimming and the screen switching off, in every power state,
/// then has PowerDevil reload so it applies straight away.
pub fn set_screen_off_when_idle(enabled: bool) -> Result<(), AppError> {
    let value = if enabled { "true" } else { "false" };
    for state in POWER_STATES {
        for key in ["DimDisplayWhenIdle", "TurnOffDisplayWhenIdle"] {
            appearance::write_config("powerdevilrc", &[state, "Display"], key, value)?;
        }
    }
    let output = Command::new("busctl")
        .args([
            "--user",
            "call",
            "org.kde.Solid.PowerManagement",
            "/org/kde/Solid/PowerManagement",
            "org.kde.Solid.PowerManagement",
            "reparseConfiguration",
        ])
        .output()?;
    if !output.status.success() {
        return Err(AppError::new(format!(
            "PowerDevil didn't reload its settings: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )));
    }
    Ok(())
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

    let value = brightness_value(percent, max);
    let output = Command::new("busctl")
        .args([
            "--user",
            "call",
            "org.kde.ScreenBrightness",
            &path,
            "org.kde.ScreenBrightness.Display",
            "SetBrightness",
            "iu",
            &value.to_string(),
            &SUPPRESS_INDICATOR.to_string(),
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
