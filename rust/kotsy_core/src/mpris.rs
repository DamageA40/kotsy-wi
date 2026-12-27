//! MPRIS player classification/scoring and /proc process text extraction.
//!
//! All policy decisions live here; the Qt frontend only enumerates D-Bus names
//! and reads properties. This keeps media-source heuristics testable and
//! independent from Qt/KDE.

use std::ffi::c_char;
use std::fs;
use std::os::raw::c_void;

use crate::{cstr, to_c_string};

pub const KOTSY_MPRIS_NONE: i32 = 0;
pub const KOTSY_MPRIS_OSU: i32 = 1;
pub const KOTSY_MPRIS_YANDEX: i32 = 2;
pub const KOTSY_MPRIS_YOUTUBE: i32 = 3;
pub const KOTSY_MPRIS_SOUNDCLOUD: i32 = 4;
pub const KOTSY_MPRIS_NAMI: i32 = 5;
pub const KOTSY_MPRIS_BROWSER: i32 = 6;
pub const KOTSY_MPRIS_OTHER: i32 = 7;
pub const KOTSY_MPRIS_SPOTIFY: i32 = 8;

#[repr(C)]
pub struct KotsyMprisPlayer {
    pub bus: *const c_char,
    pub identity: *const c_char,
    pub proc_text: *const c_char,
    pub title: *const c_char,
    pub url: *const c_char,
    pub art_url: *const c_char,
    pub status: *const c_char,
}

#[repr(C)]
pub struct KotsyMprisChoice {
    pub index: i32,
    pub source: i32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlayerCandidate {
    pub bus: String,
    pub identity: String,
    pub proc_text: String,
    pub title: String,
    pub url: String,
    pub art_url: String,
    pub status: String,
}

pub fn contains_any(haystack: &str, needles: &[&str]) -> bool {
    needles.iter().any(|n| haystack.contains(n))
}

fn is_osu_wave(name_text: &str, proc_text: &str) -> bool {
    contains_any(name_text, &["osu", "beatloop", "wave"])
        || contains_any(
            proc_text,
            &[
                "osu-wave",
                "osu!wave",
                "osuwave",
                "osu_wave",
                "beatloop",
            ],
        )
}

fn is_browser_player(text: &str) -> bool {
    contains_any(
        text,
        &[
            "chromium",
            "chrome",
            "brave",
            "vivaldi",
            "opera",
            "edge",
            "yandex-browser",
            "yandex_browser",
            "yandex browser",
            "yandexbrowser",
            "яндекс браузер",
            "firefox",
            "librewolf",
            "waterfox",
            "zen",
        ],
    )
}

fn is_yandex_app(text: &str) -> bool {
    contains_any(
        text,
        &[
            "yandexmusic",
            "yandex-music",
            "yandex_music",
            "yandex music",
            "yandex.music",
            "yandex.музыка",
            "ru.yandex.music",
            "com.yandex.music",
            "яндекс музыка",
            "яндекс.музыка",
            "яндексмузыка",
        ],
    )
}

fn is_youtube_app(text: &str) -> bool {
    contains_any(
        text,
        &[
            "youtubemusic",
            "youtube-music",
            "youtube_music",
            "youtube music",
            "ytmusic",
            "yt music",
            "ytmdesktop",
            "ytm-rs",
            "ytm_rs",
            "ytmrs",
        ],
    )
}

fn is_soundcloud_app(text: &str) -> bool {
    contains_any(
        text,
        &[
            "soundcloud",
            "sound-cloud",
            "sound_cloud",
            "soundcloud-go",
            "soundcloudgo",
            "scloud",
            "com.soundcloud",
            "soundcloud desktop",
        ],
    )
}

fn is_spotify_app(text: &str) -> bool {
    contains_any(
        text,
        &[
            "spotify",
            "com.spotify.client",
            "spotify-client",
            "spotifyd",
        ],
    )
}

fn is_nami_app(name_text: &str, all_text: &str, proc_text: &str) -> bool {
    // D-Bus name/identity ("Nami", org.mpris.MediaPlayer2.nami) or binary
    // nami-desktop / process path containing nami. Avoid bare "nami" inside
    // unrelated words by matching explicit tokens.
    name_text.contains("mediaplayer2.nami")
        || name_text.split(|c: char| !c.is_alphanumeric()).any(|w| w == "nami")
        || all_text.split(|c: char| !c.is_alphanumeric()).any(|w| w == "nami")
        || proc_text.contains("nami-desktop")
        || proc_text.contains("/nami")
        || proc_text.contains(" nami ")
}

fn push_best(best: &mut Option<(i32, i32)>, base: i32, status: &str, idx: usize, source: i32) {
    let bonus = match status {
        "Playing" => 10_000,
        "Paused" => 5_000,
        _ => 0,
    };
    let score = base + bonus;
    match best {
        Some((best_score, _)) if *best_score >= score => {}
        _ => *best = Some((score, (idx as i32) << 8 | source)),
    }
}

/// Choose the most relevant MPRIS player.
pub fn choose_player(players: &[PlayerCandidate]) -> (i32, i32) {
    // osu!wave has the highest priority whenever it is present.
    for (idx, p) in players.iter().enumerate() {
        let name_text = format!("{} {}", p.bus, p.identity).to_lowercase();
        let proc_text = p.proc_text.to_lowercase();
        if is_osu_wave(&name_text, &proc_text) {
            return (idx as i32, KOTSY_MPRIS_OSU);
        }
    }

    let mut best: Option<(i32, i32)> = None;
    for (idx, p) in players.iter().enumerate() {
        let name_text = format!("{} {}", p.bus, p.identity).to_lowercase();
        let proc_text = p.proc_text.to_lowercase();
        let all_text = format!("{name_text} {proc_text}");

        let url_str = p.url.trim();
        let url_low = url_str.to_lowercase();
        let art_low = p.art_url.to_lowercase();
        let title = p.title.trim();

        // QUrl-style host extraction. For schemeless URLs Qt prepends https://.
        let normalized = if !url_str.is_empty() && !url_str.contains("://") {
            format!("https://{url_str}")
            .to_lowercase()
        } else {
            url_low.clone()
        };
        let host = extract_host(&normalized).unwrap_or_default();

        let yandex_app = is_yandex_app(&all_text);
        let spotify_app = !yandex_app && is_spotify_app(&all_text);
        let youtube_app = !spotify_app && is_youtube_app(&all_text);
        let soundcloud_app = !yandex_app && !spotify_app && !youtube_app && is_soundcloud_app(&all_text);
        let nami_app = is_nami_app(&name_text, &all_text, &proc_text);
        let browser = !yandex_app
            && !spotify_app
            && !youtube_app
            && !soundcloud_app
            && !nami_app
            && is_browser_player(&all_text);

        let yandex_url = host.starts_with("music.yandex.")
            || url_low.contains("music.yandex.");
        let youtube_url = host == "music.youtube.com"
            || host.ends_with(".music.youtube.com")
            || url_low.contains("music.youtube.com");
        let soundcloud_url = host == "soundcloud.com"
            || host.ends_with(".soundcloud.com")
            || host == "snd.sc"
            || url_low.contains("soundcloud.com")
            || url_low.contains("soundcloud.app.goo.gl")
            || url_low.contains("sndcdn.com");
        let spotify_url = host == "open.spotify.com"
            || host.ends_with(".spotify.com")
            || url_low.starts_with("spotify:")
            || url_low.contains("open.spotify.com");

        // Chrome does not expose xesam:url, so also check the cover domain.
        let yandex_art = browser && art_low.contains("yandex");
        let spotify_art = (browser || spotify_app)
            && (art_low.contains("scdn.co")
                || art_low.contains("spotifycdn.com")
                || art_low.contains("spotify.com"));
        let youtube_art = browser
            && (art_low.contains("ytimg.com")
                || art_low.contains("youtube.com")
                || art_low.contains("ggpht.com")
                || art_low.contains("googleusercontent.com"));
        let soundcloud_art = (browser || soundcloud_app)
            && (art_low.contains("sndcdn.com")
                || art_low.contains("soundcloud.com")
                || art_low.contains("snd.sc"));

        let (base, source) = if nami_app {
            (420, KOTSY_MPRIS_NAMI)
        } else if yandex_app {
            (400, KOTSY_MPRIS_YANDEX)
        } else if spotify_app {
            (395, KOTSY_MPRIS_SPOTIFY)
        } else if youtube_app {
            (380, KOTSY_MPRIS_YOUTUBE)
        } else if soundcloud_app {
            (370, KOTSY_MPRIS_SOUNDCLOUD)
        } else if yandex_url || yandex_art {
            (340, KOTSY_MPRIS_YANDEX)
        } else if youtube_url || youtube_art {
            (330, KOTSY_MPRIS_YOUTUBE)
        } else if soundcloud_url || soundcloud_art {
            (325, KOTSY_MPRIS_SOUNDCLOUD)
        } else if spotify_url || spotify_art {
            (320, KOTSY_MPRIS_SPOTIFY)
        } else if browser && !title.is_empty() {
            (100, KOTSY_MPRIS_BROWSER)
        } else if !browser && !title.is_empty() {
            // Any other desktop MPRIS player (VLC, Rhythmbox, Elisa, mpv, Deezer, ...).
            (300, KOTSY_MPRIS_OTHER)
        } else {
            continue;
        };
        push_best(&mut best, base, p.status.trim(), idx, source);
    }

    if let Some((_, packed)) = best {
        (packed >> 8, packed & 0xff)
    } else {
        (-1, KOTSY_MPRIS_NONE)
    }
}

fn extract_host(url: &str) -> Option<String> {
    let rest = url.split_once("://").map(|(_, r)| r)?;
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    let authority = authority.rsplit('@').next().unwrap_or(authority);
    let host = if let Some(stripped) = authority.strip_prefix('[') {
        stripped.split(']').next().unwrap_or("")
    } else {
        authority.split(':').next().unwrap_or("")
    };
    if host.is_empty() {
        None
    } else {
        Some(host.to_lowercase())
    }
}

/// Extract PID from an MPRIS bus suffix like `chromium.instance12345`.
fn pid_from_bus(bus: &str) -> u32 {
    let Some(pos) = bus.rfind("instance") else {
        return 0;
    };
    let digits = &bus[pos + "instance".len()..];
    if digits.is_empty() || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return 0;
    }
    digits.parse().unwrap_or(0)
}

/// Lowercased process description (`/proc/pid/cmdline` + exe target) for MPRIS.
pub fn process_text(pid: u32, bus: &str) -> String {
    let mut pid = pid;
    if pid <= 1 {
        pid = pid_from_bus(bus);
    }
    if pid <= 1 {
        return String::new();
    }
    let mut out = String::new();
    if let Ok(cmdline) = fs::read(format!("/proc/{pid}/cmdline")) {
        let bytes: Vec<u8> = cmdline
            .into_iter()
            .map(|b| if b == 0 { b' ' } else { b })
            .collect();
        out.push_str(&String::from_utf8_lossy(&bytes));
    }
    if let Ok(exe) = fs::read_link(format!("/proc/{pid}/exe")) {
        if !exe.as_os_str().is_empty() {
            out.push(' ');
            out.push_str(&exe.to_string_lossy());
        }
    }
    out.to_lowercase()
}

#[no_mangle]
pub extern "C" fn kotsy_mpris_choose(
    players: *const KotsyMprisPlayer,
    count: i32,
) -> KotsyMprisChoice {
    if players.is_null() || count <= 0 {
        return KotsyMprisChoice {
            index: -1,
            source: KOTSY_MPRIS_NONE,
        };
    }
    let slice = unsafe { std::slice::from_raw_parts(players, count as usize) };
    let mut candidates = Vec::with_capacity(slice.len());
    for p in slice {
        unsafe {
            candidates.push(PlayerCandidate {
                bus: cstr(p.bus).to_owned(),
                identity: cstr(p.identity).to_owned(),
                proc_text: cstr(p.proc_text).to_owned(),
                title: cstr(p.title).to_owned(),
                url: cstr(p.url).to_owned(),
                art_url: cstr(p.art_url).to_owned(),
                status: cstr(p.status).to_owned(),
            });
        }
    }
    let (index, source) = choose_player(&candidates);
    KotsyMprisChoice { index, source }
}

#[no_mangle]
pub extern "C" fn kotsy_process_text(pid: u32, bus: *const c_char) -> *mut c_char {
    let bus = unsafe { cstr(bus) };
    let text = process_text(pid, bus);
    to_c_string(&text)
}

// Keep std::ffi::c_void import used on toolchains warning about unused imports.
#[allow(dead_code)]
fn _c_void_marker(_: *mut c_void) {}

#[cfg(test)]
mod tests {
    use super::*;

    fn p(bus: &str, id: &str, proc_text: &str, title: &str, url: &str, art: &str, status: &str) -> PlayerCandidate {
        PlayerCandidate {
            bus: bus.into(),
            identity: id.into(),
            proc_text: proc_text.into(),
            title: title.into(),
            url: url.into(),
            art_url: art.into(),
            status: status.into(),
        }
    }

    #[test]
    fn nami_is_detected_and_preferred() {
        let players = vec![
            p("org.mpris.MediaPlayer2.nami", "Nami", "nami-desktop", "Song", "", "", "Playing"),
            p("org.mpris.MediaPlayer2.chromium.instance1", "Chromium", "chrome music.youtube.com", "YT", "https://music.youtube.com/watch?v=1", "", "Playing"),
        ];
        let (idx, src) = choose_player(&players);
        assert_eq!((idx, src), (0, KOTSY_MPRIS_NAMI));
    }

    #[test]
    fn nami_paused_loses_to_playing_spotify() {
        let players = vec![
            p("org.mpris.MediaPlayer2.nami", "Nami", "nami-desktop", "Song", "", "", "Paused"),
            p("org.mpris.MediaPlayer2.spotify", "Spotify", "spotify", "Other", "", "", "Playing"),
        ];
        let (idx, src) = choose_player(&players);
        assert_eq!((idx, src), (1, KOTSY_MPRIS_SPOTIFY));
    }

    #[test]
    fn spotify_desktop_and_flatpak_are_detected() {
        let players = vec![p(
            "org.mpris.MediaPlayer2.spotify",
            "Spotify",
            "/app/extra/bin/spotify",
            "Track",
            "spotify:track:123",
            "https://i.scdn.co/image/abc",
            "Playing",
        )];
        assert_eq!(choose_player(&players), (0, KOTSY_MPRIS_SPOTIFY));

        let players = vec![p(
            "org.mpris.MediaPlayer2.chromium.instance5",
            "Chromium",
            "chrome",
            "Web Track",
            "https://open.spotify.com/track/1",
            "",
            "Playing",
        )];
        assert_eq!(choose_player(&players), (0, KOTSY_MPRIS_SPOTIFY));
    }

    #[test]
    fn generic_desktop_players_are_supported() {
        let players = vec![
            p("org.mpris.MediaPlayer2.vlc", "VLC media player", "vlc", "Video", "", "", "Paused"),
            p("org.mpris.MediaPlayer2.rhythmbox", "Rhythmbox", "rhythmbox", "Song", "", "", "Playing"),
        ];
        assert_eq!(choose_player(&players), (1, KOTSY_MPRIS_OTHER));

        let players = vec![p(
            "org.mpris.MediaPlayer2.vlc",
            "VLC media player",
            "vlc",
            "Video",
            "",
            "",
            "Playing",
        )];
        assert_eq!(choose_player(&players), (0, KOTSY_MPRIS_OTHER));
    }

    #[test]
    fn spotify_beats_browser_and_loses_to_yandex_app() {
        let players = vec![
            p("org.mpris.MediaPlayer2.spotify", "Spotify", "spotify", "Song", "", "", "Playing"),
            p("org.mpris.MediaPlayer2.chromium.instance1", "Chromium", "chrome", "YT", "https://music.youtube.com/a", "", "Paused"),
        ];
        assert_eq!(choose_player(&players), (0, KOTSY_MPRIS_SPOTIFY));

        let players = vec![
            p("org.mpris.MediaPlayer2.spotify", "Spotify", "spotify", "Song", "", "", "Playing"),
            p("org.mpris.MediaPlayer2.yandexmusic", "Yandex Music", "yandex-music", "Song", "", "", "Playing"),
        ];
        assert_eq!(choose_player(&players), (1, KOTSY_MPRIS_YANDEX));
    }

    #[test]
    fn osu_wave_has_highest_priority() {
        let players = vec![
            p("org.mpris.MediaPlayer2.nami", "Nami", "nami-desktop", "Song", "", "", "Playing"),
            p("org.mpris.MediaPlayer2.chromium.instance9", "osu!wave", "osu-wave", "Beat", "", "", "Paused"),
        ];
        let (idx, src) = choose_player(&players);
        assert_eq!((idx, src), (1, KOTSY_MPRIS_OSU));
    }

    #[test]
    fn yandex_url_and_browser_art() {
        let players = vec![p(
            "org.mpris.MediaPlayer2.chromium.instance2",
            "Chromium",
            "chrome",
            "Track",
            "music.yandex.ru/track/1",
            "",
            "Playing",
        )];
        assert_eq!(choose_player(&players), (0, KOTSY_MPRIS_YANDEX));

        let players = vec![p(
            "org.mpris.MediaPlayer2.chromium.instance2",
            "Chromium",
            "chrome",
            "Track",
            "",
            "https://ytimg.com/vi/x.jpg",
            "Paused",
        )];
        assert_eq!(choose_player(&players), (0, KOTSY_MPRIS_YOUTUBE));

        let players = vec![p(
            "org.mpris.MediaPlayer2.chromium.instance2",
            "Chromium",
            "chrome",
            "Track",
            "",
            "https://i1.sndcdn.com/art.jpg",
            "Playing",
        )];
        assert_eq!(choose_player(&players), (0, KOTSY_MPRIS_SOUNDCLOUD));
    }

    #[test]
    fn playing_beats_paused() {
        let players = vec![
            p("org.mpris.MediaPlayer2.chromium.instance1", "Chromium", "chrome", "A", "https://music.youtube.com/a", "", "Paused"),
            p("org.mpris.MediaPlayer2.firefox.instance2", "Firefox", "firefox", "B", "https://soundcloud.com/b", "", "Playing"),
        ];
        assert_eq!(choose_player(&players), (1, KOTSY_MPRIS_SOUNDCLOUD));
    }

    #[test]
    fn pid_from_bus_suffix() {
        assert_eq!(pid_from_bus("chromium.instance1234"), 1234);
        assert_eq!(pid_from_bus("org.mpris.MediaPlayer2.nami"), 0);
    }
}
