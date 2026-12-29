//! Auto-rotate: the accelerometer (Kionix KX022 on the Lumia 735, through
//! IIO; a DSP's accelerometer through iio-sensor-proxy) says how the phone is
//! held, the backend turns the screen and the
//! interface turns into place with an animation.
//!
//! Apps, the home and the shade turn; the lock screen stays upright.

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

use crate::controller::{remember, shared, ui_handle};
use crate::{AppWindow, Shell, Sys};
use slint::ComponentHandle;

/// Wanted rotation from the sensor, degrees (0, 90, 270)
static WANTED: AtomicU32 = AtomicU32::new(0);
static RUNNING: AtomicBool = AtomicBool::new(false);
static SCREEN_ON: AtomicBool = AtomicBool::new(true);

/// O_NONBLOCK, spelled out: libc is an optional dependency of this crate (pulled
/// in for the native desktop build only), and the flag is the same value on
/// every Linux architecture. Linux-only (the wasm32 demo has no /dev/iio).
#[cfg(unix)]
const O_NONBLOCK: i32 = 0o4000;

thread_local! {
    static NOW: std::cell::Cell<u32> = const { std::cell::Cell::new(0) };
    static TIMER: std::cell::RefCell<Option<slint::Timer>> = const { std::cell::RefCell::new(None) };
}

fn accel_dir() -> Option<std::path::PathBuf> {
    let devices: Vec<_> = std::fs::read_dir("/sys/bus/iio/devices").ok()?.flatten().map(|e| e.path()).collect();
    // Keep the legacy raw sysfs path first; Wayne's SSC device has only scan elements.
    devices.iter().find(|p| p.join("in_accel_x_raw").exists()).cloned().or_else(|| {
        devices.into_iter().find(|p| {
            let scan = p.join("scan_elements");
            let channels = ["x", "y", "z"].iter().all(|axis| scan.join(format!("in_accel_{axis}_en")).exists());
            let named = std::fs::read_to_string(p.join("name")).ok().is_some_and(|n| n.to_ascii_lowercase().contains("accel"));
            channels && (named || scan.join("in_accel_x_index").exists())
        })
    })
}

fn read(dir: &std::path::Path, axis: &str) -> Option<f32> {
    std::fs::read_to_string(dir.join(format!("in_accel_{axis}_raw"))).ok()?.trim().parse().ok()
}

#[derive(Clone, Copy)]
struct ChannelLayout {
    index: usize,
    storage_bytes: usize,
    shift: u32,
}

fn channel_layout(scan: &std::path::Path, axis: &str) -> Option<ChannelLayout> {
    let prefix = format!("in_accel_{axis}");
    let index = std::fs::read_to_string(scan.join(format!("{prefix}_index"))).ok()?.trim().parse().ok()?;
    let ty = std::fs::read_to_string(scan.join(format!("{prefix}_type"))).ok()?;
    let (endian, spec) = ty.trim().split_once(':')?;
    if endian != "le" { return None; }
    let (signed_bits, shift) = spec.split_once(">>").unwrap_or((spec, "0"));
    let shift = shift.parse().ok()?;
    let (signed, widths) = signed_bits.split_once('/')?;
    if !signed.starts_with('s') { return None; }
    let storage_bits: usize = widths.parse().ok()?;
    let real_bits: usize = signed[1..].parse().ok()?;
    // Two widths exist in the wild: le:s16/16 on the older chips and le:s32/32
    // on Wayne, where the ADSP (qcom-smgr) hands the axes over as 32-bit Q16
    // values. in_accel_scale carries the unit for both.
    if !matches!(storage_bits, 16 | 32) || real_bits == 0 || real_bits > storage_bits || shift as usize >= storage_bits {
        return None;
    }
    Some(ChannelLayout { index, storage_bytes: storage_bits / 8, shift })
}

fn decode_record(record: &[u8], layout: [ChannelLayout; 3]) -> Option<(f32, f32, f32)> {
    let mut values = [0.0; 3];
    for (slot, channel) in values.iter_mut().zip(layout) {
        let offset = channel.index.checked_mul(channel.storage_bytes)?;
        let bytes = record.get(offset..offset.checked_add(channel.storage_bytes)?)?;
        let raw = match channel.storage_bytes {
            2 => i16::from_le_bytes([bytes[0], bytes[1]]) as i32 >> channel.shift,
            4 => i32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]) >> channel.shift,
            _ => return None,
        };
        *slot = raw as f32;
    }
    Some((values[0], values[1], values[2]))
}

/// The buffered IIO read: `/dev/iio:device*` with O_NONBLOCK. Linux-only
/// (std::os::unix does not exist on the wasm32 demo), so it is the same
/// `#[cfg(unix)]` gate the sensor-proxy path in this file already uses.
#[cfg(unix)]
fn buffered_read(dir: &std::path::Path) -> Option<(f32, f32, f32)> {
    use std::io::Read;
    let scan = dir.join("scan_elements");
    let layout = [channel_layout(&scan, "x")?, channel_layout(&scan, "y")?, channel_layout(&scan, "z")?];
    let scale: f32 = std::fs::read_to_string(dir.join("in_accel_scale")).ok()?.trim().parse().ok()?;
    let record_len = layout.iter().map(|c| c.index.checked_add(1)?.checked_mul(c.storage_bytes)).collect::<Option<Vec<_>>>()?.into_iter().max()?;
    for axis in ["x", "y", "z"] {
        std::fs::write(scan.join(format!("in_accel_{axis}_en")), "1").ok()?;
    }
    if let Ok(frequency) = std::fs::read_to_string(dir.join("in_accel_sampling_frequency")) {
        std::fs::write(dir.join("in_accel_sampling_frequency"), frequency.trim()).ok()?;
    }
    let enable = dir.join("buffer/enable");
    std::fs::write(&enable, "1").ok()?;
    let result = (|| {
        let number = dir.file_name()?.to_str()?.strip_prefix("iio:device")?;
        // Non-blocking on purpose: a plain read on a sensor that has not started
        // streaming would park the rotate poll for good, and the shell with it.
        // Poll for at most half a second, then give up and leave the screen as
        // it is - a stale rotation beats a frozen phone.
        let mut device = {
            use std::os::unix::fs::OpenOptionsExt;
            std::fs::OpenOptions::new()
                .read(true)
                .custom_flags(O_NONBLOCK)
                .open(format!("/dev/iio:device{number}"))
                .ok()?
        };
        let mut record = vec![0; record_len];
        let mut filled = 0;
        for _ in 0..50 {
            if filled >= record_len {
                break;
            }
            match device.read(&mut record[filled..]) {
                Ok(0) => break,
                Ok(n) => filled += n,
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    std::thread::sleep(std::time::Duration::from_millis(10));
                }
                Err(_) => return None,
            }
        }
        if filled < record_len {
            return None;
        }
        let (x, y, z) = decode_record(&record, layout)?;
        Some((x * scale, y * scale, z * scale))
    })();
    // A failed open/read must not leave the SSC buffer sampling.
    if std::fs::write(enable, "0").is_ok() { result } else { None }
}

/// Web demo: no `/dev/iio`, no libc, no accelerometer. The sensor thread is
/// not started there either ([`start_sensor`] returns at once), so `sample`
/// is never reached: this only keeps the build compiling.
#[cfg(not(unix))]
fn buffered_read(_dir: &std::path::Path) -> Option<(f32, f32, f32)> {
    None
}

fn sample(dir: &std::path::Path) -> Option<(f32, f32, f32)> {
    if dir.join("in_accel_x_raw").exists() {
        Some((read(dir, "x")?, read(dir, "y")?, read(dir, "z")?))
    } else {
        buffered_read(dir)
    }
}

#[cfg(test)]
mod tests {
    use super::{chip, decode_record, roll, ChannelLayout, IDENTITY, orientation};

    #[test]
    fn decodes_channels_at_scan_indices_and_applies_signed_shift() {
        let layout = [
            ChannelLayout { index: 2, storage_bytes: 2, shift: 1 },
            ChannelLayout { index: 0, storage_bytes: 2, shift: 0 },
            ChannelLayout { index: 1, storage_bytes: 2, shift: 0 },
        ];
        let record = [0x04, 0x00, 0xfe, 0xff, 0x34, 0x12];
        assert_eq!(decode_record(&record, layout), Some((0x091a as f32, 4.0, -2.0)));
    }

    #[test]
    fn decodes_32_bit_channels() {
        // Wayne's qcom-smgr declares le:s32/32>>0: three 32-bit Q16 values per
        // record, scaled by in_accel_scale (1/65536) after decoding.
        let layout = [
            ChannelLayout { index: 0, storage_bytes: 4, shift: 0 },
            ChannelLayout { index: 1, storage_bytes: 4, shift: 0 },
            ChannelLayout { index: 2, storage_bytes: 4, shift: 0 },
        ];
        let mut record = Vec::new();
        for raw in [630_000i32, -12_000, 262_144] {
            record.extend_from_slice(&raw.to_le_bytes());
        }
        assert_eq!(decode_record(&record, layout), Some((630_000.0, -12_000.0, 262_144.0)));
    }

    #[test]
    fn rejects_a_short_record() {
        let channel = ChannelLayout { index: 2, storage_bytes: 2, shift: 0 };
        assert_eq!(decode_record(&[0; 5], [channel; 3]), None);
    }

    #[test]
    fn sides_follow_the_mount_matrix() {
        // readings of a Galaxy Tab A 10.5: right edge up, left edge up, upright
        assert_eq!(orientation(16139.0, 1106.0, 2013.0, true), Some(90));
        assert_eq!(orientation(-15566.0, -1912.0, -2141.0, true), Some(270));
        assert_eq!(orientation(-880.0, 8473.0, 8782.0, true), Some(0));
        // no mount matrix: as on the Lumia 735
        assert_eq!(orientation(16139.0, 1106.0, 2013.0, false), Some(270));
        assert_eq!(orientation(-250.0, -1490.0, -15870.0, true), None);
    }

    #[test]
    fn matrix_of_st_accel_is_read() {
        let dir = std::env::temp_dir().join(format!("cheip-rotate-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("mount_matrix"), "-1, 0, 0; 0, 1, 0; 0, 0, -1\n").unwrap();
        let turned = chip(&dir);
        // what the kernel writes when the device tree has no mount-matrix
        std::fs::write(dir.join("mount_matrix"), "1, 0, 0; 0, 1, 0; 0, 0, 1\n").unwrap();
        let plain = chip(&dir);
        std::fs::remove_dir_all(&dir).unwrap();
        assert_eq!(turned, ([[-1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, -1.0]], true));
        assert_eq!(plain, (IDENTITY, false));
    }

    #[test]
    fn level_line_leans_the_same_way_with_a_matrix() {
        // turned 10 degrees clockwise: by the standard the left edge is up
        let (s, c) = 10f32.to_radians().sin_cos();
        for (x, mounted) in [(-s, true), (s, false)] {
            assert!((roll(x, c, 0.0, mounted).unwrap() - 10.0).abs() < 0.01);
        }
    }
}

const IDENTITY: [[f32; 3]; 3] = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]];

/// "a, b, c; d, e, f; g, h, i" from in_mount_matrix or mount_matrix (identity
/// when missing)
///
/// kxcjk-1013 (the Lumias' Kionix) names the file in_accel_mount_matrix and
/// went unread: orientation() and roll_deg() were tuned on the Lumia 735's
/// raw readings. Its matrix (1, -1, 1 on the diagonal) is applied with the
/// y row turned back, so the 735 reads exactly as before and a Lumia whose
/// chip sits another way round (the 636: -1, 1, 1) reads like the 735
fn mount_matrix(dir: &std::path::Path) -> [[f32; 3]; 3] {
    let parse = |t: String| -> Option<[[f32; 3]; 3]> {
        let v: Vec<f32> = t.split(|c| c == ',' || c == ';').filter_map(|x| x.trim().parse().ok()).collect();
        (v.len() == 9).then(|| [[v[0], v[1], v[2]], [v[3], v[4], v[5]], [v[6], v[7], v[8]]])
    };
    if let Some(t) = standard_matrix(dir).and_then(|p| std::fs::read_to_string(p).ok()) {
        return parse(t).unwrap_or(IDENTITY);
    }
    let Some(mut m) = std::fs::read_to_string(dir.join("in_accel_mount_matrix")).ok().and_then(parse) else { return IDENTITY };
    for c in &mut m[1] {
        *c = -*c;
    }
    m
}

/// The mount matrix under the names that are read as they are: in_mount_matrix,
/// or mount_matrix (st_accel, so ST's chips and Silan's SC7A20; st_lsm6dsx and
/// InvenSense's inv_icm426xx and inv_icm45600)
fn standard_matrix(dir: &std::path::Path) -> Option<std::path::PathBuf> {
    ["in_mount_matrix", "mount_matrix"].iter().map(|n| dir.join(n)).find(|p| p.exists())
}

/// The chip's mount matrix, and whether the device tree turned it: then the
/// axes follow the standard (x > 0: right edge up), otherwise x reads the
/// other way, as on the Lumia 735
fn chip(dir: &std::path::Path) -> ([[f32; 3]; 3], bool) {
    let m = mount_matrix(dir);
    (m, standard_matrix(dir).is_some() && m != IDENTITY)
}

/// How far the phone leans from level, in degrees (0 = upright or exactly
/// on its side), for the camera's level line. None with no accelerometer
/// file or when the phone lies flat
pub fn roll_deg() -> Option<f32> {
    static DIR: std::sync::OnceLock<Option<(std::path::PathBuf, ([[f32; 3]; 3], bool))>> = std::sync::OnceLock::new();
    let (dir, (m, mounted)) = DIR.get_or_init(|| accel_dir().map(|d| { let c = chip(&d); (d, c) })).as_ref()?;
    let (rx, ry, rz) = sample(dir)?;
    let x = m[0][0] * rx + m[0][1] * ry + m[0][2] * rz;
    let y = m[1][0] * rx + m[1][1] * ry + m[1][2] * rz;
    let z = m[2][0] * rx + m[2][1] * ry + m[2][2] * rz;
    roll(x, y, z, *mounted)
}

/// The lean of one reading, None when flat
fn roll(x: f32, y: f32, z: f32, mounted: bool) -> Option<f32> {
    if (x * x + y * y).sqrt() < z.abs() * 0.5 {
        return None;
    }
    // the line was tuned on the Lumia 735, whose x reads the other way
    let roll = (if mounted { -x } else { x }).atan2(y).to_degrees();
    Some((roll + 45.0).rem_euclid(90.0) - 45.0)
}

/// How the phone is held, from one reading: None when flat or unsure.
/// `mounted`: the device tree says how the chip sits, so the axes follow the
/// standard and x > 0 is the right edge up
fn orientation(x: f32, y: f32, z: f32, mounted: bool) -> Option<u32> {
    let (ax, ay) = (x.abs(), y.abs());
    // flat on the table: nothing to decide
    if ax.max(ay) < z.abs() * 0.55 {
        return None;
    }
    if ax > ay * 1.6 {
        // left and right were swapped on the Lumia 735: x > 0 is the top to the left
        return Some(if (x > 0.0) != mounted { 270 } else { 90 });
    }
    if ay > ax * 1.6 {
        // upside down stays upright, like Android
        return Some(0);
    }
    None
}

/// The same answer three times in a row counts
fn settle(o: Option<u32>, last: &mut Option<u32>, same: &mut u32) {
    if o.is_some() && o == *last {
        *same += 1;
    } else {
        *same = 0;
    }
    *last = o;
    if let (Some(o), true) = (o, *same >= 2) {
        WANTED.store(o, Ordering::Relaxed);
    }
}

/// The accelerometer behind iio-sensor-proxy (a DSP's sensors): it gives the
/// orientation itself. The claim is dropped while the screen is off, so the
/// DSP stops reading
#[cfg(unix)]
fn follow_proxy() {
    use crate::sensorproxy::{rotation, Conn, Val};
    eprintln!("rotate: accelerometer through iio-sensor-proxy");
    let (mut last, mut same) = (None, 0);
    let mut conn: Option<Conn> = None;
    let mut logged = 0;
    while RUNNING.load(Ordering::SeqCst) {
        std::thread::sleep(std::time::Duration::from_millis(200));
        if !SCREEN_ON.load(Ordering::Relaxed) {
            conn = None;
            continue;
        }
        if conn.is_none() {
            conn = Conn::system().and_then(|mut c| c.claim("Accelerometer").then_some(c));
            if conn.is_none() {
                std::thread::sleep(std::time::Duration::from_secs(2));
                continue;
            }
        }
        let Some(c) = conn.as_mut() else { continue };
        let o = match c.get("AccelerometerOrientation") {
            Some(Val::Str(s)) => {
                if logged < 5 && rotation(&s) != last {
                    eprintln!("rotate: proxy says {s}");
                    logged += 1;
                }
                rotation(&s)
            }
            Some(_) => None,
            None => {
                conn = None;
                continue;
            }
        };
        settle(o, &mut last, &mut same);
    }
}

/// Sensor thread: reads 5 times a second while auto-rotate is on and the
/// screen is on
fn start_sensor() {
    // no sensor (and no threads) in the browser demo
    if cfg!(target_arch = "wasm32") {
        return;
    }
    if RUNNING.swap(true, Ordering::SeqCst) {
        return;
    }
    std::thread::spawn(|| {
        // the driver is a module: at boot it can show up after the shell;
        // a DSP's sensors (iio-sensor-proxy) take longer still
        let mut tries = 0;
        let dir = loop {
            if let Some(d) = accel_dir() {
                break d;
            }
            #[cfg(unix)]
            if crate::sensorproxy::Conn::system()
                .and_then(|mut c| c.get("HasAccelerometer"))
                .is_some_and(|v| matches!(v, crate::sensorproxy::Val::Bool(true)))
            {
                follow_proxy();
                return;
            }
            tries += 1;
            let limit = if crate::sensorproxy::may_come() { 120 } else { 30 };
            if tries > limit || !RUNNING.load(Ordering::SeqCst) {
                eprintln!("rotate: no accelerometer");
                RUNNING.store(false, Ordering::SeqCst);
                return;
            }
            std::thread::sleep(std::time::Duration::from_secs(1));
        };
        let (m, mounted) = chip(&dir);
        eprintln!("rotate: accelerometer at {}, mount {:?}", dir.display(), m);
        let (mut last, mut same) = (None, 0);
        let mut logged = 0;
        // A failure here used to be completely silent: no reading, no line, and
        // the screen simply never turned. Say it once, and again after a reading
        // comes back, so a permission or buffer problem is visible in the log.
        let mut silent = false;
        let mut first = true;
        while RUNNING.load(Ordering::SeqCst) {
            std::thread::sleep(std::time::Duration::from_millis(200));
            if !SCREEN_ON.load(Ordering::Relaxed) {
                continue;
            }
            let Some((rx, ry, rz)) = sample(&dir) else {
                if !silent {
                    eprintln!("rotate: no reading from {} (buffer not readable or not streaming)", dir.display());
                    silent = true;
                }
                continue;
            };
            if silent || first {
                eprintln!("rotate: reading x {rx} y {ry} z {rz}");
                silent = false;
                first = false;
            }
            // the chip sits turned on the board: the device tree's mount
            // matrix brings its axes to the phone's
            let x = m[0][0] * rx + m[0][1] * ry + m[0][2] * rz;
            let y = m[1][0] * rx + m[1][1] * ry + m[1][2] * rz;
            let z = m[2][0] * rx + m[2][1] * ry + m[2][2] * rz;
            let o = orientation(x, y, z, mounted);
            if logged < 5 && o.is_some() && o != last {
                eprintln!("rotate: x {x} y {y} z {z} -> {o:?}");
                logged += 1;
            }
            settle(o, &mut last, &mut same);
        }
    });
}

fn stop_sensor() {
    RUNNING.store(false, Ordering::SeqCst);
    WANTED.store(0, Ordering::Relaxed);
}

/// Turn the screen to `deg` with the animation
fn turn(ui: &AppWindow, deg: u32) {
    let from = NOW.with(|n| n.replace(deg));
    if from == deg {
        return;
    }
    let mut delta = deg as i32 - from as i32;
    if delta > 180 {
        delta -= 360;
    }
    if delta < -180 {
        delta += 360;
    }
    #[cfg(feature = "device")]
    i_slint_backend_linuxkms::set_runtime_rotation(deg);
    let sh = ui.global::<Shell>();
    sh.set_landscape(deg == 90 || deg == 270);
    // the new layout starts turned back to where the old one was, smaller
    // so it fits, then turns into place
    let anim = !ui.global::<crate::Theme>().get_lite();
    if anim {
        // while it turns the interface is drawn once into a layer and only
        // that picture is turned: smooth on a slow GPU
        sh.set_rotating(true);
        sh.set_rot_snap(true);
        sh.set_rot_from(-delta as f32);
        sh.set_rot_scale(if delta.abs() == 90 { 360.0 / 640.0 } else { 1.0 });
        let w = ui.as_weak();
        slint::Timer::single_shot(std::time::Duration::from_millis(24), move || {
            if let Some(ui) = w.upgrade() {
                let sh = ui.global::<Shell>();
                sh.set_rot_snap(false);
                sh.set_rot_from(0.0);
                sh.set_rot_scale(1.0);
            }
        });
        let w = ui.as_weak();
        slint::Timer::single_shot(std::time::Duration::from_millis(420), move || {
            if let Some(ui) = w.upgrade() {
                ui.global::<Shell>().set_rotating(false);
            }
        });
    }
    ui.window().request_redraw();
    eprintln!("rotate: screen at {deg}°");
}

/// Everything turns with auto-rotate on: apps, home, shade and the lock
/// screen (tablets live on their side). Detox stays upright
fn allowed(ui: &AppWindow) -> bool {
    let sh = ui.global::<Shell>();
    !sh.get_screen_off() && !ui.global::<crate::DetoxG>().get_active()
        && matches!(sh.get_screen(), crate::ScreenId::Home | crate::ScreenId::Lock | crate::ScreenId::Switcher)
}

/// Turned by hand (the viewers' rotate button): wins over the sensor until
/// the app closes. u32::MAX = not set
static MANUAL: AtomicU32 = AtomicU32::new(u32::MAX);
/// ... or, for a full screen, until the phone is held that way
static UNTIL_HELD: AtomicBool = AtomicBool::new(false);

/// Called often on the UI thread: follow the sensor when allowed
fn tick() {
    let Some(ui) = ui_handle() else { return };
    let on = ui.global::<Sys>().get_auto_rotate();
    SCREEN_ON.store(!ui.global::<Shell>().get_screen_off(), Ordering::Relaxed);
    let ok = allowed(&ui);
    let held = WANTED.load(Ordering::Relaxed);
    let mut manual = MANUAL.load(Ordering::Relaxed);
    let agree = UNTIL_HELD.load(Ordering::Relaxed) && (manual == 0) == (held == 0);
    if manual != u32::MAX && (!ok || agree) {
        // the app closed: upright again, the hand turn is over
        manual = u32::MAX;
        MANUAL.store(manual, Ordering::Relaxed);
        if !on {
            TIMER.with(|t| *t.borrow_mut() = None);
        }
    }
    let want = if !ok { 0 } else if manual != u32::MAX { manual } else if on { held } else { 0 };
    turn(&ui, want);
}

/// Degrees the interface is turned now (0, 90, 270)
pub fn current() -> u32 {
    NOW.with(|n| n.get())
}

/// The rotate button: portrait to landscape and back, whatever the sensor says
pub fn rotate_by_hand(ui: &AppWindow) {
    hold(ui, if current() == 0 { 90 } else { 0 }, false);
}

/// A video in full screen lies on its side, however the phone is held, and
/// comes back after it. Once the phone is held that way the sensor goes on. A
/// tablet has room for it either way
pub fn full_screen(ui: &AppWindow, on: bool) {
    if on == (current() != 0) || ui.global::<Sys>().get_dev() == "tablet" {
        return;
    }
    let side = if WANTED.load(Ordering::Relaxed) == 270 { 270 } else { 90 };
    hold(ui, if on { side } else { 0 }, true);
}

fn hold(ui: &AppWindow, deg: u32, until_held: bool) {
    MANUAL.store(deg, Ordering::Relaxed);
    UNTIL_HELD.store(until_held, Ordering::Relaxed);
    turn(ui, deg);
    // the tick that ends it when the app closes, also with auto-rotate off
    TIMER.with(|t| {
        let mut t = t.borrow_mut();
        if t.is_none() {
            let timer = slint::Timer::default();
            timer.start(slint::TimerMode::Repeated, std::time::Duration::from_millis(150), tick);
            *t = Some(timer);
        }
    });
}

/// Switch auto-rotate on or off (quick settings tile, Display settings)
pub fn set(ui: &AppWindow, on: bool) {
    ui.global::<Sys>().set_auto_rotate(on);
    remember("autorotate", if on { "1" } else { "0" }.into());
    apply(ui, on);
    if let Some(st) = shared() {
        if let Ok(s) = st.try_borrow() {
            crate::controller::push_toggles(ui, &s);
        }
    }
}

/// At start and on change: the sensor runs only while auto-rotate is on
pub fn apply(ui: &AppWindow, on: bool) {
    if on {
        start_sensor();
    } else {
        stop_sensor();
    }
    TIMER.with(|t| {
        let mut t = t.borrow_mut();
        if on {
            let timer = slint::Timer::default();
            timer.start(slint::TimerMode::Repeated, std::time::Duration::from_millis(150), tick);
            *t = Some(timer);
        } else {
            *t = None;
        }
    });
    if !on {
        turn(ui, 0);
    }
}

