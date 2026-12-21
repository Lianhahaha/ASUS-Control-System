mod commands;
mod error;
mod model;
mod providers;

pub fn run() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            commands::get_snapshot,
            commands::get_live_state,
            commands::set_aura,
            commands::set_aura_live,
            commands::set_brightness_live,
            commands::set_night_light_live,
            commands::set_profile,
            commands::set_profile_live,
            commands::set_charge_limit,
            commands::set_charge_limit_live,
            commands::set_profile_on_ac,
            commands::set_profile_on_battery,
            commands::apply_preset,
            commands::set_wallpaper,
            commands::pick_wallpaper,
            commands::set_live_wallpaper,
            commands::stop_live_wallpaper,
            commands::start_asusd,
            commands::pick_live_wallpaper,
            commands::set_lock_wallpaper,
            commands::set_lookandfeel,
            commands::set_color_scheme,
            commands::set_desktop_theme,
            commands::set_icon_theme,
            commands::set_cursor_theme,
            commands::set_night_light,
            commands::set_screen_off_when_idle,
            commands::set_display_mode,
            commands::set_display_scale,
            commands::set_brightness
        ])
        .run(tauri::generate_context!())
        .expect("error while running ASUS Control System");
}
