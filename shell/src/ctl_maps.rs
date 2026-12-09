//! Maps inside the shell: the app whose files live in apps/maps (drawing
//! the map, places, the way, the guidance). Here only what ties it to the
//! system: the position from the modem, the voice, the language, the
//! network switch of Settings > Apps.
#[path = "../../apps/maps/src/mvt.rs"]
mod mvt;
#[path = "../../apps/maps/src/net.rs"]
mod net;
#[path = "../../apps/maps/src/render.rs"]
mod render;
#[path = "../../apps/maps/src/tiles.rs"]
mod tiles;
#[path = "../../apps/maps/src/ui.rs"]
mod ui;

pub type Win = crate::AppWindow;

/// The guidance said out loud, one sentence at a time (espeak-ng, in the
/// phone's language); a new sentence cuts the old one short
fn speak(text: &str) {
    static LAST: std::sync::Mutex<Option<std::process::Child>> = std::sync::Mutex::new(None);
    let voice = match crate::i18n::current().as_str() {
        "it" => "it",
        "de" => "de",
        "fr" => "fr",
        "es" => "es",
        _ => "en",
    };
    let mut g = LAST.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(mut c) = g.take() {
        let _ = c.kill();
        let _ = c.wait();
    }
    for prog in ["espeak-ng", "espeak"] {
        if let Ok(c) = std::process::Command::new(prog).args(["-v", voice, "-s", "165", "--", text]).stdout(std::process::Stdio::null()).stderr(std::process::Stdio::null()).spawn() {
            *g = Some(c);
            return;
        }
    }
}

fn gps_on() -> bool {
    crate::controller::shared().and_then(|st| st.try_borrow().ok().map(|s| s.toggle_on("gps"))).unwrap_or(false)
}

pub fn wire(ui: &Win) {
    let _ = ui::HOST.set(ui::Host {
        location: crate::modem::location,
        gps_on,
        gps_enable: |ui| {
            if !gps_on() {
                slint::ComponentHandle::global::<crate::Sys>(ui).invoke_toggle("gps".into());
            }
        },
        speak,
        lang: crate::i18n::current,
        tr: crate::i18n::tr,
        net_ok: || crate::perms::allowed("maps", "net"),
    });
    ui::wire(ui);
}

/// Uninstalled: the map tiles kept on the phone go too
pub fn forget() {
    let _ = std::fs::remove_dir_all(net::cache_dir());
}

/// Screenshots: "" the map, "search", "route", "nav"
pub fn preview(ui: &Win, mode: &str) {
    ui::demo(ui, mode);
}
