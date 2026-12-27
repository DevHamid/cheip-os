//! Turning the screen off from the interface (quick settings tile, panel
//! button): the decisions, apart from Slint and the hardware, so they can be
//! tested on their own.
//!
//! The interface never turns the display off by itself: it asks for the same
//! path the power key takes (lock screen, standby, CPU floor), so a tap on the
//! control and a press of the key leave the phone in the same state and wake
//! behaves the same way.

/// What a tap on the screen-off control must do
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Request {
    /// Turn the screen off (the path the power key takes)
    Off,
    /// The screen is already off: nothing to do
    AlreadyOff,
    /// A call is up: the tap is ignored, a call must not go black by accident
    InCall,
}

/// The screen-off control was tapped
pub fn request(screen_off: bool, in_call: bool) -> Request {
    if screen_off {
        Request::AlreadyOff
    } else if in_call {
        Request::InCall
    } else {
        Request::Off
    }
}

/// The inactivity timeout may turn the screen off: nothing needs it awake and
/// `idle_secs` has passed since the last touch. `limit_secs` 0 means never.
/// `starting` is an Android launch being performed right now; a launch that
/// only left a waiting state behind is not one (it must not hold the screen
/// for the 480 s that state lasts).
pub fn timeout_lock(idle_secs: u64, limit_secs: u64, busy: bool, starting: bool) -> bool {
    limit_secs > 0 && !busy && !starting && idle_secs >= limit_secs
}

/// The panel is blank but the shell thinks the screen is on: the framebuffer
/// console blanked it behind the shell's back (`consoleblank` on a quiet
/// `console=tty0`, which is how wayne ships) and nothing turns it back on.
/// The guard asks for a repair, the wake path does the same writes.
pub fn display_repair(screen_off: bool, blank: Option<u32>) -> bool {
    !screen_off && blank.is_some_and(|b| b != 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    // ---- the framebuffer console behind the shell's back ----

    #[test]
    fn a_blank_panel_with_the_screen_on_is_repaired() {
        assert!(display_repair(false, Some(4)));
        assert!(display_repair(false, Some(1)));
    }

    #[test]
    fn a_lit_panel_is_left_alone() {
        assert!(!display_repair(false, Some(0)));
    }

    #[test]
    fn nothing_to_repair_without_a_framebuffer() {
        // no /sys/class/graphics/fb* (a phone whose compositor has no fbdev)
        assert!(!display_repair(false, None));
    }

    #[test]
    fn a_screen_off_stays_off() {
        // the power key put the screen off: blanking is expected, not a fault
        assert!(!display_repair(true, Some(4)));
    }

    // ---- the explicit control ----

    #[test]
    fn tile_turns_the_screen_off() {
        assert_eq!(request(false, false), Request::Off);
    }

    #[test]
    fn tile_does_nothing_when_the_screen_is_already_off() {
        assert_eq!(request(true, false), Request::AlreadyOff);
    }

    #[test]
    fn tile_does_nothing_during_a_call() {
        // a tap in the panel must not black the screen mid-call
        assert_eq!(request(false, true), Request::InCall);
    }

    #[test]
    fn already_off_wins_over_a_call() {
        assert_eq!(request(true, true), Request::AlreadyOff);
    }

    // ---- the inactivity timeout ----

    #[test]
    fn timeout_turns_the_screen_off_at_the_limit() {
        assert!(timeout_lock(30, 30, false, false));
        assert!(timeout_lock(600, 30, false, false));
    }

    #[test]
    fn timeout_waits_before_the_limit() {
        assert!(!timeout_lock(29, 30, false, false));
        assert!(!timeout_lock(0, 30, false, false));
    }

    #[test]
    fn timeout_never_turns_the_screen_off_when_switched_off() {
        // Settings > Display: "Never" is limit 0
        assert!(!timeout_lock(600, 0, false, false));
    }

    #[test]
    fn timeout_does_not_lock_while_a_call_or_a_ring_needs_the_screen() {
        assert!(!timeout_lock(600, 30, true, false));
    }

    #[test]
    fn timeout_does_not_lock_while_android_is_actually_starting() {
        assert!(!timeout_lock(600, 30, false, true));
    }

    #[test]
    fn a_stale_android_waiting_state_does_not_hold_the_screen() {
        // A launch that never finished leaves a waiting state behind for up to
        // 480 s (android_pending): the screen must still go off at the limit.
        assert!(timeout_lock(480, 30, false, false));
    }
}
