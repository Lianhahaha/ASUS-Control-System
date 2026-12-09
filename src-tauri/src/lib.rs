mod commands;
mod error;
mod model;
mod providers;

pub fn run() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            commands::get_snapshot,
            commands::set_aura
        ])
        .run(tauri::generate_context!())
        .expect("error while running ASUS Control System");
}
