//! Novagram's interface code, the same for the program of its own
//! (apps/novagram) and for the app inside the shell: each crate includes
//! this file and says which window type holds the Nova global (`Win`).
use std::cell::RefCell;
use std::rc::Rc;

use slint::{ComponentHandle, Model, ModelRc, VecModel};
use tokio::sync::mpsc::UnboundedSender;

use super::tg::{self, ChatRow, Cmd, Ev, MsgRow};
use super::Win;
use crate::{Nova, NovaChat, NovaMsg};

thread_local! {
    static VIEW: Rc<RefCell<View>> = Rc::new(RefCell::new(View::default()));
    static TX: RefCell<Option<UnboundedSender<Cmd>>> = const { RefCell::new(None) };
}

fn view() -> Rc<RefCell<View>> {
    VIEW.with(|v| v.clone())
}

fn send(c: Cmd) {
    TX.with(|t| {
        if let Some(t) = t.borrow().as_ref() {
            let _ = t.send(c);
        }
    });
}

#[derive(Default)]
struct View {
    chats: Vec<ChatRow>,
    open: i64,
    msgs: Vec<MsgRow>,
    photos: std::collections::HashMap<i32, slint::Image>,
}

fn initial(s: &str) -> String {
    s.chars().find(|c| c.is_alphanumeric()).map(|c| c.to_uppercase().to_string()).unwrap_or_else(|| "?".into())
}

fn hue(id: i64) -> i32 {
    (id.unsigned_abs() % 6) as i32
}

fn hue_of(name: &str) -> i32 {
    (name.bytes().fold(0u32, |a, b| a.wrapping_mul(31).wrapping_add(b as u32)) % 6) as i32
}

fn chat_item(c: &ChatRow) -> NovaChat {
    NovaChat {
        id: c.id.to_string().into(),
        name: c.name.clone().into(),
        last: c.last.clone().into(),
        time: c.time.clone().into(),
        unread: c.unread,
        kind: c.kind,
        pinned: c.pinned,
        muted: c.muted,
        out: c.out,
        initial: initial(&c.name).into(),
        hue: hue(c.id),
    }
}

fn push_chats(ui: &Win, v: &View) {
    let app = ui.global::<Nova>();
    let f = app.get_filter().to_lowercase();
    // the three tabs of the Android app: people (with bots and Saved
    // Messages), groups, channels. A search looks in all of them
    let tab_of = |c: &ChatRow| match c.kind {
        1 => 1,
        2 => 2,
        _ => 0,
    };
    let tab = app.get_tab();
    let rows: Vec<NovaChat> = v.chats.iter().filter(|c| if f.is_empty() { tab_of(c) == tab } else { c.name.to_lowercase().contains(&f) }).map(chat_item).collect();
    let mut unread = [0i32; 3];
    for c in v.chats.iter().filter(|c| !c.muted && c.unread > 0) {
        unread[tab_of(c) as usize] += 1;
    }
    app.set_tab_unread(ModelRc::new(VecModel::from(unread.to_vec())));
    app.set_chats(ModelRc::new(VecModel::from(rows)));
}

/// The rows of the open chat: the day line only on the first message of a
/// day, the sender's name only on the first of a run
fn msg_items(v: &View) -> Vec<NovaMsg> {
    let mut out = Vec::with_capacity(v.msgs.len());
    let (mut day, mut who) = (String::new(), String::new());
    for m in &v.msgs {
        let new_day = m.day != day;
        if new_day {
            day = m.day.clone();
            who.clear();
        }
        let sender = if m.sender != who { m.sender.clone() } else { String::new() };
        who = if m.service { String::new() } else { m.sender.clone() };
        let photo = v.photos.get(&m.id).cloned();
        out.push(NovaMsg {
            id: m.id,
            out: m.out,
            text: m.text.clone().into(),
            time: m.time.clone().into(),
            day: if new_day { m.day.clone().into() } else { "".into() },
            hue: hue_of(&m.sender),
            sender: sender.into(),
            media: m.media.clone().into(),
            has_photo: photo.is_some(),
            photo: photo.unwrap_or_default(),
            edited: m.edited,
            service: m.service,
        });
    }
    out
}

fn push_msgs(ui: &Win, v: &View, to_bottom: bool) {
    let app = ui.global::<Nova>();
    app.set_msgs(ModelRc::new(VecModel::from(msg_items(v))));
    if to_bottom {
        // after the list has laid the new rows out
        let w = ui.as_weak();
        slint::Timer::single_shot(std::time::Duration::from_millis(30), move || {
            if let Some(ui) = w.upgrade() {
                let app = ui.global::<Nova>();
                app.set_bottom_gen(app.get_bottom_gen() + 1);
            }
        });
    }
}

fn on_event(ui: &Win, view: &Rc<RefCell<View>>, e: Ev, notify: fn(&Win, &str, &str)) {
    let app = ui.global::<Nova>();
    let mut v = view.borrow_mut();
    match e {
        Ev::Auth(step, info) => {
            app.set_auth(step);
            app.set_auth_info(info.into());
            app.set_error("".into());
            if step != 4 {
                app.set_chatting(false);
                app.set_chats_loaded(false);
                *v = View::default();
                push_chats(ui, &v);
            }
        }
        Ev::Busy(b) => app.set_busy(b),
        Ev::Error(t) => {
            app.set_loading(false);
            app.set_error(t.clone().into());
            // in the chats it goes away by itself; while signing in it stays
            if app.get_auth() == 4 {
                let w = ui.as_weak();
                slint::Timer::single_shot(std::time::Duration::from_secs(6), move || {
                    if let Some(ui) = w.upgrade() {
                        let app = ui.global::<Nova>();
                        if app.get_error() == t.as_str() {
                            app.set_error("".into());
                        }
                    }
                });
            }
        }
        Ev::Me(n) => {
            app.set_me_initial(initial(&n).into());
            app.set_me(n.into());
        }
        Ev::Chats(rows) => {
            v.chats = rows;
            app.set_chats_loaded(true);
            push_chats(ui, &v);
        }
        Ev::Messages(id, name, sub, rows, more, older) => {
            if id != v.open {
                return;
            }
            app.set_loading(false);
            app.set_more(more);
            if older {
                let have: std::collections::HashSet<i32> = v.msgs.iter().map(|m| m.id).collect();
                let mut all: Vec<MsgRow> = rows.into_iter().filter(|m| !have.contains(&m.id)).collect();
                all.append(&mut v.msgs);
                v.msgs = all;
                push_msgs(ui, &v, false);
            } else {
                app.set_chat_name(name.into());
                app.set_chat_sub(sub.into());
                v.msgs = rows;
                push_msgs(ui, &v, true);
            }
        }
        Ev::Message(id, row) => {
            if id != v.open {
                return;
            }
            match v.msgs.iter_mut().find(|m| m.id == row.id) {
                Some(m) => {
                    *m = row;
                    push_msgs(ui, &v, false);
                }
                None => {
                    v.msgs.push(row);
                    v.msgs.sort_by_key(|m| m.id);
                    push_msgs(ui, &v, true);
                }
            }
        }
        Ev::Deleted(id, ids) => {
            if id != v.open {
                return;
            }
            let n = v.msgs.len();
            v.msgs.retain(|m| !ids.contains(&m.id));
            if v.msgs.len() != n {
                push_msgs(ui, &v, false);
            }
        }
        Ev::Photo(id, mid, path) => {
            if id != v.open {
                return;
            }
            if let Ok(img) = slint::Image::load_from_path(std::path::Path::new(&path)) {
                v.photos.insert(mid, img.clone());
                // only that row changes: the list keeps its place
                let model = app.get_msgs();
                if let Some(i) = (0..model.row_count()).find(|i| model.row_data(*i).is_some_and(|r| r.id == mid)) {
                    if let Some(mut r) = model.row_data(i) {
                        r.photo = img;
                        r.has_photo = true;
                        model.set_row_data(i, r);
                    }
                }
            }
        }
        Ev::Notify(title, text) => notify(ui, &title, &text),
        Ev::Sent => {}
    }
}

/// Sample chats for the Store pictures and the layout checks: NOVA_DEMO=1
pub fn demo(ui: &Win) {
    let view = &view();
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0);
    let c = |id: i64, name: &str, last: &str, ago: i64, unread: i32, kind: i32, pinned: bool, out: bool| ChatRow {
        id,
        name: name.into(),
        last: last.into(),
        time: tg::short_when(now - ago),
        unread,
        kind,
        pinned,
        muted: kind == 2,
        out,
        date: now - ago,
    };
    let chats = vec![
        c(1, "Saved Messages", "Photo, cover idea for the 735", 300, 0, 4, true, true),
        c(2, "Cheip OS", "Marco: aarch64 build is green on my Poco", 420, 12, 1, true, false),
        c(3, "Ghofran", "Porto io il pane, tu pensa al dolce", 3600, 2, 0, false, false),
        c(4, "Fred", "The pins look right now, thanks", 3 * 3600, 0, 0, false, true),
        c(5, "postmarketOS", "v25.12 is out with new device ports", 26 * 3600, 48, 2, false, false),
        c(6, "Second Dream", "Voice message", 2 * 86400, 0, 1, false, false),
        c(7, "BotFather", "Done! Congratulations on your new bot.", 5 * 86400, 0, 3, false, false),
        c(8, "Antonio", "File: preventivo.pdf", 9 * 86400, 0, 0, false, false),
    ];
    let m = |id: i32, out: bool, text: &str, ago: i64, sender: &str, media: &str| MsgRow {
        id,
        out,
        text: text.into(),
        time: tg::clock(now - ago),
        day: tg::day_label(now - ago),
        sender: sender.into(),
        media: media.into(),
        photo: String::new(),
        edited: id == 4,
        service: false,
        date: now - ago,
    };
    let mut msgs = vec![
        m(1, false, "Has anyone tried 0.6.35 on the Poco F1?", 90000, "Marco", ""),
        m(2, false, "Booting fine here. Wi-Fi and touch work, audio not yet", 89000, "Lena", ""),
        m(3, true, "Nice. The release has one package per device now, so your kernel fixes ship with the same update as everyone's shell", 88000, "", ""),
        m(4, false, "aarch64 build is green on my Poco", 1200, "Marco", ""),
        m(5, false, "", 900, "Marco", "File: dmesg.txt"),
        m(6, true, "Grazie! I'll look at it tonight", 420, "", ""),
    ];
    msgs.insert(3, MsgRow { id: 30, service: true, text: "Lena pinned a message".into(), day: tg::day_label(now - 87000), date: now - 87000, ..Default::default() });
    let app = ui.global::<Nova>();
    app.set_auth(if std::env::var("NOVA_DEMO").as_deref() == Ok("login") { 1 } else { 4 });
    app.set_me("Eugenio".into());
    app.set_me_initial("E".into());
    app.set_chats_loaded(true);
    let mut v = view.borrow_mut();
    v.chats = chats;
    push_chats(ui, &v);
    if std::env::var("NOVA_DEMO").as_deref() == Ok("chat") || ui.window().size().width >= 1400 {
        v.open = 2;
        v.msgs = msgs;
        app.set_chat_name("Cheip OS".into());
        app.set_chat_sub("group".into());
        app.set_chat_initial("C".into());
        app.set_chat_hue(hue(2));
        app.set_more(true);
        app.set_chatting(true);
        push_msgs(ui, &v, true);
    }
}


/// Asked before going online; not set (the standalone program): always yes
pub static NET_OK: std::sync::OnceLock<fn() -> bool> = std::sync::OnceLock::new();

/// Telegram starts (once): at the first opening, or with the shell when
/// an account is already signed in, so that messages are announced
pub fn start(ui: &Win, notify: fn(&Win, &str, &str)) {
    if TX.with(|t| t.borrow().is_some()) {
        return;
    }
    // the host may keep the app offline (Cheip OS: Settings > Apps > Network)
    if NET_OK.get().is_some_and(|ok| !ok()) {
        ui.global::<Nova>().set_error("Network is turned off for Novagram in Settings > Apps".into());
        return;
    }
    let weak = ui.as_weak();
    // events come from the Telegram thread: each one hops to the
    // interface's own thread
    let tx = tg::start(move |e| {
        let weak = weak.clone();
        let _ = slint::invoke_from_event_loop(move || {
            let Some(ui) = weak.upgrade() else { return };
            on_event(&ui, &view(), e, notify);
        });
    });
    TX.with(|t| *t.borrow_mut() = Some(tx));
}

/// An account is signed in on this device (its session file is there)
pub fn has_account() -> bool {
    tg::data_dir().join("session.json").exists()
}

pub fn wire(ui: &Win, notify: fn(&Win, &str, &str)) {
    let app = ui.global::<Nova>();
    let w = ui.as_weak();
    app.on_opened(move || {
        if let Some(ui) = w.upgrade() {
            start(&ui, notify);
        }
    });
    app.on_api(move |id, hash| send(Cmd::Api(id.trim().parse().unwrap_or(0), hash.to_string())));
    let w = ui.as_weak();
    app.on_phone(move |p| {
        if let Some(ui) = w.upgrade() {
            ui.global::<Nova>().set_error("".into());
        }
        send(Cmd::Phone(p.to_string()));
    });
    let w = ui.as_weak();
    app.on_code(move |c| {
        if let Some(ui) = w.upgrade() {
            ui.global::<Nova>().set_error("".into());
        }
        send(Cmd::Code(c.to_string()));
    });
    let w = ui.as_weak();
    app.on_password(move |p| {
        if let Some(ui) = w.upgrade() {
            ui.global::<Nova>().set_error("".into());
        }
        send(Cmd::Password(p.to_string()));
    });
    app.on_back(|| send(Cmd::Back));
    app.on_reload(|| send(Cmd::Chats));
    let w = ui.as_weak();
    app.on_open(move |id| {
        let Some(ui) = w.upgrade() else { return };
        let Ok(id) = id.parse::<i64>() else { return };
        let app = ui.global::<Nova>();
        let vw = view();
        let mut v = vw.borrow_mut();
        let Some(c) = v.chats.iter().find(|c| c.id == id).cloned() else { return };
        v.open = id;
        v.msgs.clear();
        v.photos.clear();
        app.set_chat_name(c.name.clone().into());
        app.set_chat_sub("".into());
        app.set_chat_initial(initial(&c.name).into());
        app.set_chat_hue(hue(id));
        app.set_more(false);
        app.set_loading(true);
        // a channel is for reading
        app.set_can_write(c.kind != 2);
        app.set_msgs(ModelRc::default());
        app.set_chatting(true);
        send(Cmd::Open(id));
    });
    let w = ui.as_weak();
    app.on_close(move || {
        if let Some(ui) = w.upgrade() {
            ui.global::<Nova>().set_chatting(false);
        }
        let vw = view();
        let mut v = vw.borrow_mut();
        v.open = 0;
        v.msgs.clear();
        v.photos.clear();
        send(Cmd::Close);
    });
    let w = ui.as_weak();
    app.on_older(move || {
        if let Some(ui) = w.upgrade() {
            ui.global::<Nova>().set_loading(true);
        }
        send(Cmd::Older);
    });
    app.on_send(|text| send(Cmd::Send(text.to_string())));
    app.on_delete(|id| send(Cmd::Delete(id)));
    app.on_copy(|text| {
        let _ = std::process::Command::new("wl-copy").arg(text.as_str()).spawn();
    });
    app.on_logout(|| send(Cmd::Logout));
    // typing in the search box filters the list at once
    thread_local! {
        static POLL: slint::Timer = slint::Timer::default();
        static LAST: RefCell<String> = const { RefCell::new(String::new()) };
    }
    let w = ui.as_weak();
    POLL.with(|t| {
        t.start(slint::TimerMode::Repeated, std::time::Duration::from_millis(200), move || {
            let Some(ui) = w.upgrade() else { return };
            let f = format!("{}|{}", ui.global::<Nova>().get_tab(), ui.global::<Nova>().get_filter());
            if LAST.with(|l| *l.borrow() != f) {
                LAST.with(|l| *l.borrow_mut() = f);
                push_chats(&ui, &view().borrow());
            }
        });
    });
}
