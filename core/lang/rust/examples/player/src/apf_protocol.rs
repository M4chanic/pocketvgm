pub const OPEN_SLOT: u32 = 3;
const OPEN_RETRY_TICKS: [u32; 3] = [2_205, 4_410, 8_820];

pub trait OpenBridge {
    fn begin_open(&mut self);
    fn bridge_reads(&mut self) -> u32;
    fn user_slot(&mut self) -> u32;
    fn set_slot(&mut self, slot: u32);
    fn update_count(&mut self) -> u32;
    fn open_as(&mut self, path: &str) -> bool;
    fn note_user_reads(&mut self, reads: u32);
    fn wait_slot_update(&mut self, previous: u32, slot: u32) -> bool;
    fn update_size(&mut self) -> u32;
    fn datatable_size(&mut self, slot: u32) -> u32;
    fn set_open_size(&mut self, size: u32);
    fn note_user_error(&mut self, code: u32);
    fn note_open_reads(&mut self, reads: u32);
    fn last_err(&mut self) -> u32;
    fn delay_ticks(&mut self, ticks: u32);
}

pub fn open<B: OpenBridge>(bridge: &mut B, path: &str) -> bool {
    for attempt in 0..4u32 {
        if open_once(bridge, path) {
            return true;
        }
        if bridge.last_err() != 4 || attempt == 3 {
            break;
        }
        bridge.delay_ticks(OPEN_RETRY_TICKS[attempt as usize]);
    }
    false
}

fn open_once<B: OpenBridge>(bridge: &mut B, path: &str) -> bool {
    bridge.begin_open();
    let c0 = bridge.bridge_reads();
    let user_slot = bridge.user_slot();
    bridge.set_slot(user_slot);
    let update = bridge.update_count();
    let ok = bridge.open_as(path);
    let c1 = bridge.bridge_reads();
    bridge.note_user_reads(c1.wrapping_sub(c0) & 0xFFFF);
    if ok {
        let size = if bridge.wait_slot_update(update, user_slot) {
            bridge.update_size()
        } else {
            bridge.datatable_size(user_slot)
        };
        bridge.set_open_size(size);
        return true;
    }
    let error = bridge.last_err();
    bridge.note_user_error(error);
    bridge.set_slot(OPEN_SLOT);
    let ok = bridge.open_as(path);
    let reads = bridge.bridge_reads().wrapping_sub(c1) & 0xFFFF;
    bridge.note_open_reads(reads);
    if ok {
        let size = bridge.datatable_size(OPEN_SLOT);
        bridge.set_open_size(size);
        return true;
    }
    bridge.set_slot(user_slot);
    false
}

pub trait LoadBridge {
    fn open(&mut self, path: &str) -> bool;
    fn take_open_size(&mut self) -> Option<u32>;
    fn last_update_size(&mut self) -> Option<u32>;
    fn datatable_size(&mut self) -> u32;
    fn slot(&mut self) -> u32;
    fn last_err(&mut self) -> u32;
    fn delay_ms(&mut self, ms: u32);
    fn read(&mut self, size: u32) -> &'static [u8];
}

#[derive(Debug)]
pub struct LoadError {
    pub code: u32,
    pub attempt: u32,
    pub reason: &'static str,
    pub slot: u32,
    pub size: u32,
    pub first: u32,
    pub second: u32,
    pub head: u32,
    pub tail: u32,
}

impl LoadError {
    fn new(attempt: u32, size: u32, slot: u32) -> Self {
        Self {
            code: 98,
            attempt,
            reason: "fmt",
            slot,
            size,
            first: 0,
            second: 0,
            head: 0,
            tail: 0,
        }
    }
}

pub fn load_validated<B: LoadBridge>(
    bridge: &mut B,
    path: &str,
    mut size: u32,
    stage_max: u32,
    reopen: bool,
) -> Result<&'static [u8], LoadError> {
    let mut failure = LoadError::new(0, size, bridge.slot());
    for attempt in 1..=3u32 {
        failure = LoadError::new(attempt, size, bridge.slot());
        if attempt > 1 {
            if reopen {
                if !bridge.open(path) {
                    failure.code = bridge.last_err();
                    failure.reason = "open";
                    return Err(failure);
                }
                size = bridge.take_open_size().unwrap_or_else(|| bridge.datatable_size());
            } else {
                size = bridge.last_update_size().unwrap_or_else(|| bridge.datatable_size());
                bridge.delay_ms(50);
            }
            failure = LoadError::new(attempt, size, bridge.slot());
        }
        if size == 0 || size == 0xFFFF_FFFF || size > stage_max {
            failure.reason = "size";
            return Err(failure);
        }
        let data = bridge.read(size);
        failure.slot = bridge.slot();
        if data.is_empty() {
            failure.code = bridge.last_err();
            failure.reason = "read";
            return Err(failure);
        }
        failure.first = fnv1a32(data);
        failure.second = failure.first;
        if data.len() < 4 {
            continue;
        }
        failure.head = u32::from_be_bytes([data[0], data[1], data[2], data[3]]);
        let n = data.len();
        failure.tail = u32::from_be_bytes([data[n - 4], data[n - 3], data[n - 2], data[n - 1]]);
        if !content_plausible(path, data) {
            continue;
        }
        bridge.delay_ms(20);
        failure.second = fnv1a32(data);
        if failure.first == failure.second {
            return Ok(data);
        }
        failure.reason = "chg";
    }
    Err(failure)
}

pub fn fnv1a32(data: &[u8]) -> u32 {
    let mut h = 0x811c_9dc5u32;
    for &b in data {
        h = (h ^ b as u32).wrapping_mul(0x0100_0193);
    }
    h
}

pub fn has_ext(path: &str, ext: &str) -> bool {
    let (b, e) = (path.as_bytes(), ext.as_bytes());
    b.len() > e.len() && b[b.len() - e.len()..].eq_ignore_ascii_case(e)
}

pub fn playable_path(path: &str) -> bool {
    const EXTENSIONS: [&str; 8] = [".vgm", ".vgz", ".gym", ".nsf", ".gbs", ".spc", ".sid", ".mid"];
    EXTENSIONS.iter().any(|ext| has_ext(path, ext))
}

pub fn response_len(raw: &[u8]) -> usize {
    raw.iter().position(|&b| b == 0).unwrap_or(255)
}

fn m3u_plausible(data: &[u8]) -> bool {
    if data.iter().any(|&b| b == 0 || (b < 0x20 && b != b'\r' && b != b'\n' && b != b'\t')) {
        return false;
    }
    const TRACK_EXTENSIONS: [&[u8]; 8] = [b".vgm", b".vgz", b".gym", b".nsf", b".gbs", b".spc", b".sid", b".mid"];
    data.split(|&b| b == b'\n').any(|line| {
        let line = match line {
            [b'\xEF', b'\xBB', b'\xBF', rest @ ..] => rest,
            _ => line,
        };
        let start = line.iter().position(|&b| b != b' ' && b != b'\t').unwrap_or(line.len());
        let end = line.iter().rposition(|&b| b != b' ' && b != b'\t' && b != b'\r')
            .map_or(start, |i| i + 1);
        let line = &line[start..end];
        !line.starts_with(b"#") && TRACK_EXTENSIONS.iter().any(|ext| {
            line.len() > ext.len() && line[line.len() - ext.len()..].eq_ignore_ascii_case(ext)
        })
    })
}

fn content_plausible(path: &str, data: &[u8]) -> bool {
    if data.len() < 8 {
        return false;
    }
    if &data[0..4] == b"Vgm " {
        let eof = u32::from_le_bytes([data[4], data[5], data[6], data[7]]);
        return eof == 0 || eof + 4 == data.len() as u32;
    }
    if data[0] == 0x1F && data[1] == 0x8B {
        let n = data.len();
        let size = u32::from_le_bytes([data[n - 4], data[n - 3], data[n - 2], data[n - 1]]);
        return size <= 28 * 1024 * 1024;
    }
    if data.len() >= 5 && &data[0..5] == b"NESM\x1A" {
        return true;
    }
    if data.len() >= 4 && &data[0..4] == b"SNES" {
        return true;
    }
    if &data[0..3] == b"GBS" && data[3] == 1 {
        return true;
    }
    if &data[0..4] == b"PSID" || &data[0..4] == b"RSID" {
        return true;
    }
    if &data[0..4] == b"MThd" || &data[0..4] == b"GYMX" {
        return true;
    }
    if has_ext(path, ".m3u") {
        return m3u_plausible(data);
    }
    has_ext(path, ".gym")
}

#[cfg(test)]
mod tests {
    extern crate std;

    use super::*;
    use std::collections::VecDeque;
    use std::vec::Vec;

    struct OpenMock {
        user: u32,
        active: u32,
        user_results: VecDeque<bool>,
        service_results: VecDeque<bool>,
        update_ready: bool,
        size: u32,
        error: u32,
        user_opens: u32,
        service_opens: u32,
        fallbacks: Vec<u32>,
        delays: Vec<u32>,
        opened_size: Option<u32>,
    }

    impl OpenMock {
        fn new() -> Self {
            Self {
                user: 1,
                active: 1,
                user_results: VecDeque::new(),
                service_results: VecDeque::new(),
                update_ready: true,
                size: 1234,
                error: 4,
                user_opens: 0,
                service_opens: 0,
                fallbacks: Vec::new(),
                delays: Vec::new(),
                opened_size: None,
            }
        }
    }

    impl OpenBridge for OpenMock {
        fn begin_open(&mut self) {
            self.opened_size = None;
        }
        fn bridge_reads(&mut self) -> u32 {
            0
        }
        fn user_slot(&mut self) -> u32 {
            self.user
        }
        fn set_slot(&mut self, slot: u32) {
            self.active = slot;
        }
        fn update_count(&mut self) -> u32 {
            7
        }
        fn open_as(&mut self, _path: &str) -> bool {
            let ok = if self.active == self.user {
                self.user_opens += 1;
                self.user_results.pop_front().unwrap_or(false)
            } else {
                assert_eq!(self.active, OPEN_SLOT);
                self.service_opens += 1;
                self.service_results.pop_front().unwrap_or(false)
            };
            ok
        }
        fn note_user_reads(&mut self, _reads: u32) {}
        fn wait_slot_update(&mut self, previous: u32, slot: u32) -> bool {
            assert_eq!(previous, 7);
            assert_eq!(slot, self.user);
            self.update_ready
        }
        fn update_size(&mut self) -> u32 {
            self.size
        }
        fn datatable_size(&mut self, slot: u32) -> u32 {
            self.fallbacks.push(slot);
            self.size
        }
        fn set_open_size(&mut self, size: u32) {
            self.opened_size = Some(size);
        }
        fn note_user_error(&mut self, _code: u32) {}
        fn note_open_reads(&mut self, _reads: u32) {}
        fn last_err(&mut self) -> u32 {
            self.error
        }
        fn delay_ticks(&mut self, ticks: u32) {
            self.delays.push(ticks);
        }
    }

    #[test]
    fn open_uses_008a_size_before_datatable() {
        let mut mock = OpenMock::new();
        mock.user_results.push_back(true);
        assert!(open(&mut mock, "a.vgz"));
        assert_eq!(mock.opened_size, Some(1234));
        assert!(mock.fallbacks.is_empty());
        assert_eq!(mock.service_opens, 0);
    }

    #[test]
    fn open_falls_back_when_008a_is_absent() {
        let mut mock = OpenMock::new();
        mock.user_results.push_back(true);
        mock.update_ready = false;
        assert!(open(&mut mock, "a.vgz"));
        assert_eq!(mock.fallbacks, [1]);
        assert_eq!(mock.opened_size, Some(1234));
    }

    #[test]
    fn open_uses_service_slot_only_after_user_error() {
        let mut mock = OpenMock::new();
        mock.user_results.push_back(false);
        mock.service_results.push_back(true);
        assert!(open(&mut mock, "a.vgz"));
        assert_eq!(mock.active, OPEN_SLOT);
        assert_eq!(mock.fallbacks, [OPEN_SLOT]);
        assert!(mock.delays.is_empty());
    }

    #[test]
    fn open_retries_only_error_four_with_original_backoff() {
        let mut mock = OpenMock::new();
        assert!(!open(&mut mock, "missing.vgz"));
        assert_eq!(mock.user_opens, 4);
        assert_eq!(mock.service_opens, 4);
        assert_eq!(mock.delays, [2_205, 4_410, 8_820]);
        assert_eq!(mock.active, mock.user);

        let mut mock = OpenMock::new();
        mock.error = 2;
        assert!(!open(&mut mock, "missing.vgz"));
        assert_eq!(mock.user_opens, 1);
        assert_eq!(mock.service_opens, 1);
        assert!(mock.delays.is_empty());
    }

    static VGM: &[u8] = b"Vgm \x08\x00\x00\x00\x00\x00\x00\x00";
    static SPC: &[u8] = b"SNES-SPC700";
    static VGZ: &[u8] = b"\x1f\x8b\x00\x00\x04\x00\x00\x00";
    static BAD_GZIP: &[u8] = b"\x1f\x8b\x00\x00\xff\xff\xff\xff";
    static WRONG: &[u8] = b"not a music file";

    struct LoadMock {
        size: u32,
        open_size: Option<u32>,
        update_size: Option<u32>,
        error: u32,
        reads: VecDeque<&'static [u8]>,
        open_results: VecDeque<bool>,
        read_count: u32,
        open_count: u32,
        delays: Vec<u32>,
    }

    impl LoadMock {
        fn new(size: u32) -> Self {
            Self {
                size,
                open_size: None,
                update_size: Some(size),
                error: 2,
                reads: VecDeque::new(),
                open_results: VecDeque::new(),
                read_count: 0,
                open_count: 0,
                delays: Vec::new(),
            }
        }
    }

    impl LoadBridge for LoadMock {
        fn open(&mut self, _path: &str) -> bool {
            self.open_count += 1;
            let ok = self.open_results.pop_front().unwrap_or(true);
            if ok {
                self.open_size = Some(self.size);
            }
            ok
        }
        fn take_open_size(&mut self) -> Option<u32> {
            self.open_size.take()
        }
        fn last_update_size(&mut self) -> Option<u32> {
            self.update_size
        }
        fn datatable_size(&mut self) -> u32 {
            self.size
        }
        fn slot(&mut self) -> u32 {
            1
        }
        fn last_err(&mut self) -> u32 {
            self.error
        }
        fn delay_ms(&mut self, ms: u32) {
            self.delays.push(ms);
        }
        fn read(&mut self, _size: u32) -> &'static [u8] {
            self.read_count += 1;
            self.reads.pop_front().unwrap_or(&[])
        }
    }

    #[test]
    fn validated_read_accepts_real_formats() {
        for (path, data) in [("a.vgm", VGM), ("a.vgz", VGZ), ("a.spc", SPC)] {
            let mut mock = LoadMock::new(data.len() as u32);
            mock.reads.push_back(data);
            let got = load_validated(&mut mock, path, data.len() as u32, 7 * 1024 * 1024, true)
                .unwrap();
            assert_eq!(got, data);
            assert_eq!(mock.read_count, 1);
            assert_eq!(mock.open_count, 0);
            assert_eq!(mock.delays, [20]);
        }
    }

    #[test]
    fn validated_read_accepts_text_m3u_and_rejects_stale_data() {
        static M3U: &[u8] = b"\xEF\xBB\xBF#EXTM3U\r\n01 - Opening.vgz\r\n02 - Theme.VGM\r\n";
        let mut mock = LoadMock::new(M3U.len() as u32);
        mock.reads.push_back(M3U);
        let got = load_validated(&mut mock, "playlist.m3u", M3U.len() as u32, 7 * 1024 * 1024, false)
            .unwrap();
        assert_eq!(got, M3U);
        assert_eq!(mock.read_count, 1);

        let mut mock = LoadMock::new(WRONG.len() as u32);
        mock.reads.extend([WRONG, WRONG, WRONG]);
        let error = load_validated(&mut mock, "playlist.m3u", WRONG.len() as u32, 7 * 1024 * 1024, false)
            .err()
            .unwrap();
        assert_eq!(error.code, 98);
        assert_eq!(error.reason, "fmt");
    }

    #[test]
    fn validated_read_accepts_spc_m3u() {
        static M3U: &[u8] = b"01 - Opening.SPC\r\n02 - Theme.spc\r\n";
        let mut mock = LoadMock::new(M3U.len() as u32);
        mock.reads.push_back(M3U);
        let got = load_validated(&mut mock, "playlist.m3u", M3U.len() as u32, 7 * 1024 * 1024, false)
            .unwrap();
        assert_eq!(got, M3U);
    }

    #[test]
    fn validated_read_reopens_only_on_retry() {
        let mut mock = LoadMock::new(VGM.len() as u32);
        mock.reads.extend([BAD_GZIP, VGM]);
        let got = load_validated(&mut mock, "a.vgz", VGM.len() as u32, 7 * 1024 * 1024, true)
            .unwrap();
        assert_eq!(got, VGM);
        assert_eq!(mock.read_count, 2);
        assert_eq!(mock.open_count, 1);
        assert_eq!(mock.delays, [20]);
    }

    #[test]
    fn menu_retry_rereads_slot_without_openfile() {
        let mut mock = LoadMock::new(VGM.len() as u32);
        mock.reads.extend([BAD_GZIP, BAD_GZIP, VGM]);
        let got = load_validated(&mut mock, "a.vgz", VGM.len() as u32, 7 * 1024 * 1024, false)
            .unwrap();
        assert_eq!(got, VGM);
        assert_eq!(mock.read_count, 3);
        assert_eq!(mock.open_count, 0);
        assert_eq!(mock.delays, [50, 50, 20]);
    }

    #[test]
    fn read_errors_do_not_dispatch_or_retry_stale_data() {
        let mut mock = LoadMock::new(VGM.len() as u32);
        mock.reads.push_back(&[]);
        let error = load_validated(&mut mock, "a.vgm", VGM.len() as u32, 7 * 1024 * 1024, true)
            .err()
            .unwrap();
        assert_eq!(error.code, 2);
        assert_eq!(error.reason, "read");
        assert_eq!(error.attempt, 1);
        assert_eq!(mock.open_count, 0);
    }

    #[test]
    fn corrupt_data_gets_exactly_three_attempts() {
        let mut mock = LoadMock::new(WRONG.len() as u32);
        mock.reads.extend([WRONG, WRONG, WRONG]);
        let error = load_validated(&mut mock, "a.vgm", WRONG.len() as u32, 7 * 1024 * 1024, true)
            .err()
            .unwrap();
        assert_eq!(error.code, 98);
        assert_eq!(error.reason, "fmt");
        assert_eq!(error.attempt, 3);
        assert_eq!(mock.read_count, 3);
        assert_eq!(mock.open_count, 2);
    }

    #[test]
    fn long_switch_series_keeps_retry_sequence() {
        let mut mock = LoadMock::new(VGM.len() as u32);
        for _ in 0..128 {
            mock.reads.extend([BAD_GZIP, VGM]);
        }
        for _ in 0..128 {
            let got = load_validated(&mut mock, "a.vgz", VGM.len() as u32, 7 * 1024 * 1024, true)
                .unwrap();
            assert_eq!(got, VGM);
        }
        assert_eq!(mock.read_count, 256);
        assert_eq!(mock.open_count, 128);
    }

    #[test]
    fn getfile_response_and_extensions_handle_edges() {
        assert_eq!(response_len(b"abc\0tail"), 3);
        assert_eq!(response_len(b"\0abc"), 0);
        assert_eq!(response_len(&[b'x'; 256]), 255);
        assert!(has_ext("Песня.VGZ", ".vgz"));
        assert!(!has_ext(".vgz", ".vgz"));
        assert!(playable_path("01 - Opening.SPC"));
        assert!(playable_path("02 - Theme.spc"));
        assert!(!playable_path("notes.txt"));
    }
}
