use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;
use std::process::Command;
use std::sync::OnceLock;

use crate::model::{
    BatteryState, Disk, Hardware, MemoryApp, MemoryState, ResourcesState, StorageVolume,
    SystemHealth, SystemInfo,
};

const MIN_VOLUME_BYTES: u64 = 1_000_000_000;
const REAL_FILESYSTEMS: &[&str] = &[
    "ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs", "jfs", "reiserfs", "vfat", "exfat", "ntfs",
    "ntfs3", "fuseblk", "zfs",
];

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

/// Read once: none of this changes while the app is open.
pub fn read_hardware() -> &'static Hardware {
    static HARDWARE: OnceLock<Hardware> = OnceLock::new();
    HARDWARE.get_or_init(probe_hardware)
}

fn probe_hardware() -> Hardware {
    let cpuinfo = fs::read_to_string("/proc/cpuinfo").unwrap_or_default();
    let field = |name: &str| {
        cpuinfo.lines().find_map(|line| {
            let (key, value) = line.split_once(':')?;
            (key.trim() == name).then(|| value.trim().to_string())
        })
    };
    let threads = cpuinfo
        .lines()
        .filter(|line| line.starts_with("processor"))
        .count() as u32;
    let cores = field("cpu cores")
        .and_then(|value| value.parse().ok())
        .unwrap_or(threads);
    let max_mhz =
        read_u32("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq").map(|khz| khz / 1000);

    let pci = Command::new("lspci")
        .arg("-mm")
        .output()
        .map(|output| String::from_utf8_lossy(&output.stdout).into_owned())
        .unwrap_or_default();

    let battery_path = fs::read_dir("/sys/class/power_supply")
        .ok()
        .and_then(|entries| {
            entries
                .filter_map(Result::ok)
                .find(|entry| entry.file_name().to_string_lossy().starts_with("BAT"))
        })
        .map(|entry| entry.path());
    let battery_design_wh = battery_path.as_ref().and_then(|path| {
        // Energy is reported directly, or as charge at the design voltage.
        read_f64(path.join("energy_full_design"))
            .map(|microwatt_hours| microwatt_hours / 1_000_000.0)
            .or_else(|| {
                let charge = read_f64(path.join("charge_full_design"))?;
                let volts = read_f64(path.join("voltage_min_design"))?;
                Some(charge * volts / 1e12)
            })
    });

    Hardware {
        cpu: field("model name")
            .map(|name| tidy_cpu_name(&name))
            .unwrap_or_else(|| "Unknown processor".to_string()),
        cores,
        threads,
        max_mhz,
        gpus: pci_devices(
            &pci,
            &[
                "VGA compatible controller",
                "3D controller",
                "Display controller",
            ],
        ),
        disks: read_disks(),
        network: pci_devices(&pci, &["Network controller", "Ethernet controller"]),
        bios: match (
            read_trim("/sys/class/dmi/id/bios_version"),
            read_trim("/sys/class/dmi/id/bios_date"),
        ) {
            (Some(version), Some(date)) => Some(format!("{version}, {date}")),
            (Some(version), None) => Some(version),
            _ => None,
        },
        board: read_trim("/sys/class/dmi/id/board_name"),
        battery_model: battery_path
            .as_ref()
            .and_then(|path| read_trim(path.join("model_name"))),
        battery_design_wh,
    }
}

/// "AMD Ryzen 7 4800H with Radeon Graphics" stays; stray runs of spaces and
/// "(R)" / "(TM)" marks, which Intel adds, go.
fn tidy_cpu_name(name: &str) -> String {
    name.replace("(R)", "")
        .replace("(TM)", "")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn read_disks() -> Vec<Disk> {
    let mut disks: Vec<Disk> = fs::read_dir("/sys/block")
        .into_iter()
        .flatten()
        .filter_map(Result::ok)
        .filter_map(|entry| {
            let name = entry.file_name().to_string_lossy().into_owned();
            if ["loop", "zram", "ram", "sr", "dm-", "md"]
                .iter()
                .any(|prefix| name.starts_with(prefix))
            {
                return None;
            }
            let path = entry.path();
            let sectors = read_f64(path.join("size"))? as u64;
            if sectors == 0 {
                return None;
            }
            Some(Disk {
                model: read_trim(path.join("device/model")).unwrap_or(name),
                size_bytes: sectors * 512,
            })
        })
        .collect();
    disks.sort_by(|left, right| left.model.cmp(&right.model));
    disks
}

/// Pull the devices of the given classes out of `lspci -mm`, named the way
/// people say them: "NVIDIA GeForce RTX 3050 Mobile".
fn pci_devices(lspci: &str, classes: &[&str]) -> Vec<String> {
    lspci
        .lines()
        .filter_map(|line| {
            let quoted: Vec<&str> = line.split('"').skip(1).step_by(2).collect();
            let (class, vendor, device) = (*quoted.first()?, *quoted.get(1)?, *quoted.get(2)?);
            if !classes.contains(&class) {
                return None;
            }
            Some(pci_name(vendor, device, is_graphics(class)))
        })
        .collect()
}

fn is_graphics(class: &str) -> bool {
    matches!(
        class,
        "VGA compatible controller" | "3D controller" | "Display controller"
    )
}

fn pci_name(vendor: &str, device: &str, prefer_marketing_name: bool) -> String {
    let vendor = match vendor {
        value if value.starts_with("NVIDIA") => "NVIDIA",
        value if value.starts_with("Advanced Micro Devices") => "AMD",
        value if value.starts_with("Intel") => "Intel",
        value if value.starts_with("Realtek") => "Realtek",
        value if value.starts_with("MEDIATEK") => "MediaTek",
        value if value.starts_with("Qualcomm") => "Qualcomm",
        value => value.trim_end_matches([',', '.']),
    };
    // Graphics chips are listed as "GA107M [GeForce RTX 3050 Mobile]": the
    // bracket is the name on the box.
    let device = match (
        prefer_marketing_name,
        device.rfind('['),
        device.ends_with(']'),
    ) {
        (true, Some(start), true) => &device[start + 1..device.len() - 1],
        _ => device,
    };
    if device.starts_with(vendor) {
        device.to_string()
    } else {
        format!("{vendor} {device}")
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

pub fn read_resources() -> ResourcesState {
    let meminfo = fs::read_to_string("/proc/meminfo").unwrap_or_default();
    let memory = parse_meminfo(&meminfo);
    let swap_cost = memory.as_ref().map_or(0.0, |memory| {
        swap_cost(zram_bytes(), memory.swap_used_bytes)
    });
    let top_memory = read_memory_apps(swap_cost);
    let graphics_bytes = graphics_bytes(&meminfo);
    let listed: u64 = top_memory.iter().map(|app| app.bytes).sum();
    let used = memory.as_ref().map_or(0, |memory| memory.used_bytes);

    ResourcesState {
        memory,
        top_memory,
        graphics_bytes,
        other_bytes: used.saturating_sub(listed + graphics_bytes),
        storage: read_storage(),
    }
}

/// RAM taken by swap that lives in RAM (zram). Swap on a drive takes none.
fn zram_bytes() -> u64 {
    fs::read_to_string("/proc/swaps")
        .unwrap_or_default()
        .lines()
        .filter_map(|line| line.split_whitespace().next()?.strip_prefix("/dev/"))
        .filter(|name| name.starts_with("zram"))
        .filter_map(|name| read_trim(format!("/sys/block/{name}/mm_stat")))
        // The third number is the memory used, bookkeeping included.
        .filter_map(|stat| stat.split_whitespace().nth(2)?.parse::<u64>().ok())
        .sum()
}

/// How many bytes of RAM each swapped byte still costs, between 0 and 1.
fn swap_cost(zram_bytes: u64, swap_used: u64) -> f64 {
    if swap_used == 0 {
        0.0
    } else {
        (zram_bytes as f64 / swap_used as f64).min(1.0)
    }
}

fn graphics_bytes(meminfo: &str) -> u64 {
    (status_kilobytes(meminfo, "GPUActive:") + status_kilobytes(meminfo, "GPUReclaim:")) * 1024
}

const TOP_APPS: usize = 12;
/// Below this an app isn't worth a row.
const MIN_APP_BYTES: u64 = 20 * 1024 * 1024;

/// Memory per program. A browser or Electron app is dozens of processes, so
/// they are added up under the program's name. Swapped memory counts for what
/// it still costs in RAM after compression.
fn read_memory_apps(swap_cost: f64) -> Vec<MemoryApp> {
    struct Process {
        parent: u32,
        name: String,
        bytes: u64,
        swapped: u64,
        cgroup: String,
        worker: bool,
    }
    let mut processes: HashMap<u32, Process> = HashMap::new();

    for entry in fs::read_dir("/proc").into_iter().flatten().flatten() {
        let file_name = entry.file_name();
        let pid = file_name.to_string_lossy();
        if !pid.bytes().all(|byte| byte.is_ascii_digit()) {
            continue;
        }
        let path = entry.path();
        let Ok(status) = fs::read_to_string(path.join("status")) else {
            continue;
        };
        // Anonymous and shared memory is what closing the program gives back;
        // file-backed pages are shared libraries that the kernel can drop.
        let bytes = status_kilobytes(&status, "RssAnon:") + status_kilobytes(&status, "RssShmem:");
        let swapped = status_kilobytes(&status, "VmSwap:");
        if bytes == 0 && swapped == 0 {
            continue;
        }
        let cgroup = read_trim(path.join("cgroup"))
            .and_then(|line| line.strip_prefix("0::").map(str::to_string))
            .unwrap_or_default();

        let exe = fs::read_link(path.join("exe"))
            .ok()
            .map(|target| target.to_string_lossy().into_owned())
            .unwrap_or_default();
        let comm = read_trim(path.join("comm")).unwrap_or_default();
        let cmdline = fs::read(path.join("cmdline")).unwrap_or_default();
        let args: Vec<String> = cmdline
            .split(|byte| *byte == 0)
            .filter(|part| !part.is_empty())
            .map(|part| String::from_utf8_lossy(part).into_owned())
            .collect();

        let Ok(pid) = pid.parse::<u32>() else {
            continue;
        };
        processes.insert(
            pid,
            Process {
                parent: status_kilobytes(&status, "PPid:") as u32,
                // A sandboxed app's helpers have names nobody would recognise.
                name: flatpak_id(&cgroup)
                    .map(flatpak_name)
                    .unwrap_or_else(|| app_name(&exe, &comm, &args)),
                bytes: bytes * 1024,
                swapped: swapped * 1024,
                cgroup,
                worker: is_worker(&args),
            },
        );
    }

    #[derive(Default)]
    struct Usage {
        processes: u32,
        bytes: u64,
        swapped: u64,
    }
    /// Swap the processes of one cgroup admit to, and its biggest program.
    #[derive(Default)]
    struct Group {
        swapped: u64,
        biggest: u64,
        name: String,
    }
    let mut apps: HashMap<String, Usage> = HashMap::new();
    let mut groups: HashMap<&str, Group> = HashMap::new();
    for process in processes.values() {
        // Python's multiprocessing starts workers with inline code, which says
        // nothing about the job. They belong to the script that started them.
        let mut name = &process.name;
        let mut parent = process.parent;
        let mut hops = 0;
        while process.worker && hops < 4 {
            match processes.get(&parent) {
                Some(next) => {
                    name = &next.name;
                    if !next.worker {
                        break;
                    }
                    parent = next.parent;
                }
                None => break,
            }
            hops += 1;
        }
        let slot = apps.entry(name.clone()).or_default();
        slot.processes += 1;
        slot.bytes += process.bytes;
        slot.swapped += process.swapped;

        let group = groups.entry(process.cgroup.as_str()).or_default();
        group.swapped += process.swapped;
        if group.name.is_empty() || process.bytes + process.swapped > group.biggest {
            group.biggest = process.bytes + process.swapped;
            group.name = name.clone();
        }
    }

    // Shared memory that was swapped out is in no process's VmSwap. Only the
    // cgroup knows about it, and it can be gigabytes.
    for (cgroup, group) in groups {
        if cgroup.len() < 2 {
            continue;
        }
        let total = read_trim(format!("/sys/fs/cgroup{cgroup}/memory.swap.current"))
            .and_then(|value| value.parse::<u64>().ok())
            .unwrap_or(0);
        if let Some(slot) = apps.get_mut(&group.name) {
            slot.swapped += total.saturating_sub(group.swapped);
        }
    }

    let mut list: Vec<MemoryApp> = apps
        .into_iter()
        .map(|(name, usage)| {
            let compressed_bytes = (usage.swapped as f64 * swap_cost) as u64;
            MemoryApp {
                name,
                processes: usage.processes,
                bytes: usage.bytes + compressed_bytes,
                compressed_bytes,
            }
        })
        .filter(|app| app.bytes >= MIN_APP_BYTES)
        .collect();
    list.sort_by(|left, right| {
        right
            .bytes
            .cmp(&left.bytes)
            .then(left.name.cmp(&right.name))
    });
    list.truncate(TOP_APPS);
    list
}

/// The app ID in a Flatpak cgroup such as
/// `…/app-flatpak-org.vinegarhq.Vinegar-1303204731.scope`.
fn flatpak_id(cgroup: &str) -> Option<&str> {
    let scope = cgroup.rsplit('/').next()?;
    let rest = scope.strip_prefix("app-flatpak-")?.strip_suffix(".scope")?;
    rest.rsplit_once('-').map(|(id, _)| id)
}

/// The name in the app's menu entry, or the last part of its ID.
fn flatpak_name(id: &str) -> String {
    let home = std::env::var("HOME").unwrap_or_default();
    [
        format!("{home}/.local/share/flatpak"),
        "/var/lib/flatpak".to_string(),
    ]
    .iter()
    .find_map(|root| {
        fs::read_to_string(format!("{root}/exports/share/applications/{id}.desktop")).ok()
    })
    .and_then(|entry| {
        entry
            .lines()
            .find_map(|line| line.strip_prefix("Name="))
            .map(|name| name.trim().to_string())
    })
    .unwrap_or_else(|| id.rsplit('.').next().unwrap_or(id).to_string())
}

fn is_worker(args: &[String]) -> bool {
    args.iter().any(|arg| arg.contains("multiprocessing."))
}

fn status_kilobytes(status: &str, key: &str) -> u64 {
    status
        .lines()
        .find_map(|line| line.strip_prefix(key))
        .and_then(|rest| rest.split_whitespace().next())
        .and_then(|value| value.parse().ok())
        .unwrap_or(0)
}

/// The name people know a process by. The kernel cuts `comm` to 15 letters, so
/// the executable's name comes first. Scripts run under an interpreter are
/// named after the script, because "python" alone says nothing.
fn app_name(exe: &str, comm: &str, args: &[String]) -> String {
    let program = exe
        .trim_end_matches(" (deleted)")
        .rsplit('/')
        .next()
        .filter(|name| !name.is_empty())
        .unwrap_or(comm);

    let interpreter = ["python", "node", "ruby", "perl", "bun", "deno"]
        .into_iter()
        .find(|name| program.starts_with(name));
    let Some(interpreter) = interpreter else {
        return program.to_string();
    };

    let mut rest = args.iter().skip(1);
    while let Some(arg) = rest.next() {
        if arg == "-c" {
            // The next argument is code, not a file name.
            rest.next();
            return format!("{interpreter} -c");
        } else if arg == "-m" {
            if let Some(module) = rest.next() {
                return format!("{module} ({interpreter})");
            }
        } else if !arg.starts_with('-') {
            let script = arg.rsplit('/').next().unwrap_or(arg);
            return format!("{script} ({interpreter})");
        }
    }
    interpreter.to_string()
}

fn parse_meminfo(contents: &str) -> Option<MemoryState> {
    let mut total = None;
    let mut available = None;
    let mut free = None;
    let mut swap_total = None;
    let mut swap_free = None;

    for line in contents.lines() {
        let Some((key, rest)) = line.split_once(':') else {
            continue;
        };
        let Some(value) = rest
            .split_whitespace()
            .next()
            .and_then(|value| value.parse::<u64>().ok())
        else {
            continue;
        };
        let bytes = value.saturating_mul(1024);
        match key {
            "MemTotal" => total = Some(bytes),
            "MemAvailable" => available = Some(bytes),
            "MemFree" => free = Some(bytes),
            "SwapTotal" => swap_total = Some(bytes),
            "SwapFree" => swap_free = Some(bytes),
            _ => {}
        }
    }

    let total = total?;
    if total == 0 {
        return None;
    }
    let available = available.or(free).unwrap_or(0).min(total);
    let swap_total = swap_total.unwrap_or(0);
    let swap_free = swap_free.unwrap_or(0).min(swap_total);

    Some(MemoryState {
        total_bytes: total,
        used_bytes: total.saturating_sub(available),
        available_bytes: available,
        swap_total_bytes: swap_total,
        swap_used_bytes: swap_total.saturating_sub(swap_free),
    })
}

fn read_storage() -> Vec<StorageVolume> {
    let Ok(contents) = fs::read_to_string("/proc/self/mounts") else {
        return Vec::new();
    };

    let mut seen = HashSet::new();
    let mut volumes = Vec::new();

    for line in contents.lines() {
        let mut fields = line.split_whitespace();
        let (Some(device), Some(mount), Some(fstype)) =
            (fields.next(), fields.next(), fields.next())
        else {
            continue;
        };
        if !REAL_FILESYSTEMS.contains(&fstype) || !seen.insert(device.to_string()) {
            continue;
        }

        let mount = unescape_mount(mount);
        let Some((total, used, free)) = statvfs(&mount) else {
            continue;
        };
        if total < MIN_VOLUME_BYTES {
            continue;
        }

        volumes.push(StorageVolume {
            name: volume_name(&mount),
            mount,
            total_bytes: total,
            used_bytes: used,
            free_bytes: free,
        });
    }

    volumes.sort_by(|left, right| {
        volume_rank(&left.mount)
            .cmp(&volume_rank(&right.mount))
            .then_with(|| left.mount.cmp(&right.mount))
    });
    volumes
}

fn statvfs(mount: &str) -> Option<(u64, u64, u64)> {
    let path = std::ffi::CString::new(mount).ok()?;
    let mut stats: libc::statvfs = unsafe { std::mem::zeroed() };
    // SAFETY: `path` is a valid NUL-terminated mount path and `stats` points
    // to writable stack memory owned by this function.
    if unsafe { libc::statvfs(path.as_ptr(), &mut stats) } != 0 {
        return None;
    }

    let block = if stats.f_frsize > 0 {
        stats.f_frsize
    } else {
        stats.f_bsize
    } as u64;
    let total = (stats.f_blocks as u64).saturating_mul(block);
    let free = (stats.f_bavail as u64).saturating_mul(block);
    let used = (stats.f_blocks as u64)
        .saturating_sub(stats.f_bfree as u64)
        .saturating_mul(block);
    Some((total, used, free))
}

fn volume_name(mount: &str) -> String {
    match mount {
        "/" => "System".to_string(),
        "/home" => "Home".to_string(),
        other => other
            .trim_end_matches('/')
            .rsplit('/')
            .next()
            .filter(|name| !name.is_empty())
            .unwrap_or(other)
            .to_string(),
    }
}

fn volume_rank(mount: &str) -> u8 {
    match mount {
        "/" => 0,
        "/home" => 1,
        _ => 2,
    }
}

fn unescape_mount(value: &str) -> String {
    let bytes = value.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut index = 0;

    while index < bytes.len() {
        if bytes[index] == b'\\' && index + 3 < bytes.len() {
            let digits = &bytes[index + 1..index + 4];
            if digits.iter().all(|digit| (b'0'..=b'7').contains(digit)) {
                let code = digits
                    .iter()
                    .fold(0u16, |value, digit| value * 8 + u16::from(*digit - b'0'));
                out.push(code as u8);
                index += 4;
                continue;
            }
        }
        out.push(bytes[index]);
        index += 1;
    }

    String::from_utf8_lossy(&out).into_owned()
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

#[cfg(test)]
mod tests {
    #[test]
    fn parses_meminfo_into_bytes() {
        let memory = super::parse_meminfo(
            "MemTotal:       16384000 kB\n\
             MemFree:         2048000 kB\n\
             MemAvailable:    8192000 kB\n\
             SwapTotal:       2097152 kB\n\
             SwapFree:        1048576 kB\n",
        )
        .expect("meminfo parses");

        assert_eq!(memory.total_bytes, 16_384_000 * 1024);
        assert_eq!(memory.available_bytes, 8_192_000 * 1024);
        assert_eq!(memory.used_bytes, (16_384_000 - 8_192_000) * 1024);
        assert_eq!(memory.swap_total_bytes, 2_097_152 * 1024);
        assert_eq!(memory.swap_used_bytes, 1_048_576 * 1024);
    }

    #[test]
    fn falls_back_to_memfree_when_memavailable_is_missing() {
        let memory = super::parse_meminfo(
            "MemTotal: 1000 kB\n\
             MemFree: 250 kB\n",
        )
        .expect("meminfo parses");
        assert_eq!(memory.available_bytes, 250 * 1024);
        assert_eq!(memory.used_bytes, 750 * 1024);
    }

    #[test]
    fn swapped_memory_costs_what_its_compressed_copy_takes() {
        assert_eq!(super::swap_cost(500, 1000), 0.5);
        assert_eq!(super::swap_cost(0, 1000), 0.0);
        assert_eq!(super::swap_cost(500, 0), 0.0);
        assert_eq!(super::swap_cost(2000, 1000), 1.0);
    }

    #[test]
    fn finds_the_flatpak_app_behind_a_cgroup() {
        assert_eq!(
            super::flatpak_id("/user.slice/app-org.a.B.slice/app-flatpak-org.my-co.App-1303.scope"),
            Some("org.my-co.App")
        );
        assert_eq!(super::flatpak_id("/user.slice/app-org.a.B-12.scope"), None);
        assert_eq!(super::flatpak_id(""), None);
        assert_eq!(
            super::flatpak_name("org.example.NotInstalled"),
            "NotInstalled"
        );
    }

    #[test]
    fn listed_memory_adds_up_to_the_memory_in_use() {
        let state = super::read_resources();
        let used = state.memory.expect("this machine has memory").used_bytes;
        let listed: u64 = state.top_memory.iter().map(|app| app.bytes).sum();
        let sum = listed + state.graphics_bytes + state.other_bytes;
        assert!(sum >= used);
        assert!(state
            .top_memory
            .iter()
            .all(|app| app.compressed_bytes <= app.bytes));
        println!(
            "used {used} listed {listed} graphics {} other {}",
            state.graphics_bytes, state.other_bytes
        );
        for app in &state.top_memory {
            println!(
                "{:>6} MB ({:>5} compressed) {:>3} {}",
                app.bytes >> 20,
                app.compressed_bytes >> 20,
                app.processes,
                app.name
            );
        }
    }

    #[test]
    fn names_pci_devices_the_way_people_say_them() {
        let lspci = r#"01:00.0 "VGA compatible controller" "NVIDIA Corporation" "GA107M [GeForce RTX 3050 Mobile]" -ra1 -p00 "ASUSTeK Computer Inc." "Device 11dc"
02:00.0 "Ethernet controller" "Realtek Semiconductor Co., Ltd." "RTL8111/8168/8211/8411 PCI Express Gigabit Ethernet Controller" -r15 -p00 "ASUSTeK Computer Inc." "Device 208f"
03:00.0 "Network controller" "MEDIATEK Corp." "MT7921 802.11ax PCIe Wireless Network Adapter [Filogic 330]" -p00 "AzureWave" "Device 4680"
05:00.0 "VGA compatible controller" "Advanced Micro Devices, Inc. [AMD/ATI]" "Renoir [Radeon Vega Series / Radeon Vega Mobile Series]" -rc6 -p00 "ASUSTeK Computer Inc." "Device 11dc"
00:00.0 "Host bridge" "Advanced Micro Devices, Inc. [AMD]" "Renoir/Cezanne Root Complex" -p00 "" """#;

        assert_eq!(
            super::pci_devices(lspci, &["VGA compatible controller"]),
            vec![
                "NVIDIA GeForce RTX 3050 Mobile",
                "AMD Radeon Vega Series / Radeon Vega Mobile Series"
            ]
        );
        assert_eq!(
            super::pci_devices(lspci, &["Network controller", "Ethernet controller"]),
            vec![
                "Realtek RTL8111/8168/8211/8411 PCI Express Gigabit Ethernet Controller",
                "MediaTek MT7921 802.11ax PCIe Wireless Network Adapter [Filogic 330]"
            ]
        );
    }

    #[test]
    fn names_programs_the_way_people_know_them() {
        let args = |list: &[&str]| list.iter().map(|arg| arg.to_string()).collect::<Vec<_>>();

        assert_eq!(
            super::app_name(
                "/opt/spotify/spotify",
                "spotify",
                &args(&["/opt/spotify/spotify"])
            ),
            "spotify"
        );
        assert_eq!(
            super::app_name(
                "/usr/lib/webkit2gtk-4.1/WebKitWebProcess",
                "WebKitWebProces",
                &[]
            ),
            "WebKitWebProcess"
        );
        assert_eq!(
            super::app_name(
                "/usr/bin/python3.12",
                "python3",
                &args(&["python3", "-I", "/home/peon/MOR/train.py", "--fast"])
            ),
            "train.py (python)"
        );
        assert_eq!(
            super::app_name(
                "/usr/bin/python3.12",
                "python3",
                &args(&["python3", "-m", "http.server"])
            ),
            "http.server (python)"
        );
        assert_eq!(
            super::app_name("/usr/bin/python3.12", "python3", &args(&["python3"])),
            "python"
        );
        assert_eq!(super::app_name("", "kworker", &[]), "kworker");
        assert_eq!(
            super::app_name(
                "/usr/bin/python3.12",
                "python3",
                &args(&[
                    "python3",
                    "-c",
                    "from multiprocessing.spawn import spawn_main; spawn_main(x, {'k': 13})"
                ])
            ),
            "python -c"
        );
        assert!(super::is_worker(&args(&[
            "python3",
            "-c",
            "from multiprocessing.spawn import spawn_main"
        ])));
        assert!(!super::is_worker(&args(&["python3", "train.py"])));
    }

    #[test]
    fn reads_memory_lines_from_proc_status() {
        let status = "Name:\tx\nRssAnon:\t  1234 kB\nRssFile:\t 99 kB\nRssShmem:\t   66 kB\n";
        assert_eq!(super::status_kilobytes(status, "RssAnon:"), 1234);
        assert_eq!(super::status_kilobytes(status, "RssShmem:"), 66);
        assert_eq!(super::status_kilobytes(status, "Missing:"), 0);
    }

    #[test]
    fn tidies_cpu_names() {
        assert_eq!(
            super::tidy_cpu_name("Intel(R) Core(TM) i7-1165G7   @ 2.80GHz"),
            "Intel Core i7-1165G7 @ 2.80GHz"
        );
    }

    #[test]
    fn unescapes_mount_paths() {
        assert_eq!(
            super::unescape_mount("/run/media/My\\040Disk"),
            "/run/media/My Disk"
        );
        assert_eq!(super::unescape_mount("/mnt/plain"), "/mnt/plain");
    }

    #[test]
    fn names_volumes_for_the_ui() {
        assert_eq!(super::volume_name("/"), "System");
        assert_eq!(super::volume_name("/home"), "Home");
        assert_eq!(super::volume_name("/run/media/peon/USB"), "USB");
    }
}
