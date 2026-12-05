//! Mail: IMAP to read and SMTP to send, straight to the mail server over
//! TLS (rustls, the same one the rest of the shell uses). No other service
//! in between, no background checks: the app talks to the server only while
//! it is open. The account lives in ~/.local/share/cheip-mail/account.json
//! (readable by the owner only)
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::sync::Arc;
use std::time::Duration;

use serde::{Deserialize, Serialize};

#[derive(Clone, Default, Serialize, Deserialize, Debug)]
pub struct Account {
    pub email: String,
    pub name: String,
    pub user: String,
    pub pass: String,
    pub imap_host: String,
    pub imap_port: u16,
    pub smtp_host: String,
    pub smtp_port: u16,
}

/// Known providers: (imap host, port, smtp host, port, note shown at setup)
pub fn preset(email: &str) -> Option<(&'static str, u16, &'static str, u16)> {
    let dom = email.rsplit('@').next().unwrap_or("").to_lowercase();
    Some(match dom.as_str() {
        "gmail.com" | "googlemail.com" => ("imap.gmail.com", 993, "smtp.gmail.com", 465),
        "libero.it" | "inwind.it" | "iol.it" | "blu.it" | "giallo.it" => ("imapmail.libero.it", 993, "smtp.libero.it", 465),
        "virgilio.it" | "alice.it" | "tim.it" | "tin.it" => ("in.virgilio.it", 993, "out.virgilio.it", 465),
        "tiscali.it" => ("imap.tiscali.it", 993, "smtp.tiscali.it", 465),
        "aruba.it" | "pec.it" => ("imaps.aruba.it", 993, "smtps.aruba.it", 465),
        "icloud.com" | "me.com" | "mac.com" => ("imap.mail.me.com", 993, "smtp.mail.me.com", 587),
        "yahoo.com" | "yahoo.it" | "ymail.com" => ("imap.mail.yahoo.com", 993, "smtp.mail.yahoo.com", 465),
        "gmx.com" | "gmx.net" | "gmx.de" | "gmx.it" => ("imap.gmx.com", 993, "mail.gmx.com", 465),
        "zoho.com" | "zohomail.eu" => ("imap.zoho.com", 993, "smtp.zoho.com", 465),
        "proton.me" | "protonmail.com" => return None,
        "fastmail.com" => ("imap.fastmail.com", 993, "smtp.fastmail.com", 465),
        "yandex.com" | "yandex.ru" => ("imap.yandex.com", 993, "smtp.yandex.com", 465),
        "mail.ru" => ("imap.mail.ru", 993, "smtp.mail.ru", 465),
        _ => return None,
    })
}

/// Microsoft mail turned password logins off: it needs its own sign-in
pub fn is_microsoft(email: &str) -> bool {
    let dom = email.rsplit('@').next().unwrap_or("").to_lowercase();
    dom.starts_with("outlook.") || dom.starts_with("hotmail.") || dom.starts_with("live.") || dom == "msn.com"
}

pub fn is_gmail(acc: &Account) -> bool {
    acc.imap_host.ends_with("gmail.com")
}

fn dir() -> Option<std::path::PathBuf> {
    let home = std::env::var_os("HOME")?;
    Some(std::path::PathBuf::from(home).join(".local/share/cheip-mail"))
}

pub fn cache_dir() -> Option<std::path::PathBuf> {
    let home = std::env::var_os("HOME")?;
    Some(std::path::PathBuf::from(home).join(".cache/cheip-mail"))
}

pub fn load_account() -> Option<Account> {
    let f = dir()?.join("account.json");
    serde_json::from_str(&std::fs::read_to_string(f).ok()?).ok()
}

pub fn save_account(a: &Account) -> io::Result<()> {
    let d = dir().ok_or_else(|| io::Error::other("no home"))?;
    std::fs::create_dir_all(&d)?;
    let f = d.join("account.json");
    let tmp = d.join("account.json.tmp");
    {
        use std::os::unix::fs::OpenOptionsExt;
        let mut o = std::fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&tmp)?;
        o.write_all(serde_json::to_string(a).unwrap_or_default().as_bytes())?;
    }
    std::fs::rename(tmp, f)
}

pub fn forget_account() {
    if let Some(d) = dir() {
        let _ = std::fs::remove_file(d.join("account.json"));
    }
    if let Some(c) = cache_dir() {
        let _ = std::fs::remove_dir_all(c);
    }
}

// ---- TLS ----

trait Rw: Read + Write + Send {}
impl<T: Read + Write + Send> Rw for T {}

fn tls_config() -> Arc<rustls::ClientConfig> {
    static CFG: once_cell::sync::OnceCell<Arc<rustls::ClientConfig>> = once_cell::sync::OnceCell::new();
    CFG.get_or_init(|| {
        let mut roots = rustls::RootCertStore::empty();
        roots.extend(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
        let cfg = rustls::ClientConfig::builder_with_provider(Arc::new(rustls::crypto::ring::default_provider()))
            .with_safe_default_protocol_versions()
            .expect("tls versions")
            .with_root_certificates(roots)
            .with_no_client_auth();
        Arc::new(cfg)
    })
    .clone()
}

fn tcp(host: &str, port: u16) -> io::Result<TcpStream> {
    let mut last = io::Error::other("no address");
    for a in (host, port).to_socket_addrs()? {
        match TcpStream::connect_timeout(&a, Duration::from_secs(12)) {
            Ok(s) => {
                s.set_read_timeout(Some(Duration::from_secs(40)))?;
                s.set_write_timeout(Some(Duration::from_secs(40)))?;
                return Ok(s);
            }
            Err(e) => last = e,
        }
    }
    Err(last)
}

fn wrap(host: &str, s: TcpStream) -> io::Result<rustls::StreamOwned<rustls::ClientConnection, TcpStream>> {
    let name = rustls::pki_types::ServerName::try_from(host.to_string()).map_err(|_| io::Error::other("bad server name"))?;
    let conn = rustls::ClientConnection::new(tls_config(), name).map_err(io::Error::other)?;
    Ok(rustls::StreamOwned::new(conn, s))
}

// ---- IMAP ----

/// One response line, with its literals ({n} byte blocks) taken out: each
/// one stands as \u{1} in the text
pub struct Line {
    pub text: String,
    pub lits: Vec<Vec<u8>>,
}

pub struct Imap {
    r: BufReader<Box<dyn Rw>>,
    tag: u32,
    pub caps: String,
    pub selected: String,
    pub exists: u32,
}

fn quote(s: &str) -> String {
    format!("\"{}\"", s.replace('\\', "\\\\").replace('"', "\\\""))
}

fn lit_len(s: &str) -> Option<usize> {
    let s = s.strip_suffix('}')?;
    let i = s.rfind('{')?;
    s[i + 1..].trim_end_matches('+').parse().ok()
}

impl Imap {
    pub fn connect(acc: &Account) -> io::Result<Imap> {
        let s = tcp(&acc.imap_host, acc.imap_port)?;
        let t = wrap(&acc.imap_host, s)?;
        let mut m = Imap { r: BufReader::with_capacity(32 * 1024, Box::new(t)), tag: 0, caps: String::new(), selected: String::new(), exists: 0 };
        let hello = m.item()?;
        if !hello.text.starts_with("* OK") && !hello.text.starts_with("* PREAUTH") {
            return Err(io::Error::other(hello.text));
        }
        let user = if acc.user.is_empty() { &acc.email } else { &acc.user };
        m.cmd(&format!("LOGIN {} {}", quote(user), quote(&acc.pass))).map_err(|e| io::Error::new(io::ErrorKind::PermissionDenied, e.to_string()))?;
        let caps = m.cmd("CAPABILITY")?;
        m.caps = caps.iter().map(|l| l.text.to_uppercase()).collect::<Vec<_>>().join(" ");
        Ok(m)
    }

    fn item(&mut self) -> io::Result<Line> {
        let mut text = String::new();
        let mut lits = Vec::new();
        loop {
            let mut buf = Vec::new();
            if self.r.read_until(b'\n', &mut buf)? == 0 {
                return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "connection closed"));
            }
            let s = String::from_utf8_lossy(&buf).trim_end_matches(['\r', '\n']).to_string();
            if let Some(n) = lit_len(&s) {
                text.push_str(&s[..s.rfind('{').unwrap_or(s.len())]);
                text.push('\u{1}');
                let mut b = vec![0u8; n];
                self.r.read_exact(&mut b)?;
                lits.push(b);
                continue;
            }
            text.push_str(&s);
            return Ok(Line { text, lits });
        }
    }

    fn send_tagged(&mut self, c: &str) -> io::Result<String> {
        self.tag += 1;
        let t = format!("c{}", self.tag);
        let w = self.r.get_mut();
        w.write_all(format!("{t} {c}\r\n").as_bytes())?;
        w.flush()?;
        Ok(t)
    }

    fn finish(&mut self, t: &str) -> io::Result<Vec<Line>> {
        let mut out = Vec::new();
        let pre = format!("{t} ");
        loop {
            let l = self.item()?;
            if let Some(rest) = l.text.strip_prefix(&pre) {
                if rest.starts_with("OK") {
                    return Ok(out);
                }
                return Err(io::Error::other(rest.trim_start_matches("NO ").trim_start_matches("BAD ").to_string()));
            }
            if let Some(n) = l.text.strip_prefix("* ").and_then(|r| r.strip_suffix(" EXISTS")) {
                self.exists = n.trim().parse().unwrap_or(self.exists);
            }
            out.push(l);
        }
    }

    pub fn cmd(&mut self, c: &str) -> io::Result<Vec<Line>> {
        let t = self.send_tagged(c)?;
        self.finish(&t)
    }

    pub fn select(&mut self, folder: &str) -> io::Result<u32> {
        self.exists = 0;
        self.selected.clear();
        self.cmd(&format!("SELECT {}", quote(folder)))?;
        self.selected = folder.to_string();
        Ok(self.exists)
    }

    pub fn append(&mut self, folder: &str, msg: &[u8]) -> io::Result<()> {
        let t = self.send_tagged(&format!("APPEND {} (\\Seen) {{{}}}", quote(folder), msg.len()))?;
        loop {
            let l = self.item()?;
            if l.text.starts_with('+') {
                break;
            }
            if l.text.starts_with(&t) {
                return Err(io::Error::other(l.text));
            }
        }
        let w = self.r.get_mut();
        w.write_all(msg)?;
        w.write_all(b"\r\n")?;
        w.flush()?;
        self.finish(&t).map(|_| ())
    }

    pub fn logout(mut self) {
        let _ = self.cmd("LOGOUT");
    }
}

// ---- folders ----

#[derive(Clone, Serialize, Deserialize, Debug, PartialEq)]
pub struct Folder {
    /// the server's name (modified UTF-7), used in commands
    pub raw: String,
    pub label: String,
    /// inbox, sent, drafts, trash, junk, all, other
    pub kind: String,
}

/// IMAP's modified UTF-7 folder names ("Posta &AOg-" and so on) to text
pub fn utf7_decode(s: &str) -> String {
    let mut out = String::new();
    let mut it = s.split('&');
    if let Some(first) = it.next() {
        out.push_str(first);
    }
    for part in it {
        let Some(end) = part.find('-') else {
            out.push('&');
            out.push_str(part);
            continue;
        };
        let (enc, rest) = (&part[..end], &part[end + 1..]);
        if enc.is_empty() {
            out.push('&');
        } else {
            let b = b64_decode(&enc.replace(',', "/"));
            let units: Vec<u16> = b.chunks(2).filter(|c| c.len() == 2).map(|c| u16::from_be_bytes([c[0], c[1]])).collect();
            out.push_str(&String::from_utf16_lossy(&units));
        }
        out.push_str(rest);
    }
    out
}

fn parse_list(l: &Line) -> Option<(String, String)> {
    let t = l.text.strip_prefix("* LIST ")?;
    let flags_end = t.find(')')?;
    let flags = t[..flags_end].trim_start_matches('(').to_string();
    let rest = t[flags_end + 1..].trim_start();
    // the delimiter: "/" or NIL
    let rest = if let Some(r) = rest.strip_prefix("NIL") {
        r.trim_start()
    } else {
        let r = rest.strip_prefix('"')?;
        let mut i = 0;
        let b = r.as_bytes();
        while i < b.len() && b[i] != b'"' {
            if b[i] == b'\\' {
                i += 1;
            }
            i += 1;
        }
        r.get(i + 1..)?.trim_start()
    };
    let name = if rest == "\u{1}" {
        String::from_utf8_lossy(l.lits.first()?).to_string()
    } else if let Some(q) = rest.strip_prefix('"') {
        q.strip_suffix('"').unwrap_or(q).replace("\\\"", "\"").replace("\\\\", "\\")
    } else {
        rest.to_string()
    };
    Some((flags, name))
}

pub fn folders(m: &mut Imap) -> io::Result<Vec<Folder>> {
    let lines = m.cmd("LIST \"\" \"*\"")?;
    let mut v = Vec::new();
    for l in &lines {
        let Some((flags, raw)) = parse_list(l) else { continue };
        let f = flags.to_lowercase();
        if f.contains("\\noselect") || f.contains("\\nonexistent") {
            continue;
        }
        let low = raw.to_lowercase();
        let leaf = low.rsplit(['/', '.']).next().unwrap_or(&low).to_string();
        let kind = if raw.eq_ignore_ascii_case("INBOX") {
            "inbox"
        } else if f.contains("\\sent") || matches!(leaf.as_str(), "sent" | "sent mail" | "sent items" | "sent messages" | "posta inviata" | "inviata" | "inviati") {
            "sent"
        } else if f.contains("\\trash") || matches!(leaf.as_str(), "trash" | "deleted" | "deleted items" | "deleted messages" | "cestino" | "bin") {
            "trash"
        } else if f.contains("\\junk") || matches!(leaf.as_str(), "spam" | "junk" | "junk e-mail" | "posta indesiderata" | "bulk mail") {
            "junk"
        } else if f.contains("\\drafts") || matches!(leaf.as_str(), "drafts" | "bozze" | "draft") {
            "drafts"
        } else if f.contains("\\all") || f.contains("\\important") || f.contains("\\flagged") {
            "all"
        } else {
            "other"
        };
        let label = match kind {
            "inbox" => "Inbox".to_string(),
            "sent" => "Sent".to_string(),
            "trash" => "Trash".to_string(),
            "junk" => "Spam".to_string(),
            "drafts" => "Drafts".to_string(),
            _ => {
                let d = utf7_decode(&raw);
                d.strip_prefix("[Gmail]/").or_else(|| d.strip_prefix("INBOX.")).unwrap_or(&d).to_string()
            }
        };
        // one of each special folder (Gmail lists some twice under labels)
        if kind != "other" && kind != "all" && v.iter().any(|x: &Folder| x.kind == kind) {
            continue;
        }
        v.push(Folder { raw, label, kind: kind.into() });
    }
    let rank = |k: &str| match k {
        "inbox" => 0,
        "sent" => 1,
        "drafts" => 2,
        "junk" => 3,
        "trash" => 4,
        "other" => 5,
        _ => 6,
    };
    v.sort_by(|a, b| rank(&a.kind).cmp(&rank(&b.kind)).then(a.label.to_lowercase().cmp(&b.label.to_lowercase())));
    if !v.iter().any(|f| f.kind == "inbox") {
        v.insert(0, Folder { raw: "INBOX".into(), label: "Inbox".into(), kind: "inbox".into() });
    }
    Ok(v)
}

// ---- message list ----

#[derive(Clone, Serialize, Deserialize, Debug, Default)]
pub struct Summary {
    pub uid: u32,
    pub from: String,
    pub addr: String,
    pub subject: String,
    pub snippet: String,
    pub date: i64,
    pub seen: bool,
    pub attach: bool,
}

/// What follows `key` in a FETCH response: a literal, a quoted string or NIL
fn section(l: &Line, key: &str) -> Vec<u8> {
    let Some(p) = l.text.find(key) else { return Vec::new() };
    let after = &l.text[p + key.len()..];
    // skip the rest of "[HEADER.FIELDS (...)]" and a "<0>" the server echoes
    let mut rest = after;
    if !key.ends_with(']') {
        if let Some(i) = rest.find(']') {
            rest = &rest[i + 1..];
        }
    }
    if rest.starts_with('<') {
        if let Some(i) = rest.find('>') {
            rest = &rest[i + 1..];
        }
    }
    let rest = rest.trim_start();
    if rest.starts_with('\u{1}') {
        let idx = l.text[..l.text.len() - rest.len()].matches('\u{1}').count();
        return l.lits.get(idx).cloned().unwrap_or_default();
    }
    if let Some(q) = rest.strip_prefix('"') {
        if let Some(e) = q.find('"') {
            return q[..e].as_bytes().to_vec();
        }
    }
    Vec::new()
}

fn num_after(text: &str, key: &str) -> Option<u32> {
    let p = text.find(key)? + key.len();
    text[p..].split(|c: char| !c.is_ascii_digit()).next()?.parse().ok()
}

fn header_text(v: &str) -> String {
    // encoded words were decoded by mailparse; collapse folding
    v.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// "Name <addr>" to (name, addr)
pub fn split_addr(v: &str) -> (String, String) {
    if let Ok(list) = mailparse::addrparse(v) {
        for a in list.iter() {
            match a {
                mailparse::MailAddr::Single(s) => return (s.display_name.clone().unwrap_or_default().trim_matches('"').to_string(), s.addr.clone()),
                mailparse::MailAddr::Group(g) => {
                    if let Some(s) = g.addrs.first() {
                        return (s.display_name.clone().unwrap_or_default(), s.addr.clone());
                    }
                }
            }
        }
    }
    (String::new(), v.trim().to_string())
}

/// The first text of a message, from its headers and the first bytes of its
/// body: enough for the line under the subject
fn snippet(headers: &[u8], text: &[u8]) -> (String, bool) {
    let mut raw = headers.to_vec();
    if !raw.ends_with(b"\r\n\r\n") && !raw.ends_with(b"\n\n") {
        raw.extend_from_slice(b"\r\n");
    }
    raw.extend_from_slice(text);
    let Ok(m) = mailparse::parse_mail(&raw) else { return (String::new(), false) };
    let attach = m.ctype.mimetype.eq_ignore_ascii_case("multipart/mixed");
    let body = best_text(&m, true).map(|(t, _)| t).unwrap_or_default();
    let s: String = body.split_whitespace().collect::<Vec<_>>().join(" ").chars().take(160).collect();
    (s, attach)
}

pub fn list(m: &mut Imap, folder: &str, count: u32, before_seq: Option<u32>) -> io::Result<(Vec<Summary>, u32)> {
    let n = m.select(folder)?;
    if n == 0 {
        return Ok((Vec::new(), 0));
    }
    let top = before_seq.map(|b| b.saturating_sub(1)).unwrap_or(n).min(n);
    if top == 0 {
        return Ok((Vec::new(), 0));
    }
    let lo = top.saturating_sub(count - 1).max(1);
    let lines = m.cmd(&format!(
        "FETCH {lo}:{top} (UID FLAGS INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT DATE CONTENT-TYPE CONTENT-TRANSFER-ENCODING)] BODY.PEEK[TEXT]<0.1500>)"
    ))?;
    let mut v = Vec::new();
    for l in &lines {
        if !l.text.contains(" FETCH ") {
            continue;
        }
        let Some(uid) = num_after(&l.text, "UID ") else { continue };
        let flags = l.text.find("FLAGS (").map(|p| &l.text[p + 7..]).and_then(|f| f.find(')').map(|e| f[..e].to_string())).unwrap_or_default();
        let hdr = section(l, "BODY[HEADER.FIELDS");
        let txt = section(l, "BODY[TEXT]");
        let (heads, _) = mailparse::parse_headers(&hdr).unwrap_or_default();
        let get = |k: &str| heads.iter().find(|h| h.get_key().eq_ignore_ascii_case(k)).map(|h| header_text(&h.get_value())).unwrap_or_default();
        let (name, addr) = split_addr(&get("From"));
        let date = mailparse::dateparse(&get("Date")).unwrap_or(0);
        let (snip, attach) = snippet(&hdr, &txt);
        v.push(Summary {
            uid,
            from: if name.is_empty() { addr.clone() } else { name },
            addr,
            subject: get("Subject"),
            snippet: snip,
            date,
            seen: flags.contains("\\Seen"),
            attach,
        });
    }
    v.sort_by(|a, b| b.uid.cmp(&a.uid));
    Ok((v, lo))
}

// ---- one message ----

#[derive(Clone, Default, Debug)]
pub struct Attachment {
    pub name: String,
    pub data: Vec<u8>,
}

#[derive(Clone, Default, Debug)]
pub struct Message {
    pub uid: u32,
    pub from: String,
    pub addr: String,
    pub reply_to: String,
    pub to: String,
    pub cc: String,
    pub subject: String,
    pub date: i64,
    pub text: String,
    pub html: Option<String>,
    pub message_id: String,
    pub references: String,
    pub atts: Vec<Attachment>,
}

/// The readable text of a message: text/plain, or text/html made plain.
/// (text, came from html)
fn best_text(m: &mailparse::ParsedMail, lenient: bool) -> Option<(String, bool)> {
    let mt = m.ctype.mimetype.to_lowercase();
    if m.subparts.is_empty() {
        let disp = m.get_content_disposition();
        if disp.disposition == mailparse::DispositionType::Attachment {
            return None;
        }
        let body = match m.get_body() {
            Ok(b) => b,
            Err(_) if lenient => String::from_utf8_lossy(&m.get_body_raw().unwrap_or_default()).to_string(),
            Err(_) => return None,
        };
        if mt == "text/plain" || mt.is_empty() {
            return Some((body, false));
        }
        if mt == "text/html" {
            return Some((html_to_text(&body), true));
        }
        return None;
    }
    // alternatives: the plain one first; mixed: the first readable part
    if mt == "multipart/alternative" {
        if let Some(p) = m.subparts.iter().find(|p| p.ctype.mimetype.eq_ignore_ascii_case("text/plain")) {
            if let Some(t) = best_text(p, lenient) {
                if !t.0.trim().is_empty() {
                    return Some(t);
                }
            }
        }
    }
    m.subparts.iter().find_map(|p| best_text(p, lenient))
}

fn find_html(m: &mailparse::ParsedMail) -> Option<String> {
    if m.subparts.is_empty() {
        if m.ctype.mimetype.eq_ignore_ascii_case("text/html") && m.get_content_disposition().disposition != mailparse::DispositionType::Attachment {
            return m.get_body().ok();
        }
        return None;
    }
    m.subparts.iter().find_map(find_html)
}

fn collect_atts(m: &mailparse::ParsedMail, out: &mut Vec<Attachment>) {
    if !m.subparts.is_empty() {
        for p in &m.subparts {
            collect_atts(p, out);
        }
        return;
    }
    let d = m.get_content_disposition();
    let name = d.params.get("filename").cloned().or_else(|| m.ctype.params.get("name").cloned());
    let is_att = d.disposition == mailparse::DispositionType::Attachment || (name.is_some() && !m.ctype.mimetype.starts_with("text/"));
    if is_att {
        if let Ok(data) = m.get_body_raw() {
            out.push(Attachment { name: name.unwrap_or_else(|| "attachment".into()), data });
        }
    }
}

pub fn fetch(m: &mut Imap, folder: &str, uid: u32) -> io::Result<Message> {
    if m.selected != folder {
        m.select(folder)?;
    }
    let lines = m.cmd(&format!("UID FETCH {uid} (BODY.PEEK[])"))?;
    let raw = lines.iter().find(|l| l.text.contains(" FETCH ")).map(|l| section(l, "BODY[]")).unwrap_or_default();
    if raw.is_empty() {
        return Err(io::Error::other("The message is gone from the server"));
    }
    let _ = m.cmd(&format!("UID STORE {uid} +FLAGS.SILENT (\\Seen)"));
    let p = mailparse::parse_mail(&raw).map_err(io::Error::other)?;
    let get = |k: &str| p.headers.iter().find(|h| h.get_key().eq_ignore_ascii_case(k)).map(|h| header_text(&h.get_value())).unwrap_or_default();
    let (name, addr) = split_addr(&get("From"));
    let mut atts = Vec::new();
    collect_atts(&p, &mut atts);
    let (text, _) = best_text(&p, true).unwrap_or_default();
    Ok(Message {
        uid,
        from: if name.is_empty() { addr.clone() } else { name },
        addr,
        reply_to: get("Reply-To"),
        to: get("To"),
        cc: get("Cc"),
        subject: get("Subject"),
        date: mailparse::dateparse(&get("Date")).unwrap_or(0),
        text: tidy(&text),
        html: find_html(&p),
        message_id: get("Message-ID"),
        references: get("References"),
        atts,
    })
}

/// To the trash (or gone for good when already there)
pub fn delete(m: &mut Imap, folder: &str, uid: u32, trash: Option<&str>) -> io::Result<()> {
    if m.selected != folder {
        m.select(folder)?;
    }
    if let Some(t) = trash.filter(|t| *t != folder) {
        if m.caps.contains("MOVE") {
            return m.cmd(&format!("UID MOVE {uid} {}", quote(t))).map(|_| ());
        }
        m.cmd(&format!("UID COPY {uid} {}", quote(t)))?;
    }
    m.cmd(&format!("UID STORE {uid} +FLAGS.SILENT (\\Deleted)"))?;
    if m.caps.contains("UIDPLUS") {
        m.cmd(&format!("UID EXPUNGE {uid}"))?;
    } else {
        m.cmd("EXPUNGE")?;
    }
    Ok(())
}

pub fn mark_unread(m: &mut Imap, folder: &str, uid: u32) -> io::Result<()> {
    if m.selected != folder {
        m.select(folder)?;
    }
    m.cmd(&format!("UID STORE {uid} -FLAGS.SILENT (\\Seen)")).map(|_| ())
}

// ---- text ----

fn entity(e: &str) -> Option<String> {
    Some(match e {
        "amp" => "&".into(),
        "lt" => "<".into(),
        "gt" => ">".into(),
        "quot" => "\"".into(),
        "apos" => "'".into(),
        "nbsp" => " ".into(),
        "zwnj" | "zwj" | "shy" => String::new(),
        "rsquo" | "lsquo" => "'".into(),
        "rdquo" | "ldquo" => "\"".into(),
        "hellip" => "...".into(),
        "mdash" | "ndash" => "-".into(),
        "euro" => "€".into(),
        "copy" => "©".into(),
        "egrave" => "è".into(),
        "eacute" => "é".into(),
        "agrave" => "à".into(),
        "ograve" => "ò".into(),
        "ugrave" => "ù".into(),
        "igrave" => "ì".into(),
        _ => {
            let n = e.strip_prefix('#')?;
            let c = if let Some(h) = n.strip_prefix(['x', 'X']) { u32::from_str_radix(h, 16).ok()? } else { n.parse().ok()? };
            char::from_u32(c)?.to_string()
        }
    })
}

/// HTML mail as plain text: blocks become lines, tags go, entities decode
pub fn html_to_text(h: &str) -> String {
    let low = h.to_lowercase();
    let mut out = String::with_capacity(h.len() / 3);
    let b = h.as_bytes();
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'<' {
            // whole blocks that are not text
            let skip = ["<style", "<script", "<head", "<title"].iter().find(|t| low[i..].starts_with(*t)).map(|t| t[1..].to_string());
            if let Some(tag) = skip {
                let close = format!("</{tag}");
                i = low[i..].find(&close).map(|p| i + p).unwrap_or(b.len());
                i = low[i..].find('>').map(|p| i + p + 1).unwrap_or(b.len());
                continue;
            }
            if low[i..].starts_with("<!--") {
                i = low[i..].find("-->").map(|p| i + p + 3).unwrap_or(b.len());
                continue;
            }
            let end = low[i..].find('>').map(|p| i + p).unwrap_or(b.len());
            let tag = &low[i + 1..end.min(low.len())];
            let name: String = tag.trim_start_matches('/').chars().take_while(|c| c.is_ascii_alphanumeric()).collect();
            match name.as_str() {
                "br" | "tr" | "div" | "p" | "h1" | "h2" | "h3" | "h4" | "table" | "ul" | "ol" | "blockquote" | "hr" => out.push('\n'),
                "li" if !tag.starts_with('/') => out.push_str("\n• "),
                "td" | "th" => out.push(' '),
                _ => {}
            }
            if name == "p" || name == "h1" || name == "h2" || name == "h3" {
                out.push('\n');
            }
            i = end + 1;
            continue;
        }
        if b[i] == b'&' {
            if let Some(e) = h[i + 1..].find(';').filter(|e| *e <= 8) {
                if let Some(s) = entity(&h[i + 1..i + 1 + e]) {
                    out.push_str(&s);
                    i += e + 2;
                    continue;
                }
            }
        }
        let ch = h[i..].chars().next().unwrap_or(' ');
        if ch == '\n' || ch == '\r' || ch == '\t' {
            out.push(' ');
        } else {
            out.push(ch);
        }
        i += ch.len_utf8();
    }
    out
}

/// Lines trimmed, runs of blank lines down to one, long text capped
fn tidy(t: &str) -> String {
    let mut out = String::new();
    let mut blank = 0;
    for l in t.lines() {
        let l = l.split_whitespace().collect::<Vec<_>>().join(" ");
        if l.is_empty() {
            blank += 1;
            if blank > 1 {
                continue;
            }
        } else {
            blank = 0;
        }
        out.push_str(&l);
        out.push('\n');
    }
    let out = out.trim().to_string();
    if out.chars().count() > 30000 {
        let mut s: String = out.chars().take(30000).collect();
        s.push_str("\n\n[...]");
        return s;
    }
    out
}

// ---- sending ----

const B64: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

pub fn b64(data: &[u8]) -> String {
    let mut s = String::with_capacity(data.len() * 4 / 3 + 4);
    for c in data.chunks(3) {
        let n = (c[0] as u32) << 16 | (*c.get(1).unwrap_or(&0) as u32) << 8 | *c.get(2).unwrap_or(&0) as u32;
        s.push(B64[(n >> 18) as usize & 63] as char);
        s.push(B64[(n >> 12) as usize & 63] as char);
        s.push(if c.len() > 1 { B64[(n >> 6) as usize & 63] as char } else { '=' });
        s.push(if c.len() > 2 { B64[n as usize & 63] as char } else { '=' });
    }
    s
}

fn b64_decode(s: &str) -> Vec<u8> {
    let mut out = Vec::new();
    let mut buf = 0u32;
    let mut bits = 0;
    for c in s.bytes() {
        let v = match B64.iter().position(|x| *x == c) {
            Some(v) => v as u32,
            None => continue,
        };
        buf = buf << 6 | v;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((buf >> bits) as u8);
        }
    }
    out
}

/// A header value, as an encoded word when it is not plain ASCII
fn enc_header(v: &str) -> String {
    if v.is_ascii() {
        v.to_string()
    } else {
        format!("=?UTF-8?B?{}?=", b64(v.as_bytes()))
    }
}

pub struct Outgoing {
    pub to: Vec<String>,
    pub subject: String,
    pub body: String,
    pub in_reply_to: String,
    pub references: String,
}

/// Addresses typed in "To": separated by commas, semicolons or spaces
pub fn parse_recipients(s: &str) -> Vec<String> {
    s.split([',', ';', ' ', '\n'])
        .map(|a| a.trim().trim_matches(['<', '>']).to_string())
        .filter(|a| a.contains('@') && a.contains('.'))
        .collect()
}

pub fn build(acc: &Account, o: &Outgoing) -> Vec<u8> {
    let now = chrono::Local::now();
    let host = acc.email.rsplit('@').next().unwrap_or("cheipos.local");
    let from = if acc.name.is_empty() { acc.email.clone() } else { format!("{} <{}>", enc_header(&acc.name), acc.email) };
    let mut m = String::new();
    m.push_str(&format!("From: {from}\r\n"));
    m.push_str(&format!("To: {}\r\n", o.to.join(", ")));
    m.push_str(&format!("Subject: {}\r\n", enc_header(&o.subject)));
    m.push_str(&format!("Date: {}\r\n", now.to_rfc2822()));
    m.push_str(&format!("Message-ID: <{}.{}@{}>\r\n", now.timestamp_millis(), std::process::id(), host));
    if !o.in_reply_to.is_empty() {
        m.push_str(&format!("In-Reply-To: {}\r\n", o.in_reply_to));
        m.push_str(&format!("References: {}\r\n", if o.references.is_empty() { o.in_reply_to.clone() } else { format!("{} {}", o.references, o.in_reply_to) }));
    }
    m.push_str("MIME-Version: 1.0\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\nUser-Agent: Cheip OS Mail\r\n\r\n");
    let body = o.body.replace("\r\n", "\n").replace('\n', "\r\n");
    let enc = b64(body.as_bytes());
    for chunk in enc.as_bytes().chunks(76) {
        m.push_str(std::str::from_utf8(chunk).unwrap_or(""));
        m.push_str("\r\n");
    }
    m.into_bytes()
}

fn smtp_reply<S: Read>(s: &mut S) -> io::Result<(u16, String)> {
    let mut all = String::new();
    loop {
        let mut line = Vec::new();
        let mut b = [0u8; 1];
        loop {
            if s.read(&mut b)? == 0 {
                return Err(io::Error::new(io::ErrorKind::UnexpectedEof, "mail server closed the connection"));
            }
            line.push(b[0]);
            if b[0] == b'\n' {
                break;
            }
        }
        let l = String::from_utf8_lossy(&line).trim_end().to_string();
        all.push_str(&l);
        all.push('\n');
        if l.len() < 4 || l.as_bytes()[3] != b'-' {
            let code = l.get(..3).and_then(|c| c.parse().ok()).unwrap_or(0);
            return Ok((code, all));
        }
    }
}

fn smtp_cmd<S: Read + Write>(s: &mut S, c: &str, ok: &[u16]) -> io::Result<String> {
    s.write_all(c.as_bytes())?;
    s.write_all(b"\r\n")?;
    s.flush()?;
    let (code, text) = smtp_reply(s)?;
    if ok.contains(&code) {
        Ok(text)
    } else {
        Err(io::Error::other(text.lines().last().unwrap_or("").to_string()))
    }
}

pub fn send(acc: &Account, to: &[String], msg: &[u8]) -> io::Result<()> {
    let mut plain = tcp(&acc.smtp_host, acc.smtp_port)?;
    let mut s: Box<dyn Rw> = if acc.smtp_port == 465 {
        Box::new(wrap(&acc.smtp_host, plain)?)
    } else {
        // STARTTLS: hello in the clear, then everything over TLS
        let (c, t) = smtp_reply(&mut plain)?;
        if c != 220 {
            return Err(io::Error::other(t));
        }
        smtp_cmd(&mut plain, "EHLO cheipos", &[250])?;
        smtp_cmd(&mut plain, "STARTTLS", &[220])?;
        let mut t = wrap(&acc.smtp_host, plain)?;
        smtp_cmd(&mut t, "EHLO cheipos", &[250])?;
        Box::new(t)
    };
    let caps = if acc.smtp_port == 465 {
        let (c, t) = smtp_reply(&mut s)?;
        if c != 220 {
            return Err(io::Error::other(t));
        }
        smtp_cmd(&mut s, "EHLO cheipos", &[250])?
    } else {
        smtp_cmd(&mut s, "EHLO cheipos", &[250])?
    };
    let user = if acc.user.is_empty() { &acc.email } else { &acc.user };
    let auth = if caps.to_uppercase().contains("PLAIN") || !caps.to_uppercase().contains("LOGIN") {
        smtp_cmd(&mut s, &format!("AUTH PLAIN {}", b64(format!("\0{user}\0{}", acc.pass).as_bytes())), &[235])
    } else {
        smtp_cmd(&mut s, "AUTH LOGIN", &[334])
            .and_then(|_| smtp_cmd(&mut s, &b64(user.as_bytes()), &[334]))
            .and_then(|_| smtp_cmd(&mut s, &b64(acc.pass.as_bytes()), &[235]))
    };
    auth.map_err(|e| io::Error::new(io::ErrorKind::PermissionDenied, e.to_string()))?;
    smtp_cmd(&mut s, &format!("MAIL FROM:<{}>", acc.email), &[250])?;
    for r in to {
        smtp_cmd(&mut s, &format!("RCPT TO:<{r}>"), &[250, 251])?;
    }
    smtp_cmd(&mut s, "DATA", &[354])?;
    // dot-stuffing: a line that starts with "." gets one more
    let mut data = Vec::with_capacity(msg.len() + 16);
    let mut start = true;
    for &c in msg {
        if start && c == b'.' {
            data.push(b'.');
        }
        data.push(c);
        start = c == b'\n';
    }
    if !data.ends_with(b"\r\n") {
        data.extend_from_slice(b"\r\n");
    }
    data.extend_from_slice(b".");
    s.write_all(&data)?;
    smtp_cmd(&mut s, "", &[250])?;
    let _ = smtp_cmd(&mut s, "QUIT", &[221]);
    Ok(())
}

/// The words to show for a failure
pub fn explain(e: &io::Error, acc: &Account) -> String {
    let t = e.to_string();
    let low = t.to_lowercase();
    if e.kind() == io::ErrorKind::PermissionDenied || low.contains("authenticat") || low.contains("invalid credentials") || low.contains("login") {
        if is_gmail(acc) {
            return "Google refused the password. Gmail needs an app password: myaccount.google.com/apppasswords".into();
        }
        return "The server refused the email or the password".into();
    }
    if low.contains("failed to lookup") || low.contains("name or service") || low.contains("no address") || low.contains("resolve") {
        return "No connection to the mail server. Check Wi-Fi or data".into();
    }
    if low.contains("timed out") || low.contains("would block") {
        return "The mail server did not answer in time".into();
    }
    if low.contains("certificate") {
        return "The server's security certificate is not valid".into();
    }
    let t: String = t.chars().take(140).collect();
    format!("Mail error: {t}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn b64_roundtrip() {
        for s in ["", "a", "ab", "abc", "\0user\0pass", "Ciao è"] {
            assert_eq!(b64_decode(&b64(s.as_bytes())), s.as_bytes());
        }
        assert_eq!(b64(b"\0u\0p"), "AHUAcA==");
    }

    #[test]
    fn utf7() {
        assert_eq!(utf7_decode("Posta &AOg- qui"), "Posta è qui");
        assert_eq!(utf7_decode("A&-B"), "A&B");
        assert_eq!(utf7_decode("INBOX"), "INBOX");
    }

    #[test]
    fn list_line() {
        let l = Line { text: "* LIST (\\HasNoChildren \\Sent) \"/\" \"[Gmail]/Sent Mail\"".into(), lits: vec![] };
        assert_eq!(parse_list(&l), Some(("\\HasNoChildren \\Sent".into(), "[Gmail]/Sent Mail".into())));
        let l = Line { text: "* LIST (\\HasNoChildren) \".\" INBOX.Archive".into(), lits: vec![] };
        assert_eq!(parse_list(&l).map(|x| x.1), Some("INBOX.Archive".into()));
    }

    #[test]
    fn fetch_sections() {
        let l = Line {
            text: "* 3 FETCH (UID 77 FLAGS (\\Seen) INTERNALDATE \"x\" BODY[HEADER.FIELDS (FROM SUBJECT)] \u{1} BODY[TEXT]<0> \u{1})".into(),
            lits: vec![b"From: A <a@b.c>\r\nSubject: Hi\r\n\r\n".to_vec(), b"hello there".to_vec()],
        };
        assert_eq!(num_after(&l.text, "UID "), Some(77));
        assert!(section(&l, "BODY[HEADER.FIELDS").starts_with(b"From"));
        assert_eq!(section(&l, "BODY[TEXT]"), b"hello there");
        let l2 = Line { text: "* 1 FETCH (UID 5 BODY[] \u{1})".into(), lits: vec![b"raw".to_vec()] };
        assert_eq!(section(&l2, "BODY[]"), b"raw");
    }

    #[test]
    fn html_plain() {
        let t = html_to_text("<html><head><style>p{}</style></head><body><p>Ciao&nbsp;Eugenio</p><br>riga &amp; due<ul><li>uno</li></ul></body>");
        let t = tidy(&t);
        assert!(t.contains("Ciao Eugenio"));
        assert!(t.contains("riga & due"));
        assert!(t.contains("• uno"));
        assert!(!t.contains("p{}"));
    }

    #[test]
    fn snippet_multipart() {
        let h = b"Content-Type: multipart/alternative; boundary=\"XX\"\r\n";
        let body = b"--XX\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nCiao =C3=A8 tutto ok\r\n--XX\r\nContent-Type: text/html\r\n\r\n<p>x</p>\r\n--XX--\r\n";
        let (s, _) = snippet(h, body);
        assert_eq!(s, "Ciao è tutto ok");
    }

    #[test]
    fn recipients() {
        assert_eq!(parse_recipients("a@b.it, <c@d.com>; nope"), vec!["a@b.it", "c@d.com"]);
    }
}
