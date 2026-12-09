use crate::error::AppError;
use crate::model::{
    Capabilities, DisplayState, Snapshot,
};
use crate::providers::{asus, display, system};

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

    let display_state = match display::read() {
        Ok(state) => state,
        Err(error) => {
            warnings.push(format!("display probe failed: {error}"));
            DisplayState {
                outputs: Vec::new(),
                error: Some(error.to_string()),
            }
        }
    };

    let battery = system::read_battery();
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
        asus: asus_state,
        display: display_state,
        battery,
        capabilities,
    })
}

#[cfg(test)]
mod tests {
    #[test]
    #[ignore = "requires an ASUS laptop with asusd and KDE Wayland"]
    fn reads_live_snapshot() {
        let snapshot = tauri::async_runtime::block_on(super::get_snapshot())
            .expect("snapshot should be readable on the target machine");
        let json = serde_json::to_string_pretty(&snapshot).expect("snapshot should serialize");
        println!("{json}");
        assert!(!snapshot.system.product.is_empty());
    }
}
