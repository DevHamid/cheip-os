//! Novagram inside the shell: the Telegram client whose files live in
//! apps/novagram (interface, Telegram thread, session file). Here only what
//! ties it to the system: notifications, the start with the shell when an
//! account is signed in, what an uninstall removes.
#[path = "../../apps/novagram/src/session.rs"]
mod session;
#[path = "../../apps/novagram/src/tg.rs"]
mod tg;
#[path = "../../apps/novagram/src/ui.rs"]
mod ui;

pub type Win = crate::AppWindow;

/// A message for a chat that is not on screen
fn notify(ui: &Win, who: &str, what: &str) {
    let Some(st) = crate::controller::shared() else { return };
    let Ok(mut st) = st.try_borrow_mut() else { return };
    crate::controller::post(ui, &mut st, "novagram", who, what, crate::feedback::Sound::Message);
}

thread_local! {
    static WAIT: std::cell::RefCell<Option<slint::Timer>> = const { std::cell::RefCell::new(None) };
}

pub fn wire(ui: &Win) {
    // The session file (the keys of the account) is sealed with the vault's
    // key: readable only once the phone has been unlocked
    let _ = session::CODEC.set(session::Codec { seal: crate::vault::seal_bytes, open: crate::vault::open_bytes });
    let _ = ui::NET_OK.set(|| crate::perms::allowed("novagram", "net"));
    ui::wire(ui, notify);
    // signed in already: Telegram starts a little after the shell, so new
    // messages are announced without opening the app first. Behind a PIN it
    // waits for the first unlock (before that the session cannot be opened)
    if ui::has_account() {
        let w = slint::ComponentHandle::as_weak(ui);
        let t = slint::Timer::default();
        let started = std::time::Instant::now();
        t.start(slint::TimerMode::Repeated, std::time::Duration::from_secs(5), move || {
            if started.elapsed().as_secs() < 25 || !crate::vault::unlocked() {
                return;
            }
            WAIT.with(|t| t.borrow_mut().take());
            if let Some(ui) = w.upgrade() {
                ui::start(&ui, notify);
            }
        });
        WAIT.with(|x| *x.borrow_mut() = Some(t));
    }
}

/// Sign out, from the app's settings
pub fn sign_out(ui: &Win) {
    slint::ComponentHandle::global::<crate::Nova>(ui).invoke_logout();
}

/// Uninstalled: the account key, the cached pictures, everything goes
pub fn forget() {
    let _ = std::fs::remove_dir_all(tg::data_dir());
}

/// Screenshots: chats and one conversation, nothing from the network
pub fn preview(ui: &Win) {
    ui::demo(ui);
}
