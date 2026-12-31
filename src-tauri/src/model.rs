use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize)]
pub struct Snapshot {
    pub system: SystemInfo,
    pub hardware: Hardware,
    pub asus: Option<AsusState>,
    pub display: DisplayState,
    pub appearance: AppearanceState,
    pub battery: Option<BatteryState>,
    pub health: SystemHealth,
    pub resources: ResourcesState,
    pub capabilities: Capabilities,
}

#[derive(Debug, Clone, Serialize)]
pub struct SystemHealth {
    pub cpu_temp: Option<f32>,
    pub gpu_temp: Option<f32>,
    pub fan_rpm: Option<u32>,
    pub power_watts: Option<f32>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ResourcesState {
    pub memory: Option<MemoryState>,
    /// The programs using the most memory, helper processes counted with their app.
    pub top_memory: Vec<MemoryApp>,
    /// Main memory lent to the graphics chips, which belongs to no program.
    pub graphics_bytes: u64,
    /// What is left of the used memory: the kernel and programs too small to list.
    pub other_bytes: u64,
    pub storage: Vec<StorageVolume>,
}

#[derive(Debug, Clone, Serialize)]
pub struct MemoryApp {
    pub name: String,
    pub processes: u32,
    /// Everything the program costs in RAM, `compressed_bytes` included.
    pub bytes: u64,
    /// The part of `bytes` that is its swapped memory, compressed inside RAM.
    pub compressed_bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct MemoryState {
    pub total_bytes: u64,
    pub used_bytes: u64,
    pub available_bytes: u64,
    pub swap_total_bytes: u64,
    pub swap_used_bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct StorageVolume {
    pub name: String,
    pub mount: String,
    pub total_bytes: u64,
    pub used_bytes: u64,
    pub free_bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct LiveState {
    pub asus: Option<AsusState>,
    pub display: DisplayState,
    pub battery: Option<BatteryState>,
    pub health: SystemHealth,
    pub resources: ResourcesState,
}

/// What the laptop is made of. It never changes while the app runs.
#[derive(Debug, Clone, Serialize)]
pub struct Hardware {
    pub cpu: String,
    pub cores: u32,
    pub threads: u32,
    pub max_mhz: Option<u32>,
    pub gpus: Vec<String>,
    pub disks: Vec<Disk>,
    pub network: Vec<String>,
    pub bios: Option<String>,
    pub board: Option<String>,
    pub battery_model: Option<String>,
    pub battery_design_wh: Option<f64>,
}

#[derive(Debug, Clone, Serialize)]
pub struct Disk {
    pub model: String,
    pub size_bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct SystemInfo {
    pub product: String,
    pub vendor: String,
    pub kernel: String,
    pub os: String,
    pub session_type: String,
    pub desktop: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct Capabilities {
    pub asusd: bool,
    pub aura: bool,
    pub kscreen: bool,
    pub power_profiles_daemon: bool,
    pub warnings: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct AsusState {
    pub daemon_version: String,
    pub profiles: ProfileState,
    pub aura: Option<AuraState>,
    pub charge: Option<ArmouryAttr>,
    pub charge_threshold: Option<u8>,
    pub dgpu: Option<ArmouryAttr>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ProfileState {
    pub current: u32,
    pub current_label: String,
    pub choices: Vec<ProfileChoice>,
    pub on_ac: u32,
    pub on_ac_label: String,
    pub on_battery: u32,
    pub on_battery_label: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct ProfileChoice {
    pub value: u32,
    pub label: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct AuraState {
    pub mode: u32,
    pub mode_label: String,
    pub colour1: [u8; 3],
    pub colour2: [u8; 3],
    pub speed: String,
    pub direction: String,
    pub brightness: u32,
    pub modes: Vec<AuraMode>,
}

#[derive(Debug, Clone, Serialize)]
pub struct AuraMode {
    pub id: u32,
    pub label: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct AuraRequest {
    pub mode: u32,
    pub colour1: [u8; 3],
    pub colour2: [u8; 3],
    pub speed: String,
    pub direction: String,
    pub brightness: u32,
}

#[derive(Debug, Clone, Deserialize)]
pub struct DisplayModeRequest {
    pub output: String,
    pub mode_id: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct DisplayScaleRequest {
    pub output: String,
    pub scale: f64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct NightLightRequest {
    pub enabled: bool,
    pub temperature: u32,
}

#[derive(Debug, Clone, Serialize)]
pub struct ArmouryAttr {
    pub name: String,
    pub current: i32,
    pub current_label: String,
    pub possible: Vec<ArmouryOption>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ArmouryOption {
    pub value: i32,
    pub label: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct DisplayState {
    pub outputs: Vec<DisplayOutput>,
    pub brightness: Option<u32>,
    /// False when the screen is set to stay on while the laptop is idle.
    pub screen_off_when_idle: bool,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct AppearanceState {
    pub wallpapers: Vec<WallpaperItem>,
    pub current_wallpaper: Option<String>,
    pub lock_wallpaper: Option<String>,
    pub lookandfeel: Vec<NamedId>,
    pub current_lookandfeel: String,
    pub color_schemes: Vec<String>,
    pub current_color_scheme: String,
    pub desktop_themes: Vec<String>,
    pub current_desktop_theme: String,
    pub icon_themes: Vec<String>,
    pub current_icon_theme: String,
    pub cursor_themes: Vec<NamedId>,
    pub current_cursor_theme: String,
    pub night_light: NightLightState,
    pub live_wallpapers: Vec<LiveWallpaper>,
    /// The video playing as the desktop wallpaper, when the live wallpaper is on.
    pub current_live_wallpaper: Option<String>,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct LiveWallpaper {
    pub name: String,
    pub path: String,
    pub preview_path: Option<String>,
    pub width: u32,
    pub height: u32,
    pub seconds: f64,
}

#[derive(Debug, Clone, Serialize)]
pub struct WallpaperItem {
    pub name: String,
    pub path: String,
    pub preview_path: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct NamedId {
    pub id: String,
    pub name: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct NightLightState {
    pub enabled: bool,
    pub temperature: u32,
}

#[derive(Debug, Clone, Serialize)]
pub struct DisplayOutput {
    pub name: String,
    pub enabled: bool,
    pub connected: bool,
    pub current_mode: String,
    pub scale: f64,
    pub rotation: i32,
    pub modes: Vec<DisplayMode>,
}

#[derive(Debug, Clone, Serialize)]
pub struct DisplayMode {
    pub id: String,
    pub name: String,
    pub width: u32,
    pub height: u32,
    pub refresh: f64,
}

#[derive(Debug, Clone, Serialize)]
pub struct BatteryState {
    pub capacity: u8,
    pub status: String,
    pub cycles: Option<u32>,
    pub health: Option<f64>,
}
