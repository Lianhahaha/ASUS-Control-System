//! Video wallpapers. KDE has no built-in one, so this app installs a small
//! Plasma wallpaper plugin (see `plasma/live-wallpaper`) and points the desktop
//! at it. Plasma keeps the still wallpaper's settings, so switching back
//! restores whatever was there before.

use std::collections::hash_map::DefaultHasher;
use std::fs;
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::UNIX_EPOCH;

use crate::error::AppError;
use crate::model::LiveWallpaper;

const PLUGIN_ID: &str = "io.github.lianhahaha.livewallpaper";
const STILL_PLUGIN: &str = "org.kde.image";
const VIDEO_EXTENSIONS: &[&str] = &["mp4", "webm", "mkv", "mov", "m4v"];
const MAX_VIDEOS: usize = 40;

const PLUGIN_FILES: [(&str, &str); 3] = [
    (
        "metadata.json",
        include_str!("../../../plasma/live-wallpaper/metadata.json"),
    ),
    (
        "contents/config/main.xml",
        include_str!("../../../plasma/live-wallpaper/contents/config/main.xml"),
    ),
    (
        "contents/ui/main.qml",
        include_str!("../../../plasma/live-wallpaper/contents/ui/main.qml"),
    ),
];

fn home() -> PathBuf {
    std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."))
}

/// Where added videos are kept, and where the app looks for them.
fn library() -> PathBuf {
    home().join(".local/share/wallpapers")
}

fn added_dir() -> PathBuf {
    library().join("live")
}

fn cache_dir() -> PathBuf {
    std::env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home().join(".cache"))
        .join("asus-control-system/live")
}

/// Write the plugin where Plasma looks for wallpapers, if it isn't there or is
/// out of date.
/// Returns true when the installed files were out of date and got rewritten.
pub fn ensure_plugin() -> Result<bool, AppError> {
    let root = home()
        .join(".local/share/plasma/wallpapers")
        .join(PLUGIN_ID);
    let mut changed = false;
    for (relative, contents) in PLUGIN_FILES {
        let path = root.join(relative);
        if fs::read_to_string(&path).ok().as_deref() == Some(contents) {
            continue;
        }
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(&path, contents)?;
        changed = true;
    }
    Ok(changed)
}

/// Plasma keeps a wallpaper plugin's code in memory once it has loaded it, so a
/// plugin that was just updated on disk only takes effect after the shell restarts.
fn restart_shell() {
    let restarted = Command::new("systemctl")
        .args(["--user", "restart", "plasma-plasmashell.service"])
        .status()
        .map(|status| status.success())
        .unwrap_or(false);
    if !restarted {
        return;
    }
    for _ in 0..30 {
        std::thread::sleep(std::time::Duration::from_millis(500));
        if run_script("print('ready');").is_ok() {
            return;
        }
    }
}

pub fn is_video(path: &Path) -> bool {
    path.extension()
        .and_then(|extension| extension.to_str())
        .map(|extension| VIDEO_EXTENSIONS.contains(&extension.to_lowercase().as_str()))
        .unwrap_or(false)
}

/// The video the desktop is playing, if the live wallpaper is on.
pub fn current() -> Option<String> {
    let script = format!(
        "var d = desktops()[0]; if (d) {{ var plugin = d.wallpaperPlugin; \
         d.currentConfigGroup = ['Wallpaper', '{PLUGIN_ID}', 'General']; \
         print(plugin + '\\t' + d.readConfig('VideoSource', '')); }}"
    );
    let output = run_script(&script).ok()?;
    let (plugin, source) = output.trim().split_once('\t')?;
    if plugin != PLUGIN_ID || source.is_empty() {
        return None;
    }
    url::Url::parse(source)
        .ok()?
        .to_file_path()
        .ok()
        .map(|path| path.to_string_lossy().into_owned())
}

/// Play this video on every desktop.
pub fn apply(path: &str) -> Result<(), AppError> {
    let path = check_video_path(path)?;
    if ensure_plugin()? {
        restart_shell();
    }
    let source = url::Url::from_file_path(&path)
        .map_err(|_| AppError::new("that video's path can't be used"))?;
    let script = format!(
        "desktops().forEach(function (d) {{ d.wallpaperPlugin = '{PLUGIN_ID}'; \
         d.currentConfigGroup = ['Wallpaper', '{PLUGIN_ID}', 'General']; \
         d.writeConfig('VideoSource', {}); }});",
        js_string(source.as_str())
    );
    run_script(&script)?;

    // Plasma ignores a plugin it hasn't picked up yet, without saying so.
    if current().as_deref() != Some(path.to_string_lossy().as_ref()) {
        return Err(AppError::new(
            "Plasma didn't switch to the live wallpaper. Log out and back in once so it \
             finds the new wallpaper plugin, then try again.",
        ));
    }
    Ok(())
}

/// Go back to the still wallpaper that was set before.
pub fn stop() -> Result<(), AppError> {
    run_script(&format!(
        "desktops().forEach(function (d) {{ d.wallpaperPlugin = '{STILL_PLUGIN}'; }});"
    ))?;
    Ok(())
}

pub fn pick() -> Result<Option<String>, AppError> {
    let videos = home().join("Videos");
    let start = if videos.is_dir() { videos } else { home() };
    let output = Command::new("kdialog")
        .arg("--getopenfilename")
        .arg(start)
        .arg("Videos (*.mp4 *.webm *.mkv *.mov *.m4v)")
        .output()?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
        if stderr.is_empty() {
            return Ok(None);
        }
        return Err(AppError::new(format!("kdialog failed: {stderr}")));
    }
    let path = String::from_utf8_lossy(&output.stdout).trim().to_string();
    Ok(if path.is_empty() { None } else { Some(path) })
}

/// Put a video into the library, so it stays put even if the original moves.
/// On Btrfs the copy costs no extra space. Returns the library path.
pub fn add(path: &str) -> Result<String, AppError> {
    let source = check_video_path(path)?;
    let Some(info) = probe(&source) else {
        return Err(AppError::new(
            "that file has no video in it, or Plasma can't read it",
        ));
    };
    if info.width == 0 {
        return Err(AppError::new("that file has no picture to play"));
    }

    // Already in the library: nothing to copy.
    if source.starts_with(library()) {
        return Ok(source.to_string_lossy().into_owned());
    }

    let directory = added_dir();
    fs::create_dir_all(&directory)?;
    let target = unique_name(&directory, &source);
    fs::copy(&source, &target)?;
    Ok(target.to_string_lossy().into_owned())
}

pub fn list() -> Vec<LiveWallpaper> {
    let mut paths = Vec::new();
    collect(&library(), &mut paths, 0);
    if let Some(current) = current() {
        let current = PathBuf::from(current);
        if !paths.contains(&current) {
            paths.push(current);
        }
    }
    paths.sort_by_key(|path| {
        path.file_name()
            .map(|name| name.to_string_lossy().to_lowercase())
    });
    paths.truncate(MAX_VIDEOS);

    paths
        .into_iter()
        .filter_map(|path| {
            let info = probe(&path)?;
            Some(LiveWallpaper {
                name: path
                    .file_stem()
                    .map(|stem| stem.to_string_lossy().into_owned())
                    .unwrap_or_else(|| "Live wallpaper".to_string()),
                preview_path: thumbnail(&path),
                path: path.to_string_lossy().into_owned(),
                width: info.width,
                height: info.height,
                seconds: info.seconds,
            })
        })
        .collect()
}

fn collect(directory: &Path, found: &mut Vec<PathBuf>, depth: usize) {
    if depth > 2 {
        return;
    }
    let Ok(entries) = fs::read_dir(directory) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect(&path, found, depth + 1);
        } else if is_video(&path) {
            found.push(path);
        }
    }
}

fn check_video_path(path: &str) -> Result<PathBuf, AppError> {
    if path.starts_with('-') || path.chars().any(char::is_control) {
        return Err(AppError::new("invalid video path"));
    }
    let path = Path::new(path);
    if !path.is_absolute() || !path.is_file() {
        return Err(AppError::new("the video file doesn't exist"));
    }
    if !is_video(path) {
        return Err(AppError::new(
            "a live wallpaper must be an mp4, webm, mkv, mov or m4v video",
        ));
    }
    Ok(path.to_path_buf())
}

/// "clip.mp4", then "clip 2.mp4", and so on.
fn unique_name(directory: &Path, source: &Path) -> PathBuf {
    let stem = source
        .file_stem()
        .map(|stem| stem.to_string_lossy().into_owned())
        .unwrap_or_else(|| "video".to_string());
    let extension = source
        .extension()
        .map(|extension| extension.to_string_lossy().to_lowercase())
        .unwrap_or_default();

    let mut candidate = directory.join(format!("{stem}.{extension}"));
    let mut number = 2;
    while candidate.exists() {
        candidate = directory.join(format!("{stem} {number}.{extension}"));
        number += 1;
    }
    candidate
}

/// A JavaScript string literal for Plasma's scripting console. JSON strings are
/// valid JavaScript, and escape quotes and newlines.
fn js_string(value: &str) -> String {
    serde_json::to_string(value).unwrap_or_else(|_| "\"\"".to_string())
}

fn run_script(script: &str) -> Result<String, AppError> {
    let output = Command::new("qdbus6")
        .args([
            "org.kde.plasmashell",
            "/PlasmaShell",
            "org.kde.PlasmaShell.evaluateScript",
            script,
        ])
        .output()?;
    if !output.status.success() {
        return Err(AppError::new(format!(
            "couldn't reach the Plasma shell: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )));
    }
    Ok(String::from_utf8_lossy(&output.stdout).into_owned())
}

#[derive(Debug, PartialEq)]
struct VideoInfo {
    width: u32,
    height: u32,
    seconds: f64,
}

fn parse_probe(output: &str) -> Option<VideoInfo> {
    let mut width = 0;
    let mut height = 0;
    let mut seconds = 0.0;
    for line in output.lines() {
        match line.split_once('=') {
            Some(("width", value)) => width = value.trim().parse().ok()?,
            Some(("height", value)) => height = value.trim().parse().ok()?,
            Some(("duration", value)) => seconds = value.trim().parse().unwrap_or(0.0),
            _ => {}
        }
    }
    (width > 0 && height > 0).then_some(VideoInfo {
        width,
        height,
        seconds,
    })
}

/// The cache key changes when the file does.
fn cache_key(path: &Path) -> String {
    let mut hasher = DefaultHasher::new();
    path.hash(&mut hasher);
    if let Ok(meta) = fs::metadata(path) {
        meta.len().hash(&mut hasher);
        if let Ok(modified) = meta.modified() {
            if let Ok(since) = modified.duration_since(UNIX_EPOCH) {
                since.as_secs().hash(&mut hasher);
            }
        }
    }
    format!("{:016x}", hasher.finish())
}

fn probe(path: &Path) -> Option<VideoInfo> {
    let directory = cache_dir();
    let cached = directory.join(format!("{}.info", cache_key(path)));
    if let Some(info) = fs::read_to_string(&cached)
        .ok()
        .and_then(|text| parse_probe(&text))
    {
        return Some(info);
    }

    let output = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-select_streams",
            "v:0",
            "-show_entries",
            "stream=width,height:format=duration",
            "-of",
            "default=nw=1",
        ])
        .arg(path)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&output.stdout).into_owned();
    let info = parse_probe(&text)?;
    if fs::create_dir_all(&directory).is_ok() {
        let _ = fs::write(&cached, text);
    }
    Some(info)
}

/// A still from near the start, made once and kept.
fn thumbnail(path: &Path) -> Option<String> {
    let directory = cache_dir();
    let target = directory.join(format!("{}.jpg", cache_key(path)));
    if target.is_file() {
        return Some(target.to_string_lossy().into_owned());
    }
    fs::create_dir_all(&directory).ok()?;

    let status = Command::new("ffmpeg")
        .args(["-v", "error", "-y", "-ss", "1", "-i"])
        .arg(path)
        .args(["-frames:v", "1", "-vf", "scale=480:-2", "-q:v", "4"])
        .arg(&target)
        .status()
        .ok()?;
    if status.success() && target.is_file() {
        return Some(target.to_string_lossy().into_owned());
    }
    // A clip shorter than a second has nothing at 1 s: take the first frame.
    let status = Command::new("ffmpeg")
        .args(["-v", "error", "-y", "-i"])
        .arg(path)
        .args(["-frames:v", "1", "-vf", "scale=480:-2", "-q:v", "4"])
        .arg(&target)
        .status()
        .ok()?;
    (status.success() && target.is_file()).then(|| target.to_string_lossy().into_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn knows_videos_by_extension() {
        assert!(is_video(Path::new("/a/b/Clip.MP4")));
        assert!(is_video(Path::new("loop.webm")));
        assert!(!is_video(Path::new("photo.jpg")));
        assert!(!is_video(Path::new("noextension")));
    }

    #[test]
    fn makes_safe_javascript_strings() {
        assert_eq!(js_string("file:///a b.mp4"), "\"file:///a b.mp4\"");
        // A quote or a line break can't end the string early.
        assert_eq!(js_string("x\"); evil(); (\""), "\"x\\\"); evil(); (\\\"\"");
        assert_eq!(js_string("a\nb"), "\"a\\nb\"");
    }

    #[test]
    fn parses_ffprobe_output() {
        let info = parse_probe("width=2560\nheight=1440\nduration=24.433333\n").unwrap();
        assert_eq!(
            info,
            VideoInfo {
                width: 2560,
                height: 1440,
                seconds: 24.433333
            }
        );
        assert_eq!(parse_probe("duration=3.0\n"), None);
        assert_eq!(parse_probe(""), None);
    }

    #[test]
    fn rejects_unusable_paths() {
        assert!(check_video_path("-rf").is_err());
        assert!(check_video_path("relative.mp4").is_err());
        assert!(check_video_path("/definitely/not/here.mp4").is_err());
        assert!(check_video_path("/etc/hostname").is_err());
    }

    #[test]
    fn numbers_a_name_that_is_taken() {
        let directory =
            std::env::temp_dir().join(format!("live-wallpaper-test-{}", std::process::id()));
        fs::create_dir_all(&directory).unwrap();
        let source = Path::new("/somewhere/Rain.MP4");
        let first = unique_name(&directory, source);
        assert_eq!(first.file_name().unwrap(), "Rain.mp4");
        fs::write(&first, b"x").unwrap();
        let second = unique_name(&directory, source);
        assert_eq!(second.file_name().unwrap(), "Rain 2.mp4");
        fs::remove_dir_all(&directory).unwrap();
    }

    #[test]
    fn the_embedded_plugin_names_itself_the_same() {
        assert!(PLUGIN_FILES[0].1.contains(PLUGIN_ID));
    }
}
