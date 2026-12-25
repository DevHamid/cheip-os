// Cheip OS: the numbers of the frame rate overlay, for the renderers any
// phone can use (the MDP ones write their own)
// SPDX-License-Identifier: GPL-3.0-only OR LicenseRef-Slint-Royalty-free-2.0 OR LicenseRef-Slint-Software-3.0

use std::cmp::Ordering;
use std::time::Instant;

const FRAME_WINDOW: usize = 120;
const FRAME_BUDGET_MS: f64 = 16.7; // one 60 Hz panel period

fn cpu_ms() -> f64 {
    let mut ts: nix::libc::timespec = unsafe { std::mem::zeroed() };
    unsafe { nix::libc::clock_gettime(nix::libc::CLOCK_THREAD_CPUTIME_ID, &mut ts) };
    ts.tv_sec as f64 * 1000. + ts.tv_nsec as f64 / 1_000_000.
}

/// A frame being drawn, counted when it goes out of scope
pub struct Frame {
    renderer: &'static str,
    start: Instant,
    cpu: f64,
}

impl Frame {
    pub fn start(renderer: &'static str) -> Self {
        Frame { renderer, start: Instant::now(), cpu: cpu_ms() }
    }
}

/// Nearest-rank percentile of a sorted slice, p in 0.0..=1.0: element at
/// round(n * p), 1-based — the same convention tools/perf-frames.sh uses.
fn percentile(sorted: &[f64], p: f64) -> f64 {
    let n = sorted.len();
    if n == 0 {
        return 0.;
    }
    let idx = (n as f64 * p).round() as usize;
    let idx = idx.min(n).max(1);
    sorted[idx - 1]
}

impl Drop for Frame {
    fn drop(&mut self) {
        thread_local! {
            /// One window: count, cpu sum, interval sum, last start instant,
            /// per-frame cpu ms, per-frame wall interval ms.
            static ACC: std::cell::Cell<
                (u32, f64, f64, Option<Instant>, [f64; FRAME_WINDOW], [f64; FRAME_WINDOW]),
            > = const { std::cell::Cell::new((0, 0., 0., None, [0.; FRAME_WINDOW], [0.; FRAME_WINDOW])) };
        }
        let (mut n, mut cpu_sum, mut ivl_sum, last, mut cpu, mut ivl) = ACC.get();
        let since = last.map_or(f64::MAX, |l| (self.start - l).as_secs_f64() * 1000.);
        if since < 250. {
            // a pause longer than 250 ms is not frame time
            let now = cpu_ms();
            (n, cpu_sum, ivl_sum) = (n + 1, cpu_sum + now - self.cpu, ivl_sum + since);
            cpu[n as usize] = now - self.cpu;
            ivl[n as usize] = since;
        } else {
            // the pause is abandoned: the first frame after it re-anchors
            // `last` but is not counted itself
            n = 0;
            cpu_sum = 0.;
            ivl_sum = 0.;
        }
        if n == FRAME_WINDOW as u32 {
            let mut sorted_cpu = cpu;
            let mut sorted_ivl = ivl;
            sorted_cpu.sort_unstable_by(|a, b| a.partial_cmp(b).unwrap_or(Ordering::Equal));
            sorted_ivl.sort_unstable_by(|a, b| a.partial_cmp(b).unwrap_or(Ordering::Equal));
            let cpu_p95 = percentile(&sorted_cpu, 0.95);
            let ivl_p95 = percentile(&sorted_ivl, 0.95);
            let ivl_max = sorted_ivl[FRAME_WINDOW - 1];
            let over16 = ivl
                .iter()
                .take(FRAME_WINDOW)
                .filter(|v| **v > FRAME_BUDGET_MS)
                .count() as u32;
            let dir = std::env::var_os("XDG_RUNTIME_DIR")
                .map(std::path::PathBuf::from)
                .filter(|d| d.is_dir())
                .unwrap_or_else(|| "/tmp".into());
            let line = format!(
                "{} frames: cpu {:.1} ms, interval {:.1} ms, cpu_p95 {:.1} ms, ivl_p95 {:.1} ms, max {:.1} ms, over16 {}",
                self.renderer,
                cpu_sum / n as f64,
                ivl_sum / n as f64,
                cpu_p95,
                ivl_p95,
                ivl_max,
                over16
            );
            let _ = std::fs::write(dir.join("cheip-frames.txt"), line);
            (n, cpu_sum, ivl_sum) = (0, 0., 0.);
        }
        ACC.set((n, cpu_sum, ivl_sum, Some(self.start), cpu, ivl));
    }
}
