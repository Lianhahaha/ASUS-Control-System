use std::sync::OnceLock;

use tokio::sync::Mutex;
use zbus::Connection;

use crate::error::AppError;
use crate::model::{
    ArmouryAttr, ArmouryOption, AsusState, AuraMode, AuraRequest, AuraState, ProfileChoice,
    ProfileState,
};

pub type LedModeData = (u32, u32, (u8, u8, u8), (u8, u8, u8), String, String);

#[zbus::proxy(
    interface = "xyz.ljones.Platform",
    default_service = "xyz.ljones.Asusd",
    default_path = "/xyz/ljones"
)]
trait Platform {
    #[zbus(property)]
    #[zbus(name = "Version")]
    fn version(&self) -> zbus::Result<String>;

    #[zbus(property)]
    #[zbus(name = "PlatformProfile")]
    fn platform_profile(&self) -> zbus::Result<u32>;

    #[zbus(property)]
    #[zbus(name = "PlatformProfile")]
    fn set_platform_profile(&self, value: u32) -> zbus::Result<()>;

    #[zbus(property)]
    #[zbus(name = "PlatformProfileChoices")]
    fn platform_profile_choices(&self) -> zbus::Result<Vec<u32>>;

    #[zbus(property)]
    #[zbus(name = "PlatformProfileOnAc")]
    fn platform_profile_on_ac(&self) -> zbus::Result<u32>;

    #[zbus(property)]
    #[zbus(name = "PlatformProfileOnAc")]
    fn set_platform_profile_on_ac(&self, value: u32) -> zbus::Result<()>;

    #[zbus(property)]
    #[zbus(name = "PlatformProfileOnBattery")]
    fn platform_profile_on_battery(&self) -> zbus::Result<u32>;

    #[zbus(property)]
    #[zbus(name = "PlatformProfileOnBattery")]
    fn set_platform_profile_on_battery(&self, value: u32) -> zbus::Result<()>;

    #[zbus(property)]
    #[zbus(name = "ChargeControlEndThreshold")]
    fn charge_control_end_threshold(&self) -> zbus::Result<u8>;

    #[zbus(property)]
    #[zbus(name = "ChargeControlEndThreshold")]
    fn set_charge_control_end_threshold(&self, value: u8) -> zbus::Result<()>;
}

#[zbus::proxy(
    interface = "xyz.ljones.Aura",
    default_service = "xyz.ljones.Asusd",
    default_path = "/xyz/ljones/aura/tuf"
)]
trait Aura {
    #[zbus(property)]
    #[zbus(name = "LedMode")]
    fn led_mode(&self) -> zbus::Result<u32>;

    #[zbus(property)]
    #[zbus(name = "LedMode")]
    fn set_led_mode(&self, value: u32) -> zbus::Result<()>;

    #[zbus(property)]
    #[zbus(name = "LedModeData")]
    fn led_mode_data(&self) -> zbus::Result<LedModeData>;

    #[zbus(property)]
    #[zbus(name = "LedModeData")]
    fn set_led_mode_data(&self, value: LedModeData) -> zbus::Result<()>;

    #[zbus(property)]
    #[zbus(name = "Brightness")]
    fn brightness(&self) -> zbus::Result<u32>;

    #[zbus(property)]
    #[zbus(name = "Brightness")]
    fn set_brightness(&self, value: u32) -> zbus::Result<()>;

    #[zbus(property)]
    #[zbus(name = "SupportedBasicModes")]
    fn supported_basic_modes(&self) -> zbus::Result<Vec<u32>>;

    #[zbus(property)]
    #[zbus(name = "SupportedBrightness")]
    fn supported_brightness(&self) -> zbus::Result<Vec<u32>>;
}

#[zbus::proxy(
    interface = "xyz.ljones.AsusArmoury",
    default_service = "xyz.ljones.Asusd"
)]
trait Armoury {
    #[zbus(property)]
    #[zbus(name = "Name")]
    fn name(&self) -> zbus::Result<String>;

    #[zbus(property)]
    #[zbus(name = "CurrentValue")]
    fn current_value(&self) -> zbus::Result<i32>;

    #[zbus(property)]
    #[zbus(name = "PossibleValues")]
    fn possible_values(&self) -> zbus::Result<Vec<i32>>;
}

static AURA_LOCK: OnceLock<Mutex<()>> = OnceLock::new();
static AURA_LIMITS: OnceLock<(Vec<u32>, u32)> = OnceLock::new();

fn aura_lock() -> &'static Mutex<()> {
    AURA_LOCK.get_or_init(|| Mutex::new(()))
}

async fn aura_limits(aura: &AuraProxy<'_>) -> (Vec<u32>, u32) {
    if let Some(limits) = AURA_LIMITS.get() {
        return limits.clone();
    }

    let modes = aura.supported_basic_modes().await.unwrap_or_default();
    let max_brightness = aura
        .supported_brightness()
        .await
        .ok()
        .and_then(|values| values.into_iter().max())
        .unwrap_or(3);
    let limits = (modes, max_brightness);
    if !limits.0.is_empty() {
        let _ = AURA_LIMITS.set(limits.clone());
    }
    limits
}

pub async fn read() -> Result<AsusState, AppError> {
    let connection = crate::providers::dbus::system().await?;
    let bus = zbus::fdo::DBusProxy::new(connection).await?;
    let owner = zbus::names::BusName::try_from("xyz.ljones.Asusd")
        .map_err(|error| AppError::new(error.to_string()))?;
    if !bus.name_has_owner(owner).await? {
        return Err(AppError::new("asusd is not running"));
    }

    let platform = PlatformProxy::new(connection).await?;
    let version = platform.version().await?;
    let current = platform.platform_profile().await?;
    let choices = platform.platform_profile_choices().await?;
    if choices.is_empty() {
        return Err(AppError::new("asusd exposed no platform profiles"));
    }
    let on_ac = platform.platform_profile_on_ac().await.unwrap_or(current);
    let on_battery = platform
        .platform_profile_on_battery()
        .await
        .unwrap_or(current);

    let profiles = ProfileState {
        current,
        current_label: profile_label(current).to_string(),
        choices: choices
            .into_iter()
            .map(|value| ProfileChoice {
                value,
                label: profile_label(value).to_string(),
            })
            .collect(),
        on_ac,
        on_ac_label: profile_label(on_ac).to_string(),
        on_battery,
        on_battery_label: profile_label(on_battery).to_string(),
    };

    let aura = read_aura(connection).await.ok();
    let charge = read_armoury(connection, "/xyz/ljones/asus_armoury/charge_mode")
        .await
        .ok();
    let charge_threshold = platform.charge_control_end_threshold().await.ok();
    let dgpu = read_armoury(connection, "/xyz/ljones/asus_armoury/dgpu_disable")
        .await
        .ok();

    Ok(AsusState {
        daemon_version: version,
        profiles,
        aura,
        charge,
        charge_threshold,
        dgpu,
    })
}

pub async fn set_profile(value: u32) -> Result<(), AppError> {
    let connection = crate::providers::dbus::system().await?;
    let platform = PlatformProxy::new(connection).await?;
    let choices = platform.platform_profile_choices().await?;
    if !choices.contains(&value) {
        return Err(AppError::new(format!(
            "ASUS profile {value} is not offered by asusd"
        )));
    }
    platform.set_platform_profile(value).await?;
    Ok(())
}

pub async fn set_profile_on_ac(value: u32) -> Result<(), AppError> {
    set_profile_preference(value, true).await
}

pub async fn set_profile_on_battery(value: u32) -> Result<(), AppError> {
    set_profile_preference(value, false).await
}

async fn set_profile_preference(value: u32, on_ac: bool) -> Result<(), AppError> {
    let connection = crate::providers::dbus::system().await?;
    let platform = PlatformProxy::new(connection).await?;
    let choices = platform.platform_profile_choices().await?;
    if !choices.contains(&value) {
        return Err(AppError::new(format!(
            "ASUS profile {value} is not offered by asusd"
        )));
    }
    if on_ac {
        platform.set_platform_profile_on_ac(value).await?;
    } else {
        platform.set_platform_profile_on_battery(value).await?;
    }
    Ok(())
}

pub async fn set_charge_limit(percent: u8) -> Result<(), AppError> {
    if !(20..=100).contains(&percent) {
        return Err(AppError::new(
            "charge limit must be between 20 and 100 percent",
        ));
    }
    let connection = crate::providers::dbus::system().await?;
    let platform = PlatformProxy::new(connection).await?;
    platform.set_charge_control_end_threshold(percent).await?;
    Ok(())
}

pub async fn set_aura(request: AuraRequest) -> Result<(), AppError> {
    if !matches!(request.speed.as_str(), "Low" | "Med" | "High") {
        return Err(AppError::new("invalid Aura speed"));
    }
    if !matches!(request.direction.as_str(), "Left" | "Right" | "Up" | "Down") {
        return Err(AppError::new("invalid Aura direction"));
    }

    let _guard = aura_lock().lock().await;
    let connection = crate::providers::dbus::system().await?;
    let aura = AuraProxy::new(connection).await?;
    let (modes, max_brightness) = aura_limits(&aura).await;

    if !modes.is_empty() && !modes.contains(&request.mode) {
        return Err(AppError::new(format!(
            "Aura mode {} is not supported by this keyboard",
            request.mode
        )));
    }
    if request.brightness > max_brightness {
        return Err(AppError::new(format!(
            "Aura brightness must be between 0 and {max_brightness}"
        )));
    }

    // Select the mode first. Writing effect data while the old mode is still
    // active makes asusd reject the change with "Aura effect is not supported".
    aura.set_led_mode(request.mode).await?;
    aura.set_led_mode_data(aura_data(&request)).await?;
    aura.set_brightness(request.brightness).await?;

    Ok(())
}

fn aura_data(request: &AuraRequest) -> LedModeData {
    (
        request.mode,
        0,
        (request.colour1[0], request.colour1[1], request.colour1[2]),
        (request.colour2[0], request.colour2[1], request.colour2[2]),
        request.speed.clone(),
        request.direction.clone(),
    )
}

async fn read_aura(connection: &Connection) -> Result<AuraState, AppError> {
    let proxy = AuraProxy::new(connection).await?;

    let mode = proxy.led_mode().await?;
    let data = proxy.led_mode_data().await?;
    let (data_mode, _zone, colour1, colour2, speed, direction) = data;
    let mode = if mode == 0 && data_mode != 0 {
        data_mode
    } else {
        mode
    };

    let brightness = proxy.brightness().await?;
    let mut modes: Vec<AuraMode> = proxy
        .supported_basic_modes()
        .await?
        .into_iter()
        .map(|id| AuraMode {
            id,
            label: aura_mode_label(id).to_string(),
        })
        .collect();
    if modes.is_empty() {
        return Err(AppError::new("Aura exposed no supported modes"));
    }
    modes.sort_by_key(|mode| mode.id);

    Ok(AuraState {
        mode,
        mode_label: aura_mode_label(mode).to_string(),
        colour1: [colour1.0, colour1.1, colour1.2],
        colour2: [colour2.0, colour2.1, colour2.2],
        speed,
        direction,
        brightness,
        modes,
    })
}

async fn read_armoury(connection: &Connection, path: &str) -> Result<ArmouryAttr, AppError> {
    let proxy = ArmouryProxy::builder(connection)
        .path(path.to_string())
        .map_err(|error| AppError::new(error.to_string()))?
        .build()
        .await?;

    let name = proxy.name().await?;
    let current = proxy.current_value().await?;
    let possible = proxy
        .possible_values()
        .await?
        .into_iter()
        .map(|value| ArmouryOption {
            value,
            label: armoury_label(&name, value),
        })
        .collect();

    Ok(ArmouryAttr {
        current_label: armoury_label(&name, current),
        name,
        current,
        possible,
    })
}

fn profile_label(value: u32) -> &'static str {
    match value {
        0 => "Balanced",
        1 => "Performance",
        2 => "Quiet",
        3 => "Low Power",
        4 => "Custom",
        _ => "Unknown",
    }
}

fn aura_mode_label(value: u32) -> &'static str {
    match value {
        0 => "Static",
        1 => "Breathe",
        2 => "Rainbow Cycle",
        3 => "Rainbow Wave",
        10 => "Pulse",
        _ => "Unknown",
    }
}

fn armoury_label(name: &str, value: i32) -> String {
    match name {
        "ChargeMode" => match value {
            0 => "100%",
            1 => "80%",
            2 => "60%",
            _ => "Unknown",
        },
        "DgpuDisable" => match value {
            0 => "dGPU enabled",
            1 => "dGPU disabled",
            _ => "Unknown",
        },
        _ => return value.to_string(),
    }
    .to_string()
}

/// Ask systemd to start asusd, and wait until it answers on D-Bus.
pub fn start_service() -> Result<(), AppError> {
    let output = std::process::Command::new("systemctl")
        .args(["start", "asusd"])
        .output()?;
    if !output.status.success() {
        let reason = String::from_utf8_lossy(&output.stderr).trim().to_string();
        return Err(AppError::new(if reason.is_empty() {
            "couldn't start asusd".to_string()
        } else {
            format!("couldn't start asusd: {reason}")
        }));
    }
    Ok(())
}
