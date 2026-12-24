use vgm_core::Clocks;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CoreKind {
    Console,
    Arcade,
    Snes,
    Sim,
    Unknown,
}

impl CoreKind {
    pub fn from_register(value: u32) -> Self {
        if value & 0xFFFF_FF00 != 0x4D34_5600 {
            return Self::Unknown;
        }
        match value & 0xFF {
            1 => Self::Console,
            2 => Self::Arcade,
            3 => Self::Sim,
            4 => Self::Snes,
            _ => Self::Unknown,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Problem {
    NeedConsole(&'static str),
    NeedArcade(&'static str),
    SplitCores,
    Unsupported(&'static str),
}

fn home_chip(c: &Clocks) -> Option<&'static str> {
    if c.k051649 != 0 {
        Some("SCC")
    } else if c.huc6280 != 0 {
        Some("HuC6280")
    } else if c.gb_dmg != 0 {
        Some("Game Boy APU")
    } else if c.upd7759 != 0 && c.upd7759_slave {
        Some("uPD7759 slave")
    } else if c.wonderswan != 0 {
        Some("WonderSwan")
    } else if c.vrc7 {
        Some("VRC7")
    } else {
        None
    }
}

fn arcade_chip(c: &Clocks) -> Option<&'static str> {
    if c.ym2151 != 0 {
        Some("YM2151")
    } else if c.sega_pcm != 0 {
        Some("SegaPCM")
    } else if c.okim6258 != 0 {
        Some("MSM6258")
    } else if c.okim6295 != 0 {
        Some("OKIM6295")
    } else if c.k053260 != 0 {
        Some("K053260")
    } else {
        None
    }
}

pub fn unsupported_name(c: &Clocks) -> Option<&'static str> {
    const NAMES: [&str; 18] = [
        "YM2610", "Y8950", "YMF278B", "YMF271", "YMZ280B", "MultiPCM", "K054539", "C140", "Pokey",
        "QSound", "SCSP", "VSU", "SAA1099", "ES5503", "ES5506", "X1-010", "C352", "GA20",
    ];
    if c.upd7759 != 0 && !c.upd7759_slave {
        return Some("uPD7759 master ROM");
    }
    NAMES.iter().enumerate().find_map(|(i, name)| {
        if c.unsupported & (1 << i) != 0 {
            Some(*name)
        } else {
            None
        }
    })
}

pub fn unsupported_command(cmd: u8) -> Option<&'static str> {
    match cmd {
        0xBF => Some("GA20"),
        _ => None,
    }
}

pub fn check(core: CoreKind, c: &Clocks) -> Result<(), Problem> {
    if let Some(name) = unsupported_name(c) {
        return Err(Problem::Unsupported(name));
    }
    let home = home_chip(c);
    let arcade = arcade_chip(c);
    if home.is_some() && arcade.is_some() {
        return Err(Problem::SplitCores);
    }
    match core {
        CoreKind::Console => arcade.map_or(Ok(()), |name| Err(Problem::NeedArcade(name))),
        CoreKind::Arcade | CoreKind::Snes => home.map_or(Ok(()), |name| Err(Problem::NeedConsole(name))),
        CoreKind::Sim | CoreKind::Unknown => Ok(()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn register_identifies_core_and_rejects_old_bitstream() {
        assert_eq!(CoreKind::from_register(0x4D34_5601), CoreKind::Console);
        assert_eq!(CoreKind::from_register(0x4D34_5602), CoreKind::Arcade);
        assert_eq!(CoreKind::from_register(0x4D34_5603), CoreKind::Sim);
        assert_eq!(CoreKind::from_register(0x4D34_5604), CoreKind::Snes);
        assert_eq!(CoreKind::from_register(0), CoreKind::Unknown);
        assert_eq!(CoreKind::from_register(0x4D34_5605), CoreKind::Unknown);
    }

    #[test]
    fn common_chips_play_in_both_cores() {
        let c = Clocks {
            ym2612: 7_670_453,
            sn76489: 3_579_545,
            ..Clocks::default()
        };
        assert_eq!(check(CoreKind::Console, &c), Ok(()));
        assert_eq!(check(CoreKind::Arcade, &c), Ok(()));
    }

    #[test]
    fn wrong_core_names_the_required_core_and_chip() {
        let home = Clocks {
            wonderswan: 3_072_000,
            ..Clocks::default()
        };
        assert_eq!(
            check(CoreKind::Arcade, &home),
            Err(Problem::NeedConsole("WonderSwan"))
        );
        let arcade = Clocks {
            ym2151: 4_000_000,
            ..Clocks::default()
        };
        assert_eq!(
            check(CoreKind::Console, &arcade),
            Err(Problem::NeedArcade("YM2151"))
        );
    }

    #[test]
    fn unsupported_features_stop_before_playback() {
        let master = Clocks {
            upd7759: 640_000,
            ..Clocks::default()
        };
        assert_eq!(
            check(CoreKind::Console, &master),
            Err(Problem::Unsupported("uPD7759 master ROM"))
        );
        let qs = Clocks {
            unsupported: 1 << 9,
            ..Clocks::default()
        };
        assert_eq!(
            check(CoreKind::Console, &qs),
            Err(Problem::Unsupported("QSound"))
        );
    }

    #[test]
    fn declared_but_unused_second_chip_does_not_block_playback() {
        let c = Clocks {
            ym2151: 4_000_000,
            okim6295: 1_000_000,
            second_chip: true,
            ..Clocks::default()
        };
        assert_eq!(check(CoreKind::Arcade, &c), Ok(()));
    }

    #[test]
    fn ga20_is_detected_from_the_command_stream() {
        assert_eq!(unsupported_command(0xBF), Some("GA20"));
        assert_eq!(unsupported_command(0xB8), None);
    }

    #[test]
    fn split_file_is_not_misreported_as_one_wrong_core() {
        let c = Clocks {
            wonderswan: 3_072_000,
            ym2151: 4_000_000,
            ..Clocks::default()
        };
        assert_eq!(check(CoreKind::Console, &c), Err(Problem::SplitCores));
        assert_eq!(check(CoreKind::Arcade, &c), Err(Problem::SplitCores));
        assert_eq!(check(CoreKind::Sim, &c), Err(Problem::SplitCores));
    }
}
