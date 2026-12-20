use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use crate::error::AppError;
use crate::model::{AppearanceState, NamedId, NightLightState, WallpaperItem};
use crate::providers::live_wallpaper;

const IMAGE_EXTENSIONS: &[&str] = &["png", "jpg", "jpeg", "webp", "bmp"];

pub fn read() -> AppearanceState {
    let mut errors = Vec::new();

    let wallpapers = list_wallpapers();
    let current_wallpaper = read_current_wallpaper();
    let lock_wallpaper = read_config(
        "kscreenlockerrc",
        &["Greeter", "Wallpaper", "org.kde.image", "General"],
        "Image",
    );

    let (lookandfeel, lookandfeel_error) = list_lookandfeel();
    if let Some(error) = lookandfeel_error {
        errors.push(error);
    }

    let (color_schemes, current_color_scheme) =
        match list_star_names("plasma-apply-colorscheme", &["--list-schemes"]) {
            Ok(values) => values,
            Err(error) => {
                errors.push(error.to_string());
                (Vec::new(), String::new())
            }
        };

    let (desktop_themes, current_desktop_theme) =
        match list_star_names("plasma-apply-desktoptheme", &["--list-themes"]) {
            Ok(values) => values,
            Err(error) => {
                errors.push(error.to_string());
                (Vec::new(), String::new())
            }
        };

    let (cursor_themes, current_cursor_theme) = match list_cursor_themes() {
        Ok(values) => values,
        Err(error) => {
            errors.push(error.to_string());
            (Vec::new(), String::new())
        }
    };

    AppearanceState {
        wallpapers,
        current_wallpaper,
        lock_wallpaper,
        lookandfeel,
        current_lookandfeel: read_config("kdeglobals", &["KDE"], "LookAndFeelPackage")
            .unwrap_or_default(),
        color_schemes,
        current_color_scheme,
        desktop_themes,
        current_desktop_theme,
        icon_themes: list_icon_themes(),
        current_icon_theme: read_config("kdeglobals", &["Icons"], "Theme").unwrap_or_default(),
        cursor_themes,
        current_cursor_theme,
        night_light: read_night_light(),
        live_wallpapers: live_wallpaper::list(),
        current_live_wallpaper: live_wallpaper::current(),
        error: if errors.is_empty() {
            None
        } else {
            Some(errors.join("; "))
        },
    }
}

pub fn set_wallpaper(path: &str) -> Result<(), AppError> {
    validate_image_path(path)?;
    run("plasma-apply-wallpaperimage", &[path])
}

pub fn pick_wallpaper() -> Result<Option<String>, AppError> {
    let pictures = home().join("Pictures");
    let start = if pictures.is_dir() { pictures } else { home() };

    let output = Command::new("kdialog")
        .arg("--getopenfilename")
        .arg(start)
        .arg("Images (*.png *.jpg *.jpeg *.webp *.bmp)")
        .output()?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
        if stderr.is_empty() {
            return Ok(None);
        }
        return Err(AppError::new(format!("kdialog failed: {stderr}")));
    }

    let path = String::from_utf8_lossy(&output.stdout).trim().to_string();
    if path.is_empty() {
        Ok(None)
    } else {
        Ok(Some(path))
    }
}

pub fn set_lock_wallpaper(path: &str) -> Result<(), AppError> {
    validate_image_path(path)?;
    write_config(
        "kscreenlockerrc",
        &["Greeter"],
        "WallpaperPlugin",
        "org.kde.image",
    )?;
    write_config(
        "kscreenlockerrc",
        &["Greeter", "Wallpaper", "org.kde.image", "General"],
        "Image",
        path,
    )
}

pub fn set_lookandfeel(id: &str) -> Result<(), AppError> {
    validate_token(id)?;
    run("plasma-apply-lookandfeel", &["--apply", id])
}

pub fn set_color_scheme(name: &str) -> Result<(), AppError> {
    validate_token(name)?;
    run("plasma-apply-colorscheme", &[name])
}

pub fn set_desktop_theme(name: &str) -> Result<(), AppError> {
    validate_token(name)?;
    run("plasma-apply-desktoptheme", &[name])
}

pub fn set_cursor_theme(name: &str) -> Result<(), AppError> {
    validate_token(name)?;
    run("plasma-apply-cursortheme", &[name])
}

pub fn set_icon_theme(name: &str) -> Result<(), AppError> {
    validate_token(name)?;
    write_config("kdeglobals", &["Icons"], "Theme", name)?;
    let _ = Command::new("kbuildsycoca6")
        .arg("--noincremental")
        .status();
    let _ = Command::new("qdbus6")
        .args(["org.kde.KWin", "/KWin", "reconfigure"])
        .status();
    Ok(())
}

pub fn set_night_light(enabled: bool, temperature: u32) -> Result<(), AppError> {
    let temperature = temperature.clamp(2500, 6500);
    write_config(
        "kwinrc",
        &["NightColor"],
        "Active",
        if enabled { "true" } else { "false" },
    )?;
    write_config(
        "kwinrc",
        &["NightColor"],
        "NightTemperature",
        &temperature.to_string(),
    )?;
    let _ = Command::new("qdbus6")
        .args(["org.kde.KWin", "/KWin", "reconfigure"])
        .status();
    Ok(())
}

fn list_star_names(program: &str, args: &[&str]) -> Result<(Vec<String>, String), AppError> {
    let output = Command::new(program).args(args).output()?;
    if !output.status.success() {
        return Err(AppError::new(format!(
            "{program} failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )));
    }

    Ok(parse_star_names(&String::from_utf8_lossy(&output.stdout)))
}

fn parse_star_names(output: &str) -> (Vec<String>, String) {
    let mut names = Vec::new();
    let mut current = String::new();

    for line in output.lines() {
        let line = line.trim();
        let Some(rest) = line.strip_prefix("* ") else {
            continue;
        };
        let is_current = rest.to_lowercase().contains("current");
        let name = rest.split(" (").next().unwrap_or(rest).trim().to_string();
        if is_current {
            current = name.clone();
        }
        if !name.is_empty() {
            names.push(name);
        }
    }

    (names, current)
}

fn list_cursor_themes() -> Result<(Vec<NamedId>, String), AppError> {
    let output = Command::new("plasma-apply-cursortheme")
        .arg("--list-themes")
        .output()?;
    if !output.status.success() {
        return Err(AppError::new(format!(
            "plasma-apply-cursortheme failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )));
    }

    Ok(parse_cursor_list(&String::from_utf8_lossy(&output.stdout)))
}

fn parse_cursor_list(output: &str) -> (Vec<NamedId>, String) {
    let mut items = Vec::new();
    let mut current = String::new();

    for line in output.lines() {
        let line = line.trim();
        let Some(rest) = line.strip_prefix("* ") else {
            continue;
        };
        let is_current = rest.to_lowercase().contains("current");
        let without_current = rest.split(" (").next().unwrap_or(rest).trim();

        let (name, id) = if let Some(open) = without_current.find('[') {
            let name = without_current[..open].trim().to_string();
            let id = without_current[open + 1..]
                .trim_end_matches(']')
                .trim()
                .to_string();
            (name, id)
        } else {
            (without_current.to_string(), without_current.to_string())
        };

        if is_current {
            current = id.clone();
        }
        if !id.is_empty() {
            items.push(NamedId { id, name });
        }
    }

    (items, current)
}

fn list_lookandfeel() -> (Vec<NamedId>, Option<String>) {
    match Command::new("plasma-apply-lookandfeel")
        .arg("--list")
        .output()
    {
        Ok(output) if output.status.success() => {
            let items = String::from_utf8_lossy(&output.stdout)
                .lines()
                .map(str::trim)
                .filter(|line| !line.is_empty())
                .map(|id| NamedId {
                    id: id.to_string(),
                    name: lookandfeel_name(id),
                })
                .collect();
            (items, None)
        }
        Ok(output) => (
            Vec::new(),
            Some(format!(
                "plasma-apply-lookandfeel failed: {}",
                String::from_utf8_lossy(&output.stderr).trim()
            )),
        ),
        Err(error) => (Vec::new(), Some(error.to_string())),
    }
}

fn lookandfeel_name(id: &str) -> String {
    for root in [
        PathBuf::from("/usr/share/plasma/look-and-feel"),
        home().join(".local/share/plasma/look-and-feel"),
    ] {
        let path = root.join(id).join("metadata.json");
        if let Ok(text) = fs::read_to_string(path) {
            if let Ok(json) = serde_json::from_str::<serde_json::Value>(&text) {
                if let Some(name) = json
                    .pointer("/KPlugin/Name")
                    .and_then(|value| value.as_str())
                {
                    return name.to_string();
                }
            }
        }
    }
    id.to_string()
}

fn list_icon_themes() -> Vec<String> {
    let mut names = BTreeSet::new();
    for root in [
        PathBuf::from("/usr/share/icons"),
        home().join(".local/share/icons"),
    ] {
        let Ok(entries) = fs::read_dir(root) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if !path.join("index.theme").is_file() {
                continue;
            }
            if let Some(name) = path.file_name().and_then(|name| name.to_str()) {
                if name != "hicolor" {
                    names.insert(name.to_string());
                }
            }
        }
    }
    names.into_iter().collect()
}

fn list_wallpapers() -> Vec<WallpaperItem> {
    let mut items = Vec::new();
    let mut seen = BTreeSet::new();

    for root in wallpaper_roots() {
        collect_wallpapers(&root, &mut items, &mut seen, 0);
    }

    items.sort_by(|left, right| {
        left.name
            .to_lowercase()
            .cmp(&right.name.to_lowercase())
            .then_with(|| left.path.cmp(&right.path))
    });

    if let Some(current) = read_current_wallpaper() {
        if let Some(index) = items.iter().position(|item| item.path == current) {
            let item = items.remove(index);
            items.insert(0, item);
        } else {
            let name = Path::new(&current)
                .file_stem()
                .map(|stem| stem.to_string_lossy().to_string())
                .unwrap_or_else(|| "Current wallpaper".to_string());
            items.insert(
                0,
                WallpaperItem {
                    name,
                    path: current.clone(),
                    preview_path: Some(current),
                },
            );
        }
    }

    items
}

fn collect_wallpapers(
    directory: &Path,
    items: &mut Vec<WallpaperItem>,
    seen: &mut BTreeSet<String>,
    depth: usize,
) {
    if depth > 5 || items.len() > 120 {
        return;
    }

    let Ok(entries) = fs::read_dir(directory) else {
        return;
    };

    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_wallpapers(&path, items, seen, depth + 1);
            continue;
        }
        if !is_image(&path) {
            continue;
        }

        let path_string = path.to_string_lossy().to_string();
        if !seen.insert(path_string.clone()) {
            continue;
        }

        let name = path
            .file_stem()
            .map(|stem| stem.to_string_lossy().to_string())
            .unwrap_or_else(|| "Wallpaper".to_string());
        items.push(WallpaperItem {
            name,
            path: path_string.clone(),
            preview_path: Some(path_string),
        });
    }
}

fn wallpaper_roots() -> Vec<PathBuf> {
    vec![
        PathBuf::from("/usr/share/wallpapers"),
        PathBuf::from("/usr/share/backgrounds"),
        home().join(".local/share/wallpapers"),
        home().join("Pictures"),
    ]
}

fn read_current_wallpaper() -> Option<String> {
    let output = Command::new("qdbus6")
        .args([
            "org.kde.plasmashell",
            "/PlasmaShell",
            "org.kde.PlasmaShell.wallpaper",
            "0",
        ])
        .output()
        .ok()?;

    if !output.status.success() {
        return None;
    }

    let text = String::from_utf8_lossy(&output.stdout);
    let value = text
        .lines()
        .find_map(|line| line.strip_prefix("Image: "))?
        .trim();
    file_url_to_path(value)
}

fn read_night_light() -> NightLightState {
    let enabled = read_config("kwinrc", &["NightColor"], "Active")
        .map(|value| value.eq_ignore_ascii_case("true"))
        .unwrap_or(false);
    let temperature = read_config("kwinrc", &["NightColor"], "NightTemperature")
        .and_then(|value| value.parse().ok())
        .unwrap_or(4500);

    NightLightState {
        enabled,
        temperature,
    }
}

pub(crate) fn read_config(file: &str, groups: &[&str], key: &str) -> Option<String> {
    let mut command = Command::new("kreadconfig6");
    command.arg("--file").arg(file);
    for group in groups {
        command.arg("--group").arg(group);
    }
    command.arg("--key").arg(key);

    let output = command.output().ok()?;
    if !output.status.success() {
        return None;
    }
    let value = String::from_utf8_lossy(&output.stdout).trim().to_string();
    if value.is_empty() {
        None
    } else {
        Some(value)
    }
}

pub(crate) fn write_config(
    file: &str,
    groups: &[&str],
    key: &str,
    value: &str,
) -> Result<(), AppError> {
    let mut command = Command::new("kwriteconfig6");
    command.arg("--file").arg(file);
    for group in groups {
        command.arg("--group").arg(group);
    }
    command.arg("--key").arg(key).arg("--notify").arg(value);

    let output = command.output()?;
    if !output.status.success() {
        return Err(AppError::new(format!(
            "kwriteconfig6 failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        )));
    }
    Ok(())
}

fn run(program: &str, args: &[&str]) -> Result<(), AppError> {
    let output = Command::new(program).args(args).output()?;
    if output.status.success() {
        return Ok(());
    }
    let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
    let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
    let detail = if stderr.is_empty() { stdout } else { stderr };
    Err(AppError::new(format!("{program} failed: {detail}")))
}

fn validate_image_path(path: &str) -> Result<(), AppError> {
    if path.starts_with('-') || path.chars().any(char::is_control) {
        return Err(AppError::new("invalid wallpaper path"));
    }
    let path = Path::new(path);
    if !path.is_file() {
        return Err(AppError::new("wallpaper file does not exist"));
    }
    if !is_image(path) {
        return Err(AppError::new(
            "wallpaper must be a png, jpg, jpeg, webp, or bmp image",
        ));
    }
    Ok(())
}

fn validate_token(value: &str) -> Result<(), AppError> {
    if value.is_empty()
        || value.len() > 128
        || value.starts_with('-')
        || !value
            .chars()
            .all(|ch| ch.is_ascii_alphanumeric() || matches!(ch, '.' | '_' | '-'))
    {
        return Err(AppError::new("invalid theme identifier"));
    }
    Ok(())
}

fn is_image(path: &Path) -> bool {
    path.extension()
        .and_then(|extension| extension.to_str())
        .map(|extension| IMAGE_EXTENSIONS.contains(&extension.to_lowercase().as_str()))
        .unwrap_or(false)
}

fn file_url_to_path(value: &str) -> Option<String> {
    if value.is_empty() || value == "null" {
        return None;
    }
    if value.starts_with("file://") {
        url::Url::parse(value)
            .ok()?
            .to_file_path()
            .ok()
            .map(|path| path.to_string_lossy().to_string())
    } else {
        Some(value.to_string())
    }
}

fn home() -> PathBuf {
    std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_color_scheme_list() {
        let output = "You have the following color schemes on your system:\n \
            * BreezeClassic\n * BreezeDark (current color scheme)\n";
        let (names, current) = parse_star_names(output);
        assert_eq!(names, vec!["BreezeClassic", "BreezeDark"]);
        assert_eq!(current, "BreezeDark");
    }

    #[test]
    fn parses_cursor_list() {
        let output = "You have the following mouse pointer themes on your system:\n \
            * Breeze Dark [breeze_cursors] (Current theme for this Plasma session)\n \
            * Capitaine Cursors [capitaine-cursors]\n";
        let (items, current) = parse_cursor_list(output);
        assert_eq!(items.len(), 2);
        assert_eq!(items[0].id, "breeze_cursors");
        assert_eq!(items[1].name, "Capitaine Cursors");
        assert_eq!(current, "breeze_cursors");
    }

    #[test]
    fn converts_file_urls() {
        assert_eq!(
            file_url_to_path("file:///tmp/a%20b.png").as_deref(),
            Some("/tmp/a b.png")
        );
        assert_eq!(file_url_to_path("null"), None);
    }
}
