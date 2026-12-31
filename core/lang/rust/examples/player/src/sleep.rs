//! Компактный savestate плеера для Pocket Sleep/Memories.
//! Содержит путь, позицию в тиках 44100 Гц и режим воспроизведения.

use alloc::string::String;

extern crate alloc;

const WORDS: usize = 128;
const MAGIC: u32 = 0x4D34_5653; // M4VS
const VERSION: u32 = 1;
const PATH_MAX: usize = 256;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct State {
    pub path: String,
    pub ticks: u32,
    pub mode: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BlobError {
    EmptyPath,
    PathTooLong,
    BadMagic,
    BadVersion,
    BadLength,
    BadChecksum,
    BadUtf8,
}

fn checksum(ticks: u32, mode: u32, path: &[u8]) -> u32 {
    let mut h = 0x811C_9DC5u32;
    let mut add = |b: u8| {
        h = (h ^ b as u32).wrapping_mul(0x0100_0193);
    };
    for b in ticks.to_le_bytes().into_iter()
        .chain(mode.to_le_bytes())
        .chain((path.len() as u32).to_le_bytes())
        .chain(path.iter().copied())
    {
        add(b);
    }
    h
}

pub fn encode(state: &State) -> Result<[u32; WORDS], BlobError> {
    let path = state.path.as_bytes();
    if path.is_empty() {
        return Err(BlobError::EmptyPath);
    }
    if path.len() > PATH_MAX {
        return Err(BlobError::PathTooLong);
    }
    let mut words = [0u32; WORDS];
    words[0] = MAGIC;
    words[1] = VERSION;
    words[2] = state.ticks;
    words[3] = state.mode;
    words[4] = path.len() as u32;
    words[5] = checksum(state.ticks, state.mode, path);
    for (i, &b) in path.iter().enumerate() {
        words[6 + i / 4] |= (b as u32) << ((i % 4) * 8);
    }
    Ok(words)
}

/// Один интервал ожидания во время reseek: (осталось пропустить, пауза в FIFO,
/// достигли цели на этом интервале).
pub fn resume_step(left: u32, ticks: u32) -> (u32, u32, bool) {
    if left == 0 {
        return (0, ticks, false);
    }
    if left > ticks {
        return (left - ticks, 0, false);
    }
    (0, ticks - left, true)
}

pub fn decode(words: &[u32; WORDS]) -> Result<State, BlobError> {
    if words[0] != MAGIC {
        return Err(BlobError::BadMagic);
    }
    if words[1] != VERSION {
        return Err(BlobError::BadVersion);
    }
    let len = words[4] as usize;
    if len == 0 || len > PATH_MAX {
        return Err(BlobError::BadLength);
    }
    let mut path = alloc::vec::Vec::with_capacity(len);
    for i in 0..len {
        path.push((words[6 + i / 4] >> ((i % 4) * 8)) as u8);
    }
    if checksum(words[2], words[3], &path) != words[5] {
        return Err(BlobError::BadChecksum);
    }
    let path = String::from_utf8(path).map_err(|_| BlobError::BadUtf8)?;
    Ok(State { path, ticks: words[2], mode: words[3] & 3 })
}

#[cfg(not(test))]
mod hardware {
    use super::*;
    use core::sync::atomic::{AtomicU32, AtomicU8, Ordering};

    static KIND: AtomicU8 = AtomicU8::new(0); // 0 = не reseek-формат, 1 = VGM, 2 = GYM
    static LAST_REQ: AtomicU32 = AtomicU32::new(0);
    static PENDING_TICKS: AtomicU32 = AtomicU32::new(0);
    static PENDING_MODE: AtomicU32 = AtomicU32::new(0);
    static PENDING_LEN: AtomicU32 = AtomicU32::new(0);
    static PENDING_VALID: AtomicU32 = AtomicU32::new(0);
    static mut PENDING_PATH: [u8; PATH_MAX] = [0; PATH_MAX];

    pub fn set_kind(kind: u8) {
        KIND.store(kind, Ordering::Relaxed);
    }

    fn complete(bit: u32) {
        // Каждый результат — toggle в своём бите, а не уровень, который
        // мог бы остаться от предыдущего Sleep.
        crate::chipbox_write(0x41, 1 << bit);
    }

    pub fn take_resume() -> Option<State> {
        if PENDING_VALID.swap(0, Ordering::Relaxed) == 0 {
            return None;
        }
        let len = PENDING_LEN.load(Ordering::Relaxed) as usize;
        let path = unsafe { core::slice::from_raw_parts(core::ptr::addr_of!(PENDING_PATH) as *const u8, len) };
        Some(State {
            path: String::from_utf8_lossy(path).into_owned(),
            ticks: PENDING_TICKS.load(Ordering::Relaxed),
            mode: PENDING_MODE.load(Ordering::Relaxed),
        })
    }

    fn take_request() -> u32 {
        let req = crate::chipbox_read(0x41) & 3;
        req ^ LAST_REQ.swap(req, Ordering::Relaxed)
    }

    fn load_state() -> bool {
        let mut words = [0u32; WORDS];
        for (i, word) in words.iter_mut().enumerate() {
            crate::chipbox_write(0x35, i as u32);
            let _ = crate::chipbox_read(0x40);
            *word = crate::chipbox_read(0x40);
        }
        match decode(&words) {
            Ok(state) => {
                let bytes = state.path.as_bytes();
                unsafe {
                    core::ptr::copy_nonoverlapping(
                        bytes.as_ptr(),
                        core::ptr::addr_of_mut!(PENDING_PATH) as *mut u8,
                        bytes.len(),
                    );
                }
                PENDING_TICKS.store(state.ticks, Ordering::Relaxed);
                PENDING_MODE.store(state.mode, Ordering::Relaxed);
                PENDING_LEN.store(bytes.len() as u32, Ordering::Relaxed);
                PENDING_VALID.store(1, Ordering::Relaxed);
                complete(2);
                true
            }
            Err(_) => {
                complete(3);
                false
            }
        }
    }

    pub fn resume_pending() -> bool {
        PENDING_VALID.load(Ordering::Relaxed) != 0
    }

    pub fn poll_boot() {
        let new = take_request();
        // Бит Save может остаться от уже завершённого запроса перед Sleep.
        // На холодном старте LAST_REQ равен нулю, поэтому этот старый бит
        // нельзя считать новым Save и отвечать на него save_err.
        if new & 2 != 0 {
            load_state();
        }
    }

    pub fn poll(pl: &crate::PlayCtx) -> Option<crate::Ctl> {
        let new = take_request();
        if new & 1 != 0 {
            if KIND.load(Ordering::Relaxed) == 0 {
                complete(1);
            } else {
                crate::ctrl_pause(true);
                let state = State {
                    path: pl.list[pl.idx].clone(),
                    ticks: crate::position_ticks(),
                    mode: crate::play_mode(),
                };
                let result = encode(&state);
                crate::ctrl_pause(false);
                match result {
                    Ok(words) => {
                        crate::chipbox_write(0x35, 0);
                        for word in words {
                            crate::chipbox_write(0x36, word);
                        }
                        complete(0);
                    }
                    Err(_) => complete(1),
                }
            }
        }
        if new & 2 != 0 {
            if KIND.load(Ordering::Relaxed) == 0 {
                complete(3);
            } else if load_state() {
                return Some(crate::Ctl::Resume);
            }
        }
        None
    }
}

#[cfg(not(test))]
pub use hardware::*;

#[cfg(test)]
mod tests {
    extern crate std;
    use super::*;

    fn state(path: &str) -> State {
        State { path: String::from(path), ticks: 0x1234_5678, mode: 3 }
    }

    #[test]
    fn roundtrip_preserves_path_position_and_mode() {
        let original = state("/Assets/pocketvgm/common/Contra/01 - Конami 🎵.vgz");
        let words = encode(&original).unwrap();
        assert_eq!(decode(&words), Ok(original));
    }

    #[test]
    fn maximum_and_oversized_paths_are_distinguished() {
        let original = state(&"a".repeat(PATH_MAX));
        assert_eq!(decode(&encode(&original).unwrap()), Ok(original));
        let too_long = state(&"a".repeat(PATH_MAX + 1));
        assert_eq!(encode(&too_long), Err(BlobError::PathTooLong));
    }

    #[test]
    fn reseek_skips_waits_and_splits_the_target_interval() {
        assert_eq!(resume_step(0, 735), (0, 735, false));
        assert_eq!(resume_step(1000, 735), (265, 0, false));
        assert_eq!(resume_step(265, 265), (0, 0, true));
        assert_eq!(resume_step(100, 735), (0, 635, true));
        assert_eq!(resume_step(0, 0), (0, 0, false));
    }

    #[test]
    fn invalid_blobs_are_rejected() {
        let original = state("a.vgz");
        let mut words = encode(&original).unwrap();
        words[0] = 0;
        assert_eq!(decode(&words), Err(BlobError::BadMagic));
        let mut words = encode(&original).unwrap();
        words[4] = 0;
        assert_eq!(decode(&words), Err(BlobError::BadLength));
        let mut words = encode(&original).unwrap();
        words[2] ^= 1;
        assert_eq!(decode(&words), Err(BlobError::BadChecksum));
        let mut words = encode(&original).unwrap();
        words[6] = 0xFF;
        assert_eq!(decode(&words), Err(BlobError::BadChecksum));
    }
}
