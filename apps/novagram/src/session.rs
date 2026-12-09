//! The Telegram session (keys of the servers, the peers met, where the
//! updates are) kept in one small JSON file, private to the user. The
//! library's own storage is SQLite: a C library the phone does not need
//! for a few kilobytes.
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

use grammers_session::types::{ChannelState, DcOption, PeerId, PeerInfo, UpdateState, UpdatesState};
use grammers_session::{BoxFuture, Session, SessionData};
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize)]
struct Disk {
    home_dc: i32,
    dc_options: Vec<DcOption>,
    peers: Vec<PeerInfo>,
    updates: UpdatesState,
}

pub struct FileSession {
    data: Mutex<SessionData>,
    path: PathBuf,
    dirty: AtomicBool,
}

#[derive(Debug)]
pub struct Poisoned;
impl std::fmt::Display for Poisoned {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "session lock is poisoned")
    }
}
impl std::error::Error for Poisoned {}

impl FileSession {
    /// The session in `path`, or a new one
    pub fn open(path: PathBuf) -> FileSession {
        let mut data = SessionData::default();
        if let Some(d) = std::fs::read(&path).ok().and_then(|b| serde_json::from_slice::<Disk>(&b).ok()) {
            data.home_dc = d.home_dc;
            for o in d.dc_options {
                data.dc_options.insert(o.id, o);
            }
            data.peer_infos = d.peers.into_iter().map(|p| (p.id(), p)).collect::<HashMap<PeerId, PeerInfo>>();
            data.updates_state = d.updates;
        }
        FileSession { data: Mutex::new(data), path, dirty: AtomicBool::new(false) }
    }

    fn lock(&self) -> Result<std::sync::MutexGuard<'_, SessionData>, Poisoned> {
        self.data.lock().map_err(|_| Poisoned)
    }

    fn touch(&self) {
        self.dirty.store(true, Ordering::Relaxed);
    }

    /// Writes the file when something changed (called every few seconds and
    /// at the moments that matter: after the login, on the way out)
    pub fn save(&self) {
        if !self.dirty.swap(false, Ordering::Relaxed) {
            return;
        }
        let Ok(d) = self.lock() else { return };
        let disk = Disk {
            home_dc: d.home_dc,
            dc_options: d.dc_options.values().cloned().collect(),
            peers: d.peer_infos.values().cloned().collect(),
            updates: d.updates_state.clone(),
        };
        drop(d);
        let Ok(bytes) = serde_json::to_vec(&disk) else { return };
        if let Some(dir) = self.path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        // the keys in here are the account: only the user reads the file
        let tmp = self.path.with_extension("tmp");
        let ok = {
            use std::io::Write;
            use std::os::unix::fs::OpenOptionsExt;
            std::fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&tmp).and_then(|mut f| f.write_all(&bytes)).is_ok()
        };
        if ok {
            let _ = std::fs::rename(&tmp, &self.path);
        }
    }

    /// Signed out: nothing of the account stays on the device
    pub fn forget(&self) {
        if let Ok(mut d) = self.lock() {
            *d = SessionData::default();
        }
        let _ = std::fs::remove_file(&self.path);
        self.dirty.store(false, Ordering::Relaxed);
    }
}

impl Session for FileSession {
    type Error = Poisoned;

    fn home_dc_id(&self) -> Result<i32, Poisoned> {
        Ok(self.lock()?.home_dc)
    }

    fn set_home_dc_id(&self, dc_id: i32) -> BoxFuture<'_, Result<(), Poisoned>> {
        Box::pin(async move {
            self.lock()?.home_dc = dc_id;
            self.touch();
            Ok(())
        })
    }

    fn dc_option(&self, dc_id: i32) -> Result<Option<DcOption>, Poisoned> {
        Ok(self.lock()?.dc_options.get(&dc_id).cloned())
    }

    fn set_dc_option(&self, dc_option: &DcOption) -> BoxFuture<'_, Result<(), Poisoned>> {
        let o = dc_option.clone();
        Box::pin(async move {
            self.lock()?.dc_options.insert(o.id, o);
            self.touch();
            Ok(())
        })
    }

    fn peer(&self, peer: PeerId) -> BoxFuture<'_, Result<Option<PeerInfo>, Poisoned>> {
        Box::pin(async move { Ok(self.lock()?.peer_infos.get(&peer).cloned()) })
    }

    fn cache_peer(&self, peer: PeerInfo) -> BoxFuture<'_, Result<(), Poisoned>> {
        Box::pin(async move {
            self.lock()?.peer_infos.entry(peer.id()).or_insert_with(|| peer.clone()).extend_info(&peer);
            self.touch();
            Ok(())
        })
    }

    fn updates_state(&self) -> BoxFuture<'_, Result<UpdatesState, Poisoned>> {
        Box::pin(async move { Ok(self.lock()?.updates_state.clone()) })
    }

    fn set_update_state(&self, update: UpdateState) -> BoxFuture<'_, Result<(), Poisoned>> {
        Box::pin(async move {
            let mut d = self.lock()?;
            match update {
                UpdateState::All(s) => d.updates_state = s,
                UpdateState::Primary { pts, date, seq } => {
                    d.updates_state.pts = pts;
                    d.updates_state.date = date;
                    d.updates_state.seq = seq;
                }
                UpdateState::Secondary { qts } => d.updates_state.qts = qts,
                UpdateState::Channel { id, pts } => {
                    d.updates_state.channels.retain(|c| c.id != id);
                    d.updates_state.channels.push(ChannelState { id, pts });
                }
            }
            drop(d);
            self.touch();
            Ok(())
        })
    }
}
