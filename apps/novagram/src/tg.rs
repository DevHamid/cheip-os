//! Telegram: one thread with its own small async runtime talks to the
//! servers (MTProto, the grammers library, all Rust). The interface sends
//! it commands and gets events back; nothing here touches the screen.
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Arc;

use grammers_client::client::{LoginToken, PasswordToken};
use grammers_client::media::Media;
use grammers_client::message::Message;
use grammers_client::peer::{Dialog, Peer};
use grammers_client::session::types::PeerRef;
use grammers_client::update::Update;
use grammers_client::{tl, Client, InvocationError, SignInError};
use grammers_mtsender::{ConnectionParams, SenderPool, UpdatesConfiguration};
use tokio::sync::mpsc;

use super::session::FileSession;

pub enum Cmd {
    /// Telegram's key for this app, typed by the user (when the build has none)
    Api(i32, String),
    Phone(String),
    Code(String),
    Password(String),
    /// start over from the phone number
    Back,
    Chats,
    Open(i64),
    Close,
    Older,
    Send(String),
    Delete(i32),
    Logout,
}

#[derive(Clone, Default, Debug)]
pub struct ChatRow {
    pub id: i64,
    pub name: String,
    pub last: String,
    pub time: String,
    pub unread: i32,
    /// 0 person, 1 group, 2 channel, 3 bot, 4 saved messages
    pub kind: i32,
    pub pinned: bool,
    pub muted: bool,
    /// the last message is mine
    pub out: bool,
    pub date: i64,
}

#[derive(Clone, Default, Debug)]
pub struct MsgRow {
    pub id: i32,
    pub out: bool,
    pub text: String,
    pub time: String,
    /// "Today", "Yesterday", "3 December": shown above the first of a day
    pub day: String,
    /// who wrote it, in groups
    pub sender: String,
    /// "Photo", "Voice message", "File: name.pdf"... empty for plain text
    pub media: String,
    /// a picture on disk for this message, when it has been fetched
    pub photo: String,
    pub edited: bool,
    /// "X joined the group" and the like: a line in the middle
    pub service: bool,
    pub date: i64,
}

pub enum Ev {
    /// 0 needs the API key, 1 phone, 2 code, 3 password, 4 signed in
    Auth(i32, String),
    Busy(bool),
    Error(String),
    Me(String),
    Chats(Vec<ChatRow>),
    /// chat id, its title, subtitle, messages oldest first, more to load,
    /// and whether this is an older page of the chat already on screen
    Messages(i64, String, String, Vec<MsgRow>, bool, bool),
    /// a message came in or changed in the open chat
    Message(i64, MsgRow),
    Deleted(i64, Vec<i32>),
    Photo(i64, i32, String),
    /// a message for a chat that is not on screen: who, what
    Notify(String, String),
    Sent,
}

pub fn data_dir() -> PathBuf {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/tmp"));
    home.join(".local/share/cheip-novagram")
}

fn api_file() -> PathBuf {
    data_dir().join("api.json")
}

/// The key Telegram gives every app: the build's, or the one the user typed
fn api_key() -> Option<(i32, String)> {
    if let (Some(id), Some(hash)) = (option_env!("TG_API_ID"), option_env!("TG_API_HASH")) {
        if let Ok(id) = id.trim().parse::<i32>() {
            if id > 0 && hash.trim().len() >= 8 {
                return Some((id, hash.trim().to_string()));
            }
        }
    }
    let v: serde_json::Value = serde_json::from_slice(&std::fs::read(api_file()).ok()?).ok()?;
    Some((v.get("id")?.as_i64()? as i32, v.get("hash")?.as_str()?.to_string()))
}

// ---- time, in the phone's own zone ----

fn local(ts: i64) -> libc::tm {
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    let t = ts as libc::time_t;
    unsafe { libc::localtime_r(&t, &mut tm) };
    tm
}

fn now() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0)
}

const MONTHS: [&str; 12] = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const DAYS: [&str; 7] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

pub fn clock(ts: i64) -> String {
    let t = local(ts);
    format!("{:02}:{:02}", t.tm_hour, t.tm_min)
}

/// For the chat list: the time today, the weekday this week, else the date
pub fn short_when(ts: i64) -> String {
    if ts == 0 {
        return String::new();
    }
    let (t, n) = (local(ts), local(now()));
    if t.tm_year == n.tm_year && t.tm_yday == n.tm_yday {
        clock(ts)
    } else if now() - ts < 6 * 86400 && ts <= now() {
        DAYS[(t.tm_wday as usize) % 7].to_string()
    } else {
        format!("{}/{}/{:02}", t.tm_mday, t.tm_mon + 1, (t.tm_year + 1900) % 100)
    }
}

/// The line between two days in a chat
pub fn day_label(ts: i64) -> String {
    let (t, n) = (local(ts), local(now()));
    let y = local(now() - 86400);
    if t.tm_year == n.tm_year && t.tm_yday == n.tm_yday {
        "Today".into()
    } else if t.tm_year == y.tm_year && t.tm_yday == y.tm_yday {
        "Yesterday".into()
    } else if t.tm_year == n.tm_year {
        format!("{} {}", t.tm_mday, MONTHS[(t.tm_mon as usize) % 12])
    } else {
        format!("{} {} {}", t.tm_mday, MONTHS[(t.tm_mon as usize) % 12], t.tm_year + 1900)
    }
}

// ---- what a message is, in words ----

fn media_label(m: &Media) -> String {
    match m {
        Media::Photo(_) => "Photo".into(),
        Media::Sticker(s) => format!("{} Sticker", s.emoji()).trim().to_string(),
        Media::Document(d) => {
            let mime = d.mime_type().unwrap_or("");
            if mime.starts_with("audio/ogg") {
                "Voice message".into()
            } else if mime.starts_with("audio/") {
                match (d.performer(), d.audio_title()) {
                    (Some(p), Some(t)) => format!("Music: {p}, {t}"),
                    (_, Some(t)) => format!("Music: {t}"),
                    _ => format!("Music: {}", d.name().unwrap_or("audio")),
                }
            } else if d.is_animated() {
                "GIF".into()
            } else if mime.starts_with("video/") {
                "Video".into()
            } else {
                format!("File: {}", d.name().filter(|n| !n.is_empty()).unwrap_or("document"))
            }
        }
        Media::Contact(c) => format!("Contact: {} {}", c.first_name(), c.last_name()).trim().to_string(),
        Media::Poll(_) => "Poll".into(),
        Media::Geo(_) | Media::GeoLive(_) => "Location".into(),
        Media::Venue(_) => "Place".into(),
        Media::Dice(_) => "Dice".into(),
        Media::WebPage(_) => String::new(),
        _ => "Attachment".into(),
    }
}

fn action_text(m: &Message) -> Option<String> {
    use tl::enums::MessageAction as A;
    let who = m.sender().and_then(|p| p.name()).unwrap_or("Someone").to_string();
    Some(match m.action()? {
        A::ChatCreate(a) => format!("{who} created the group \u{201c}{}\u{201d}", a.title),
        A::ChannelCreate(_) => "Channel created".into(),
        A::ChatEditTitle(a) => format!("{who} changed the name to \u{201c}{}\u{201d}", a.title),
        A::ChatEditPhoto(_) => format!("{who} changed the picture"),
        A::ChatDeletePhoto => format!("{who} removed the picture"),
        A::ChatAddUser(_) => format!("{who} added someone"),
        A::ChatDeleteUser(_) => format!("{who} left"),
        A::ChatJoinedByLink(_) | A::ChatJoinedByRequest => format!("{who} joined"),
        A::PinMessage => format!("{who} pinned a message"),
        A::PhoneCall(c) => if c.video { "Video call".into() } else { "Call".into() },
        A::ContactSignUp => format!("{who} joined Telegram"),
        A::HistoryClear => "History cleared".into(),
        _ => "Service message".into(),
    })
}

/// One line for the chat list
fn preview(m: &Message) -> String {
    if let Some(a) = action_text(m) {
        return a;
    }
    let text = m.text().split_whitespace().collect::<Vec<_>>().join(" ");
    let label = m.media().map(|x| media_label(&x)).unwrap_or_default();
    match (label.is_empty(), text.is_empty()) {
        (true, _) => text.chars().take(120).collect(),
        (false, true) => label,
        (false, false) => format!("{label}, {}", text.chars().take(100).collect::<String>()),
    }
}

fn msg_row(m: &Message, group: bool) -> MsgRow {
    let date = m.date().as_second();
    let service = m.action().is_some();
    MsgRow {
        id: m.id(),
        out: m.outgoing(),
        text: if service { action_text(m).unwrap_or_default() } else { m.text().to_string() },
        time: clock(date),
        day: day_label(date),
        sender: if group && !m.outgoing() && !service { m.sender().and_then(|p| p.name()).unwrap_or("").to_string() } else { String::new() },
        media: if service { String::new() } else { m.media().map(|x| media_label(&x)).unwrap_or_default() },
        photo: String::new(),
        edited: m.edit_date().is_some(),
        service,
        date,
    }
}

fn chat_kind(p: &Peer) -> i32 {
    match p {
        Peer::User(u) if u.is_self() => 4,
        Peer::User(u) if u.is_bot() => 3,
        Peer::User(_) => 0,
        Peer::Group(_) => 1,
        _ => 2,
    }
}

fn chat_id(r: &PeerRef) -> i64 {
    r.id.bot_api_dialog_id_unchecked()
}

fn chat_row(d: &Dialog) -> ChatRow {
    let (unread, pinned, muted) = match &d.raw {
        tl::enums::Dialog::Dialog(x) => {
            let tl::enums::PeerNotifySettings::Settings(n) = &x.notify_settings;
            (x.unread_count, x.pinned, n.mute_until.unwrap_or(0) as i64 > now())
        }
        _ => (0, false, false),
    };
    let kind = chat_kind(&d.peer);
    let date = d.last_message.as_ref().map(|m| m.date().as_second()).unwrap_or(0);
    let mut last = d.last_message.as_ref().map(preview).unwrap_or_default();
    // in a group, who said it
    if kind == 1 {
        if let Some(m) = d.last_message.as_ref().filter(|m| !m.outgoing() && m.action().is_none()) {
            if let Some(n) = m.sender().and_then(|p| p.name()) {
                last = format!("{}: {last}", n.split_whitespace().next().unwrap_or(n));
            }
        }
    }
    ChatRow {
        id: chat_id(&d.peer_ref()),
        name: if kind == 4 { "Saved Messages".into() } else { d.peer.name().filter(|n| !n.is_empty()).unwrap_or("Deleted account").to_string() },
        last,
        time: short_when(date),
        unread,
        kind,
        pinned,
        muted,
        out: d.last_message.as_ref().is_some_and(|m| m.outgoing()),
        date,
    }
}

/// What went wrong, in words a person can act on
fn explain(e: &InvocationError) -> String {
    let t = e.to_string();
    let up = t.to_uppercase();
    let has = |k: &str| up.contains(k);
    if has("PHONE_NUMBER_INVALID") {
        "That phone number is not valid. Write it with the country code, like +39 333 1234567".into()
    } else if has("PHONE_NUMBER_BANNED") {
        "Telegram has blocked this number".into()
    } else if has("PHONE_CODE_INVALID") || has("PHONE_CODE_EMPTY") {
        "The code is not right".into()
    } else if has("PHONE_CODE_EXPIRED") {
        "The code expired. Go back and ask for a new one".into()
    } else if has("PASSWORD_HASH_INVALID") {
        "The password is not right".into()
    } else if has("FLOOD_WAIT") || has("FLOOD_PREMIUM_WAIT") {
        let secs: u64 = t.chars().filter(|c| c.is_ascii_digit()).collect::<String>().parse().unwrap_or(0);
        if secs >= 120 { format!("Too many tries. Telegram asks to wait {} minutes", secs.div_ceil(60)) } else { format!("Too many tries. Wait {} seconds", secs.max(1)) }
    } else if has("API_ID_INVALID") || has("API_ID_PUBLISHED_FLOOD") {
        "Telegram refused this app's key (api_id and api_hash)".into()
    } else if has("AUTH_KEY_UNREGISTERED") || has("SESSION_REVOKED") || has("USER_DEACTIVATED") {
        "This device was signed out of the account. Sign in again".into()
    } else if has("CHAT_WRITE_FORBIDDEN") || has("USER_BANNED_IN_CHANNEL") || has("CHAT_SEND_PLAIN_FORBIDDEN") {
        "You cannot write in this chat".into()
    } else if has("MESSAGE_DELETE_FORBIDDEN") {
        "This message cannot be deleted".into()
    } else if matches!(e, InvocationError::Io(_)) || has("DROPPED") || has("CONNECTION") || has("TIMED OUT") || has("READ ERROR") {
        "No connection to Telegram. Check Wi-Fi or data".into()
    } else {
        format!("Telegram: {}", t.chars().take(120).collect::<String>())
    }
}

struct Open {
    id: i64,
    peer: PeerRef,
    group: bool,
    /// the oldest message on screen: older ones are asked from here
    oldest: i32,
}

struct Worker {
    client: Client,
    session: Arc<FileSession>,
    hash: String,
    send: Box<dyn Fn(Ev) + Send>,
    token: Option<LoginToken>,
    pass: Option<PasswordToken>,
    peers: HashMap<i64, (PeerRef, ChatRow)>,
    open: Option<Open>,
}

const PAGE: usize = 40;

impl Worker {
    fn ev(&self, e: Ev) {
        (self.send)(e);
    }

    async fn chats(&mut self) {
        let mut it = self.client.iter_dialogs();
        let mut rows = Vec::new();
        loop {
            match it.next().await {
                Ok(Some(d)) => {
                    // folders and the like have no chat to open
                    if !matches!(d.raw, tl::enums::Dialog::Dialog(_)) {
                        continue;
                    }
                    let row = chat_row(&d);
                    self.peers.insert(row.id, (d.peer_ref(), row.clone()));
                    rows.push(row);
                    if rows.len() >= 200 {
                        break;
                    }
                }
                Ok(None) => break,
                Err(e) => {
                    self.ev(Ev::Error(explain(&e)));
                    if rows.is_empty() {
                        return;
                    }
                    break;
                }
            }
        }
        self.push_chats();
        self.session.save();
    }

    /// The list as it is now: pinned first, then the newest
    fn push_chats(&self) {
        let mut rows: Vec<ChatRow> = self.peers.values().map(|(_, r)| r.clone()).collect();
        rows.sort_by(|a, b| b.pinned.cmp(&a.pinned).then(b.date.cmp(&a.date)));
        self.ev(Ev::Chats(rows));
    }

    async fn history(&mut self, older: bool) {
        let Some(o) = self.open.as_ref() else { return };
        let (id, peer, group, from) = (o.id, o.peer, o.group, o.oldest);
        let mut it = self.client.iter_messages(peer).limit(PAGE);
        if older && from > 0 {
            it = it.offset_id(from);
        }
        let mut msgs = Vec::new();
        loop {
            match it.next().await {
                Ok(Some(m)) => msgs.push(m),
                Ok(None) => break,
                Err(e) => {
                    self.ev(Ev::Error(explain(&e)));
                    break;
                }
            }
        }
        let more = msgs.len() >= PAGE;
        msgs.reverse();
        let rows: Vec<MsgRow> = msgs.iter().map(|m| msg_row(m, group)).collect();
        if let (Some(o), Some(first)) = (self.open.as_mut(), rows.first()) {
            o.oldest = first.id;
        }
        let (name, sub) = self.peers.get(&id).map(|(_, r)| (r.name.clone(), subtitle(r))).unwrap_or_default();
        self.ev(Ev::Messages(id, name, sub, rows, more, older));
        if !older {
            let _ = self.client.mark_as_read(peer).await;
            if let Some((_, r)) = self.peers.get_mut(&id) {
                if r.unread != 0 {
                    r.unread = 0;
                    self.push_chats();
                }
            }
        }
        // pictures, the newest first, one at a time
        for m in msgs.iter().rev().take(12) {
            if self.open.as_ref().map(|o| o.id) != Some(id) {
                break;
            }
            self.photo(id, m).await;
        }
    }

    /// The picture of a message on disk (fetched once, then kept)
    async fn photo(&self, chat: i64, m: &Message) {
        let Some(Media::Photo(p)) = m.media() else { return };
        let dir = data_dir().join("photos");
        let _ = std::fs::create_dir_all(&dir);
        let path = dir.join(format!("{}.jpg", p.id()));
        if !path.exists() {
            let tmp = dir.join(format!("{}.part", p.id()));
            if m.download_media(&tmp).await.unwrap_or(false) {
                let _ = std::fs::rename(&tmp, &path);
            } else {
                let _ = std::fs::remove_file(&tmp);
                return;
            }
        }
        self.ev(Ev::Photo(chat, m.id(), path.to_string_lossy().to_string()));
    }

    async fn update(&mut self, u: Update) {
        match u {
            Update::NewMessage(m) | Update::MessageEdited(m) => {
                let Ok(Some(pr)) = m.peer_ref().await else { return };
                let id = chat_id(&pr);
                let date = m.date().as_second();
                let open_here = self.open.as_ref().is_some_and(|o| o.id == id);
                let mut note = None;
                if let Some((_, r)) = self.peers.get_mut(&id) {
                    if date >= r.date {
                        r.last = preview(&m);
                        if r.kind == 1 && !m.outgoing() && m.action().is_none() {
                            if let Some(n) = m.sender().and_then(|p| p.name()) {
                                r.last = format!("{}: {}", n.split_whitespace().next().unwrap_or(n), r.last);
                            }
                        }
                        r.time = short_when(date);
                        r.out = m.outgoing();
                        if date > r.date && !m.outgoing() && !open_here {
                            r.unread += 1;
                            // said out loud only when it is of now (not what
                            // piled up while the phone slept) and not muted
                            if !r.muted && m.action().is_none() && now() - date < 90 {
                                note = Some((r.name.clone(), r.last.clone()));
                            }
                        }
                        r.date = date;
                    }
                    self.push_chats();
                    if let Some((who, what)) = note {
                        self.ev(Ev::Notify(who, what));
                    }
                } else {
                    // a chat that was not in the list yet
                    self.chats().await;
                }
                if open_here {
                    let group = self.open.as_ref().is_some_and(|o| o.group);
                    self.ev(Ev::Message(id, msg_row(&m, group)));
                    if !m.outgoing() {
                        let _ = self.client.mark_as_read(pr).await;
                    }
                    self.photo(id, &m).await;
                }
            }
            Update::MessageDeleted(d) => {
                if let Some(o) = self.open.as_ref() {
                    // channels say where; the others only which numbers, and
                    // those are shared by every chat that is not a channel
                    let here = match d.channel_id() {
                        Some(c) => o.peer.id.bare_id_unchecked() == c,
                        None => o.peer.id.kind() != grammers_client::session::types::PeerKind::Channel,
                    };
                    if here {
                        self.ev(Ev::Deleted(o.id, d.messages().to_vec()));
                    }
                }
            }
            _ => {}
        }
    }

    async fn signed_in(&mut self) {
        self.token = None;
        self.pass = None;
        self.session.save();
        if let Ok(me) = self.client.get_me().await {
            self.ev(Ev::Me(me.full_name()));
        }
        self.ev(Ev::Auth(4, String::new()));
        self.chats().await;
    }

    /// true: the account was signed out, the worker starts again
    async fn cmd(&mut self, c: Cmd) -> bool {
        match c {
            Cmd::Api(..) => {}
            Cmd::Phone(p) => {
                let phone: String = p.chars().filter(|c| c.is_ascii_digit() || *c == '+').collect();
                if phone.trim_start_matches('+').len() < 7 {
                    self.ev(Ev::Error("Write your phone number with the country code, like +39 333 1234567".into()));
                    return false;
                }
                self.ev(Ev::Busy(true));
                match self.client.request_login_code(&phone, &self.hash).await {
                    Ok(t) => {
                        self.token = Some(t);
                        self.ev(Ev::Auth(2, phone));
                    }
                    Err(e) => self.ev(Ev::Error(explain(&e))),
                }
                self.ev(Ev::Busy(false));
            }
            Cmd::Code(code) => {
                let Some(t) = self.token.as_ref() else {
                    self.ev(Ev::Auth(1, String::new()));
                    return false;
                };
                let code: String = code.chars().filter(|c| c.is_ascii_digit()).collect();
                self.ev(Ev::Busy(true));
                match self.client.sign_in(t, &code).await {
                    Ok(_) => self.signed_in().await,
                    Err(SignInError::PasswordRequired(p)) => {
                        let hint = p.hint().unwrap_or("").to_string();
                        self.pass = Some(p);
                        self.ev(Ev::Auth(3, hint));
                    }
                    Err(SignInError::InvalidCode) => self.ev(Ev::Error("The code is not right".into())),
                    Err(SignInError::SignUpRequired) => self.ev(Ev::Error("This number has no Telegram account yet. Make one with the official app first".into())),
                    Err(SignInError::InvalidPassword(_)) => self.ev(Ev::Error("The password is not right".into())),
                    Err(SignInError::Other(e)) => self.ev(Ev::Error(explain(&e))),
                    #[allow(unreachable_patterns)]
                    Err(e) => self.ev(Ev::Error(e.to_string())),
                }
                self.ev(Ev::Busy(false));
            }
            Cmd::Password(pw) => {
                let Some(p) = self.pass.take() else { return false };
                self.ev(Ev::Busy(true));
                match self.client.check_password(p, pw.as_bytes()).await {
                    Ok(_) => self.signed_in().await,
                    Err(SignInError::InvalidPassword(p)) => {
                        self.pass = Some(p);
                        self.ev(Ev::Error("The password is not right".into()));
                    }
                    Err(SignInError::Other(e)) => self.ev(Ev::Error(explain(&e))),
                    Err(e) => self.ev(Ev::Error(e.to_string())),
                }
                self.ev(Ev::Busy(false));
            }
            Cmd::Back => {
                self.token = None;
                self.pass = None;
                self.ev(Ev::Auth(1, String::new()));
            }
            Cmd::Chats => self.chats().await,
            Cmd::Open(id) => {
                let Some((peer, row)) = self.peers.get(&id).cloned() else { return false };
                self.open = Some(Open { id, peer, group: row.kind == 1, oldest: 0 });
                self.history(false).await;
            }
            Cmd::Close => self.open = None,
            Cmd::Older => self.history(true).await,
            Cmd::Send(text) => {
                let text = text.trim().to_string();
                let Some(o) = self.open.as_ref() else { return false };
                if text.is_empty() {
                    return false;
                }
                let (id, peer, group) = (o.id, o.peer, o.group);
                match self.client.send_message(peer, text.as_str()).await {
                    Ok(m) => {
                        self.ev(Ev::Message(id, msg_row(&m, group)));
                        if let Some((_, r)) = self.peers.get_mut(&id) {
                            r.last = preview(&m);
                            r.date = m.date().as_second();
                            r.time = short_when(r.date);
                            r.out = true;
                        }
                        self.push_chats();
                        self.ev(Ev::Sent);
                    }
                    Err(e) => self.ev(Ev::Error(explain(&e))),
                }
            }
            Cmd::Delete(mid) => {
                let Some(o) = self.open.as_ref() else { return false };
                let (id, peer) = (o.id, o.peer);
                match self.client.delete_messages(peer, &[mid]).await {
                    Ok(_) => self.ev(Ev::Deleted(id, vec![mid])),
                    Err(e) => self.ev(Ev::Error(explain(&e))),
                }
            }
            Cmd::Logout => {
                let _ = self.client.sign_out().await;
                self.session.forget();
                let _ = std::fs::remove_dir_all(data_dir().join("photos"));
                return true;
            }
        }
        false
    }
}

fn subtitle(r: &ChatRow) -> String {
    match r.kind {
        1 => "group".into(),
        2 => "channel".into(),
        3 => "bot".into(),
        4 => "your own notes and files".into(),
        _ => String::new(),
    }
}

async fn run(mut rx: mpsc::UnboundedReceiver<Cmd>, mut send: Box<dyn Fn(Ev) + Send>) {
    loop {
        // the app's key first: without it Telegram answers nothing
        let (api_id, hash) = loop {
            if let Some(k) = api_key() {
                break k;
            }
            send(Ev::Auth(0, String::new()));
            match rx.recv().await {
                Some(Cmd::Api(id, hash)) if id > 0 && hash.trim().len() >= 8 => {
                    let _ = std::fs::create_dir_all(data_dir());
                    let _ = std::fs::write(api_file(), serde_json::json!({ "id": id, "hash": hash.trim() }).to_string());
                }
                Some(Cmd::Api(..)) => send(Ev::Error("Both come from my.telegram.org: a number and a long code".into())),
                Some(_) => {}
                None => return,
            }
        };
        let session = Arc::new(FileSession::open(data_dir().join("session.json")));
        let params = ConnectionParams {
            device_model: std::fs::read_to_string("/proc/device-tree/model").map(|m| m.trim_end_matches('\0').trim().to_string()).ok().filter(|m| !m.is_empty()).unwrap_or_else(|| "Cheip OS device".into()),
            system_version: "Cheip OS".into(),
            app_version: env!("CARGO_PKG_VERSION").into(),
            ..Default::default()
        };
        let SenderPool { runner, updates, handle } = SenderPool::with_configuration(Arc::clone(&session), api_id, params);
        let client = Client::new(handle);
        let pool = tokio::spawn(runner.run());
        let mut w = Worker { client: client.clone(), session: Arc::clone(&session), hash, send, token: None, pass: None, peers: HashMap::new(), open: None };

        w.ev(Ev::Busy(true));
        let authed = loop {
            match client.is_authorized().await {
                Ok(a) => break a,
                Err(e) => {
                    // no network at start: say so and try again in a while
                    w.ev(Ev::Error(explain(&e)));
                    tokio::time::sleep(std::time::Duration::from_secs(5)).await;
                }
            }
        };
        w.ev(Ev::Busy(false));
        let mut updates = Some(updates);
        let mut stream = None;
        if authed {
            w.signed_in().await;
        } else {
            w.ev(Ev::Auth(1, String::new()));
        }
        let mut tick = tokio::time::interval(std::time::Duration::from_secs(20));
        let out = loop {
            // updates start once the account is in
            if stream.is_none() && w.token.is_none() && w.pass.is_none() && !w.peers.is_empty() {
                if let Some(u) = updates.take() {
                    match client.stream_updates(u, UpdatesConfiguration { catch_up: false }).await {
                        Ok(s) => stream = Some(s),
                        Err(e) => w.ev(Ev::Error(format!("Telegram: {e}"))),
                    }
                }
            }
            tokio::select! {
                c = rx.recv() => match c {
                    Some(c) => {
                        if w.cmd(c).await {
                            break true;
                        }
                    }
                    None => break false,
                },
                u = async { match stream.as_mut() { Some(s) => s.next().await, None => std::future::pending().await } } => match u {
                    Ok(u) => w.update(u).await,
                    Err(e) => {
                        w.ev(Ev::Error(explain(&e)));
                        tokio::time::sleep(std::time::Duration::from_secs(3)).await;
                    }
                },
                _ = tick.tick() => session.save(),
            }
        };
        session.save();
        client.disconnect();
        pool.abort();
        send = w.send;
        if !out {
            return;
        }
        send(Ev::Chats(Vec::new()));
    }
}

/// Starts the Telegram thread. `send` is called from that thread
pub fn start(send: impl Fn(Ev) + Send + 'static) -> mpsc::UnboundedSender<Cmd> {
    let (tx, rx) = mpsc::unbounded_channel();
    std::thread::spawn(move || {
        let rt = match tokio::runtime::Builder::new_current_thread().enable_all().build() {
            Ok(rt) => rt,
            Err(e) => {
                send(Ev::Error(format!("Could not start: {e}")));
                return;
            }
        };
        rt.block_on(run(rx, Box::new(send)));
    });
    tx
}
