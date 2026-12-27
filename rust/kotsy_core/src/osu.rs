//! Pure-std osu! beatmap (.osu) metadata parser.

use std::ffi::{c_char, CString};
use std::path::{Path, PathBuf};

use crate::cstr;

#[repr(C)]
pub struct KotsyOsuMap {
    pub title: *mut c_char,
    pub artist: *mut c_char,
    pub version: *mut c_char,
    pub creator: *mut c_char,
    pub bg_full: *mut c_char,
    pub set_id: *mut c_char,
    pub beatmap_id: *mut c_char,
    pub meta: *mut c_char,
    pub duration_sec: f64,
    pub bpm: f64,
    pub mode: i32,
    pub cs: f64,
    pub ar: f64,
    pub od: f64,
    pub hp: f64,
}

#[derive(Debug, Default, Clone, PartialEq)]
pub struct ParsedMap {
    pub title: String,
    pub artist: String,
    pub version: String,
    pub creator: String,
    pub bg_full: String,
    pub set_id: String,
    pub beatmap_id: String,
    pub meta: String,
    pub duration_sec: f64,
    pub bpm: f64,
    pub mode: i32,
    pub cs: f64,
    pub ar: f64,
    pub od: f64,
    pub hp: f64,
}

fn fmt_num(v: f64) -> String {
    if (v - v.round()).abs() < 0.05 {
        format!("{}", v.round() as i64)
    } else {
        format!("{v:.1}")
    }
}

fn looks_like_mania_keys(version: &str) -> bool {
    let b = version.as_bytes();
    let mut i = 0;
    while i < b.len() {
        if b[i].is_ascii_digit() {
            let mut j = i;
            while j < b.len() && b[j].is_ascii_digit() {
                j += 1;
            }
            while j < b.len() && b[j].is_ascii_whitespace() {
                j += 1;
            }
            if j < b.len() && (b[j] == b'K' || b[j] == b'k') {
                return true;
            }
            i = j;
        } else {
            i += 1;
        }
    }
    false
}

/// Parse the metadata of an `.osu` file. `path` is used for background image resolution.
pub fn parse_osu_file(path: &Path) -> Option<ParsedMap> {
    let data = std::fs::read(path).ok()?;
    let mut map = parse_osu_bytes(&data);
    if map.title.is_empty() {
        return None;
    }
    if !map.bg_full.is_empty() {
        let base: PathBuf = if path.is_absolute() {
            path.parent().unwrap_or(Path::new("")).to_path_buf()
        } else {
            std::env::current_dir()
                .unwrap_or_default()
                .join(path)
                .parent()
                .unwrap_or(Path::new(""))
                .to_path_buf()
        };
        let mut candidate = base;
        candidate.push(&map.bg_full);
        if candidate.exists() {
            map.bg_full = candidate.to_string_lossy().into_owned();
        } else {
            map.bg_full.clear();
        }
    }
    Some(map)
}

pub fn parse_osu_bytes(data: &[u8]) -> ParsedMap {
    let mut out = ParsedMap::default();
    let mut section = String::new();
    let mut bg_rel = String::new();
    let mut last_obj_ms: i64 = 0;

    for raw in data.split(|b| *b == b'\n') {
        let line = String::from_utf8_lossy(raw);
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') && line.len() >= 2 {
            section = line[1..line.len() - 1].to_owned();
            continue;
        }
        match section.as_str() {
            "Metadata" => {
                if let Some(v) = line.strip_prefix("Title:") {
                    out.title = v.trim().to_owned();
                } else if let Some(v) = line.strip_prefix("Artist:") {
                    out.artist = v.trim().to_owned();
                } else if let Some(v) = line.strip_prefix("Creator:") {
                    out.creator = v.trim().to_owned();
                } else if let Some(v) = line.strip_prefix("Version:") {
                    out.version = v.trim().to_owned();
                } else if let Some(v) = line.strip_prefix("BeatmapSetID:") {
                    out.set_id = v.trim().to_owned();
                } else if let Some(v) = line.strip_prefix("BeatmapID:") {
                    out.beatmap_id = v.trim().to_owned();
                }
            }
            "General" => {
                if let Some(v) = line.strip_prefix("Mode:") {
                    out.mode = v.trim().parse().unwrap_or(0);
                }
            }
            "Difficulty" => {
                if let Some((_, v)) = line.split_once(':') {
                    let v = v.trim().parse::<f64>().unwrap_or(0.0);
                    if line.starts_with("CircleSize:") || line.starts_with("CS:") {
                        out.cs = v;
                    } else if line.starts_with("ApproachRate:") || line.starts_with("AR:") {
                        out.ar = v;
                    } else if line.starts_with("OverallDifficulty:") || line.starts_with("OD:") {
                        out.od = v;
                    } else if line.starts_with("HPDrainRate:") || line.starts_with("HP:") {
                        out.hp = v;
                    }
                }
            }
            "Events" => {
                if bg_rel.is_empty() && line.starts_with("0,0,\"") {
                    if let Some(q2) = line[5..].find('"') {
                        bg_rel = line[5..5 + q2].to_owned();
                    }
                }
            }
            "TimingPoints" => {
                if out.bpm <= 0.0 {
                    let mut parts = line.split(',');
                    if parts.next().is_some() {
                        if let Some(beat_len) = parts.next().and_then(|p| p.trim().parse::<f64>().ok()) {
                            if beat_len > 0.0 {
                                out.bpm = 60000.0 / beat_len;
                            }
                        }
                    }
                }
            }
            "HitObjects" => {
                let parts: Vec<&str> = line.split(',').collect();
                if parts.len() >= 3 {
                    if let Ok(t_ms) = parts[2].trim().parse::<i64>() {
                        if t_ms > last_obj_ms {
                            last_obj_ms = t_ms;
                        }
                    }
                }
            }
            _ => {}
        }
    }

    out.duration_sec = if last_obj_ms > 0 {
        last_obj_ms as f64 / 1000.0 + 2.0
    } else {
        0.0
    };

    let mut meta_parts: Vec<String> = Vec::new();
    if out.mode == 3 && out.cs > 0.0 {
        if !looks_like_mania_keys(&out.version) {
            meta_parts.push(format!("{}K", out.cs.round() as i64));
        }
    } else if out.ar > 0.0 {
        meta_parts.push(format!("AR {}", fmt_num(out.ar)));
    }
    if out.od > 0.0 {
        meta_parts.push(format!("OD {}", fmt_num(out.od)));
    }
    if out.bpm > 0.0 {
        meta_parts.push(format!("{} BPM", out.bpm.round() as i64));
    }
    out.meta = meta_parts.join(" • ");
    out.bg_full = bg_rel;
    out
}

fn put(s: &str) -> *mut c_char {
    let clean = if s.as_bytes().contains(&0) {
        s.replace('\0', " ")
    } else {
        s.to_owned()
    };
    CString::new(clean).map(|c| c.into_raw()).unwrap_or(std::ptr::null_mut())
}

fn take(p: *mut c_char) {
    if !p.is_null() {
        unsafe {
            drop(CString::from_raw(p));
        }
    }
}

#[no_mangle]
pub extern "C" fn kotsy_osu_parse_file(path: *const c_char, out: *mut KotsyOsuMap) -> bool {
    if out.is_null() {
        return false;
    }
    unsafe {
        *out = KotsyOsuMap {
            title: std::ptr::null_mut(),
            artist: std::ptr::null_mut(),
            version: std::ptr::null_mut(),
            creator: std::ptr::null_mut(),
            bg_full: std::ptr::null_mut(),
            set_id: std::ptr::null_mut(),
            beatmap_id: std::ptr::null_mut(),
            meta: std::ptr::null_mut(),
            duration_sec: 0.0,
            bpm: 0.0,
            mode: 0,
            cs: 0.0,
            ar: 0.0,
            od: 0.0,
            hp: 0.0,
        };
    }
    let path_str = unsafe { cstr(path) };
    if path_str.is_empty() {
        return false;
    }
    let Some(map) = parse_osu_file(Path::new(path_str)) else {
        return false;
    };
    unsafe {
        (*out).title = put(&map.title);
        (*out).artist = put(&map.artist);
        (*out).version = put(&map.version);
        (*out).creator = put(&map.creator);
        (*out).bg_full = put(&map.bg_full);
        (*out).set_id = put(&map.set_id);
        (*out).beatmap_id = put(&map.beatmap_id);
        (*out).meta = put(&map.meta);
        (*out).duration_sec = map.duration_sec;
        (*out).bpm = map.bpm;
        (*out).mode = map.mode;
        (*out).cs = map.cs;
        (*out).ar = map.ar;
        (*out).od = map.od;
        (*out).hp = map.hp;
    }
    true
}

#[no_mangle]
pub extern "C" fn kotsy_osu_map_free(map: *mut KotsyOsuMap) {
    if map.is_null() {
        return;
    }
    unsafe {
        take((*map).title);
        take((*map).artist);
        take((*map).version);
        take((*map).creator);
        take((*map).bg_full);
        take((*map).set_id);
        take((*map).beatmap_id);
        take((*map).meta);
        (*map).title = std::ptr::null_mut();
        (*map).artist = std::ptr::null_mut();
        (*map).version = std::ptr::null_mut();
        (*map).creator = std::ptr::null_mut();
        (*map).bg_full = std::ptr::null_mut();
        (*map).set_id = std::ptr::null_mut();
        (*map).beatmap_id = std::ptr::null_mut();
        (*map).meta = std::ptr::null_mut();
    }
}


/// Parse an osu!stable window title (`osu! - Artist - Title [Diff]`) into
/// `(title, difficulty)`. Returns `None` when the title is not a gameplay title.
pub fn parse_window_title(window_title: &str) -> Option<(String, String)> {
    let rest = window_title.trim().strip_prefix("osu!")?.trim_start();
    let rest = rest.strip_prefix('-')?.trim();
    if !rest.ends_with(']') {
        return None;
    }
    let open = rest.rfind(" [")?;
    let title = rest[..open].trim();
    let diff = rest[open + 2..rest.len() - 1].trim();
    if title.is_empty() || diff.is_empty() {
        return None;
    }
    Some((title.to_owned(), diff.to_owned()))
}

/// C ABI wrapper for [`parse_window_title`]. On success writes freshly
/// allocated strings into `out_title` / `out_diff` (free with
/// `kotsy_string_free`) and returns `true`.
#[no_mangle]
pub extern "C" fn kotsy_osu_parse_window_title(
    window_title: *const c_char,
    out_title: *mut *mut c_char,
    out_diff: *mut *mut c_char,
) -> bool {
    if out_title.is_null() || out_diff.is_null() {
        return false;
    }
    unsafe {
        *out_title = std::ptr::null_mut();
        *out_diff = std::ptr::null_mut();
    }
    let input = unsafe { cstr(window_title) };
    match parse_window_title(input) {
        Some((title, diff)) => {
            unsafe {
                *out_title = crate::to_c_string(&title);
                *out_diff = crate::to_c_string(&diff);
            }
            true
        }
        None => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = "osu file format v14\r\n\r\n[General]\r\nMode: 0\r\n\r\n[Metadata]\r\nTitle:Test Song\r\nArtist:Test Artist\r\nCreator:Mapper\r\nVersion:Insane\r\nBeatmapSetID:12345\r\nBeatmapID:67890\r\n\r\n[Difficulty]\r\nCircleSize:4\r\nApproachRate:9.2\r\nOverallDifficulty:8\r\nHPDrainRate:5.5\r\n\r\n[Events]\r\n0,0,\"bg.jpg\",0,0\r\n\r\n[TimingPoints]\r\n0,300,4,2,1,100,1,0\r\n\r\n[HitObjects]\r\n256,192,12345,1,0,0:0:0:0:\r\n384,192,22345,1,0,0:0:0:0:\r\n";

    #[test]
    fn parses_standard_map() {
        let m = parse_osu_bytes(SAMPLE.as_bytes());
        assert_eq!(m.title, "Test Song");
        assert_eq!(m.artist, "Test Artist");
        assert_eq!(m.version, "Insane");
        assert_eq!(m.creator, "Mapper");
        assert_eq!(m.set_id, "12345");
        assert_eq!(m.beatmap_id, "67890");
        assert_eq!(m.mode, 0);
        assert!((m.cs - 4.0).abs() < 1e-9);
        assert!((m.ar - 9.2).abs() < 1e-9);
        assert!((m.bpm - 200.0).abs() < 1e-6);
        assert!((m.duration_sec - 24.345).abs() < 1e-6);
        assert_eq!(m.meta, "AR 9.2 • OD 8 • 200 BPM");
        assert_eq!(m.bg_full, "bg.jpg");
    }

    #[test]
    fn mania_key_meta_and_missing_title() {
        let mania = "[General]\nMode: 3\n[Metadata]\nTitle:Mania\nVersion:7K\n[Difficulty]\nCircleSize:7\nOD:8\n";
        let m = parse_osu_bytes(mania.as_bytes());
        assert_eq!(m.meta, "OD 8");
        assert_eq!(parse_osu_bytes(b"[Metadata]\nArtist:X\n").title, "");
    }

    #[test]
    fn mania_adds_key_count_when_absent() {
        let mania = "[General]\nMode: 3\n[Metadata]\nTitle:Mania\nVersion:Insane\n[Difficulty]\nCircleSize:4\nOD:8\n";
        let m = parse_osu_bytes(mania.as_bytes());
        assert_eq!(m.meta, "4K • OD 8");
    }

    #[test]
    fn parses_window_title() {
        assert_eq!(
            parse_window_title("osu! - Camellia - Exit This Earth's Atomosphere [Valkyrie]"),
            Some(("Camellia - Exit This Earth's Atomosphere".to_owned(), "Valkyrie".to_owned()))
        );
        assert_eq!(parse_window_title("osu!"), None);
        assert_eq!(parse_window_title("osu! - Only Title"), None);
        assert_eq!(parse_window_title("osu! - Artist - Song [Hard]"), Some(("Artist - Song".to_owned(), "Hard".to_owned())));
    }
}
