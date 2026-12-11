use std::fs;
use std::path::Path;
use std::process::Command;

use crate::model::{BatteryState, SystemHealth, SystemInfo};

pub fn read_system_info() -> SystemInfo {
    SystemInfo {
        product: read_trim("/sys/class/dmi/id/product_name")
            .unwrap_or_else(|| "Unknown ASUS laptop".to_string()),
        vendor: read_trim("/sys/class/dmi/id/sys_vendor")
            .unwrap_or_else(|| "ASUSTeK COMPUTER INC.".to_string()),
        kernel: read_trim("/proc/sys/kernel/osrelease").unwrap_or_else(|| "unknown".to_string()),
        os: read_os_pretty().unwrap_or_else(|| "Arch Linux".to_string()),
        session_type: std::env::var("XDG_SESSION_TYPE").unwrap_or_else(|_| "unknown".to_string()),
        desktop: std::env::var("XDG_CURRENT_DESKTOP").unwrap_or_else(|_| "unknown".to_string()),
    }
}

pub fn read_battery() -> Option<BatteryState> {
    let entry = fs::read_dir("/sys/class/power_supply")
        .ok()?
        .filter_map(Result::ok)
        .find(|entry| entry.file_name().to_string_lossy().starts_with("BAT"))?;

    let path = entry.path();
    let capacity = read_u8(path.join("capacity"))?;
    let status = read_trim(path.join("status")).unwrap_or_else(|| "Unknown".to_string());
    let cycles = read_u32(path.join("cycle_count"));
    // Keep the full/design pair in the same unit. Mixing energy_* and charge_*
    // produces nonsense health values, so fall back as a pair.
    let energy_full = read_f64(path.join("energy_full"));
    let energy_design = read_f64(path.join("energy_full_design"));
    let (full, design) = match (energy_full, energy_design) {
        (Some(full), Some(design)) => (Some(full), Some(design)),
        _ => (
            read_f64(path.join("charge_full")),
            read_f64(path.join("charge_full_design")),
        ),
    };
    let health = match (full, design) {
        (Some(full), Some(design)) if design > 0.0 => Some((full / design) * 100.0),
        _ => None,
    };

    Some(BatteryState {
        capacity,
        status,
        cycles,
        health,
    })
}

pub fn read_health() -> SystemHealth {
    let cpu_temp = hwmon_path("k10temp")
        .and_then(|path| read_f64(path.join("temp1_input")))
        .map(|value| (value / 1000.0) as f32);
    let gpu_temp = hwmon_path("amdgpu")
        .and_then(|path| read_f64(path.join("temp1_input")))
        .map(|value| (value / 1000.0) as f32);
    let fan_rpm = hwmon_path("asus").and_then(|path| read_u32(path.join("fan1_input")));

    SystemHealth {
        cpu_temp,
        gpu_temp,
        fan_rpm,
        power_watts: battery_power(),
    }
}

fn hwmon_path(name: &str) -> Option<std::path::PathBuf> {
    let entries = fs::read_dir("/sys/class/hwmon").ok()?;
    for entry in entries.flatten() {
        let path = entry.path();
        if read_trim(path.join("name")).as_deref() == Some(name) {
            return Some(path);
        }
    }
    None
}

fn battery_power() -> Option<f32> {
    let path = fs::read_dir("/sys/class/power_supply")
        .ok()?
        .filter_map(Result::ok)
        .find(|entry| entry.file_name().to_string_lossy().starts_with("BAT"))?
        .path();

    if let Some(power) = read_f64(path.join("power_now")) {
        return Some((power.abs() / 1_000_000.0) as f32);
    }

    let current = read_f64(path.join("current_now"))?;
    let voltage = read_f64(path.join("voltage_now"))?;
    Some(((current * voltage).abs() / 1_000_000_000_000.0) as f32)
}

pub fn ppd_active() -> bool {
    Command::new("systemctl")
        .args(["is-active", "power-profiles-daemon"])
        .output()
        .map(|output| String::from_utf8_lossy(&output.stdout).trim() == "active")
        .unwrap_or(false)
}

fn read_os_pretty() -> Option<String> {
    let contents = fs::read_to_string("/etc/os-release").ok()?;
    contents.lines().find_map(|line| {
        line.strip_prefix("PRETTY_NAME=")
            .map(|value| value.trim_matches('"').to_string())
    })
}

fn read_trim(path: impl AsRef<Path>) -> Option<String> {
    fs::read_to_string(path)
        .ok()
        .map(|value| value.trim().to_string())
        .filter(|value| !value.is_empty())
}

fn read_u8(path: impl AsRef<Path>) -> Option<u8> {
    read_trim(path)?.parse().ok()
}

fn read_u32(path: impl AsRef<Path>) -> Option<u32> {
    read_trim(path)?.parse().ok()
}

fn read_f64(path: impl AsRef<Path>) -> Option<f64> {
    read_trim(path)?.parse().ok()
}
