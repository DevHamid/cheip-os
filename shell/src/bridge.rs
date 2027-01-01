//! Cheip Bridge: an Android app as one process of ours, with no
//! second system behind it. The Android side is Android Translation Layer (ART
//! and the Android calls on plain Linux, from Alpine): an app starts like a
//! Linux app from the Store, in the same sandbox, and nothing runs when none
//! is open. The engine comes with the first app (from the Store or an APK in
//! Files); apps that need Google Play services or a call that is still
//! missing do not start.
//!
//! Each app is "linux.bridge.<package>" for the shell, so its home, its
//! permissions and its removal are those of the Store's Linux apps.

use std::io::Read;
use std::path::{Path, PathBuf};

const PREFIX: &str = "linux.bridge.";
const ENGINE: &str = "/usr/bin/android-translation-layer";

/// The engine is on the phone: the switch in Settings is on
pub fn on() -> bool {
    Path::new(ENGINE).exists()
}

/// This Cheip OS came with a newer engine than the one on the phone
pub fn stale() -> bool {
    let arch = if cfg!(target_arch = "aarch64") { "aarch64" } else { "armv7" };
    match std::fs::read(format!("/usr/share/cheip/bridge/{arch}.list")) {
        Ok(new) => std::fs::read("/var/lib/cheip/bridge.list").map(|old| old != new).unwrap_or(true),
        Err(_) => false,
    }
}

/// After an update of Cheip OS the engine follows, over Wi-Fi, when no app of
/// it is open. Called once at start
pub fn follow_update() {
    std::thread::spawn(|| {
        std::thread::sleep(std::time::Duration::from_secs(180));
        while on() && stale() {
            #[cfg(feature = "native")]
            let busy = crate::ctl_wl::app_pids().iter().any(|(a, _)| is(a));
            #[cfg(not(feature = "native"))]
            let busy = false;
            if !busy && crate::system::wifi_connected() && ensure().is_ok() && !stale() {
                eprintln!("bridge: engine updated");
                return;
            }
            std::thread::sleep(std::time::Duration::from_secs(3600));
        }
    });
}

/// The engine, downloaded when it is not there yet (minutes: never on the
/// interface's thread)
pub fn ensure() -> Result<(), String> {
    static ONE: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _one = ONE.lock().unwrap_or_else(|e| e.into_inner());
    if !on() || stale() {
        crate::system::helper(&["bridge", "add"]);
    }
    if on() { Ok(()) } else { Err(crate::i18n::tr("What Android apps need could not be downloaded. Check the Wi-Fi and try again")) }
}

pub fn is(id: &str) -> bool {
    id.starts_with(PREFIX)
}

pub fn shell_id(package: &str) -> String {
    format!("{PREFIX}{package}")
}

/// A package name as Android allows it: it becomes a folder name
fn valid(package: &str) -> bool {
    package.contains('.')
        && !package.starts_with('.')
        && !package.contains("..")
        && package.len() < 200
        && package.chars().all(|c| c.is_ascii_alphanumeric() || c == '.' || c == '_')
}

/// Every app's APK, name and icon, out of the app's own reach
fn root() -> Option<PathBuf> {
    Some(PathBuf::from(std::env::var_os("HOME")?).join(".local/share/cheip-bridge"))
}

fn dir(id: &str) -> Option<PathBuf> {
    let package = id.strip_prefix(PREFIX).filter(|p| valid(p))?;
    Some(root()?.join(package))
}

/// The processor's own native code, or none at all: there is no 32-bit side
/// on a 64-bit phone here
pub fn runs_here(abis: &[String]) -> bool {
    let want: &[&str] = if cfg!(target_arch = "aarch64") {
        &["arm64-v8a"]
    } else if cfg!(target_arch = "arm") {
        &["armeabi-v7a", "armeabi"]
    } else if cfg!(target_arch = "x86") {
        &["x86"]
    } else {
        &["x86_64"]
    };
    abis.is_empty() || abis.iter().any(|a| want.contains(&a.as_str()))
}

/// How good a picture of the APK is as the app's icon: launcher icons first,
/// then the densest one that is not a layer of an adaptive icon
fn icon_rank(name: &str) -> Option<i32> {
    let n = name.to_lowercase();
    let file = n.rsplit('/').next()?;
    if !n.starts_with("res/") || !(file.ends_with(".png") || file.ends_with(".webp")) || file.contains("foreground") || file.contains("background") || file.contains("monochrome") {
        return None;
    }
    let kind = if file.starts_with("ic_launcher.") { 300 } else if file.starts_with("ic_launcher") { 200 } else if n.contains("mipmap") { 150 } else if file.starts_with("icon.") || file.starts_with("app_icon") { 100 } else { return None };
    let dense = ["ldpi", "mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"].iter().rposition(|d| n.contains(&format!("-{d}"))).map(|i| i as i32).unwrap_or(0);
    Some(kind + dense * 10)
}

fn icon_of(apk: &Path) -> Option<image::DynamicImage> {
    let mut zip = zip::ZipArchive::new(std::fs::File::open(apk).ok()?).ok()?;
    let best = zip.file_names().filter_map(|n| n.ok().map(|n| n.to_string())).filter_map(|n| icon_rank(&n).map(|r| (r, n))).max()?.1;
    let mut buf = Vec::new();
    zip.by_name(&best).ok()?.take(4 << 20).read_to_end(&mut buf).ok()?;
    let img = image::load_from_memory(&buf).ok()?;
    (img.width() >= 24 && img.width() <= 2048 && img.height() <= 2048).then(|| img.thumbnail(192, 192))
}

/// Copy the APK in, with its name and icon: it is on the home from then on.
/// Again on an app that is there: an update, its data stays
pub fn install(apk: &Path) -> Result<(), String> {
    install_set(apk, &[], "")
}

/// The same for an app in several files, as Google Play gives them (the
/// language, the processor and the screen on their own), and for one that an
/// app store in here installed (`from`: which, and when)
fn install_set(apk: &Path, splits: &[PathBuf], from: &str) -> Result<(), String> {
    let info = crate::apk::read(apk)?;
    if !valid(&info.package) {
        return Err(crate::i18n::tr("This app has a name Cheip OS cannot use."));
    }
    if !runs_here(&info.abis) {
        return Err(crate::i18n::tr("This app has no code for this phone's processor."));
    }
    let d = dir(&shell_id(&info.package)).ok_or("No home folder")?;
    std::fs::create_dir_all(&d).map_err(|e| e.to_string())?;
    // whole or not at all: a full disk leaves the old version in place
    let part = d.join("app.part");
    if let Err(e) = std::fs::copy(apk, &part).and_then(|_| std::fs::rename(&part, d.join("app.apk"))) {
        let _ = std::fs::remove_file(&part);
        return Err(e.to_string());
    }
    let parts = d.join("splits");
    let _ = std::fs::remove_dir_all(&parts);
    if !splits.is_empty() {
        std::fs::create_dir_all(&parts).map_err(|e| e.to_string())?;
        for s in splits {
            std::fs::copy(s, parts.join(s.file_name().unwrap_or_default())).map_err(|e| e.to_string())?;
        }
    }
    // as Android finds it; by the name of its file when that gives nothing
    match crate::apk::icon(apk) {
        Some(crate::apk_res::Icon::Svg(s)) => {
            let _ = std::fs::remove_file(d.join("icon.png"));
            let _ = std::fs::write(d.join("icon.svg"), s);
        }
        Some(crate::apk_res::Icon::Bitmap(i)) => {
            let _ = std::fs::remove_file(d.join("icon.svg"));
            let _ = i.save(d.join("icon.png"));
        }
        None => {
            if let Some(i) = icon_of(apk).or_else(|| splits.iter().find_map(|s| icon_of(s))) {
                let _ = i.save(d.join("icon.png"));
            }
        }
    }
    let _ = std::fs::write(d.join("code"), info.version_code.to_string());
    let _ = if from.is_empty() { std::fs::remove_file(d.join("from")) } else { std::fs::write(d.join("from"), from) };
    // the name last: an app without one is not listed
    std::fs::write(d.join("name"), info.label.trim()).map_err(|e| e.to_string())
}

/// Installed apps for the home: (shell id, name, icon)
pub fn installed_apps() -> Vec<(String, String, Option<PathBuf>)> {
    if !on() {
        return Vec::new();
    }
    let mut v: Vec<_> = root()
        .and_then(|r| std::fs::read_dir(r).ok())
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| {
            let package = e.file_name().to_string_lossy().to_string();
            let name = std::fs::read_to_string(e.path().join("name")).ok()?;
            valid(&package).then(|| (shell_id(&package), if name.is_empty() { package } else { name }, ["icon.png", "icon.svg"].iter().map(|i| e.path().join(i)).find(|p| p.exists())))
        })
        .collect();
    v.sort();
    v
}

pub fn installed(package: &str) -> bool {
    dir(&shell_id(package)).is_some_and(|d| d.join("name").exists())
}

/// Every installed package with its versionCode, for the Store's updates
pub fn versions() -> Vec<(String, u64)> {
    installed_apps()
        .into_iter()
        .filter_map(|(id, ..)| {
            let code = std::fs::read_to_string(dir(&id)?.join("code")).ok().and_then(|c| c.trim().parse().ok()).unwrap_or(0);
            Some((id[PREFIX.len()..].to_string(), code))
        })
        .collect()
}

/// (name, bytes) of every app, the biggest first: its APK and its own home.
/// Reads folders: on a thread
pub fn sizes() -> Vec<(String, u64)> {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_default().join(".local/share/cheip-apps");
    let mut v: Vec<(String, u64)> = installed_apps().into_iter().map(|(id, name, _)| (name, dir(&id).map(|d| crate::files::dir_size(&d)).unwrap_or(0) + crate::files::dir_size(&home.join(&id)))).collect();
    v.sort_by(|a, b| b.1.cmp(&a.1));
    v
}

/// Not opened yet since it came: its code is compiled at that start
/// How much of the engine is here while it is being downloaded, 0 to 1
pub fn progress() -> f32 {
    let arch = if cfg!(target_arch = "aarch64") { "aarch64" } else { "armv7" };
    let list = std::fs::read_to_string(format!("/usr/share/cheip/bridge/{arch}.list")).unwrap_or_default();
    let total: u64 = list.lines().filter_map(|l| l.split_whitespace().nth(2)?.parse::<u64>().ok()).sum();
    let got: u64 = std::fs::read_dir("/var/cache/cheip-bridge").into_iter().flatten().flatten().filter_map(|e| Some(e.metadata().ok()?.len())).sum();
    if total == 0 { 0.0 } else { (got as f32 / total as f32).min(1.0) }
}

/// Before an app starts: the engine has one Android base for all of them, the
/// copy an app made for itself before 0.6.51 (68 MB) goes
pub fn tidy(own: &Path) {
    let isa = if cfg!(target_arch = "aarch64") { "arm64" } else { "arm" };
    if Path::new("/usr/lib/java/dex/art/oat").join(isa).join("boot.art").exists() {
        for f in std::fs::read_dir(own.join(".cache/art").join(isa)).into_iter().flatten().flatten() {
            if f.file_name().to_string_lossy().contains("@oat@boot") {
                let _ = std::fs::remove_file(f.path());
            }
        }
    }
}

pub fn first_start(id: &str) -> bool {
    is(id) && std::env::var_os("HOME").map(PathBuf::from).is_some_and(|h| !h.join(".local/share/cheip-apps").join(id).join(".cache").exists())
}

pub fn name(id: &str) -> Option<String> {
    std::fs::read_to_string(dir(id)?.join("name")).ok()
}

/// The command that opens it. Its data goes in the app's own home
pub fn command(id: &str) -> Option<Vec<String>> {
    let d = dir(id)?;
    let apk = d.join("app.apk");
    if !on() || !apk.exists() {
        return None;
    }
    let mut v = vec![ENGINE.to_string()];
    if let Some(u) = LINK.lock().unwrap_or_else(|e| e.into_inner()).take_if(|l| l.0 == id) {
        v.push(format!("--uri={}", u.1));
    }
    // the size from the first moment: an app that starts in a bigger window
    // chooses its layout for tablets (F-Droid)
    let size = SIZE.load(std::sync::atomic::Ordering::Relaxed);
    if size > 0 {
        v.extend(["-w".to_string(), (size >> 16).to_string(), "-h".to_string(), (size & 0xffff).to_string()]);
    }
    // its code is only prepared, not compiled whole: a start of seconds and not
    // of a minute, and what the app uses most is compiled while it runs
    v.extend(["-X", "-Xcompiler-option", "-X", "--compiler-filter=quicken"].map(String::from));
    v.push(apk.to_string_lossy().to_string());
    let mut parts: Vec<String> = std::fs::read_dir(d.join("splits")).into_iter().flatten().flatten().map(|e| e.path().to_string_lossy().to_string()).collect();
    parts.sort();
    v.extend(parts);
    Some(v)
}

/// The room an app has on screen: width << 16 | height
pub static SIZE: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);

/// A link the app opens with at its next start: (shell id, link)
pub static LINK: std::sync::Mutex<Option<(String, String)>> = std::sync::Mutex::new(None);

/// The app stores that may put apps on the home: F-Droid, Aurora Store...
/// They install in their own folder, each app is taken from there. Any other
/// app that tries it stays with itself
const STORES: [&str; 6] = ["org.fdroid.fdroid", "org.fdroid.basic", "com.aurora.store", "com.looker.droidify", "com.machiav3lli.fdroid", "dev.imranr.obtainium.fdroid"];

fn store_folder(store: &str) -> Option<PathBuf> {
    Some(PathBuf::from(std::env::var_os("HOME")?).join(".local/share/cheip-apps").join(shell_id(store)).join(".local/share/android_translation_layer/_installed_apks_"))
}

/// While an app store is open: what it installs comes on the home as an app
/// of its own, what it removes goes. Ends with the store
#[cfg(feature = "native")]
pub fn watch_store(id: &str) {
    let Some(store) = id.strip_prefix(PREFIX).and_then(|p| STORES.iter().find(|s| **s == p)).copied() else { return };
    let id = id.to_string();
    std::thread::spawn(move || {
        let Some(folder) = store_folder(store) else { return };
        let mut before: Vec<(String, u64, u64)> = Vec::new();
        loop {
            std::thread::sleep(std::time::Duration::from_secs(3));
            let open = crate::ctl_wl::app_pids().iter().any(|(a, _)| *a == id);
            let now = apks_in(&folder);
            for (package, size, time) in &now {
                // twice the same: it is whole
                let whole = before.contains(&(package.clone(), *size, *time));
                let from = format!("{store} {time}");
                if package == store || !whole || from_of(package).as_deref() == Some(from.as_str()) {
                    continue;
                }
                let apk = folder.join(format!("{package}.apk"));
                let mut parts: Vec<PathBuf> = std::fs::read_dir(folder.join(format!("{package}.apk.splits"))).into_iter().flatten().flatten().map(|e| e.path()).collect();
                parts.sort();
                match install_set(&apk, &parts, &from) {
                    Ok(()) => installed_by(store, package),
                    Err(e) => {
                        eprintln!("bridge: {package} from {store}: {e}");
                        crate::controller::toast_any(&e);
                        // not again and again: until the file changes
                        if let Some(d) = dir(&shell_id(package)).filter(|d| d.exists()) {
                            let _ = std::fs::write(d.join("from"), &from);
                        }
                    }
                }
            }
            // gone in the store (it asked there): gone here
            if open && folder.is_dir() && installed(store) {
                for (gone, _) in versions() {
                    if from_of(&gone).is_some_and(|f| f.split(' ').next() == Some(store)) && !folder.join(format!("{gone}.apk")).exists() {
                        crate::ctl_store::uninstall_bridge(&shell_id(&gone));
                    }
                }
            }
            if !open && before == now {
                return;
            }
            before = now;
        }
    });
}

#[cfg(feature = "native")]
fn installed_by(store: &str, package: &str) {
    let id = shell_id(package);
    let (app, by) = (name(&id).unwrap_or_default(), name(&shell_id(store)).unwrap_or_default());
    crate::controller::work_notif(&id, "store", &app, &crate::i18n::trf("Installed by %1. Find it on the home screen", &[&by]), None);
    let _ = slint::invoke_from_event_loop(|| {
        let (Some(ui), Some(st)) = (crate::controller::ui_handle(), crate::controller::shared()) else { return };
        if let Ok(s) = st.try_borrow() {
            crate::controller::push_apps(&ui, &s);
        };
    });
}

/// Who installed it and when, for one that came from an app store in here
fn from_of(package: &str) -> Option<String> {
    std::fs::read_to_string(dir(&shell_id(package))?.join("from")).ok()
}

/// The APKs of a folder: (package, size, when it changed)
fn apks_in(folder: &Path) -> Vec<(String, u64, u64)> {
    let mut v: Vec<_> = std::fs::read_dir(folder)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| {
            let package = e.file_name().to_string_lossy().strip_suffix(".apk").filter(|p| valid(p))?.to_string();
            // a link could lead out of the app's folder
            let m = std::fs::symlink_metadata(e.path()).ok().filter(|m| m.is_file())?;
            let time = m.modified().ok()?.duration_since(std::time::UNIX_EPOCH).ok()?.as_secs();
            Some((package, m.len(), time))
        })
        .collect();
    v.sort();
    v
}

/// The APK's folder as the app sees it: to read, not to change
pub fn binds(id: &str) -> Vec<String> {
    match dir(id) {
        Some(d) => {
            let d = d.to_string_lossy().to_string();
            vec!["--ro-bind".into(), d.clone(), d]
        }
        None => Vec::new(),
    }
}

/// The window's app_id is the package's name
pub fn matches_app_id(lower: &str) -> Option<String> {
    installed_apps().into_iter().map(|a| a.0).find(|id| id[PREFIX.len()..].to_lowercase() == lower)
}

/// The app's files here; its own home goes with the Store apps' ones
pub fn forget(id: &str) -> bool {
    // the app store it came from sees it go too, and does not bring it back
    if let Some((package, store)) = id.strip_prefix(PREFIX).and_then(|p| Some((p, from_of(p)?))) {
        if let Some(f) = store.split(' ').next().filter(|s| STORES.contains(s)).and_then(store_folder) {
            let _ = std::fs::remove_file(f.join(format!("{package}.apk")));
            let _ = std::fs::remove_dir_all(f.join(format!("{package}.apk.splits")));
        }
    }
    dir(id).is_some_and(|d| std::fs::remove_dir_all(&d).is_ok() || !d.exists())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_that_are_folders() {
        assert!(valid("org.happysanta.gd"));
        for bad in ["", "app", "../etc", "a..b", ".a.b", "a/b.c", "a b.c"] {
            assert!(!valid(bad), "{bad}");
        }
        assert!(is("linux.bridge.org.a.b") && !is("linux.amberol"));
        assert!(dir("linux.bridge.../x").is_none());
    }

    #[test]
    fn what_a_store_installed() {
        let d = std::env::temp_dir().join("cheip-bridge-test");
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(d.join("a.b.apk.splits")).unwrap();
        for n in ["a.b.apk", "x.apk", "note.txt"] {
            std::fs::write(d.join(n), "x").unwrap();
        }
        let _ = std::os::unix::fs::symlink("/etc/passwd", d.join("c.d.apk"));
        let v = apks_in(&d);
        assert_eq!(v.iter().map(|x| x.0.as_str()).collect::<Vec<_>>(), ["a.b"]);
        let _ = std::fs::remove_dir_all(&d);
    }

    #[test]
    fn the_best_icon() {
        let best = |l: &[&str]| l.iter().filter_map(|n| icon_rank(n).map(|r| (r, n.to_string()))).max().map(|x| x.1);
        assert_eq!(
            best(&["res/mipmap-mdpi-v4/ic_launcher.png", "res/mipmap-xxhdpi-v4/ic_launcher.png", "res/mipmap-xxxhdpi-v4/ic_launcher_foreground.png", "res/drawable/photo.png"]).as_deref(),
            Some("res/mipmap-xxhdpi-v4/ic_launcher.png")
        );
        assert_eq!(best(&["assets/ic_launcher.png", "res/a.png"]), None);
    }

    #[test]
    fn only_code_for_this_processor() {
        assert!(runs_here(&[]));
        assert!(!runs_here(&["mips".to_string()]));
    }
}
