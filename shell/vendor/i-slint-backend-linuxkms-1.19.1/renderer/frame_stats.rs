// Cheip OS: the numbers of the frame rate overlay, for the renderers any
// phone can use (the MDP ones write their own)
// SPDX-License-Identifier: GPL-3.0-only OR LicenseRef-Slint-Royalty-free-2.0 OR LicenseRef-Slint-Software-3.0

use std::time::Instant;

pub fn cpu_ms() -> f64 {
    let mut ts: nix::libc::timespec = unsafe { std::mem::zeroed() };
    unsafe { nix::libc::clock_gettime(nix::libc::CLOCK_THREAD_CPUTIME_ID, &mut ts) };
    ts.tv_sec as f64 * 1000. + ts.tv_nsec as f64 / 1_000_000.
}

/// A frame being drawn, counted when it goes out of scope
pub struct Frame {
    renderer: &'static str,
    start: Instant,
    cpu: f64,
    /// CPU time of the draw and of the present, when the renderer measures them
    split: Option<(f64, f64)>,
    /// Cheip OS: back buffer age and repainted share of the window (0..=1)
    info: Option<(u8, f32)>,
}

impl Frame {
    pub fn start(renderer: &'static str) -> Self {
        Frame { renderer, start: Instant::now(), cpu: cpu_ms(), split: None, info: None }
    }

    /// Record the CPU time of the draw and of the present (ms) for this frame
    pub fn set_split(&mut self, draw_ms: f64, present_ms: f64) {
        self.split = Some((draw_ms, present_ms));
    }

    /// Cheip OS: record the back buffer age the surface reported (0 = none,
    /// the whole window is repainted) and the share of the window the partial
    /// renderer repainted (0..=1). Release builds compile the debug_log! in
    /// the Skia renderer out, so this is the only way to read them on a phone.
    pub fn set_frame_info(&mut self, age: u8, repaint: f32) {
        self.info = Some((age, repaint));
    }
}

/// The sums over one window of frames
#[derive(Clone, Copy)]
struct Sum {
    n: u32,
    cpu: f64,
    interval: f64,
    draw: f64,
    present: f64,
    /// Cheip OS: buffer age and repainted share sums, and the frames that had them
    age: f64,
    repaint: f64,
    info_n: u32,
    /// The start of the last frame counted
    last: Option<Instant>,
}

impl Sum {
    const fn new() -> Self {
        Sum {
            n: 0,
            cpu: 0.,
            interval: 0.,
            draw: 0.,
            present: 0.,
            age: 0.,
            repaint: 0.,
            info_n: 0,
            last: None,
        }
    }
}

impl Drop for Frame {
    fn drop(&mut self) {
        thread_local! {
            /// Frames, their CPU time, the time between their starts (ms), the last start
            static SUM: std::cell::Cell<Sum> = const { std::cell::Cell::new(Sum::new()) };
        }
        let mut s = SUM.get();
        let since = s.last.map_or(f64::MAX, |l| (self.start - l).as_secs_f64() * 1000.);
        // the first frame after a pause is left out: a pause is not frame time
        if since < 250. {
            let (d, p) = self.split.unwrap_or((0., 0.));
            s.n += 1;
            s.cpu += cpu_ms() - self.cpu;
            s.interval += since;
            s.draw += d;
            s.present += p;
            if let Some((age, repaint)) = self.info {
                s.age += age as f64;
                s.repaint += repaint as f64;
                s.info_n += 1;
            }
        }
        if s.n == 120 {
            let dir = std::env::var_os("XDG_RUNTIME_DIR").map(std::path::PathBuf::from).filter(|d| d.is_dir()).unwrap_or_else(|| "/tmp".into());
            let mut line = format!("{} frames: cpu {:.1} ms, interval {:.1} ms", self.renderer, s.cpu / 120., s.interval / 120.);
            if s.draw > 0. || s.present > 0. {
                line.push_str(&format!(", draw {:.1} ms, present {:.1} ms", s.draw / 120., s.present / 120.));
            }
            if s.info_n > 0 {
                line.push_str(&format!(
                    ", age {:.1}, repaint {:.0}%",
                    s.age / s.info_n as f64,
                    100. * s.repaint / s.info_n as f64
                ));
            }
            line.push('\n');
            let _ = std::fs::write(dir.join("cheip-frames.txt"), line);
            s = Sum::new();
        }
        s.last = Some(self.start);
        SUM.set(s);
    }
}
