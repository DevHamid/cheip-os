//! Tasti fisici del telefono (volume e accensione) letti da evdev,
//! in un thread: i Lumia li espongono come gpio-keys o pm8941-pwrkey.

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Key {
    VolumeUp,
    VolumeDown,
    Power,
    PowerLong,
    /// Power and volume down together: a screenshot
    Screenshot,
    /// Hardware Home key (KEY_HOME, KEY_HOMEPAGE): back to the home screen
    Home,
    /// Hardware Back key (KEY_BACK): one step back, as the back gesture
    Back,
    /// Hardware Menu / recent apps key (KEY_MENU, KEY_APPSELECT): the app
    /// switcher, as the recents button
    Recents,
}

/// Power held right now, the press under way and the volume-down device: the
/// keys sit on two input devices, so what a press is depends on what the
/// other device reported. All of it lives in [`KeyBook`], one lock, no
/// atomics shared between the two evdev threads.
static BOOK: std::sync::Mutex<KeyBook> = std::sync::Mutex::new(KeyBook::new());

/// How long a power press must be held to be a long press (power menu)
pub const LONG_PRESS_MS: u64 = 600;

/// A press of the power key, as one of the input devices reported it
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Press {
    /// Which input device reported it: two devices can carry the same key
    /// (pm8941_pwrkey and gpio-keys on wayne), so the same physical press
    /// must not be counted twice
    dev: usize,
    id: u32,
    at_ms: u64,
    /// Already used for a long press or a screenshot: its release is not a
    /// short press too
    used: bool,
}

/// What one evdev event means: the keys to handle and, after a fresh power
/// press, the id to arm the long-press timer with
#[derive(Default, Debug, PartialEq)]
pub struct Step {
    pub keys: Vec<Key>,
    pub arm_long: Option<u32>,
}

/// The power and volume keys as a small state machine, apart from evdev so the
/// combinations can be tested without a device.
///
/// One physical press gives at most one event; a press seen on a second device
/// is ignored; and the press after a screenshot always counts - a screenshot
/// that swallowed the next power press left the screen dark until a reboot
/// (wayne, 2026-12-25).
#[derive(Debug)]
pub struct KeyBook {
    press: Option<Press>,
    /// The device holding volume down, if any
    vol_down: Option<usize>,
    next_id: u32,
}

impl Default for KeyBook {
    fn default() -> Self {
        Self::new()
    }
}

impl KeyBook {
    pub const fn new() -> Self {
        Self { press: None, vol_down: None, next_id: 1 }
    }

    /// One EV_KEY event from device `dev`. `now_ms` is [`mono_ms`].
    #[cfg(feature = "native")]
    pub fn feed(&mut self, dev: usize, code: u16, value: i32, now_ms: u64) -> Step {
        use crate::evdev_lite::{KEY_APPSELECT, KEY_BACK, KEY_HOME, KEY_HOMEPAGE, KEY_MENU, KEY_POWER, KEY_VOLUMEDOWN, KEY_VOLUMEUP};
        let mut step = Step::default();
        // 1 press, 2 auto-repeat, 0 release
        if code == KEY_POWER {
            match value {
                1 => {
                    // the same press, seen on the other device: nothing new
                    if self.press.is_some() {
                        return step;
                    }
                    let id = self.next_id;
                    self.next_id = self.next_id.wrapping_add(1).max(1);
                    self.press = Some(Press { dev, id, at_ms: now_ms, used: false });
                    if self.vol_down.is_some() {
                        // power and volume down together: a screenshot
                        if let Some(p) = self.press.as_mut() {
                            p.used = true;
                        }
                        step.keys.push(Key::Screenshot);
                    } else {
                        step.arm_long = Some(id);
                    }
                }
                0 => {
                    // a release belongs to the press of its own device: the
                    // other device's release is not this one ending
                    if let Some(p) = self.press.filter(|p| p.dev == dev) {
                        self.press = None;
                        if !p.used && now_ms.saturating_sub(p.at_ms) < LONG_PRESS_MS {
                            step.keys.push(Key::Power);
                        }
                    }
                }
                _ => {}
            }
            return step;
        }
        if code == KEY_VOLUMEDOWN {
            match value {
                1 => {
                    self.vol_down = self.vol_down.or(Some(dev));
                    // power held: the combo takes this press, not the volume
                    if let Some(p) = self.press.as_mut() {
                        if !p.used {
                            p.used = true;
                            step.keys.push(Key::Screenshot);
                        }
                        return step;
                    }
                }
                0 => {
                    if self.vol_down == Some(dev) {
                        self.vol_down = None;
                    }
                    return step;
                }
                // auto-repeat: the volume keeps moving while held
                _ if self.press.is_some() => return step,
                _ => {}
            }
        } else if value == 0 {
            return step;
        }
        if self.press.is_some() {
            // nothing but the combo means anything while power is held
            return step;
        }
        match (code, value) {
            (KEY_VOLUMEUP, 1 | 2) => step.keys.push(Key::VolumeUp),
            (KEY_VOLUMEDOWN, 1 | 2) => step.keys.push(Key::VolumeDown),
            (KEY_HOME | KEY_HOMEPAGE, 1) => step.keys.push(Key::Home),
            (KEY_BACK, 1) => step.keys.push(Key::Back),
            (KEY_MENU | KEY_APPSELECT, 1) => step.keys.push(Key::Recents),
            _ => {}
        }
        step
    }

    /// Web demo: the hardware keys live on /dev/input, so there is nothing to
    /// feed and no press is ever reported.
    #[cfg(not(feature = "native"))]
    pub fn feed(&mut self, _dev: usize, _code: u16, _value: i32, _now_ms: u64) -> Step {
        Step::default()
    }

    /// The long-press timer for press `id` came due: still held and unused?
    pub fn long_press(&mut self, id: u32) -> Option<Key> {
        let p = self.press.as_mut().filter(|p| p.id == id)?;
        if p.used {
            return None;
        }
        p.used = true;
        Some(Key::PowerLong)
    }
}

/// Seconds since the epoch of the last touch or key (screen timeout)
pub static LAST_ACTIVITY: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// Home and Back keys found when the shell started (Galaxy S4: Home pressed,
/// Back touched, on two devices; the touch keys below a Redmi 4A's screen):
/// navigation can then leave the screen
static NAV_KEYS: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

pub fn has_nav_keys() -> bool {
    NAV_KEYS.load(std::sync::atomic::Ordering::Relaxed)
}

/// Seconds since the shell started, on a monotonic clock: setting the date or
/// time must not look like hours of inactivity and turn the screen off
pub fn mono_secs() -> u64 {
    static START: std::sync::OnceLock<web_time::Instant> = std::sync::OnceLock::new();
    START.get_or_init(web_time::Instant::now).elapsed().as_secs() + 1
}

/// Milliseconds on the same clock (double presses)
pub fn mono_ms() -> u64 {
    static START: std::sync::OnceLock<web_time::Instant> = std::sync::OnceLock::new();
    START.get_or_init(web_time::Instant::now).elapsed().as_millis() as u64 + 1
}

pub fn touch_activity() {
    LAST_ACTIVITY.store(mono_secs(), std::sync::atomic::Ordering::Relaxed);
}

/// Tracks multi-touch slots across an evdev stream to detect a 3-finger downward
/// swipe (`dy >= 180` across 3 active slots, 1.5s debounce).
pub struct ThreeFingerSwipe {
    active: [bool; 10],
    start_y: [i32; 10],
    cur_y: [i32; 10],
    slot: usize,
    fired: bool,
    last_shot_ms: u64,
}

impl Default for ThreeFingerSwipe {
    fn default() -> Self {
        Self::new()
    }
}

impl ThreeFingerSwipe {
    pub fn new() -> Self {
        Self { active: [false; 10], start_y: [-1; 10], cur_y: [-1; 10], slot: 0, fired: false, last_shot_ms: 0 }
    }

    pub fn feed(&mut self, kind: u16, code: u16, value: i32, now_ms: u64) -> bool {
        const EV_SYN: u16 = 0x00;
        const EV_KEY: u16 = 0x01;
        const EV_ABS: u16 = 0x03;
        const ABS_MT_SLOT: u16 = 0x2f;
        const ABS_MT_POSITION_Y: u16 = 0x36;
        const ABS_MT_TRACKING_ID: u16 = 0x39;
        const BTN_TOUCH: u16 = 330;
        if kind == EV_ABS {
            match code {
                ABS_MT_SLOT => self.slot = (value.max(0) as usize).min(9),
                ABS_MT_TRACKING_ID => {
                    if value >= 0 {
                        self.active[self.slot] = true;
                        self.start_y[self.slot] = -1;
                        self.cur_y[self.slot] = -1;
                    } else {
                        self.active[self.slot] = false;
                        if self.active.iter().filter(|&&a| a).count() < 3 {
                            self.fired = false;
                        }
                    }
                }
                ABS_MT_POSITION_Y => {
                    self.cur_y[self.slot] = value;
                    if self.start_y[self.slot] < 0 {
                        self.start_y[self.slot] = value;
                    }
                }
                _ => {}
            }
        } else if kind == EV_KEY && code == BTN_TOUCH && value == 0 {
            self.active = [false; 10];
            self.fired = false;
        } else if kind == EV_SYN && code == 0 && !self.fired {
            let down_count = (0..10)
                .filter(|&i| self.active[i] && self.start_y[i] >= 0 && self.cur_y[i] - self.start_y[i] >= 180)
                .count();
            if down_count >= 3 && now_ms.saturating_sub(self.last_shot_ms) >= 1500 {
                self.fired = true;
                self.last_shot_ms = now_ms;
                return true;
            }
        }
        false
    }
}

#[cfg(feature = "native")]
pub fn listen<F: Fn(Key) + Send + Sync + Clone + 'static>(on_key: F) {
    use crate::evdev_lite::{enumerate, EV_KEY, KEY_A, KEY_APPSELECT, KEY_BACK, KEY_HOME, KEY_HOMEPAGE, KEY_MENU, KEY_POWER, KEY_VOLUMEDOWN, KEY_VOLUMEUP};
    touch_activity();
    let (mut home, mut back) = (false, false);
    for (dev_id, mut dev) in enumerate().into_iter().enumerate() {
        // a keyboard's Home is a text key, not the phone's
        if !dev.has_key(KEY_A) {
            home |= dev.has_key(KEY_HOME) || dev.has_key(KEY_HOMEPAGE);
            back |= dev.has_key(KEY_BACK);
        }
        if !(dev.has_key(KEY_VOLUMEUP) || dev.has_key(KEY_VOLUMEDOWN) || dev.has_key(KEY_POWER) || dev.has_key(KEY_HOME) || dev.has_key(KEY_HOMEPAGE) || dev.has_key(KEY_BACK) || dev.has_key(KEY_MENU) || dev.has_key(KEY_APPSELECT)) {
            // Touchscreen and the rest: track activity + 3-finger swipe-down screenshot
            let on_touch = on_key.clone();
            let _ = std::thread::Builder::new().name("touch-watch".into()).spawn(move || {
                let mut swipe = ThreeFingerSwipe::new();
                loop {
                    let Ok(events) = dev.read_events() else { return };
                    touch_activity();
                    for ev in events {
                        if swipe.feed(ev.kind, ev.code, ev.value, mono_ms()) {
                            on_touch(Key::Screenshot);
                        }
                    }
                }
            });
            continue;
        }
        let on_key = on_key.clone();
        // Power: short press on release, long press after LONG_PRESS_MS held,
        // and the combo with volume down. What a press is depends on the other
        // device too, so it goes through the shared book, not per-thread state
        let _ = std::thread::Builder::new().name("keys".into()).spawn(move || loop {
            let Ok(events) = dev.read_events() else { return };
            for ev in events {
                if ev.kind != EV_KEY {
                    continue;
                }
                touch_activity();
                let step = match BOOK.lock() {
                    Ok(mut b) => b.feed(dev_id, ev.code, ev.value, mono_ms()),
                    Err(_) => continue,
                };
                for k in step.keys {
                    on_key(k);
                }
                if let Some(id) = step.arm_long {
                    let on_key = on_key.clone();
                    std::thread::spawn(move || {
                        std::thread::sleep(std::time::Duration::from_millis(LONG_PRESS_MS));
                        // still the same press and not released: long press
                        let long = BOOK.lock().ok().and_then(|mut b| b.long_press(id));
                        if let Some(k) = long {
                            on_key(k);
                        }
                    });
                }
            }
        });
    }
    NAV_KEYS.store(home && back, std::sync::atomic::Ordering::Relaxed);
}

#[cfg(not(feature = "native"))]
pub fn listen<F: Fn(Key) + Send + Sync + Clone + 'static>(_on_key: F) {}

#[cfg(test)]
mod tests {
    use super::ThreeFingerSwipe;
    const EV_SYN: u16 = 0x00;
    const EV_KEY: u16 = 0x01;
    const EV_ABS: u16 = 0x03;
    const ABS_MT_SLOT: u16 = 0x2f;
    const ABS_MT_POSITION_Y: u16 = 0x36;
    const ABS_MT_TRACKING_ID: u16 = 0x39;

    fn touch_down(s: &mut ThreeFingerSwipe, slots: &[(i32, i32)], now: u64) -> bool {
        let mut fired = false;
        for (i, &(tid, y)) in slots.iter().enumerate() {
            let _ = s.feed(EV_ABS, ABS_MT_SLOT, i as i32, now);
            let _ = s.feed(EV_ABS, ABS_MT_TRACKING_ID, tid, now);
            let _ = s.feed(EV_ABS, ABS_MT_POSITION_Y, y, now);
        }
        fired |= s.feed(EV_SYN, 0, 0, now);
        fired
    }

    fn touch_move(s: &mut ThreeFingerSwipe, ys: &[i32], now: u64) -> bool {
        for (i, &y) in ys.iter().enumerate() {
            let _ = s.feed(EV_ABS, ABS_MT_SLOT, i as i32, now);
            let _ = s.feed(EV_ABS, ABS_MT_POSITION_Y, y, now);
        }
        s.feed(EV_SYN, 0, 0, now)
    }

    #[test]
    fn three_finger_swipe_triggers_with_cooldown_and_rearms() {
        let mut s = ThreeFingerSwipe::new();
        // Omit ABS_MT_SLOT for slot 0 on first touch (defaults to 0), then slots 1 & 2
        assert!(!s.feed(EV_ABS, ABS_MT_TRACKING_ID, 1, 2000));
        assert!(!s.feed(EV_ABS, ABS_MT_POSITION_Y, 500, 2000));
        assert!(!s.feed(EV_ABS, ABS_MT_SLOT, 1, 2000));
        assert!(!s.feed(EV_ABS, ABS_MT_TRACKING_ID, 2, 2000));
        assert!(!s.feed(EV_ABS, ABS_MT_POSITION_Y, 500, 2000));
        assert!(!s.feed(EV_ABS, ABS_MT_SLOT, 2, 2000));
        assert!(!s.feed(EV_ABS, ABS_MT_TRACKING_ID, 3, 2000));
        assert!(!s.feed(EV_ABS, ABS_MT_POSITION_Y, 500, 2000));
        assert!(!s.feed(EV_SYN, 0, 0, 2000));

        // Swipe down >= 180 on all 3 fingers -> triggers once
        assert!(!s.feed(EV_ABS, ABS_MT_SLOT, 0, 2050));
        assert!(!s.feed(EV_ABS, ABS_MT_POSITION_Y, 720, 2050));
        assert!(!s.feed(EV_ABS, ABS_MT_SLOT, 1, 2050));
        assert!(!s.feed(EV_ABS, ABS_MT_POSITION_Y, 720, 2050));
        assert!(!s.feed(EV_ABS, ABS_MT_SLOT, 2, 2050));
        assert!(!s.feed(EV_ABS, ABS_MT_POSITION_Y, 720, 2050));
        assert!(s.feed(EV_SYN, 0, 0, 2050));

        // Further movement during same gesture does not re-fire
        assert!(!s.feed(EV_ABS, ABS_MT_POSITION_Y, 900, 2100));
        assert!(!s.feed(EV_SYN, 0, 0, 2100));

        // Lift fingers via BTN_TOUCH=0 and try within 1500ms cooldown -> blocked
        assert!(!s.feed(EV_KEY, 330, 0, 2200));
        assert!(!touch_down(&mut s, &[(4, 400), (5, 400), (6, 400)], 2300));
        assert!(!touch_move(&mut s, &[650, 650, 650], 2400));

        // After BTN_TOUCH=0 reset + cooldown >= 1500ms -> fires again
        assert!(!s.feed(EV_KEY, 330, 0, 4000));
        assert!(!touch_down(&mut s, &[(7, 400), (8, 400), (9, 400)], 4100));
        assert!(touch_move(&mut s, &[650, 650, 650], 4150));
    }

    #[test]
    fn two_fingers_do_not_trigger() {
        let mut s = ThreeFingerSwipe::new();
        assert!(!touch_down(&mut s, &[(1, 300), (2, 300)], 2000));
        assert!(!touch_move(&mut s, &[800, 800], 2100));
    }

    // ---- power and volume: one physical press, one event ----

    use super::{KeyBook, LONG_PRESS_MS};
    const KEY_POWER: u16 = 116;
    const KEY_VOLUMEDOWN: u16 = 114;
    const KEY_HOME: u16 = 102;
    const KEY_BACK: u16 = 158;
    /// pm8941_pwrkey
    const PWRKEY: usize = 0;
    /// gpio-keys (the volume keys)
    const GPIO: usize = 1;

    fn keys(b: &mut KeyBook, dev: usize, code: u16, value: i32, now: u64) -> Vec<super::Key> {
        b.feed(dev, code, value, now).keys
    }

    #[test]
    fn a_short_power_press_is_one_wake() {
        let mut b = KeyBook::new();
        let step = b.feed(PWRKEY, KEY_POWER, 1, 1000);
        assert!(step.keys.is_empty());
        let armed = step.arm_long.expect("a fresh press arms the long-press timer");
        assert_eq!(keys(&mut b, PWRKEY, KEY_POWER, 0, 1100), vec![super::Key::Power]);
        // the timer came due after the release: the press is over
        assert_eq!(b.long_press(armed), None);
    }

    #[test]
    fn one_press_seen_on_two_devices_is_still_one_wake() {
        // the same physical press reported by pm8941_pwrkey and gpio-keys:
        // handling it twice toggled the screen off again at once
        let mut b = KeyBook::new();
        assert!(b.feed(PWRKEY, KEY_POWER, 1, 1000).keys.is_empty());
        let again = b.feed(GPIO, KEY_POWER, 1, 1005);
        assert!(again.keys.is_empty());
        assert_eq!(again.arm_long, None);
        assert_eq!(keys(&mut b, PWRKEY, KEY_POWER, 0, 1100), vec![super::Key::Power]);
        assert!(keys(&mut b, GPIO, KEY_POWER, 0, 1100).is_empty());
    }

    #[test]
    fn power_then_volume_down_takes_a_screenshot_and_no_wake() {
        let mut b = KeyBook::new();
        let p = b.feed(PWRKEY, KEY_POWER, 1, 1000);
        assert_eq!(keys(&mut b, GPIO, KEY_VOLUMEDOWN, 1, 1050), vec![super::Key::Screenshot]);
        assert!(keys(&mut b, PWRKEY, KEY_POWER, 0, 1100).is_empty());
        assert!(keys(&mut b, GPIO, KEY_VOLUMEDOWN, 0, 1150).is_empty());
        // the long press armed at the power press does nothing now
        assert_eq!(b.long_press(p.arm_long.expect("armed")), None);
    }

    #[test]
    fn volume_down_then_power_takes_a_screenshot() {
        let mut b = KeyBook::new();
        assert_eq!(keys(&mut b, GPIO, KEY_VOLUMEDOWN, 1, 1000), vec![super::Key::VolumeDown]);
        assert_eq!(keys(&mut b, PWRKEY, KEY_POWER, 1, 1050), vec![super::Key::Screenshot]);
        assert!(keys(&mut b, PWRKEY, KEY_POWER, 0, 1100).is_empty());
        assert!(keys(&mut b, GPIO, KEY_VOLUMEDOWN, 0, 1150).is_empty());
    }

    #[test]
    fn the_press_after_a_screenshot_always_wakes() {
        // owner report 2026-12-25: screenshot, then power, panel stayed black
        let mut b = KeyBook::new();
        b.feed(PWRKEY, KEY_POWER, 1, 1000);
        assert_eq!(keys(&mut b, GPIO, KEY_VOLUMEDOWN, 1, 1050), vec![super::Key::Screenshot]);
        keys(&mut b, PWRKEY, KEY_POWER, 0, 1100);
        keys(&mut b, GPIO, KEY_VOLUMEDOWN, 0, 1150);
        let p = b.feed(PWRKEY, KEY_POWER, 1, 4000);
        assert!(p.keys.is_empty());
        assert!(p.arm_long.is_some());
        assert_eq!(keys(&mut b, PWRKEY, KEY_POWER, 0, 4100), vec![super::Key::Power]);
    }

    #[test]
    fn a_long_press_fires_once_and_its_release_is_not_a_wake() {
        let mut b = KeyBook::new();
        let p = b.feed(PWRKEY, KEY_POWER, 1, 1000);
        let armed = p.arm_long.expect("armed");
        assert_eq!(b.long_press(armed), Some(super::Key::PowerLong));
        assert_eq!(b.long_press(armed), None);
        assert!(keys(&mut b, PWRKEY, KEY_POWER, 0, 2000).is_empty());
        // and the next press is a wake again
        b.feed(PWRKEY, KEY_POWER, 1, 3000);
        assert_eq!(keys(&mut b, PWRKEY, KEY_POWER, 0, 3100), vec![super::Key::Power]);
    }

    #[test]
    fn a_held_press_released_late_is_not_a_short_press() {
        let mut b = KeyBook::new();
        b.feed(PWRKEY, KEY_POWER, 1, 1000);
        assert!(keys(&mut b, PWRKEY, KEY_POWER, 0, 1000 + LONG_PRESS_MS).is_empty());
    }

    #[test]
    fn a_release_without_a_press_does_nothing() {
        let mut b = KeyBook::new();
        assert!(keys(&mut b, GPIO, KEY_POWER, 0, 1000).is_empty());
    }

    #[test]
    fn holding_volume_down_keeps_moving_the_volume() {
        let mut b = KeyBook::new();
        assert_eq!(keys(&mut b, GPIO, KEY_VOLUMEDOWN, 1, 1000), vec![super::Key::VolumeDown]);
        assert_eq!(keys(&mut b, GPIO, KEY_VOLUMEDOWN, 2, 1100), vec![super::Key::VolumeDown]);
        assert!(keys(&mut b, GPIO, KEY_VOLUMEDOWN, 0, 1200).is_empty());
        // the combo is not armed by a plain volume press
        let p = b.feed(PWRKEY, KEY_POWER, 1, 1300);
        assert!(p.arm_long.is_some());
        assert_eq!(keys(&mut b, PWRKEY, KEY_POWER, 0, 1400), vec![super::Key::Power]);
    }

    #[test]
    fn home_and_back_map_once_per_press() {
        let mut b = KeyBook::new();
        assert_eq!(keys(&mut b, GPIO, KEY_HOME, 1, 1000), vec![super::Key::Home]);
        assert!(keys(&mut b, GPIO, KEY_HOME, 0, 1050).is_empty());
        assert_eq!(keys(&mut b, GPIO, KEY_BACK, 1, 1100), vec![super::Key::Back]);
    }

}
