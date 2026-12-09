use crate::error::AppError;
use crate::model::{AuraRequest, Capabilities, DisplayState, Snapshot};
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

#[tauri::command]
pub async fn set_aura(request: AuraRequest) -> Result<Snapshot, AppError> {
    asus::set_aura(request).await?;
    get_snapshot().await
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
