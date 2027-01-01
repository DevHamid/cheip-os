//! Cheip Store: Android apps from a curated F-Droid list (catalog built by the
//! site workflow, scripts/store-catalog.py), the system apps that can be
//! removed and put back, the Linux apps for touch.

use std::cell::RefCell;
use std::collections::HashMap;
use std::io::{Read, Write};
use std::path::PathBuf;

use serde::Deserialize;
use slint::{ComponentHandle, Image, Model, ModelRc, SharedString, VecModel};

use crate::controller::{self, removed, FIXED_APPS, REMOVED, SYSTEM_APPS};
use crate::i18n::{tr, trf};
use crate::{AppWindow, StoreG, StoreItem};

const CATALOG: &str = "https://cheipstudio-cmyk.github.io/cheip-os/store/catalog.json";

#[derive(Deserialize, Clone, Default)]
struct App {
    id: String,
    name: String,
    #[serde(default)]
    summary: String,
    #[serde(default)]
    category: String,
    #[serde(default)]
    version: String,
    #[serde(default)]
    size: u64,
    apk: String,
    #[serde(default)]
    sha256: String,
    #[serde(default)]
    icon: String,
    #[serde(default)]
    description: String,
    #[serde(default)]
    author: String,
    #[serde(default)]
    license: String,
    #[serde(default)]
    shots: Vec<String>,
    /// Android versionCode of the catalog's APK (updates: newer than installed)
    #[serde(default)]
    code: u64,
    /// the file for 64-bit phones, when it is another one
    #[serde(default)]
    arm64: Option<Build>,
}

#[derive(Deserialize, Clone, Default)]
struct Build {
    version: String,
    code: u64,
    size: u64,
    apk: String,
    sha256: String,
}

/// Apps that are not on F-Droid and that nobody but their maker may hand out:
/// WhatsApp from its own site, Instagram Lite (no download of its own) from
/// Google Play through Aurora Store. Nothing of them is on our site
fn from_makers() -> Vec<App> {
    let app = |id: &str, name: &str, category: &str, summary: String, description: String, apk: &str, license: &str| App {
        id: id.into(),
        name: name.into(),
        category: category.into(),
        summary,
        description,
        apk: apk.into(),
        author: "Meta".into(),
        license: license.into(),
        ..Default::default()
    };
    let all = vec![
        app(
            "com.whatsapp",
            "WhatsApp",
            "Chat",
            tr("Messages and calls, from WhatsApp's own site"),
            tr("Downloaded from whatsapp.com, not from Cheip OS. It is not free software. It may ask to be linked to the WhatsApp of another phone instead of giving it a number. Calls and notifications with the app closed may not work."),
            WHATSAPP,
            "",
        ),
        app(
            "com.instagram.lite",
            "Instagram Lite",
            "Social",
            tr("From Google Play, through Aurora Store"),
            tr("Instagram gives this app only on Google Play: Aurora Store, which is free and needs no Google account, gets it from there. Install opens its page in Aurora Store: tap Install there and the app comes on the home."),
            PLAY,
            "",
        ),
    ];
    // WhatsApp's file for 32-bit processors still closes at its start
    all.into_iter().filter(|a| !(cfg!(target_arch = "arm") && a.id == "com.whatsapp")).collect()
}

const WHATSAPP: &str = "https://www.whatsapp.com/android/?lang=en";
const PLAY: &str = "market://details?id=";
const AURORA: &str = "com.aurora.store";

/// The address of the APK in WhatsApp's download page: it changes at every
/// visit. Only from their own servers
fn whatsapp_apk(page: &str) -> Option<String> {
    page.split(['"', '\'']).map(|u| u.replace("&amp;", "&").replace("\\/", "/").replace("\\u0026", "&")).find(|u| {
        let host = u.strip_prefix("https://").and_then(|r| r.split(['/', '?']).next()).unwrap_or("");
        (host.ends_with(".whatsapp.net") || host.ends_with(".whatsapp.com") || host.ends_with(".fbcdn.net")) && u.split('?').next().is_some_and(|p| p.ends_with(".apk"))
    })
}

impl App {
    /// With the file for this phone's processor
    fn here(mut self) -> App {
        if let (true, Some(b)) = (cfg!(target_arch = "aarch64"), self.arm64.take()) {
            self.version = b.version;
            self.code = b.code;
            self.size = b.size;
            self.apk = b.apk;
            self.sha256 = b.sha256;
        }
        self
    }
}

#[derive(Deserialize, Clone, Default)]
struct Catalog {
    apps: Vec<App>,
}

#[derive(Default)]
struct St {
    cat: Catalog,
    /// package -> (status text, progress 0..1)
    busy: HashMap<String, (String, f32)>,
    icons: HashMap<String, Image>,
    loaded: bool,
}

thread_local! {
    static ST: RefCell<St> = RefCell::new(St::default());
}

fn dir() -> PathBuf {
    let d = crate::media::cache_dir().join("store");
    let _ = std::fs::create_dir_all(&d);
    d
}

/// The Android apps on the phone: package and versionCode
fn installed() -> HashMap<String, u64> {
    crate::bridge::versions().into_iter().collect()
}

fn has_update(a: &App, inst: &HashMap<String, u64>) -> bool {
    a.code > 0 && inst.get(&a.id).is_some_and(|c| *c > 0 && a.code > *c)
}

/// One install at a time (1 GB of RAM): Install, Update and Update all queue here
static QUEUE: std::sync::Mutex<std::collections::VecDeque<App>> = std::sync::Mutex::new(std::collections::VecDeque::new());
static WORKER: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

fn enqueue(app: App) {
    {
        let mut q = QUEUE.lock().unwrap();
        if q.iter().any(|a| a.id == app.id) {
            return;
        }
        set_busy(&app.id, Some((tr("Waiting…"), 0.0)));
        q.push_back(app);
    }
    if WORKER.swap(true, std::sync::atomic::Ordering::SeqCst) {
        return;
    }
    std::thread::spawn(|| loop {
        let next = {
            let mut q = QUEUE.lock().unwrap();
            let n = q.pop_front();
            if n.is_none() {
                WORKER.store(false, std::sync::atomic::Ordering::SeqCst);
            }
            n
        };
        let Some(app) = next else { break };
        install_blocking(app);
    });
}

fn size_text(b: u64) -> String {
    if b >= 1 << 20 {
        format!("{:.0} MB", b as f64 / 1048576.0)
    } else {
        format!("{} KB", (b / 1024).max(1))
    }
}

/// Load the removed system apps from prefs (call at start)
pub fn load_prefs(prefs: &std::collections::BTreeMap<String, String>) {
    if let (Some(v), Ok(mut o)) = (prefs.get("optional_on"), controller::OPTIONAL_ON.lock()) {
        *o = v.split(',').filter(|s| !s.is_empty()).map(String::from).collect();
    }
    if let Some(v) = prefs.get("removed_apps") {
        if let Ok(mut r) = REMOVED.lock() {
            // a built-in app removed by an older version comes back (Clock)
            *r = v.split(',').filter(|s| !s.is_empty() && !FIXED_APPS.contains(s)).map(String::from).collect();
        }
    }
}

pub fn push(ui: &AppWindow) {
    let g = ui.global::<StoreG>();
    let inst = installed();
    ST.with(|st| {
        let st = st.borrow();
        let apps: Vec<StoreItem> = st
            .cat
            .apps
            .iter()
            .map(|a| {
                let (action, busy, progress) = match st.busy.get(&a.id) {
                    Some((t, p)) => (t.clone(), true, *p),
                    None if has_update(a, &inst) => ("Update".to_string(), false, 0.0),
                    None if inst.contains_key(&a.id) => ("Open".to_string(), false, 0.0),
                    None => ("Install".to_string(), false, 0.0),
                };
                let icon = st.icons.get(&a.id).cloned();
                StoreItem {
                    id: a.id.clone().into(),
                    glyph: SharedString::default(),
                    name: a.name.clone().into(),
                    summary: a.summary.clone().into(),
                    category: a.category.clone().into(),
                    version: a.version.clone().into(),
                    size: if a.size > 0 { size_text(a.size) } else { String::new() }.into(),
                    has_icon: icon.is_some(),
                    icon: icon.unwrap_or_default(),
                    action: action.into(),
                    busy,
                    progress,
                    fixed: false,
                }
            })
            .collect();
        // grouped by category (one heading each), in the catalog's order
        let mut apps = apps;
        let order: Vec<String> = {
            let mut o: Vec<String> = Vec::new();
            for a in &apps {
                if !o.contains(&a.category.to_string()) {
                    o.push(a.category.to_string());
                }
            }
            o
        };
        apps.sort_by_key(|a| order.iter().position(|c| c.as_str() == a.category.as_str()).unwrap_or(usize::MAX));
        // updates: installed apps with a newer version in the catalog (and
        // the ones updating right now, so the page keeps their progress)
        let ups: Vec<StoreItem> = apps
            .iter()
            .filter(|a| a.action.as_str() == "Update" || (a.busy && st.cat.apps.iter().any(|c| c.id == a.id.as_str() && has_update(c, &inst))))
            .cloned()
            .collect();
        g.set_updates(ModelRc::new(VecModel::from(ups)));
        // Linux apps: curated, from the system's repositories
        let ic = ui.global::<crate::Icons>();
        let glyph_for = |pkg: &str| match pkg {
            "amberol" => ic.get_music_f(),
            "foliate" => ic.get_doc_f(),
            "tuba" => ic.get_message_f(),
            "dialect" => ic.get_language_f(),
            "gnome-text-editor" => ic.get_edit_f(),
            "gnome-console" => ic.get_code_f(),
            "gnome-chess" => ic.get_star_f(),
            "loupe" => ic.get_picture_f(),
            "gnome-weather" => ic.get_sun_f(),
            "gnome-sudoku" => ic.get_keypad_f(),
            "gnome-mines" => ic.get_flag_f(),
            "warp" => ic.get_send_f(),
            "flare" | "dino" => ic.get_message_f(),
            "komikku" => ic.get_doc_f(),
            "solanum" => ic.get_timer_f(),
            _ => ic.get_code_f(),
        };
        let linux: Vec<StoreItem> = crate::linux_apps::CURATED
            .iter()
            .filter(|c| !c.hidden || crate::linux_apps::installed(c))
            .map(|c| {
                let id = crate::linux_apps::shell_id(c.pkg);
                let inst = crate::linux_apps::installed(c);
                let (action, busy, progress) = match st.busy.get(&id) {
                    Some((t, p)) => (t.clone(), true, *p),
                    None if inst => ("Open".to_string(), false, 0.0),
                    None => ("Install".to_string(), false, 0.0),
                };
                let icon = if inst { crate::linux_apps::icon(c).and_then(|p| slint::Image::load_from_path(&p).ok()) } else { None };
                StoreItem {
                    id: id.into(),
                    glyph: glyph_for(c.pkg),
                    name: c.name.into(),
                    summary: c.summary.into(),
                    category: c.category.into(),
                    version: SharedString::default(),
                    size: SharedString::default(),
                    has_icon: icon.is_some(),
                    icon: icon.unwrap_or_default(),
                    action: action.into(),
                    busy,
                    progress,
                    fixed: false,
                }
            })
            .collect();
        g.set_linux(ModelRc::new(VecModel::from(linux.clone())));
        // the open app page follows its row (progress, Open after install)
        if g.get_detail_open() {
            let cur = g.get_detail().id.to_string();
            if let Some(it) = apps.iter().chain(linux.iter()).find(|a| a.id.as_str() == cur) {
                g.set_detail(it.clone());
            }
        }
        g.set_apps(ModelRc::new(VecModel::from(apps)));
    });
    // Cheip apps: the ones not on the phone first (to add), then the rest.
    // Each has its own version; its update comes with Cheip OS
    let sys = ui.global::<crate::Sys>();
    let os_busy = sys.get_update_progress() >= 0.0;
    let os_p = sys.get_update_progress().max(0.0);
    let mut order: Vec<&(&str, &str, bool)> = SYSTEM_APPS.iter().filter(|a| removed(a.0)).collect();
    order.extend(SYSTEM_APPS.iter().filter(|a| !removed(a.0)));
    let system: Vec<StoreItem> = order.into_iter().filter(|a| controller::supported(a.0)).map(|(id, name, _)| sys_item(ui, id, name, os_busy, os_p)).collect();
    // their updates on the Updates page too, after the Android ones
    let mut ups: Vec<StoreItem> = g.get_updates().iter().collect();
    ups.extend(system.iter().filter(|a| a.action.as_str() == "Update" || (a.busy && crate::appinfo::update(&a.id[4..]).is_some())).cloned());
    g.set_updates(ModelRc::new(VecModel::from(ups)));
    if g.get_detail_open() {
        let cur = g.get_detail().id.to_string();
        if let Some(it) = system.iter().find(|a| a.id.as_str() == cur) {
            g.set_detail(it.clone());
        }
    }
    // search: Android, System and Linux apps together
    let q = g.get_query().to_lowercase();
    let hit = |a: &StoreItem| q.is_empty() || a.name.to_lowercase().contains(&q) || a.summary.to_lowercase().contains(&q) || a.category.to_lowercase().contains(&q);
    let results: Vec<StoreItem> = g.get_apps().iter().chain(system.iter().cloned()).chain(g.get_linux().iter()).filter(|a| hit(a)).collect();
    g.set_results(ModelRc::new(VecModel::from(results)));
    g.set_system(ModelRc::new(VecModel::from(system)));
}

/// One Cheip app as a Store row: Open, Install (not on the phone) or Update
fn sys_item(ui: &AppWindow, id: &str, name: &str, os_busy: bool, os_p: f32) -> StoreItem {
    let info = crate::appinfo::local(id);
    let up = crate::appinfo::update(id);
    let gone = removed(id);
    let (action, busy, progress) = if gone {
        ("Install", false, 0.0)
    } else if up.is_some() && os_busy {
        (if controller::apps_release() { "Updating" } else { "Updating with Cheip OS" }, true, os_p)
    } else if up.is_some() {
        ("Update", false, 0.0)
    } else {
        ("Open", false, 0.0)
    };
    let summary = info.about.split(". ").next().unwrap_or("").trim_end_matches('.').to_string();
    StoreItem {
        id: format!("sys:{id}").into(),
        glyph: controller::glyph(ui, id),
        name: name.into(),
        summary: summary.into(),
        category: if controller::OPTIONAL_APPS.contains(&id) { "System app" } else { "System app  ·  built in" }.into(),
        version: info.version.clone().into(),
        size: format!("v{}", up.as_ref().map(|u| format!("{} → {}", info.version, u.version)).unwrap_or(info.version)).into(),
        icon: Image::default(),
        has_icon: false,
        action: action.into(),
        busy,
        progress,
        fixed: FIXED_APPS.contains(&id),
    }
}

/// Pictures of a Cheip app for its Store page: rendered from the shell itself
/// at build time (/usr/share/cheip/shots, or CHEIP_SHOTS in the previews)
fn sys_shots(id: &str) -> Vec<Image> {
    let dir = std::env::var("CHEIP_SHOTS").unwrap_or_else(|_| "/usr/share/cheip/shots".into());
    (0..4)
        .filter_map(|i| {
            ["jpg", "png"].iter().find_map(|e| {
                let p = std::path::Path::new(&dir).join(format!("{id}-{i}.{e}"));
                p.exists().then(|| Image::load_from_path(&p).ok()).flatten()
            })
        })
        .collect()
}

/// Store: Check for updates, from a Cheip app's options
pub fn check_now(ui: &AppWindow) {
    ST.with(|st| st.borrow_mut().loaded = false);
    refresh(ui);
    controller::check_os_update(ui);
}

fn with_ui(f: impl FnOnce(&AppWindow) + Send + 'static) {
    let _ = slint::invoke_from_event_loop(move || {
        if let Some(ui) = controller::ui_handle() {
            f(&ui);
        }
    });
}

fn set_busy(id: &str, text: Option<(String, f32)>) {
    let id = id.to_string();
    with_ui(move |ui| {
        ST.with(|st| {
            let mut st = st.borrow_mut();
            match text {
                Some(t) => st.busy.insert(id, t),
                None => st.busy.remove(&id),
            };
        });
        push(ui);
    });
}

fn refresh(ui: &AppWindow) {
    push(ui);
    let g = ui.global::<StoreG>();
    if ST.with(|s| s.borrow().loaded) {
        return;
    }
    g.set_loading(true);
    let online = crate::perms::allowed("store", "net");
    std::thread::spawn(move || {
        let cat: Option<Catalog> = if !online { None } else { ureq::get(CATALOG).timeout(std::time::Duration::from_secs(20)).call().ok().and_then(|r| r.into_json().ok()) };
        let Some(mut cat) = cat else {
            with_ui(|ui| {
                let g = ui.global::<StoreG>();
                g.set_loading(false);
                g.set_state(tr("The Store needs the internet: connect to Wi-Fi").into());
            });
            return;
        };
        cat.apps = std::mem::take(&mut cat.apps).into_iter().map(App::here).chain(from_makers()).collect();
        // icons, cached on the card
        let mut icons: Vec<(String, PathBuf)> = Vec::new();
        for a in &cat.apps {
            if a.icon.is_empty() {
                continue;
            }
            // v2: small PNGs from the site (the old F-Droid files could be WebP)
            let p = dir().join(format!("{}-v2.png", a.id));
            if !p.exists() {
                if let Ok(r) = ureq::get(&a.icon).timeout(std::time::Duration::from_secs(15)).call() {
                    let mut buf = Vec::new();
                    if r.into_reader().take(2 << 20).read_to_end(&mut buf).is_ok() {
                        let _ = std::fs::write(&p, &buf);
                    }
                }
            }
            if p.exists() {
                icons.push((a.id.clone(), p));
            }
        }
        with_ui(move |ui| {
            ST.with(|st| {
                let mut st = st.borrow_mut();
                st.cat = cat;
                st.loaded = true;
                for (id, p) in icons {
                    match Image::load_from_path(&p) {
                        Ok(img) => {
                            st.icons.insert(id, img);
                        }
                        // unreadable: fetched again next time
                        Err(_) => {
                            let _ = std::fs::remove_file(&p);
                        }
                    }
                }
            });
            let g = ui.global::<StoreG>();
            g.set_loading(false);
            g.set_state("".into());
            push(ui);
        });
    });
}

/// A Linux app from the Store: apk through the helper, progress from apk's
/// own progress lines, the app on the home when it is done
pub fn install_linux(pkg: &str) {
    let Some(c) = crate::linux_apps::CURATED.iter().find(|c| c.pkg == pkg) else { return };
    let id = crate::linux_apps::shell_id(c.pkg);
    let (pkg, name) = (c.pkg.to_string(), c.name.to_string());
    set_busy(&id, Some((tr("Downloading…"), 0.02)));
    controller::toast_any(&trf("Installing %1", &[&name]));
    controller::work_notif(&id, "store", &name, &tr("Downloading…"), Some(0.0));
    let done = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
    {
        // progress: apk writes "done/total" to the progress file
        let (done, id, name, pkg) = (done.clone(), id.clone(), name.clone(), pkg.clone());
        std::thread::spawn(move || {
            let f = crate::linux_apps::progress_file(&pkg);
            let _ = std::fs::remove_file(&f);
            while !done.load(std::sync::atomic::Ordering::Relaxed) {
                std::thread::sleep(std::time::Duration::from_millis(700));
                let t = std::fs::read_to_string(&f).unwrap_or_default();
                let p = t.lines().rev().find_map(|l| {
                    let (a, b) = l.trim().split_once('/')?;
                    let (a, b): (f32, f32) = (a.parse().ok()?, b.parse().ok()?);
                    (b > 0.0).then_some(a / b)
                });
                if let Some(p) = p {
                    let p = p.clamp(0.02, 0.98);
                    let text = tr(if p < 0.9 { "Downloading…" } else { "Installing…" });
                    set_busy(&id, Some((text.clone(), p)));
                    controller::work_notif(&id, "store", &name, &text, Some(p));
                }
            }
        });
    }
    std::thread::spawn(move || {
        let ok = crate::system::helper(&["linux", "add", &pkg]);
        done.store(true, std::sync::atomic::Ordering::Relaxed);
        let ok = ok && crate::linux_apps::CURATED.iter().any(|c| c.pkg == pkg && crate::linux_apps::installed(c));
        set_busy(&id, None);
        if ok {
            controller::work_notif(&id, "store", &name, &tr("Installed. Find it on the home screen"), None);
            controller::toast_any(&trf("%1 installed", &[&name]));
        } else {
            controller::work_notif(&id, "store", &name, &tr("Install failed. Check the Wi-Fi and try again"), None);
            controller::toast_any(&trf("%1: install failed", &[&name]));
        }
        with_ui(|ui| {
            if let Some(st) = controller::shared() {
                controller::push_apps(ui, &st.borrow());
            }
            push(ui);
        });
    });
}

/// A Cheip Bridge app: its APK and its own home go
pub fn uninstall_bridge(id: &str) {
    let id = id.to_string();
    let name = crate::bridge::name(&id).unwrap_or_default();
    #[cfg(feature = "native")]
    crate::ctl_wl::kill_app(&id);
    std::thread::spawn(move || {
        let gone = crate::bridge::forget(&id);
        #[cfg(feature = "native")]
        if gone {
            crate::ctl_wl::forget_home(&id);
        }
        controller::toast_any(&if gone { trf("%1 removed", &[&name]) } else { trf("Couldn't remove %1, try again", &[&name]) });
        with_ui(move |ui| {
            if let Some(st) = controller::shared() {
                let mut s = st.borrow_mut();
                if gone {
                    s.store.data.app_order.retain(|o| *o != id);
                    s.store.data.dock.retain(|d| *d != id);
                    s.recents.retain(|r| r.id.as_str() != id);
                    s.store.save();
                }
                controller::push_apps(ui, &s);
                controller::push_recents(ui, &s);
            }
            push(ui);
        });
    });
}

pub fn uninstall_linux(id: &str) {
    let Some(c) = crate::linux_apps::by_id(id) else { return };
    let (id, pkg, name) = (id.to_string(), c.pkg.to_string(), c.name.to_string());
    set_busy(&id, Some((tr("Removing…"), 1.0)));
    controller::toast_any(&trf("Removing %1", &[&name]));
    #[cfg(feature = "native")]
    crate::ctl_wl::kill_app(&id);
    std::thread::spawn(move || {
        crate::system::helper(&["linux", "del", &pkg]);
        let gone = !crate::linux_apps::CURATED.iter().any(|c| c.pkg == pkg && crate::linux_apps::installed(c));
        // its private home goes with it (settings, logins, caches)
        if gone {
            if let Some(home) = std::env::var_os("HOME") {
                let name: String = id.chars().map(|c| if c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-') { c } else { '_' }).collect();
                let _ = std::fs::remove_dir_all(std::path::Path::new(&home).join(".local/share/cheip-apps").join(name));
            }
        }
        controller::toast_any(&if gone { trf("%1 removed", &[&name]) } else { trf("Couldn't remove %1, try again", &[&name]) });
        set_busy(&id, None);
        with_ui(move |ui| {
            if let Some(st) = controller::shared() {
                let mut s = st.borrow_mut();
                if gone {
                    s.store.data.app_order.retain(|o| *o != id);
                    s.store.data.dock.retain(|d| *d != id);
                    s.recents.retain(|r| r.id.as_str() != id);
                    s.store.save();
                }
                controller::push_apps(ui, &s);
                controller::push_recents(ui, &s);
            }
            push(ui);
        });
    });
}

/// An app only Google Play has: its page in Aurora Store, which comes first
/// when it is not on the phone
fn from_play(ui: &AppWindow, app: &App, aurora: bool) {
    if !aurora {
        if let Some(a) = ST.with(|st| st.borrow().cat.apps.iter().find(|a| a.id == AURORA).cloned()) {
            controller::toast(ui, &trf("Aurora Store first: then tap Install on %1 again", &[&app.name]));
            install(a);
        }
        return;
    }
    let id = crate::bridge::shell_id(AURORA);
    // already open: it takes the page at its start only
    #[cfg(feature = "native")]
    crate::ctl_wl::kill_app(&id);
    *crate::bridge::LINK.lock().unwrap_or_else(|e| e.into_inner()) = Some((id.clone(), format!("{PLAY}{}", app.id)));
    let w = ui.window().size().to_logical(ui.window().scale_factor());
    ui.global::<crate::Shell>().invoke_open_app(id.into(), w.width / 2.0 - 28.0, w.height / 2.0 - 28.0, 56.0);
}

fn install(app: App) {
    enqueue(app);
}

fn install_blocking(app: App) {
    let updating = crate::bridge::installed(&app.id);
    {
        let id = app.id.clone();
        let key = format!("install:{id}");
        let name = app.name.clone();
        let note = |text: &str, p: Option<f32>| controller::work_notif(&key, "store", &name, text, p);
        set_busy(&id, Some((tr("Downloading…"), 0.0)));
        note(&tr("Downloading…"), Some(0.0));
        controller::toast_any(&trf("Downloading %1", &[&name]));
        let path = dir().join(format!("{id}.apk"));
        let ok = (|| -> Option<()> {
            let url = if app.apk == WHATSAPP {
                // the page has the link. A name that looks like a real browser
                // without all it sends gets an error, a phone goes to Google Play
                let page = ureq::get(WHATSAPP).set("User-Agent", "Mozilla/5.0 (compatible)").timeout(std::time::Duration::from_secs(30)).call().ok()?.into_string().ok()?;
                whatsapp_apk(&page)?
            } else {
                app.apk.clone()
            };
            let r = ureq::get(&url).timeout(std::time::Duration::from_secs(600)).call().ok()?;
            let total = r.header("Content-Length").and_then(|v| v.parse::<u64>().ok()).unwrap_or(app.size.max(1));
            let mut rd = r.into_reader();
            let mut f = std::fs::File::create(&path).ok()?;
            let mut buf = vec![0u8; 64 * 1024];
            let mut got = 0u64;
            let mut last = 0u64;
            use sha2::Digest;
            let mut h = sha2::Sha256::new();
            loop {
                let n = rd.read(&mut buf).ok()?;
                if n == 0 {
                    break;
                }
                f.write_all(&buf[..n]).ok()?;
                h.update(&buf[..n]);
                got += n as u64;
                if got - last > 256 * 1024 {
                    last = got;
                    let text = trf("Downloading %1 of %2", &[&size_text(got), &size_text(total)]);
                    let p = got as f32 / total as f32;
                    // one line for the whole install: it went to the end and back (#396)
                    set_busy(&id, Some((text.clone(), p * 0.7)));
                    note(&text, Some(p * 0.7));
                }
            }
            let hex: String = h.finalize().iter().map(|b| format!("{b:02x}")).collect();
            if !app.sha256.is_empty() && hex != app.sha256.to_lowercase() {
                let _ = std::fs::remove_file(&path);
                return None;
            }
            Some(())
        })();
        if ok.is_none() {
            set_busy(&id, None);
            note(&tr("Download failed. Check the Wi-Fi and try again"), None);
            controller::toast_any(&trf("%1: download failed", &[&name]));
            with_ui(|ui| ui.global::<StoreG>().set_state(tr("Download failed, try again").into()));
            return;
        }
        let ready = std::sync::atomic::AtomicBool::new(false);
        let res = std::thread::scope(|th| {
            if !crate::bridge::on() || crate::bridge::stale() {
                // the first Android app brings what they all need, and so does
                // the first one after an update of it
                th.spawn(|| {
                    let text = tr("Getting the phone ready for Android apps…");
                    let (mut top, mut said) = (0.0f32, -1.0f32);
                    while !ready.load(std::sync::atomic::Ordering::Relaxed) {
                        top = top.max(crate::bridge::progress());
                        if top > said + 0.02 {
                            said = top;
                            set_busy(&id, Some((text.clone(), 0.7 + top * 0.22)));
                            note(&text, Some(0.7 + top * 0.22));
                        }
                        std::thread::sleep(std::time::Duration::from_millis(500));
                    }
                });
            }
            let r = crate::bridge::ensure();
            ready.store(true, std::sync::atomic::Ordering::Relaxed);
            r
        }).and_then(|_| {
            let verb = tr(if updating { "Updating…" } else { "Installing…" });
            set_busy(&id, Some((verb.clone(), 0.95)));
            note(&verb, Some(0.95));
            // what came must be the app that was asked for
            if crate::apk::read(&path)?.package != app.id {
                return Err(tr("The download was not the app. Try again later"));
            }
            crate::bridge::install(&path)
        });
        let _ = std::fs::remove_file(&path);
        set_busy(&id, None);
        if let Err(e) = res {
            note(&e, None);
            controller::toast_any(&trf("%1 was not installed", &[&name]));
            with_ui(move |ui| ui.global::<StoreG>().set_state(e.into()));
        } else {
            if updating {
                note(&tr("Updated"), None);
                controller::toast_any(&trf("%1 updated", &[&name]));
            } else {
                note(&tr("Installed. Tap Open in the Store or find it on the home screen"), None);
                controller::toast_any(&trf("%1 installed", &[&name]));
            }
            with_ui(|ui| {
                if let Some(st) = controller::shared() {
                    controller::push_apps(ui, &st.borrow());
                }
                push(ui);
            });
        }
    }
}

/// The app page: everything about it, its screenshots loaded from the card
/// cache (fetched once in the background)
pub fn open_detail(ui: &AppWindow, id: &str) {
    let g = ui.global::<StoreG>();
    g.set_detail_perms(false);
    if let Some(sid) = id.strip_prefix("sys:") {
        push(ui);
        let Some(item) = g.get_system().iter().find(|a| a.id.as_str() == id) else { return };
        let info = crate::appinfo::local(sid);
        let mut desc = info.about.clone();
        if let Some(u) = crate::appinfo::update(sid) {
            desc.push_str(&format!("\n\nComing in version {}: {}", u.version, if u.new.is_empty() { "fixes and improvements" } else { u.new.as_str() }));
        }
        desc.push_str(&format!("\n\nNew in version {}: {}", info.version, info.new));
        g.set_detail(item);
        g.set_detail_desc(desc.into());
        g.set_detail_meta(
            format!(
                "Version {}  ·  Cheip Studio  ·  {}  ·  Updates come with Cheip OS",
                info.version,
                if FIXED_APPS.contains(&sid) { "Built in" } else { "Can be removed" }
            )
            .into(),
        );
        g.set_detail_shots(ModelRc::new(VecModel::from(sys_shots(sid))));
        g.set_detail_open(true);
        return;
    }
    if let Some(c) = crate::linux_apps::by_id(id) {
        push(ui);
        let Some(item) = g.get_linux().iter().find(|a| a.id.as_str() == id) else { return };
        g.set_detail(item);
        g.set_detail_perms(true);
        g.set_perm_cam(crate::perms::allowed(id, "cam"));
        g.set_perm_mic(crate::perms::allowed(id, "mic"));
        g.set_detail_desc(c.about.into());
        g.set_detail_meta(format!("Linux app  ·  {}  ·  from the Alpine repositories, signed", c.pkg).into());
        g.set_detail_shots(ModelRc::default());
        g.set_detail_open(true);
        return;
    }
    let app = ST.with(|st| st.borrow().cat.apps.iter().find(|a| a.id == id).cloned());
    let Some(app) = app else { return };
    push(ui);
    let item = g.get_apps().iter().find(|a| a.id.as_str() == id);
    let Some(item) = item else { return };
    g.set_detail(item);
    g.set_detail_desc(if app.description.is_empty() { app.summary.clone().into() } else { app.description.clone().into() });
    let mut meta = Vec::new();
    if !app.version.is_empty() {
        meta.push(format!("Version {}", app.version));
    }
    if app.size > 0 {
        meta.push(size_text(app.size));
    }
    if !app.author.is_empty() {
        meta.push(app.author.clone());
    }
    if !app.license.is_empty() {
        meta.push(app.license.clone());
    }
    g.set_detail_meta(meta.join("  ·  ").into());
    g.set_detail_shots(ModelRc::default());
    g.set_detail_open(true);
    let shots = app.shots.clone();
    let id = app.id.clone();
    std::thread::spawn(move || {
        let mut paths = Vec::new();
        for (i, u) in shots.iter().enumerate() {
            let p = dir().join(format!("{id}-shot{i}.jpg"));
            if !p.exists() {
                if let Ok(r) = ureq::get(u).timeout(std::time::Duration::from_secs(30)).call() {
                    let mut buf = Vec::new();
                    if r.into_reader().take(1 << 20).read_to_end(&mut buf).is_ok() {
                        let _ = std::fs::write(&p, &buf);
                    }
                }
            }
            if p.exists() {
                paths.push(p);
            }
        }
        with_ui(move |ui| {
            let g = ui.global::<StoreG>();
            if g.get_detail().id.as_str() != id {
                return;
            }
            let imgs: Vec<Image> = paths.iter().filter_map(|p| Image::load_from_path(p).ok()).collect();
            g.set_detail_shots(ModelRc::new(VecModel::from(imgs)));
        });
    });
}

/// Put a Cheip app back on the home (its options page, Install)
pub fn add_system(ui: &AppWindow, id: &str) {
    set_removed(ui, id, false);
}

/// Remove a Cheip app from the home (long press, Remove)
pub fn remove_system(ui: &AppWindow, id: &str) {
    set_removed(ui, id, true);
}

/// Cheip apps that are packages of their own (shell id -> package): the
/// Store really downloads or removes them. Until one is installed the
/// built-in copy of the app keeps working
// The Calculator package (0.6.5) did not open on the phone: back to the
// built-in one until separate apps are proven there
pub const PACKAGED: &[(&str, &str, &str)] = &[];

fn package_job(ui: &AppWindow, id: &str, gone: bool) {
    let Some(pkg) = PACKAGED.iter().find(|p| p.0 == id).map(|p| p.1) else { return };
    let live = controller::shared().map(|st| st.borrow().live).unwrap_or(false);
    if !live {
        return;
    }
    if !gone {
        controller::toast(ui, "Downloading…");
    }
    std::thread::spawn(move || {
        let ok = crate::system::helper(&["app", if gone { "del" } else { "add" }, pkg]);
        let _ = slint::invoke_from_event_loop(move || {
            if let Some(ui) = controller::ui_handle() {
                if !gone {
                    controller::toast(&ui, &tr(if ok { "Installed" } else { "Download failed: the app works anyway, try again later" }));
                }
            }
        });
    });
}

fn set_removed(ui: &AppWindow, id: &str, gone: bool) {
    package_job(ui, id, gone);
    if controller::OPTIONAL_APPS.contains(&id) {
        let list = {
            let mut o = controller::OPTIONAL_ON.lock().unwrap_or_else(|e| e.into_inner());
            o.retain(|x| x != id);
            if !gone {
                o.push(id.to_string());
            }
            o.join(",")
        };
        if let Some(st) = controller::shared() {
            let mut s = st.borrow_mut();
            s.store.data.prefs.insert("optional_on".into(), list);
            s.store.data.dock.retain(|d| d != id);
            if gone {
                controller::wipe_app_data(&mut s.store.data, id);
            }
            s.store.save();
            controller::push_apps(ui, &s);
        }
        let name = controller::SYSTEM_APPS.iter().find(|a| a.0 == id).map(|a| a.1).unwrap_or(id);
        controller::toast(ui, &if gone { trf("%1 uninstalled. Get it again from the Store", &[&tr(name)]) } else { trf("%1 added to the home screen", &[&tr(name)]) });
        push(ui);
        return;
    }
    let list = {
        let mut r = REMOVED.lock().unwrap_or_else(|e| e.into_inner());
        r.retain(|x| x != id);
        if gone {
            r.push(id.to_string());
        }
        r.join(",")
    };
    if let Some(st) = controller::shared() {
        let mut s = st.borrow_mut();
        s.store.data.prefs.insert("removed_apps".into(), list);
        // uninstalled for real: its data goes too
        s.store.data.dock.retain(|d| d != id);
        if gone {
            controller::wipe_app_data(&mut s.store.data, id);
        }
        s.store.save();
        controller::push_apps(ui, &s);
        // its events are on the home screen too
        if id == "calendar" {
            controller::push_calendar(ui, &s);
        }
    }
    let name = controller::SYSTEM_APPS.iter().find(|a| a.0 == id).map(|a| a.1).unwrap_or(id);
    controller::toast(ui, &if gone { trf("%1 uninstalled. Get it again from the Store", &[&tr(name)]) } else { trf("%1 is back on the home screen", &[&tr(name)]) });
    push(ui);
}

pub fn wire(ui: &AppWindow) {
    // Phones updated from an older Cheip OS have the built-in copies only:
    // two minutes after start (network up), the packaged apps that are on
    // the home are fetched once in the background
    if controller::shared().map(|st| st.borrow().live).unwrap_or(false) {
        let want: Vec<&'static str> = PACKAGED
            .iter()
            .filter(|(id, _, bin)| !removed(id) && !std::path::Path::new(bin).exists())
            .filter(|(id, _, _)| !std::path::Path::new(&format!("/var/lib/cheip/pkg-tried-{id}")).exists())
            .map(|p| p.1)
            .collect();
        if !want.is_empty() {
            std::thread::spawn(move || {
                std::thread::sleep(std::time::Duration::from_secs(120));
                for pkg in want {
                    let id = PACKAGED.iter().find(|p| p.1 == pkg).map(|p| p.0).unwrap_or(pkg);
                    if std::path::Path::new("/var/lib/cheip").exists() {
                        crate::system::flag(&format!("pkg-tried-{id}"), true);
                    }
                    crate::system::helper(&["app", "add", pkg]);
                }
            });
        }
    }
    let g = ui.global::<StoreG>();
    let w = ui.as_weak();
    g.on_refresh(move || {
        if let Some(ui) = w.upgrade() {
            refresh(&ui);
        }
    });
    let w = ui.as_weak();
    g.on_act(move |id| {
        let Some(ui) = w.upgrade() else { return };
        if let Some(sys_id) = id.strip_prefix("sys:") {
            if removed(sys_id) {
                set_removed(&ui, sys_id, false);
            } else if crate::appinfo::update(sys_id).is_some() {
                if ui.global::<crate::Sys>().get_update_progress() < 0.0 {
                    controller::start_os_update(&ui);
                    controller::toast(&ui, &tr(if controller::apps_release() { "Downloading the update" } else { "Updating with Cheip OS" }));
                }
            } else {
                let w = ui.window().size().to_logical(ui.window().scale_factor());
                ui.global::<crate::Shell>().invoke_open_app(sys_id.into(), w.width / 2.0 - 28.0, w.height / 2.0 - 28.0, 56.0);
            }
            return;
        }
        if let Some(c) = crate::linux_apps::by_id(&id) {
            if crate::linux_apps::installed(c) {
                let w = ui.window().size().to_logical(ui.window().scale_factor());
                ui.global::<crate::Shell>().invoke_open_app(id.clone(), w.width / 2.0 - 28.0, w.height / 2.0 - 28.0, 56.0);
            } else {
                install_linux(c.pkg);
            }
            return;
        }
        let app = ST.with(|st| st.borrow().cat.apps.iter().find(|a| a.id == id.as_str()).cloned());
        let Some(app) = app else { return };
        let inst = installed();
        if app.apk == PLAY && !inst.contains_key(&app.id) {
            from_play(&ui, &app, inst.contains_key(AURORA));
            return;
        }
        if has_update(&app, &inst) {
            install(app);
            return;
        }
        if inst.contains_key(&app.id) {
            // installed: the button opens it (remove is the small bin)
            let w = ui.window().size().to_logical(ui.window().scale_factor());
            ui.global::<crate::Shell>().invoke_open_app(crate::bridge::shell_id(&app.id).into(), w.width / 2.0 - 28.0, w.height / 2.0 - 28.0, 56.0);
            return;
        }
        install(app);
    });
    let w = ui.as_weak();
    g.on_remove(move |id| {
        let Some(ui) = w.upgrade() else { return };
        if let Some(sys_id) = id.strip_prefix("sys:") {
            if !FIXED_APPS.contains(&sys_id) {
                set_removed(&ui, sys_id, true);
            }
            return;
        }
        if id.starts_with("linux.") {
            uninstall_linux(id.as_str());
            return;
        }
        if crate::bridge::installed(id.as_str()) {
            uninstall_bridge(&crate::bridge::shell_id(id.as_str()));
        }
    });
    g.on_update_all(move || {
        let ui = controller::ui_handle();
        let Some(ui) = ui else { return };
        let ids: Vec<String> = ui.global::<StoreG>().get_updates().iter().filter(|a| !a.busy).map(|a| a.id.to_string()).collect();
        if ids.iter().any(|i| i.starts_with("sys:")) && ui.global::<crate::Sys>().get_update_progress() < 0.0 {
            controller::start_os_update(&ui);
        }
        let apps: Vec<App> = ST.with(|st| st.borrow().cat.apps.iter().filter(|a| ids.contains(&a.id)).cloned().collect());
        if apps.is_empty() {
            return;
        }
        controller::toast_any(&trf("Updating %1 apps, one at a time", &[&apps.len().to_string()]));
        for a in apps {
            enqueue(a);
        }
    });
    // updates check: two minutes after start, then every 6 hours. The
    // catalog comes from the site
    std::thread::spawn(|| {
        std::thread::sleep(std::time::Duration::from_secs(120));
        let mut told = 0usize;
        loop {
            with_ui(|ui| {
                ST.with(|st| st.borrow_mut().loaded = false);
                refresh(ui);
            });
            std::thread::sleep(std::time::Duration::from_secs(60));
            let (tx, rx) = std::sync::mpsc::channel();
            with_ui(move |ui| {
                let names: Vec<String> = ui.global::<StoreG>().get_updates().iter().map(|a| a.name.to_string()).collect();
                let _ = tx.send(names);
            });
            if let Ok(names) = rx.recv_timeout(std::time::Duration::from_secs(10)) {
                let off = controller::shared().map(|s| controller::notif_off(&s.borrow(), "store")).unwrap_or(false);
                if !off && !names.is_empty() && names.len() != told {
                    let text = if names.len() == 1 { trf("%1 has an update. Tap to update", &[&names[0]]) } else { trf("%1 apps can be updated: %2", &[&names.len().to_string(), &names.join(", ")]) };
                    controller::work_notif("store-updates", "store", &tr("App updates"), &text, None);
                }
                told = names.len();
            }
            std::thread::sleep(std::time::Duration::from_secs(6 * 3600));
        }
    });
    let w = ui.as_weak();
    g.on_search(move |q| {
        let Some(ui) = w.upgrade() else { return };
        ui.global::<StoreG>().set_query(q);
        push(&ui);
    });
    let w = ui.as_weak();
    g.on_set_perm(|id, what, on| {
        let Some(ui) = controller::ui_handle() else { return };
        if !matches!(what.as_str(), "cam" | "mic") {
            return;
        }
        crate::perms::set(id.as_str(), what.as_str(), on);
        let g = ui.global::<StoreG>();
        g.set_perm_cam(crate::perms::allowed(id.as_str(), "cam"));
        g.set_perm_mic(crate::perms::allowed(id.as_str(), "mic"));
    });
    g.on_open_detail(move |id| {
        let Some(ui) = w.upgrade() else { return };
        open_detail(&ui, id.as_str());
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_link_in_whatsapps_page() {
        let page = r#"<a href="https://evil.example/WhatsApp.apk">x</a><a href="https://scontent.whatsapp.net/v/t61/WhatsApp.apk?ccb=1&amp;oh=2">Download</a>"#;
        assert_eq!(whatsapp_apk(page).as_deref(), Some("https://scontent.whatsapp.net/v/t61/WhatsApp.apk?ccb=1&oh=2"));
        assert_eq!(whatsapp_apk(r#"{"url":"https:\/\/scontent.whatsapp.net\/a.apk?x=1\u0026y=2"}"#).as_deref(), Some("https://scontent.whatsapp.net/a.apk?x=1&y=2"));
        assert_eq!(whatsapp_apk(r#""https://whatsapp.net.evil.example/a.apk""#), None);
    }
}
