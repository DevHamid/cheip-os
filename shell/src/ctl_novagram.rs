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

pub fn wire(ui: &Win) {
    ui::wire(ui, notify);
    // signed in already: Telegram starts a little after the shell, so new
    // messages are announced without opening the app first
    if ui::has_account() {
        let w = slint::ComponentHandle::as_weak(ui);
        slint::Timer::single_shot(std::time::Duration::from_secs(25), move || {
            if let Some(ui) = w.upgrade() {
                ui::start(&ui, notify);
            }
        });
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
