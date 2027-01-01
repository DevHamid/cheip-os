//! Call audio. The modem hands the call to the ADSP (CS voice); q6voice
//! routes it to the codec on SLIMBUS_0 and takes the mic back from it. The
//! voice front end only runs while its PCM is open, so cheip-voice holds the
//! playback and capture streams open for the length of the call.

use std::process::{Child, Command};
use std::sync::Mutex;

static HOLDER: Mutex<Option<Child>> = Mutex::new(None);

/// The other side has answered
static TALKING: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

const COMMON: &[(&str, &str)] = &[
    // DSP: voice to the codec port, codec port to voice
    ("SLIMBUS_0_RX Voice Mixer CS-Voice", "1"),
    ("CS-Voice Capture Mixer SLIMBUS_0_TX", "1"),
    // Codec: the SLIMbus channels of AIF1, both ways
    ("SLIM RX1 MUX", "AIF1_PB"),
    ("SLIM RX2 MUX", "AIF1_PB"),
    ("AIF1_CAP Mixer SLIM TX1", "1"),
    ("AIF1_CAP Mixer SLIM TX2", "1"),
    ("SLIM TX1 MUX", "DEC1"),
    ("SLIM TX2 MUX", "DEC2"),
    ("RX1 Digital Volume", "84"),
    ("RX2 Digital Volume", "84"),
    ("DEC1 Volume", "84"),
    ("DEC2 Volume", "84"),
    ("ADC1 Volume", "6"),
];

/// Level of the earpiece. The network sends its ringing tone much louder than
/// a voice, and it goes straight into the ear: 20 dB less until someone answers
fn ear_level(talking: bool) -> Route {
    if talking {
        &[("RX1 Digital Volume", "84"), ("RX2 Digital Volume", "84")]
    } else {
        &[("RX1 Digital Volume", "64"), ("RX2 Digital Volume", "64")]
    }
}

const MIC_ON: &[(&str, &str)] = &[("DEC1 MUX", "ADC1"), ("DEC2 MUX", "ADC1")];
const MIC_OFF: &[(&str, &str)] = &[("DEC1 MUX", "ZERO"), ("DEC2 MUX", "ZERO")];

const MARTINI_COMMON: &[(&str, &str)] = &[
    // DSP: CS-Voice to and from the SLIMbus back end (per-route below)
    ("CS-Voice Capture Mixer SLIMBUS_0_TX", "1"),
    // Codec/amp levels for a call (Lumia 930 WCD9320 + TAS2552)
    ("RX1 Digital Volume", "84"),
    ("Earpiece Volume", "6"),
    ("Capture Digital Volume", "124"),
];

fn has_control(card: u32, name: &str) -> bool {
    Command::new("amixer")
        .args(["-c", &card.to_string(), "cget", &format!("name={name}")])
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

/// Lumia 930 (martini) style card: abstract DAPM pin switches instead of the
/// WCD9306 mixer controls of the Lumia 735.
fn is_martini_voice(card: u32) -> bool {
    has_control(card, "Loudspeaker Switch")
        && has_control(card, "Earpiece Switch")
        && !has_control(card, "RX1 MIX1 INP1")
}

fn martini_route(card: u32, speaker: bool) {
    if speaker {
        cset(card, &[
            ("SEC_MI2S_RX Voice Mixer CS-Voice", "1"),
            ("SLIMBUS_0_RX Voice Mixer CS-Voice", "0"),
            ("Earpiece Switch", "0"),
            ("Loudspeaker Switch", "1"),
            ("Loudspeaker Mute", "0"),
        ]);
    } else {
        cset(card, &[
            ("SLIMBUS_0_RX Voice Mixer CS-Voice", "1"),
            ("SEC_MI2S_RX Voice Mixer CS-Voice", "0"),
            ("Earpiece Switch", "1"),
        ]);
    }
}

const EARPIECE_ON: &[(&str, &str)] = &[
    ("RX1 MIX1 INP1", "RX1"),
    ("RX1 MIX1 INP2", "RX2"),
    ("CLASS_H_DSM MUX", "RX_HPHL"),
    ("DAC1 Switch", "1"),
];
const EARPIECE_OFF: &[(&str, &str)] = &[("DAC1 Switch", "0"), ("RX1 MIX1 INP1", "ZERO"), ("RX1 MIX1 INP2", "ZERO")];

const SPEAKER_ON: &[(&str, &str)] = &[
    ("RX3 MIX1 INP1", "RX1"),
    ("RX3 MIX1 INP2", "RX2"),
    ("RX3 Digital Volume", "78"),
    ("CLASS_H_DSM MUX", "RX_SPKR"),
    ("SPK DRV Volume", "7"),
    ("SPK DAC Switch", "1"),
];
const SPEAKER_OFF: &[(&str, &str)] = &[("SPK DAC Switch", "0"), ("RX3 MIX1 INP1", "ZERO"), ("RX3 MIX1 INP2", "ZERO")];

// Lumia 830: digital microphones (DMIC1 is the lower front one), quiet
// without gain, and a loudspeaker on RX4 and the line output (RX3,
// levels by ro2342, #144)
// One channel only: the call's sound processing is made for one microphone
const L830_MIC_ON: &[(&str, &str)] = &[
    ("AIF1_CAP Mixer SLIM TX2", "0"),
    ("DEC1 MUX", "DMIC1"),
    ("DEC2 MUX", "DMIC1"),
    // these microphones are made for loud concerts: a voice at the ear comes
    // out at -69 dB and needs all the gain there is (+40 dB)
    ("DEC1 Volume", "124"),
    ("DEC2 Volume", "124"),
];
const L830_SPEAKER_ON: &[(&str, &str)] = &[
    ("RX4 MIX1 INP1", "RX1"),
    ("RX4 MIX1 INP2", "RX2"),
    ("RX4 Digital Volume", "62"),
    ("CLASS_H_DSM MUX", "RX_SPKR"),
    ("SPK DRV Volume", "8"),
    ("SPK DAC Switch", "1"),
    ("RX3 MIX1 INP1", "RX1"),
    ("RX3 MIX1 INP2", "RX2"),
    ("RX3 Digital Volume", "62"),
    ("RDAC4 MUX", "DEM3"),
    ("RDAC5 MUX", "DEM3_INV"),
    ("LINEOUT1 Volume", "14"),
    ("LINEOUT2 Volume", "14"),
];
const L830_SPEAKER_OFF: &[(&str, &str)] = &[
    ("SPK DAC Switch", "0"),
    ("RX4 MIX1 INP1", "ZERO"),
    ("RX4 MIX1 INP2", "ZERO"),
    ("RX3 MIX1 INP1", "ZERO"),
    ("RX3 MIX1 INP2", "ZERO"),
];

type Route = &'static [(&'static str, &'static str)];

/// Microphone on, loudspeaker on and off, for this Lumia
fn lumia_routes(model: &str) -> (Route, Route, Route) {
    if model.contains("Lumia 830") {
        (L830_MIC_ON, L830_SPEAKER_ON, L830_SPEAKER_OFF)
    } else {
        (MIC_ON, SPEAKER_ON, SPEAKER_OFF)
    }
}

fn routes() -> (Route, Route, Route) {
    lumia_routes(&std::fs::read_to_string("/proc/device-tree/model").unwrap_or_default())
}

const STOP: &[(&str, &str)] = &[
    ("SLIMBUS_0_RX Voice Mixer CS-Voice", "0"),
    ("CS-Voice Capture Mixer SLIMBUS_0_TX", "0"),
];

const SDM_COMMON: &[(&str, &str)] = &[
    ("CS-Voice Capture Mixer LPI_MI2S_TX_3", "1"),
    ("Digital CIC1 MUX", "AMIC"),
    ("Digital DEC1 MUX", "ADC1"),
    ("ADC1 Volume", "5"),
    ("Digital TX1 Digital Volume", "96"),
    ("Digital RX1 Mute Switch", "0"),
    ("Digital RX1 Digital Volume", "88"),
];
const SDM_MIC_ON: &[(&str, &str)] = &[("Digital DEC1 MUX", "ADC1")];
const SDM_MIC_OFF: &[(&str, &str)] = &[("Digital DEC1 MUX", "ZERO")];
const SDM_EARPIECE_ROUTE: &[(&str, &str)] = &[
    ("PRI_MI2S_RX Voice Mixer CS-Voice", "0"),
    ("LPI_MI2S_RX_0 Voice Mixer CS-Voice", "1"),
    ("Digital RX1 MIX1 INP1", "RX1"),
    ("EAR_S", "Switch"),
];
const SDM_SPEAKER_ROUTE: &[(&str, &str)] = &[
    ("EAR_S", "ZERO"),
    ("LPI_MI2S_RX_0 Voice Mixer CS-Voice", "0"),
    ("PRI_MI2S_RX Voice Mixer CS-Voice", "1"),
    ("Speaker Volume", "6"),
    ("Digital Volume", "96"),
];
const SDM_STOP: &[(&str, &str)] = &[
    ("EAR_S", "ZERO"),
    ("PRI_MI2S_RX Voice Mixer CS-Voice", "0"),
    ("LPI_MI2S_RX_0 Voice Mixer CS-Voice", "0"),
    ("CS-Voice Capture Mixer LPI_MI2S_TX_3", "0"),
    ("PRI_MI2S_RX Audio Mixer MultiMedia1", "1"),
];

/// True only when both SDM660 LPI_MI2S CS-Voice mixer controls are present.
pub fn has_sdm660_voice_controls(scontrols: &str) -> bool {
    scontrols.contains("LPI_MI2S_RX_0 Voice Mixer CS-Voice")
        && scontrols.contains("CS-Voice Capture Mixer LPI_MI2S_TX_3")
}

fn is_sdm_voice(card: u32) -> bool {
    Command::new("amixer")
        .args(["-c", &card.to_string(), "scontrols"])
        .output()
        .map(|o| has_sdm660_voice_controls(&String::from_utf8_lossy(&o.stdout)))
        .unwrap_or(false)
}

/// Card and device of the CS-Voice front end, from /proc/asound/pcm
/// ("00-04: CS-Voice (*) :  : playback 1 : capture 1")
pub fn voice_pcm(list: &str) -> Option<(u32, u32)> {
    let line = list.lines().find(|l| l.contains("CS-Voice"))?;
    let (c, d) = line.split(':').next()?.trim().split_once('-')?;
    Some((c.parse().ok()?, d.parse().ok()?))
}

fn cset(card: u32, list: &[(&str, &str)]) {
    // one amixer for the whole list (stdin batch), so a route change is quick
    let mut script = String::new();
    for (name, val) in list {
        script.push_str(&format!("cset name='{name}' {val}\n"));
    }
    if let Ok(mut child) = Command::new("amixer")
        .args(["-q", "-c", &card.to_string(), "-s"])
        .stdin(std::process::Stdio::piped())
        .stderr(std::process::Stdio::null())
        .spawn()
    {
        if let Some(mut stdin) = child.stdin.take() {
            use std::io::Write;
            let _ = stdin.write_all(script.as_bytes());
        }
        let _ = child.wait();
    }
}

fn pcm() -> Option<(u32, u32)> {
    voice_pcm(&std::fs::read_to_string("/proc/asound/pcm").ok()?)
}

/// The value of a control as amixer prints it: "  : values=6"
fn value(text: &str) -> Option<&str> {
    text.lines().find_map(|l| l.trim().strip_prefix(": values="))
}

/// Loudspeaker and microphone of the profile are connected again
fn sound_is_back(card: u32) -> bool {
    ["SLIM RX1 MUX", "DEC1 MUX"].iter().all(|name| {
        Command::new("amixer")
            .args(["-c", &card.to_string(), "cget", &format!("name={name}")])
            .output()
            .is_ok_and(|o| value(&String::from_utf8_lossy(&o.stdout)).is_some_and(|v| v != "0"))
    })
}

/// Call audio on, through the earpiece or the loudspeaker. Safe to call again.
pub fn start(speaker: bool) {
    let Some((card, dev)) = pcm() else { return };
    let mut h = HOLDER.lock().unwrap();
    if let Some(c) = h.as_mut() {
        if matches!(c.try_wait(), Ok(None)) {
            drop(h);
            route(speaker);
            return;
        }
    }
    if is_sdm_voice(card) {
        cset(card, SDM_COMMON);
        cset(card, if speaker { SDM_SPEAKER_ROUTE } else { SDM_EARPIECE_ROUTE });
    } else if is_martini_voice(card) {
        cset(card, MARTINI_COMMON);
        martini_route(card, speaker);
    } else {
        cset(card, COMMON);
        cset(card, ear_level(TALKING.load(std::sync::atomic::Ordering::SeqCst)));
        let (mic_on, speaker_on, speaker_off) = routes();
        cset(card, mic_on);
        cset(card, if speaker { EARPIECE_OFF } else { speaker_off });
        cset(card, if speaker { speaker_on } else { EARPIECE_ON });
    }
    let bin = if std::path::Path::new("/usr/libexec/cheip/voice-hold").exists() {
        "/usr/libexec/cheip/voice-hold"
    } else {
        "/usr/libexec/cheip-voice"
    };
    *h = Command::new(bin).arg(format!("hw:{card},{dev}")).spawn().ok();
}

/// Before (false) and after (true) the other side answered
pub fn talking(on: bool) {
    if TALKING.swap(on, std::sync::atomic::Ordering::SeqCst) == on {
        return;
    }
    std::thread::spawn(|| {
        let Some((card, _)) = pcm() else { return };
        // while the call audio is being opened this waits for it
        let h = HOLDER.lock().unwrap();
        if h.is_some() && !is_sdm_voice(card) && !is_martini_voice(card) {
            cset(card, ear_level(TALKING.load(std::sync::atomic::Ordering::SeqCst)));
        }
    });
}

/// Earpiece or loudspeaker during the call
pub fn route(speaker: bool) {
    let Some((card, _)) = pcm() else { return };
    // the call may have ended meanwhile: then the settings are not the call's
    // any more
    let h = HOLDER.lock().unwrap();
    if h.is_none() {
        return;
    }
    if is_sdm_voice(card) {
        cset(card, if speaker { SDM_SPEAKER_ROUTE } else { SDM_EARPIECE_ROUTE });
    } else if is_martini_voice(card) {
        martini_route(card, speaker);
    } else if speaker {
        cset(card, EARPIECE_OFF);
        cset(card, routes().1);
    } else {
        cset(card, routes().2);
        cset(card, EARPIECE_ON);
    }
}

pub fn mute(on: bool) {
    let Some((card, _)) = pcm() else { return };
    let h = HOLDER.lock().unwrap();
    if h.is_none() {
        return;
    }
    if is_sdm_voice(card) {
        cset(card, if on { SDM_MIC_OFF } else { SDM_MIC_ON });
    } else if is_martini_voice(card) {
        cset(card, &[("Capture Digital Volume", if on { "0" } else { "124" })]);
    } else {
        cset(card, if on { MIC_OFF } else { routes().0 });
    }
}

pub fn stop() {
    // kept to the end, so that nothing else changes the settings meanwhile
    let mut h = HOLDER.lock().unwrap();
    if let Some(mut c) = h.take() {
        let _ = c.kill();
        let _ = c.wait();
    }
    let Some((card, _)) = pcm() else { return };
    if is_sdm_voice(card) {
        cset(card, SDM_STOP);
    } else if is_martini_voice(card) {
        cset(card, &[
            ("SLIMBUS_0_RX Voice Mixer CS-Voice", "0"),
            ("SEC_MI2S_RX Voice Mixer CS-Voice", "0"),
            ("CS-Voice Capture Mixer SLIMBUS_0_TX", "0"),
            ("Earpiece Switch", "0"),
            ("Capture Digital Volume", "124"),
        ]);
    } else {
        cset(card, STOP);
        cset(card, EARPIECE_OFF);
        cset(card, routes().2);
        // back to the loudspeaker and the microphone of the profile, as after
        // a start: without them music and videos stay silent after a call
        for _ in 0..4 {
            let r = Command::new("alsaucm")
                .args(["-c", "Lumia 735", "set", "_verb", "HiFi", "set", "_enadev", "Speaker", "set", "_enadev", "Mic"])
                .output();
            if sound_is_back(card) {
                break;
            }
            let why = r.map_or_else(|e| e.to_string(), |o| String::from_utf8_lossy(&o.stderr).trim().to_string());
            eprintln!("voice: sound is not back after the call: {why}");
            std::thread::sleep(std::time::Duration::from_millis(700));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn routes_of_the_lumias() {
        assert!(lumia_routes("Nokia Lumia 830\0").0.contains(&("DEC1 MUX", "DMIC1")));
        assert_eq!(lumia_routes("Nokia Lumia 735\0").0[0], ("DEC1 MUX", "ADC1"));
        assert_eq!(lumia_routes("").1, SPEAKER_ON);
    }

    #[test]
    fn ringing_is_quieter_than_talking() {
        let level = |t| ear_level(t)[0].1.parse::<i32>().unwrap();
        assert_eq!(level(true) - level(false), 20);
    }

    #[test]
    fn reads_a_control() {
        let t = "numid=52,iface=MIXER,name='DEC1 MUX'\n  ; type=ENUMERATED\n  ; Item #0 'ZERO'\n  : values=6\n";
        assert_eq!(value(t), Some("6"));
        assert_eq!(value("amixer: Cannot find the given element"), None);
    }

    #[test]
    fn finds_voice_pcm() {
        let l = "00-00: MultiMedia1 (*) :  : playback 1\n00-01: MultiMedia2 (*) :  : capture 1\n00-04: CS-Voice (*) :  : playback 1 : capture 1\n";
        assert_eq!(voice_pcm(l), Some((0, 4)));
        assert_eq!(voice_pcm("00-00: MultiMedia1 (*) :  : playback 1\n"), None);
    }

    #[test]
    fn detects_sdm660_voice_controls_only_when_both_exist() {
        let sdm = "Simple mixer control 'LPI_MI2S_RX_0 Voice Mixer CS-Voice',0\nSimple mixer control 'CS-Voice Capture Mixer LPI_MI2S_TX_3',0\n";
        let lumia = "Simple mixer control 'SLIMBUS_0_RX Voice Mixer CS-Voice',0\nSimple mixer control 'CS-Voice Capture Mixer SLIMBUS_0_TX',0\n";
        let partial = "Simple mixer control 'LPI_MI2S_RX_0 Voice Mixer CS-Voice',0\n";
        assert!(has_sdm660_voice_controls(sdm));
        assert!(!has_sdm660_voice_controls(lumia));
        assert!(!has_sdm660_voice_controls(partial));
    }
}
