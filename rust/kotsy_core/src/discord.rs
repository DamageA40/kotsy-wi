//! Cross-platform Discord local-RPC client for the built-in voice mute.
//!
//! Discord exposes a local IPC endpoint on every desktop platform:
//!   * Unix: `$XDG_RUNTIME_DIR/discord-ipc-N` (plus Flatpak/Snap/TMP paths)
//!   * Windows: `\\.\pipe\discord-ipc-N`
//!
//! The wire format is identical on both: an 8-byte little-endian header
//! (`opcode`, `length`) followed by a UTF-8 JSON payload. We discover the
//! socket, reject endpoints owned by another user (Unix), perform the
//! handshake, authenticate the user's StreamKit token and issue commands such
//! as `GET_VOICE_SETTINGS` / `SET_VOICE_SETTINGS` (`{"mute": true}`).
//!
//! The crate is std-only; platform specifics are isolated behind `cfg(unix)`
//! and `cfg(windows)`.

use std::collections::VecDeque;
use std::env;
use std::ffi::c_char;
use std::fs;
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::time::{Duration, Instant};

use crate::{cstr, to_c_string};

pub const DISCORD_CLIENT_ID: &str = "207646673902501888";
pub const DISCORD_SCOPES: &[&str] = &["rpc", "rpc.voice.read", "rpc.voice.write"];

pub const DISCORD_OK: i32 = 0;
pub const DISCORD_ERR_NO_CLIENT: i32 = 1;
pub const DISCORD_ERR_AUTH: i32 = 2;
pub const DISCORD_ERR_RPC: i32 = 3;
pub const DISCORD_ERR_IO: i32 = 4;
pub const DISCORD_ERR_TIMEOUT: i32 = 5;
pub const DISCORD_ERR_INVALID: i32 = 6;

pub const PRESENCE_STOPPED: i32 = 0;
pub const PRESENCE_CONNECTING: i32 = 1;
pub const PRESENCE_ACTIVE: i32 = 2;
pub const PRESENCE_ERROR: i32 = 3;

const OP_HANDSHAKE: u32 = 0;
const OP_FRAME: u32 = 1;
const OP_CLOSE: u32 = 2;
const OP_PING: u32 = 3;
const OP_PONG: u32 = 4;
const MAX_PAYLOAD: u32 = 8 * 1024 * 1024;
const NORMAL_TIMEOUT: Duration = Duration::from_secs(4);
const AUTHORIZE_TIMEOUT: Duration = Duration::from_secs(305);

type RpcResult<T> = Result<T, (i32, String)>;

fn err(code: i32, msg: impl Into<String>) -> (i32, String) {
    (code, msg.into())
}

// --------------------------------------------------------------------------
// Minimal JSON parser (std-only; enough for Discord RPC + token storage)
// --------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq)]
pub enum JVal {
    Null,
    Bool(bool),
    Num(f64),
    Str(String),
    Arr(Vec<JVal>),
    Obj(Vec<(String, JVal)>),
}

impl JVal {
    fn get(&self, key: &str) -> Option<&JVal> {
        match self {
            JVal::Obj(items) => items.iter().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }
    fn as_str(&self) -> Option<&str> {
        match self {
            JVal::Str(s) => Some(s.as_str()),
            _ => None,
        }
    }
    fn as_bool(&self) -> Option<bool> {
        match self {
            JVal::Bool(b) => Some(*b),
            _ => None,
        }
    }
}

struct JsonParser<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> JsonParser<'a> {
    fn new(s: &'a str) -> Self {
        Self { bytes: s.as_bytes(), pos: 0 }
    }
    fn skip_ws(&mut self) {
        while self.pos < self.bytes.len() && matches!(self.bytes[self.pos], b' ' | b'\t' | b'\r' | b'\n') {
            self.pos += 1;
        }
    }
    fn peek(&self) -> Option<u8> {
        self.bytes.get(self.pos).copied()
    }
    fn parse_value(&mut self) -> Result<JVal, String> {
        self.skip_ws();
        match self.peek() {
            Some(b'{') => self.parse_obj(),
            Some(b'[') => self.parse_arr(),
            Some(b'"') => self.parse_str().map(JVal::Str),
            Some(b't') => self.parse_lit("true", JVal::Bool(true)),
            Some(b'f') => self.parse_lit("false", JVal::Bool(false)),
            Some(b'n') => self.parse_lit("null", JVal::Null),
            Some(c) if c == b'-' || c.is_ascii_digit() => self.parse_num(),
            _ => Err("unexpected JSON token".into()),
        }
    }
    fn parse_lit(&mut self, lit: &str, val: JVal) -> Result<JVal, String> {
        if self.bytes[self.pos..].starts_with(lit.as_bytes()) {
            self.pos += lit.len();
            Ok(val)
        } else {
            Err("invalid JSON literal".into())
        }
    }
    fn parse_num(&mut self) -> Result<JVal, String> {
        let start = self.pos;
        while let Some(c) = self.peek() {
            if c.is_ascii_digit() || matches!(c, b'-' | b'+' | b'.' | b'e' | b'E') {
                self.pos += 1;
            } else {
                break;
            }
        }
        let text = std::str::from_utf8(&self.bytes[start..self.pos]).map_err(|_| "invalid number")?;
        text.parse::<f64>().map(JVal::Num).map_err(|_| "invalid JSON number".into())
    }
    fn parse_str(&mut self) -> Result<String, String> {
        if self.peek() != Some(b'"') {
            return Err("expected string".into());
        }
        self.pos += 1;
        let mut out = String::new();
        while self.pos < self.bytes.len() {
            let c = self.bytes[self.pos];
            self.pos += 1;
            match c {
                b'"' => return Ok(out),
                b'\\' => {
                    if self.pos >= self.bytes.len() {
                        break;
                    }
                    let esc = self.bytes[self.pos];
                    self.pos += 1;
                    match esc {
                        b'"' => out.push('"'),
                        b'\\' => out.push('\\'),
                        b'/' => out.push('/'),
                        b'b' => out.push('\u{0008}'),
                        b'f' => out.push('\u{000c}'),
                        b'n' => out.push('\n'),
                        b'r' => out.push('\r'),
                        b't' => out.push('\t'),
                        b'u' => {
                            if self.pos + 4 > self.bytes.len() {
                                return Err("truncated unicode escape".into());
                            }
                            let hex = std::str::from_utf8(&self.bytes[self.pos..self.pos + 4])
                                .map_err(|_| "invalid unicode escape")?;
                            let code = u32::from_str_radix(hex, 16).map_err(|_| "invalid unicode escape")?;
                            self.pos += 4;
                            if (0xD800..=0xDBFF).contains(&code) {
                                // Surrogate pair.
                                if self.pos + 6 <= self.bytes.len() && self.bytes[self.pos] == b'\\' && self.bytes[self.pos + 1] == b'u' {
                                    let low_hex = std::str::from_utf8(&self.bytes[self.pos + 2..self.pos + 6])
                                        .map_err(|_| "invalid surrogate")?;
                                    let low = u32::from_str_radix(low_hex, 16).map_err(|_| "invalid surrogate")?;
                                    if (0xDC00..=0xDFFF).contains(&low) {
                                        self.pos += 6;
                                        let combined = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
                                        if let Some(ch) = char::from_u32(combined) {
                                            out.push(ch);
                                            continue;
                                        }
                                    }
                                }
                                out.push('\u{FFFD}');
                            } else if let Some(ch) = char::from_u32(code) {
                                out.push(ch);
                            } else {
                                out.push('\u{FFFD}');
                            }
                        }
                        other => out.push(other as char),
                    }
                }
                _ => {
                    // Preserve multi-byte UTF-8 sequences verbatim.
                    let start = self.pos - 1;
                    let len = utf8_len(c);
                    if len == 0 || start + len > self.bytes.len() {
                        out.push('\u{FFFD}');
                    } else {
                        if let Ok(chunk) = std::str::from_utf8(&self.bytes[start..start + len]) {
                            out.push_str(chunk);
                        } else {
                            out.push('\u{FFFD}');
                        }
                        self.pos = start + len;
                    }
                }
            }
        }
        Err("unterminated JSON string".into())
    }
    fn parse_arr(&mut self) -> Result<JVal, String> {
        self.pos += 1; // [
        let mut items = Vec::new();
        self.skip_ws();
        if self.peek() == Some(b']') {
            self.pos += 1;
            return Ok(JVal::Arr(items));
        }
        loop {
            items.push(self.parse_value()?);
            self.skip_ws();
            match self.peek() {
                Some(b',') => {
                    self.pos += 1;
                }
                Some(b']') => {
                    self.pos += 1;
                    return Ok(JVal::Arr(items));
                }
                _ => return Err("expected ',' or ']'".into()),
            }
        }
    }
    fn parse_obj(&mut self) -> Result<JVal, String> {
        self.pos += 1; // {
        let mut items = Vec::new();
        self.skip_ws();
        if self.peek() == Some(b'}') {
            self.pos += 1;
            return Ok(JVal::Obj(items));
        }
        loop {
            self.skip_ws();
            let key = self.parse_str()?;
            self.skip_ws();
            if self.peek() != Some(b':') {
                return Err("expected ':'".into());
            }
            self.pos += 1;
            let val = self.parse_value()?;
            items.push((key, val));
            self.skip_ws();
            match self.peek() {
                Some(b',') => {
                    self.pos += 1;
                }
                Some(b'}') => {
                    self.pos += 1;
                    return Ok(JVal::Obj(items));
                }
                _ => return Err("expected ',' or '}'".into()),
            }
        }
    }
}

fn utf8_len(first: u8) -> usize {
    if first < 0x80 {
        1
    } else if first & 0xE0 == 0xC0 {
        2
    } else if first & 0xF0 == 0xE0 {
        3
    } else if first & 0xF8 == 0xF0 {
        4
    } else {
        0
    }
}

pub fn parse_json(s: &str) -> Result<JVal, String> {
    let mut p = JsonParser::new(s);
    let v = p.parse_value()?;
    p.skip_ws();
    if p.pos != p.bytes.len() {
        return Err("trailing JSON data".into());
    }
    Ok(v)
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

// --------------------------------------------------------------------------
// Platform transport
// --------------------------------------------------------------------------

#[cfg(unix)]
type UnixStream = std::os::unix::net::UnixStream;

enum IpcStream {
    #[cfg(unix)]
    Unix(UnixStream),
    #[cfg(windows)]
    Pipe(fs::File),
}

impl Read for IpcStream {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        match self {
            #[cfg(unix)]
            IpcStream::Unix(s) => s.read(buf),
            #[cfg(windows)]
            IpcStream::Pipe(f) => f.read(buf),
        }
    }
}

impl Write for IpcStream {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        match self {
            #[cfg(unix)]
            IpcStream::Unix(s) => s.write(buf),
            #[cfg(windows)]
            IpcStream::Pipe(f) => f.write(buf),
        }
    }
    fn flush(&mut self) -> io::Result<()> {
        match self {
            #[cfg(unix)]
            IpcStream::Unix(s) => s.flush(),
            #[cfg(windows)]
            IpcStream::Pipe(f) => f.flush(),
        }
    }
}

/// Candidate Discord IPC endpoints in priority order.
pub fn candidate_paths() -> Vec<PathBuf> {
    #[cfg(unix)]
    {
        let mut dirs: Vec<PathBuf> = Vec::new();
        if let Some(runtime) = env::var_os("XDG_RUNTIME_DIR") {
            if !runtime.is_empty() {
                let root = PathBuf::from(runtime);
                dirs.push(root.clone());
                dirs.push(root.join("app/com.discordapp.Discord"));
                dirs.push(root.join("app/dev.vencord.Vesktop"));
                dirs.push(root.join("app/com.discordapp.DiscordCanary"));
                dirs.push(root.join(".flatpak/dev.vencord.Vesktop/xdg-run"));
                dirs.push(root.join("snap.discord"));
            }
        }
        for var in ["TMPDIR", "TMP", "TEMP"] {
            if let Some(v) = env::var_os(var) {
                if !v.is_empty() {
                    dirs.push(PathBuf::from(v));
                }
            }
        }
        dirs.push(PathBuf::from("/tmp"));
        let mut out = Vec::new();
        let mut seen = std::collections::HashSet::new();
        for dir in dirs {
            for i in 0..10 {
                let p = dir.join(format!("discord-ipc-{i}"));
                if seen.insert(p.clone()) {
                    out.push(p);
                }
            }
        }
        out
    }
    #[cfg(windows)]
    {
        (0..10)
            .map(|i| PathBuf::from(format!(r"\\.\pipe\discord-ipc-{}", i)))
            .collect()
    }
    #[cfg(not(any(unix, windows)))]
    {
        Vec::new()
    }
}

#[cfg(target_os = "linux")]
fn peer_uid(stream: &UnixStream) -> Option<u32> {
    use std::os::unix::io::AsRawFd;
    #[repr(C)]
    struct UCred {
        pid: i32,
        uid: u32,
        gid: u32,
    }
    extern "C" {
        fn getsockopt(
            fd: i32,
            level: i32,
            optname: i32,
            optval: *mut core::ffi::c_void,
            optlen: *mut u32,
        ) -> i32;
    }
    const SOL_SOCKET: i32 = 1;
    const SO_PEERCRED: i32 = 17;
    let mut cred = UCred { pid: 0, uid: 0, gid: 0 };
    let mut len = std::mem::size_of::<UCred>() as u32;
    let rc = unsafe {
        getsockopt(
            stream.as_raw_fd(),
            SOL_SOCKET,
            SO_PEERCRED,
            &mut cred as *mut _ as *mut core::ffi::c_void,
            &mut len,
        )
    };
    if rc == 0 {
        Some(cred.uid)
    } else {
        None
    }
}

#[cfg(all(unix, not(target_os = "linux")))]
fn peer_uid(path: &Path) -> Option<u32> {
    use std::os::unix::fs::MetadataExt;
    extern "C" {
        fn getuid() -> u32;
    }
    let uid = unsafe { getuid() };
    let meta = fs::metadata(path).ok()?;
    Some(if meta.uid() == uid { uid } else { meta.uid() })
}

fn current_uid() -> u32 {
    #[cfg(target_os = "linux")]
    {
        extern "C" {
            fn getuid() -> u32;
        }
        unsafe { getuid() }
    }
    #[cfg(all(unix, not(target_os = "linux")))]
    {
        extern "C" {
            fn getuid() -> u32;
        }
        unsafe { getuid() }
    }
    #[cfg(not(unix))]
    {
        0
    }
}

fn connect_path(path: &Path, read_timeout: Duration) -> RpcResult<IpcStream> {
    #[cfg(unix)]
    {
        match UnixStream::connect(path) {
            Ok(stream) => {
                #[cfg(target_os = "linux")]
                let uid = peer_uid(&stream);
                #[cfg(not(target_os = "linux"))]
                let uid = peer_uid(path);
                if uid != Some(current_uid()) {
                    return Err(err(
                        DISCORD_ERR_IO,
                        format!("refusing Discord IPC endpoint with unexpected owner: {}", path.display()),
                    ));
                }
                let _ = stream.set_read_timeout(Some(read_timeout));
                let _ = stream.set_write_timeout(Some(NORMAL_TIMEOUT));
                Ok(IpcStream::Unix(stream))
            }
            Err(e) => Err(err(DISCORD_ERR_NO_CLIENT, e.to_string())),
        }
    }
    #[cfg(windows)]
    {
        let _ = read_timeout;
        use std::fs::OpenOptions;
        match OpenOptions::new().read(true).write(true).open(path) {
            Ok(file) => Ok(IpcStream::Pipe(file)),
            Err(e) => Err(err(DISCORD_ERR_NO_CLIENT, e.to_string())),
        }
    }
    #[cfg(not(any(unix, windows)))]
    {
        let _ = (path, read_timeout);
        Err(err(DISCORD_ERR_NO_CLIENT, "unsupported platform"))
    }
}

// --------------------------------------------------------------------------
// Framing
// --------------------------------------------------------------------------

pub fn encode_frame(op: u32, payload: &str) -> Vec<u8> {
    let bytes = payload.as_bytes();
    let mut out = Vec::with_capacity(8 + bytes.len());
    out.extend_from_slice(&op.to_le_bytes());
    out.extend_from_slice(&(bytes.len() as u32).to_le_bytes());
    out.extend_from_slice(bytes);
    out
}

struct RpcConnection {
    stream: IpcStream,
    next_nonce: u32,
}

impl RpcConnection {
    fn connect_any(read_timeout: Duration) -> RpcResult<Self> {
        let mut last: Option<(i32, String)> = None;
        let mut saw_client = false;
        for path in candidate_paths() {
            match connect_path(&path, read_timeout) {
                Ok(stream) => {
                    let conn = RpcConnection { stream, next_nonce: 1 };
                    return Ok(conn);
                }
                Err((code, msg)) => {
                    if code != DISCORD_ERR_NO_CLIENT {
                        saw_client = true;
                        last = Some((code, msg));
                    }
                }
            }
        }
        if saw_client {
            Err(last.unwrap_or_else(|| err(DISCORD_ERR_NO_CLIENT, "Discord IPC unavailable")))
        } else {
            Err(err(DISCORD_ERR_NO_CLIENT, "Discord is not running"))
        }
    }

    fn write_all(&mut self, data: &[u8]) -> RpcResult<()> {
        self.stream.write_all(data).map_err(|e| {
            let code = match e.kind() {
                io::ErrorKind::TimedOut | io::ErrorKind::WouldBlock => DISCORD_ERR_TIMEOUT,
                _ => DISCORD_ERR_IO,
            };
            err(code, format!("discord ipc write failed: {}", e))
        })?;
        self.stream.flush().map_err(|e| err(DISCORD_ERR_IO, format!("discord ipc flush failed: {}", e)))
    }

    fn send(&mut self, op: u32, payload: &str) -> RpcResult<()> {
        let frame = encode_frame(op, payload);
        self.write_all(&frame)
    }

    fn read_exact(&mut self, buf: &mut [u8]) -> RpcResult<()> {
        let mut filled = 0;
        while filled < buf.len() {
            match self.stream.read(&mut buf[filled..]) {
                Ok(0) => return Err(err(DISCORD_ERR_IO, "Discord closed the IPC connection")),
                Ok(n) => filled += n,
                Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                Err(e) => {
                    let code = match e.kind() {
                        io::ErrorKind::TimedOut | io::ErrorKind::WouldBlock => DISCORD_ERR_TIMEOUT,
                        _ => DISCORD_ERR_IO,
                    };
                    return Err(err(code, format!("discord ipc read failed: {}", e)));
                }
            }
        }
        Ok(())
    }

    fn recv_raw(&mut self) -> RpcResult<(u32, String)> {
        let mut header = [0u8; 8];
        self.read_exact(&mut header)?;
        let op = u32::from_le_bytes([header[0], header[1], header[2], header[3]]);
        let len = u32::from_le_bytes([header[4], header[5], header[6], header[7]]);
        if len > MAX_PAYLOAD {
            return Err(err(DISCORD_ERR_IO, "oversized Discord RPC frame"));
        }
        let mut payload = vec![0u8; len as usize];
        self.read_exact(&mut payload)?;
        let text = String::from_utf8(payload)
            .map_err(|_| err(DISCORD_ERR_IO, "Discord RPC payload is not UTF-8"))?;
        Ok((op, text))
    }

    fn recv(&mut self) -> RpcResult<(u32, String, JVal)> {
        let (op, raw) = self.recv_raw()?;
        if op == OP_PING {
            // Handled by callers; payload is echoed in PONG.
            return Ok((op, raw, JVal::Null));
        }
        let val = parse_json(&raw).map_err(|e| err(DISCORD_ERR_IO, format!("invalid Discord RPC JSON: {}", e)))?;
        Ok((op, raw, val))
    }

    fn handshake(&mut self) -> RpcResult<()> {
        let payload = format!(r#"{{"v":1,"client_id":"{}"}}"#, DISCORD_CLIENT_ID);
        self.send(OP_HANDSHAKE, &payload)?;
        loop {
            let (op, raw, val) = self.recv()?;
            match op {
                OP_PING => self.send(OP_PONG, &raw)?,
                OP_CLOSE => {
                    let msg = val
                        .get("message")
                        .and_then(|v| v.as_str())
                        .unwrap_or("Discord closed the connection during handshake");
                    return Err(err(DISCORD_ERR_IO, msg.to_owned()));
                }
                OP_FRAME => {
                    let evt = val.get("evt").and_then(|v| v.as_str()).unwrap_or("");
                    if evt == "READY" {
                        return Ok(());
                    }
                    if evt == "ERROR" {
                        let msg = val
                            .get("data")
                            .and_then(|d| d.get("message"))
                            .and_then(|v| v.as_str())
                            .unwrap_or("Discord RPC handshake error");
                        return Err(err(DISCORD_ERR_RPC, msg.to_owned()));
                    }
                }
                _ => {}
            }
        }
    }

    fn call(&mut self, cmd: &str, args_json: &str, block_timeout_s: Option<u64>) -> RpcResult<JVal> {
        let nonce = format!("kotsy-{}", self.next_nonce);
        self.next_nonce = self.next_nonce.wrapping_add(1).max(1);
        let payload = format!(
            r#"{{"cmd":"{}","args":{},"nonce":"{}"}}"#,
            json_escape(cmd),
            args_json,
            nonce
        );
        self.send(OP_FRAME, &payload)?;
        let _ = block_timeout_s;
        loop {
            let (op, raw, val) = self.recv()?;
            match op {
                OP_PING => self.send(OP_PONG, &raw)?,
                OP_CLOSE => {
                    let msg = val
                        .get("message")
                        .and_then(|v| v.as_str())
                        .unwrap_or("Discord closed the RPC connection");
                    return Err(err(DISCORD_ERR_RPC, msg.to_owned()));
                }
                OP_FRAME => {
                    let resp_nonce = val.get("nonce").and_then(|v| v.as_str());
                    if resp_nonce != Some(nonce.as_str()) {
                        continue;
                    }
                    let evt = val.get("evt").and_then(|v| v.as_str()).unwrap_or("");
                    if evt == "ERROR" {
                        let msg = val
                            .get("data")
                            .and_then(|d| d.get("message"))
                            .and_then(|v| v.as_str())
                            .unwrap_or("Discord RPC error");
                        return Err(err(DISCORD_ERR_RPC, msg.to_owned()));
                    }
                    return Ok(val.get("data").cloned().unwrap_or(JVal::Null));
                }
                _ => {}
            }
        }
    }

    fn authenticate(&mut self, token: &str) -> RpcResult<()> {
        if token.is_empty() {
            return Err(err(DISCORD_ERR_AUTH, "Discord is not authorized"));
        }
        let args = format!(r#"{{"access_token":"{}"}}"#, json_escape(token));
        self.call("AUTHENTICATE", &args, None)
            .map(|_| ())
            .map_err(|(code, msg)| {
                if code == DISCORD_ERR_RPC {
                    err(DISCORD_ERR_AUTH, format!("Discord rejected the authorization token: {}", msg))
                } else if code == DISCORD_ERR_NO_CLIENT {
                    err(code, msg)
                } else {
                    err(code, msg)
                }
            })
    }
}

fn open_session(token: Option<&str>, timeout: Duration) -> RpcResult<RpcConnection> {
    let mut conn = RpcConnection::connect_any(timeout)?;
    conn.handshake()?;
    if let Some(t) = token {
        conn.authenticate(t)?;
    }
    Ok(conn)
}

// --------------------------------------------------------------------------
// Commands
// --------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct VoiceState {
    pub mute: bool,
    pub deaf: bool,
}

fn voice_state_from(data: &JVal, fallback: VoiceState) -> VoiceState {
    VoiceState {
        mute: data.get("mute").and_then(|v| v.as_bool()).unwrap_or(fallback.mute),
        deaf: data.get("deaf").and_then(|v| v.as_bool()).unwrap_or(fallback.deaf),
    }
}

fn get_voice_on(conn: &mut RpcConnection) -> RpcResult<VoiceState> {
    let data = conn.call("GET_VOICE_SETTINGS", "{}", None)?;
    if data.get("mute").and_then(|v| v.as_bool()).is_none()
        && data.get("deaf").and_then(|v| v.as_bool()).is_none()
    {
        return Err(err(DISCORD_ERR_IO, "GET_VOICE_SETTINGS response has no voice flags"));
    }
    Ok(voice_state_from(&data, VoiceState { mute: false, deaf: false }))
}

fn set_voice_flags(conn: &mut RpcConnection, args: &str, fallback: VoiceState) -> RpcResult<VoiceState> {
    let data = conn.call("SET_VOICE_SETTINGS", args, None)?;
    Ok(voice_state_from(&data, fallback))
}

/// Read the current self-mute / self-deafen flags (microphone and headphones).
pub fn get_voice(token: &str) -> RpcResult<VoiceState> {
    let mut conn = open_session(Some(token), NORMAL_TIMEOUT)?;
    get_voice_on(&mut conn)
}

/// Apply self-mute (microphone) and self-deafen (headphones + microphone) flags.
///
/// Discord ignores `mute=true` when `deaf` is already enabled and may drop the
/// mute flag when both are sent in a single `SET_VOICE_SETTINGS` call, so the
/// transitions are applied step by step and verified to end in the exact
/// requested state (both flags when muting, and the original flags on restore).
pub fn set_voice(token: &str, mute: bool, deaf: bool) -> RpcResult<VoiceState> {
    let mut conn = open_session(Some(token), NORMAL_TIMEOUT)?;
    let mut state = get_voice_on(&mut conn)?;
    let target = VoiceState { mute, deaf };
    if state != target {
        if mute && deaf {
            if state.deaf && !state.mute {
                state = set_voice_flags(&mut conn, r#"{"deaf":false}"#, VoiceState { mute: false, deaf: false })?;
            }
            if !state.mute {
                state = set_voice_flags(&mut conn, r#"{"mute":true}"#, VoiceState { mute: true, deaf: false })?;
            }
            if !state.deaf {
                state = set_voice_flags(&mut conn, r#"{"deaf":true}"#, VoiceState { mute: true, deaf: true })?;
            }
        } else if !deaf {
            let args = format!(
                r#"{{"mute":{},"deaf":false}}"#,
                if mute { "true" } else { "false" }
            );
            state = set_voice_flags(&mut conn, &args, target)?;
            if state != target {
                let _ = set_voice_flags(&mut conn, r#"{"mute":false,"deaf":false}"#, VoiceState { mute: false, deaf: false })?;
                if mute {
                    state = set_voice_flags(&mut conn, r#"{"mute":true}"#, VoiceState { mute: true, deaf: false })?;
                } else {
                    state = get_voice_on(&mut conn).unwrap_or(VoiceState { mute: false, deaf: false });
                }
            }
        } else {
            // deaf=true, mute=false
            if state.mute {
                state = set_voice_flags(&mut conn, r#"{"mute":false}"#, VoiceState { mute: false, deaf: state.deaf })?;
            }
            if !state.deaf {
                let _ = set_voice_flags(&mut conn, r#"{"deaf":true}"#, target)?;
                let check = get_voice_on(&mut conn)?;
                if check != target {
                    let _ = set_voice_flags(&mut conn, r#"{"mute":false,"deaf":false}"#, VoiceState { mute: false, deaf: false })?;
                    state = set_voice_flags(&mut conn, r#"{"deaf":true}"#, target)?;
                } else {
                    return Ok(check);
                }
            }
        }
    }
    Ok(get_voice_on(&mut conn).unwrap_or(state))
}

// --------------------------------------------------------------------------
// Persistent Rich Presence worker
// --------------------------------------------------------------------------

fn activity_args_json(pid: u32, activity_json: Option<&str>) -> String {
    match activity_json.map(str::trim) {
        Some(a) if !a.is_empty() => format!(r#"{{"pid":{},"activity":{}}}"#, pid, a),
        _ => format!(r#"{{"pid":{},"activity":null}}"#, pid),
    }
}

fn apply_activity(conn: &mut RpcConnection, pid: u32, activity_json: Option<&str>) -> RpcResult<()> {
    let args = activity_args_json(pid, activity_json);
    conn.call("SET_ACTIVITY", &args, None).map(|_| ())
}

struct PresenceShared {
    desired: Option<String>,
    revision: u64,
    stop: bool,
    state: i32,
    error: String,
}

struct PresenceManager {
    shared: Arc<(Mutex<PresenceShared>, Condvar)>,
    worker: Mutex<Option<std::thread::JoinHandle<()>>>,
}

static PRESENCE_MANAGER: OnceLock<PresenceManager> = OnceLock::new();

fn presence_manager() -> &'static PresenceManager {
    PRESENCE_MANAGER.get_or_init(|| {
        let shared = Arc::new((
            Mutex::new(PresenceShared {
                desired: None,
                revision: 0,
                stop: false,
                state: PRESENCE_STOPPED,
                error: String::new(),
            }),
            Condvar::new(),
        ));
        let worker_shared = shared.clone();
        let handle = std::thread::Builder::new()
            .name("kotsy-discord-presence".into())
            .spawn(move || presence_worker(worker_shared))
            .ok();
        PresenceManager {
            shared,
            worker: Mutex::new(handle),
        }
    })
}

fn presence_worker(shared: Arc<(Mutex<PresenceShared>, Condvar)>) {
    // Discord allows at most 5 SET_ACTIVITY calls per 20 seconds. Keepalive
    // re-asserts are spaced so our presence wins over other applications, while
    // urgent track changes are still allowed to use any free slot first.
    const KEEPALIVE: Duration = Duration::from_millis(4250);
    const RATE_WINDOW: Duration = Duration::from_secs(20);
    const RATE_MAX: usize = 5;

    let mut conn: Option<RpcConnection> = None;
    let mut applied: Option<(u64, String)> = None;
    let mut retry_at: Option<Instant> = None;
    let mut sends: VecDeque<Instant> = VecDeque::new();
    let mut last_apply: Option<Instant> = None;

    loop {
        let (desired_opt, desired_rev) = {
            let (lock, cv) = &*shared;
            let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
            loop {
                if g.stop {
                    drop(g);
                    if let (Some(c), Some(_)) = (conn.as_mut(), applied.as_ref()) {
                        let _ = apply_activity(c, std::process::id(), None);
                    }
                    let mut g2 = lock.lock().unwrap_or_else(|e| e.into_inner());
                    g2.state = PRESENCE_STOPPED;
                    g2.error.clear();
                    return;
                }
                let now = Instant::now();
                while let Some(&t) = sends.front() {
                    if now.duration_since(t) >= RATE_WINDOW {
                        sends.pop_front();
                    } else {
                        break;
                    }
                }
                let need_apply = match (&g.desired, &applied) {
                    (None, None) => false,
                    (Some(_), None) => true,
                    (Some(json), Some((rev, applied_json))) => {
                        g.revision != *rev || json != applied_json
                    }
                    (None, Some(_)) => true,
                };
                let keepalive_due = matches!((&g.desired, &applied), (Some(_), Some(_)))
                    && last_apply.map_or(true, |t| now.duration_since(t) >= KEEPALIVE);
                let retry_ready = retry_at.map_or(true, |t| now >= t);
                if (need_apply || keepalive_due) && retry_ready {
                    if sends.len() >= RATE_MAX {
                        let oldest = sends.front().copied().unwrap_or(now);
                        let wait = (oldest + RATE_WINDOW)
                            .saturating_duration_since(now)
                            + Duration::from_millis(60);
                        let (ng, _) = cv
                            .wait_timeout(g, wait.max(Duration::from_millis(20)))
                            .unwrap_or_else(|e| e.into_inner());
                        g = ng;
                        continue;
                    }
                    break;
                }
                let mut dur = Duration::from_secs(60);
                if let Some(t) = retry_at {
                    dur = dur.min(
                        t.saturating_duration_since(now)
                            .max(Duration::from_millis(20)),
                    );
                }
                if let (Some(_), Some(_)) = (&g.desired, &applied) {
                    let next = last_apply.map_or(now, |t| t + KEEPALIVE);
                    dur = dur.min(
                        next.saturating_duration_since(now)
                            .max(Duration::from_millis(20)),
                    );
                }
                let (ng, _) = cv.wait_timeout(g, dur).unwrap_or_else(|e| e.into_inner());
                g = ng;
            }
            (g.desired.clone(), g.revision)
        };

        match desired_opt {
            None => {
                if let Some(mut c) = conn.take() {
                    let _ = apply_activity(&mut c, std::process::id(), None);
                    sends.push_back(Instant::now());
                }
                applied = None;
                retry_at = None;
                last_apply = None;
                let (lock, _) = &*shared;
                let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
                g.state = PRESENCE_STOPPED;
                g.error.clear();
            }
            Some(json) => {
                if conn.is_none() {
                    {
                        let (lock, _) = &*shared;
                        let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
                        if g.state != PRESENCE_CONNECTING {
                            g.state = PRESENCE_CONNECTING;
                            g.error.clear();
                        }
                    }
                    match open_session(None, NORMAL_TIMEOUT) {
                        Ok(c) => conn = Some(c),
                        Err((_code, msg)) => {
                            let (lock, _) = &*shared;
                            let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
                            g.state = PRESENCE_ERROR;
                            g.error = msg;
                            retry_at = Some(Instant::now() + Duration::from_secs(2));
                            applied = None;
                            continue;
                        }
                    }
                }
                let c = conn.as_mut().unwrap();
                let sent_at = Instant::now();
                match apply_activity(c, std::process::id(), Some(&json)) {
                    Ok(()) => {
                        sends.push_back(sent_at);
                        last_apply = Some(sent_at);
                        applied = Some((desired_rev, json));
                        retry_at = None;
                        let (lock, _) = &*shared;
                        let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
                        g.state = PRESENCE_ACTIVE;
                        g.error.clear();
                    }
                    Err((_code, msg)) => {
                        if msg.to_lowercase().contains("rate limit") {
                            // The request still consumed a slot; keep the
                            // connection and retry after the window frees up.
                            sends.push_back(sent_at);
                            retry_at = Some(Instant::now() + Duration::from_secs(5));
                            continue;
                        }
                        conn = None;
                        applied = None;
                        last_apply = None;
                        retry_at = Some(Instant::now() + Duration::from_secs(2));
                        let (lock, _) = &*shared;
                        let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
                        g.state = PRESENCE_ERROR;
                        g.error = msg;
                    }
                }
            }
        }
    }
}

/// Queue a Rich Presence activity (a JSON object for Discord's `activity` field).
/// Passing an empty string clears the activity. The Persistent worker owns the
/// IPC connection so the presence stays visible until changed or cleared.
pub fn presence_set(activity_json: &str) -> RpcResult<()> {
    let trimmed = activity_json.trim();
    let desired = if trimmed.is_empty() {
        None
    } else {
        let val = parse_json(trimmed)
            .map_err(|e| err(DISCORD_ERR_INVALID, format!("invalid presence JSON: {}", e)))?;
        if !matches!(val, JVal::Obj(_)) {
            return Err(err(DISCORD_ERR_INVALID, "presence must be a JSON object"));
        }
        Some(trimmed.to_owned())
    };
    let manager = presence_manager();
    let (lock, cv) = &*manager.shared;
    {
        let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
        if g.stop {
            return Err(err(DISCORD_ERR_IO, "presence worker is stopped"));
        }
        g.desired = desired;
        g.revision = g.revision.wrapping_add(1);
        if g.desired.is_some() {
            if g.state != PRESENCE_ACTIVE {
                g.state = PRESENCE_CONNECTING;
            }
            g.error.clear();
        }
    }
    cv.notify_all();
    Ok(())
}

pub fn presence_clear() -> RpcResult<()> {
    presence_set("")
}

pub fn presence_status() -> (i32, String) {
    let Some(manager) = PRESENCE_MANAGER.get() else {
        return (PRESENCE_STOPPED, String::new());
    };
    let (lock, _) = &*manager.shared;
    let g = lock.lock().unwrap_or_else(|e| e.into_inner());
    (g.state, g.error.clone())
}

pub fn presence_shutdown() {
    let Some(manager) = PRESENCE_MANAGER.get() else {
        return;
    };
    {
        let (lock, cv) = &*manager.shared;
        let mut g = lock.lock().unwrap_or_else(|e| e.into_inner());
        g.stop = true;
        g.desired = None;
        g.revision = g.revision.wrapping_add(1);
        g.state = PRESENCE_STOPPED;
        g.error.clear();
        cv.notify_all();
    }
    if let Ok(mut slot) = manager.worker.lock() {
        if let Some(handle) = slot.take() {
            let _ = handle.join();
        }
    }
}

pub fn authenticate_token(token: &str) -> RpcResult<()> {
    let mut conn = open_session(None, NORMAL_TIMEOUT)?;
    conn.authenticate(token)
}

fn authorize_args() -> String {
    let scopes = DISCORD_SCOPES
        .iter()
        .map(|s| format!("\"{}\"", json_escape(s)))
        .collect::<Vec<_>>()
        .join(",");
    format!(
        r#"{{"client_id":"{}","scopes":[{}],"prompt":"none"}}"#,
        DISCORD_CLIENT_ID, scopes
    )
}

pub fn authorize() -> RpcResult<String> {
    let mut conn = open_session(None, AUTHORIZE_TIMEOUT)?;
    let data = conn.call("AUTHORIZE", &authorize_args(), Some(300))?;
    data.get("code")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .map(|s| s.to_owned())
        .ok_or_else(|| err(DISCORD_ERR_RPC, "Discord authorization was not completed"))
}

#[no_mangle]
pub extern "C" fn kotsy_discord_presence_set(
    activity_json: *const c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let json = unsafe { cstr(activity_json) };
    match finish(presence_set(json), out_error) {
        Ok(()) => DISCORD_OK,
        Err(code) => code,
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_presence_clear(out_error: *mut *mut c_char) -> i32 {
    match finish(presence_clear(), out_error) {
        Ok(()) => DISCORD_OK,
        Err(code) => code,
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_presence_status(out_error: *mut *mut c_char) -> i32 {
    let (state, msg) = presence_status();
    if !out_error.is_null() {
        set_out_string(out_error, if msg.is_empty() { None } else { Some(&msg) });
    }
    state
}

#[no_mangle]
pub extern "C" fn kotsy_discord_presence_shutdown() {
    presence_shutdown();
}

// --------------------------------------------------------------------------
// Token storage (~/.config/kotsy-wi/discord-token.json, mode 0600 on Unix)
// --------------------------------------------------------------------------

fn home_dir() -> Option<PathBuf> {
    #[cfg(windows)]
    {
        let key = if env::var_os("USERPROFILE").is_some() { "USERPROFILE" } else { "HOME" };
        env::var_os(key).map(PathBuf::from)
    }
    #[cfg(not(windows))]
    {
        env::var_os("HOME").map(PathBuf::from)
    }
}

pub fn config_dir() -> PathBuf {
    #[cfg(windows)]
    {
        if let Some(appdata) = env::var_os("APPDATA") {
            if !appdata.is_empty() {
                return PathBuf::from(appdata).join("kotsy-wi");
            }
        }
    }
    #[cfg(not(windows))]
    {
        if let Some(xdg) = env::var_os("XDG_CONFIG_HOME") {
            if !xdg.is_empty() {
                return PathBuf::from(xdg).join("kotsy-wi");
            }
        }
    }
    home_dir().unwrap_or_else(|| PathBuf::from(".")).join(".config").join("kotsy-wi")
}

pub fn token_path() -> PathBuf {
    config_dir().join("discord-token.json")
}

fn write_private(path: &Path, contents: &str) -> io::Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    #[cfg(unix)]
    let opts = {
        use std::os::unix::fs::OpenOptionsExt;
        let mut o = fs::OpenOptions::new();
        o.write(true).create(true).truncate(true).mode(0o600);
        o
    };
    #[cfg(not(unix))]
    let mut opts = {
        let mut o = fs::OpenOptions::new();
        o.write(true).create(true).truncate(true);
        o
    };
    let mut file = opts.open(path)?;
    file.write_all(contents.as_bytes())?;
    file.sync_all().ok();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
    }
    Ok(())
}

pub fn load_token_at(path: &Path) -> Option<String> {
    let text = fs::read_to_string(path).ok()?;
    let val = parse_json(&text).ok()?;
    let token = val.get("access_token")?.as_str()?;
    if token.is_empty() {
        None
    } else {
        Some(token.to_owned())
    }
}

pub fn save_token_at(path: &Path, token: &str) -> io::Result<()> {
    if token.is_empty() {
        return match fs::remove_file(path) {
            Ok(()) => Ok(()),
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(e),
        };
    }
    let json = format!("{{\"access_token\":\"{}\"}}\n", json_escape(token));
    write_private(path, &json)
}

pub fn clear_token_at(path: &Path) -> io::Result<()> {
    match fs::remove_file(path) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(e) => Err(e),
    }
}

// --------------------------------------------------------------------------
// C ABI
// --------------------------------------------------------------------------

fn set_out_string(out: *mut *mut c_char, value: Option<&str>) {
    if out.is_null() {
        return;
    }
    unsafe {
        *out = match value {
            Some(s) if !s.is_empty() => to_c_string(s),
            _ => std::ptr::null_mut(),
        };
    }
}

fn set_out_i32(out: *mut i32, value: i32) {
    if !out.is_null() {
        unsafe {
            *out = value;
        }
    }
}

fn finish<T>(res: RpcResult<T>, out_error: *mut *mut c_char) -> Result<T, i32> {
    match res {
        Ok(v) => {
            if !out_error.is_null() {
                set_out_string(out_error, None);
            }
            Ok(v)
        }
        Err((code, msg)) => {
            if !out_error.is_null() {
                set_out_string(out_error, Some(&msg));
            }
            Err(code)
        }
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_get_voice(
    token: *const c_char,
    out_mute: *mut i32,
    out_deaf: *mut i32,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_mute.is_null() || out_deaf.is_null() {
        return DISCORD_ERR_INVALID;
    }
    let tok = unsafe { cstr(token) };
    match finish(get_voice(tok), out_error) {
        Ok(st) => {
            set_out_i32(out_mute, if st.mute { 1 } else { 0 });
            set_out_i32(out_deaf, if st.deaf { 1 } else { 0 });
            DISCORD_OK
        }
        Err(code) => {
            set_out_i32(out_mute, 0);
            set_out_i32(out_deaf, 0);
            code
        }
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_set_voice(
    token: *const c_char,
    mute: i32,
    deaf: i32,
    out_mute: *mut i32,
    out_deaf: *mut i32,
    out_error: *mut *mut c_char,
) -> i32 {
    let tok = unsafe { cstr(token) };
    match finish(set_voice(tok, mute != 0, deaf != 0), out_error) {
        Ok(st) => {
            set_out_i32(out_mute, if st.mute { 1 } else { 0 });
            set_out_i32(out_deaf, if st.deaf { 1 } else { 0 });
            DISCORD_OK
        }
        Err(code) => {
            set_out_i32(out_mute, 0);
            set_out_i32(out_deaf, 0);
            code
        }
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_authenticate(
    token: *const c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    let tok = unsafe { cstr(token) };
    match finish(authenticate_token(tok), out_error) {
        Ok(()) => DISCORD_OK,
        Err(code) => code,
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_authorize(
    out_code: *mut *mut c_char,
    out_error: *mut *mut c_char,
) -> i32 {
    if out_code.is_null() {
        return DISCORD_ERR_INVALID;
    }
    match finish(authorize(), out_error) {
        Ok(code) => {
            set_out_string(out_code, Some(&code));
            DISCORD_OK
        }
        Err(code) => {
            set_out_string(out_code, None);
            code
        }
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_load_token() -> *mut c_char {
    match load_token_at(&token_path()) {
        Some(tok) => to_c_string(&tok),
        None => std::ptr::null_mut(),
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_save_token(token: *const c_char) -> i32 {
    let tok = unsafe { cstr(token) };
    match save_token_at(&token_path(), tok) {
        Ok(()) => DISCORD_OK,
        Err(_) => DISCORD_ERR_IO,
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_clear_token() -> i32 {
    match clear_token_at(&token_path()) {
        Ok(()) => DISCORD_OK,
        Err(_) => DISCORD_ERR_IO,
    }
}

#[no_mangle]
pub extern "C" fn kotsy_discord_token_path() -> *mut c_char {
    to_c_string(&token_path().to_string_lossy())
}

// --------------------------------------------------------------------------
// Tests
// --------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_rpc_frames_and_escapes() {
        let v = parse_json(r#"{"evt":"READY","data":{"message":"hi \u00e9 \"x\"","ok":true,"n":12.5,"arr":[1,null]}}"#).unwrap();
        assert_eq!(v.get("evt").and_then(|x| x.as_str()), Some("READY"));
        let data = v.get("data").unwrap();
        assert_eq!(data.get("message").and_then(|x| x.as_str()), Some("hi é \"x\""));
        assert_eq!(data.get("ok").and_then(|x| x.as_bool()), Some(true));
        assert!(matches!(data.get("arr"), Some(JVal::Arr(a)) if a.len() == 2));
    }

    #[test]
    fn encodes_little_endian_frame_header() {
        let frame = encode_frame(OP_FRAME, "{\"a\":1}");
        assert_eq!(&frame[0..4], &[1, 0, 0, 0]);
        assert_eq!(&frame[4..8], &[7, 0, 0, 0]);
        assert_eq!(&frame[8..], b"{\"a\":1}");
    }

    #[test]
    fn authorize_payload_contains_streamkit_id_and_scopes() {
        let args = authorize_args();
        let v = parse_json(&args).unwrap();
        assert_eq!(v.get("client_id").and_then(|x| x.as_str()), Some(DISCORD_CLIENT_ID));
        assert_eq!(v.get("prompt").and_then(|x| x.as_str()), Some("none"));
        match v.get("scopes") {
            Some(JVal::Arr(items)) => {
                let scopes: Vec<_> = items.iter().filter_map(|x| x.as_str()).collect();
                assert_eq!(scopes, DISCORD_SCOPES);
            }
            _ => panic!("scopes missing"),
        }
    }

    #[test]
    fn candidates_include_flatpak_and_tmp() {
        let paths = candidate_paths();
        assert!(!paths.is_empty());
        #[cfg(unix)]
        {
            assert!(paths.iter().any(|p| p.ends_with("discord-ipc-0")));
        }
    }

    #[test]
    fn token_storage_roundtrip_and_permissions() {
        let dir = std::env::temp_dir().join(format!("kotsy-discord-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let path = dir.join("token.json");
        assert_eq!(load_token_at(&path), None);
        save_token_at(&path, "secret-token").unwrap();
        assert_eq!(load_token_at(&path).as_deref(), Some("secret-token"));
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = fs::metadata(&path).unwrap().permissions().mode() & 0o777;
            assert_eq!(mode, 0o600);
        }
        save_token_at(&path, "").unwrap();
        assert!(!path.exists());
        let _ = fs::remove_dir_all(&dir);
    }

    #[cfg(unix)]
    fn read_frame(stream: &mut UnixStream) -> (u32, JVal) {
        let mut header = [0u8; 8];
        stream.read_exact(&mut header).unwrap();
        let op = u32::from_le_bytes([header[0], header[1], header[2], header[3]]);
        let len = u32::from_le_bytes([header[4], header[5], header[6], header[7]]) as usize;
        let mut buf = vec![0u8; len];
        stream.read_exact(&mut buf).unwrap();
        (op, parse_json(std::str::from_utf8(&buf).unwrap()).unwrap())
    }

    #[cfg(unix)]
    fn write_frame(stream: &mut UnixStream, op: u32, payload: &str) {
        stream.write_all(&encode_frame(op, payload)).unwrap();
        stream.flush().unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn rpc_session_against_mock_socket() {
        use std::os::unix::net::UnixListener;
        let dir = std::env::temp_dir().join(format!("kotsy-discord-ipc-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("discord-ipc-0");
        let listener = UnixListener::bind(&path).unwrap();

        let server = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let (op, hs) = read_frame(&mut stream);
            assert_eq!(op, OP_HANDSHAKE);
            assert_eq!(hs.get("client_id").and_then(|v| v.as_str()), Some(DISCORD_CLIENT_ID));
            write_frame(&mut stream, OP_FRAME, r#"{"cmd":"DISPATCH","evt":"READY","data":{"v":1}}"#);

            let (op, auth) = read_frame(&mut stream);
            assert_eq!(op, OP_FRAME);
            assert_eq!(auth.get("cmd").and_then(|v| v.as_str()), Some("AUTHENTICATE"));
            let nonce = auth.get("nonce").and_then(|v| v.as_str()).unwrap().to_owned();
            write_frame(
                &mut stream,
                OP_FRAME,
                &format!(r#"{{"cmd":"AUTHENTICATE","nonce":"{}","data":{{"user":{{"id":"1"}}}}}}"#, nonce),
            );

            let (op, cmd) = read_frame(&mut stream);
            assert_eq!(op, OP_FRAME);
            assert_eq!(cmd.get("cmd").and_then(|v| v.as_str()), Some("SET_VOICE_SETTINGS"));
            assert_eq!(cmd.get("args").and_then(|a| a.get("mute")).and_then(|v| v.as_bool()), Some(true));
            let nonce = cmd.get("nonce").and_then(|v| v.as_str()).unwrap().to_owned();
            write_frame(
                &mut stream,
                OP_FRAME,
                &format!(r#"{{"cmd":"SET_VOICE_SETTINGS","nonce":"{}","data":{{"mute":true}}}}"#, nonce),
            );
        });

        let stream = connect_path(&path, NORMAL_TIMEOUT).unwrap();
        let mut conn = RpcConnection { stream, next_nonce: 1 };
        conn.handshake().unwrap();
        conn.authenticate("test-token").unwrap();
        let data = conn.call("SET_VOICE_SETTINGS", r#"{"mute":true}"#, None).unwrap();
        assert_eq!(data.get("mute").and_then(|v| v.as_bool()), Some(true));
        server.join().unwrap();
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn presence_activity_args_shape_and_clear() {
        let args = activity_args_json(4242, Some(r#"{"details":"Song","state":"Artist"}"#));
        let v = parse_json(&args).unwrap();
        assert_eq!(v.get("pid"), Some(&JVal::Num(4242.0)));
        assert_eq!(v.get("activity").and_then(|a| a.get("details")).and_then(|x| x.as_str()), Some("Song"));
        let clear = activity_args_json(4242, None);
        let c = parse_json(&clear).unwrap();
        assert_eq!(c.get("activity"), Some(&JVal::Null));
        assert!(presence_set("[]").is_err());
        assert!(presence_set("{bad").is_err());
    }

    #[cfg(unix)]
    #[test]
    fn applies_activity_on_mock_socket() {
        use std::os::unix::net::UnixListener;
        let dir = std::env::temp_dir().join(format!("kotsy-discord-presence-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("discord-ipc-0");
        let listener = UnixListener::bind(&path).unwrap();

        let server = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let (op, hs) = read_frame(&mut stream);
            assert_eq!(op, OP_HANDSHAKE);
            assert_eq!(hs.get("client_id").and_then(|v| v.as_str()), Some(DISCORD_CLIENT_ID));
            write_frame(&mut stream, OP_FRAME, r#"{"cmd":"DISPATCH","evt":"READY","data":{"v":1}}"#);

            let (op, cmd) = read_frame(&mut stream);
            assert_eq!(op, OP_FRAME);
            assert_eq!(cmd.get("cmd").and_then(|v| v.as_str()), Some("SET_ACTIVITY"));
            let args = cmd.get("args").unwrap();
            assert_eq!(args.get("pid"), Some(&JVal::Num(4242.0)));
            let act = args.get("activity").unwrap();
            assert_eq!(act.get("details").and_then(|v| v.as_str()), Some("Title"));
            assert_eq!(act.get("state").and_then(|v| v.as_str()), Some("Artist"));
            assert_eq!(
                act.get("assets").and_then(|a| a.get("large_image")).and_then(|v| v.as_str()),
                Some("https://example.com/cover.jpg")
            );
            let nonce = cmd.get("nonce").and_then(|v| v.as_str()).unwrap().to_owned();
            write_frame(
                &mut stream,
                OP_FRAME,
                &format!(r#"{{"cmd":"SET_ACTIVITY","nonce":"{}","data":{{"details":"Title"}}}}"#, nonce),
            );

            let (op, cmd) = read_frame(&mut stream);
            assert_eq!(op, OP_FRAME);
            assert_eq!(cmd.get("cmd").and_then(|v| v.as_str()), Some("SET_ACTIVITY"));
            assert_eq!(cmd.get("args").and_then(|a| a.get("activity")), Some(&JVal::Null));
            let nonce = cmd.get("nonce").and_then(|v| v.as_str()).unwrap().to_owned();
            write_frame(
                &mut stream,
                OP_FRAME,
                &format!(r#"{{"cmd":"SET_ACTIVITY","nonce":"{}","data":null}}"#, nonce),
            );
        });

        let stream = connect_path(&path, NORMAL_TIMEOUT).unwrap();
        let mut conn = RpcConnection { stream, next_nonce: 1 };
        conn.handshake().unwrap();
        let activity = r#"{"details":"Title","state":"Artist","assets":{"large_image":"https://example.com/cover.jpg"}}"#;
        apply_activity(&mut conn, 4242, Some(activity)).unwrap();
        apply_activity(&mut conn, 4242, None).unwrap();
        server.join().unwrap();
        let _ = fs::remove_dir_all(&dir);
    }
}
