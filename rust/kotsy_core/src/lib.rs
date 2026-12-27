//! Portable core helpers for kotsy!wi.
//!
//! This crate intentionally has **no external dependencies** and only uses
//! std (plus a couple of libc calls on Unix for peer credential checks), so it
//! can be built offline on any distro or Windows with a Rust toolchain and
//! linked into the Qt frontend via a stable C ABI.

use std::ffi::{CStr, CString};
use std::os::raw::c_char;

pub mod discord;
pub mod mpris;
pub mod osu;

pub use discord::{
    kotsy_discord_authenticate, kotsy_discord_authorize, kotsy_discord_clear_token,
    kotsy_discord_get_voice, kotsy_discord_load_token, kotsy_discord_presence_clear,
    kotsy_discord_presence_set, kotsy_discord_presence_shutdown,
    kotsy_discord_presence_status, kotsy_discord_save_token, kotsy_discord_set_voice,
    kotsy_discord_token_path,
};
pub use mpris::{kotsy_mpris_choose, kotsy_process_text};
pub use osu::{kotsy_osu_map_free, kotsy_osu_parse_file, kotsy_osu_parse_window_title};

/// Free a string allocated by this library (`kotsy_process_text` etc.).
#[no_mangle]
pub extern "C" fn kotsy_string_free(s: *mut c_char) {
    if s.is_null() {
        return;
    }
    unsafe {
        drop(CString::from_raw(s));
    }
}

pub(crate) unsafe fn cstr<'a>(p: *const c_char) -> &'a str {
    if p.is_null() {
        return "";
    }
    CStr::from_ptr(p).to_str().unwrap_or("")
}

pub(crate) fn to_c_string(s: &str) -> *mut c_char {
    let clean = if s.as_bytes().contains(&0) {
        s.replace('\0', " ")
    } else {
        s.to_owned()
    };
    CString::new(clean)
        .map(|c| c.into_raw())
        .unwrap_or(std::ptr::null_mut())
}
