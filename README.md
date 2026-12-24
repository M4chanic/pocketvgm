# PocketVGM

**An openFPGA chiptune player for Analogue Pocket, built around FPGA sound-chip cores.**

![PocketVGM platform artwork](docs/images/pocketvgm-openfpga-menu.png)

PocketVGM plays VGM/VGZ, GYM, NSF, GBS and SPC music through hardware
recreations of classic sound chips in the Pocket's Cyclone V FPGA. A RISC-V
soft core provides file handling, decompression, playlists and the UI, while
dedicated logic handles chip synthesis, sequencing, mixing and audio output.

The package installs three cores:

- **PocketVGM Console** — consoles, handhelds and home computers.
- **PocketVGM Arcade** — arcade boards and the Sharp X68000.
- **PocketVGM SNES** — Super Nintendo SPC music.

Each bitstream is tailored to its own set of sound hardware. All three cores
share the same music directory.

[Releases](https://github.com/M4chanic/pocketvgm/releases) ·
[Sound hardware](docs/chips.md) ·
[Third-party code](rtl/vendor/VENDOR.md)

## Architecture

PocketVGM is dedicated to the audio side of classic machines. Its playback
path adapts to the way each music format stores and performs a composition.

### VGM, VGZ and GYM: hardware playback of register logs

These formats contain a timed recording of writes to sound-chip registers.
The Rust player reads and decompresses the file, then feeds commands to a
hardware sequencer. The sequencer writes the corresponding FPGA chip models
at the recorded times, and their outputs are mixed in hardware.

```text
SD card → RISC-V file reader/parser → FPGA command sequencer
        → sound-chip RTL → hardware mixer → Pocket audio output
```

The result preserves the register-level workflow of the original sound
hardware while giving each chip a dedicated FPGA datapath.

### NSF: a 6502 music program running in FPGA

An NSF contains actual music-driver code. PocketVGM runs that code on a 6502
CPU core in the FPGA, connected to the NES APU and supported expansion audio.
The original INIT and PLAY routines therefore drive the sound hardware directly.

### GBS: an SM83 music program running in FPGA

GBS works the same way: an SM83 CPU executes the Game Boy music driver and
writes the Game Boy APU. Both the CPU and sound hardware run in the FPGA.

### SPC: an SPC700 music program running in FPGA

An SPC file contains a snapshot of the SNES audio memory and music-driver
state. PocketVGM restores it into ARAM, then runs the SPC700 CPU and S-DSP in
the FPGA. This path is currently experimental.

Across these formats, the audible signal is synthesized by FPGA logic.

## Installation

1. Download the latest package from
   [Releases](https://github.com/M4chanic/pocketvgm/releases).
2. Extract it into the root of the Pocket SD card. Merge the `Cores/`,
   `Assets/` and `Platforms/` directories with the existing ones.
3. Put music under `Assets/pocketvgm/common/`.
4. Run the included `pocketvgm` updater once after adding music so it can
   rebuild the library index.
5. Open **PocketVGM Console**, **PocketVGM Arcade** or **PocketVGM SNES**.

## Formats and Load menus

| Core / Load menu | Extensions | Purpose |
|---|---|---|
| Console → VGM & playlists | `.m3u` `.vgm` `.vgz` `.gym` | Register-log music and playlists |
| Console → NSF & GBS | `.vgm` `.vgz` `.nsf` `.gbs` | NES/Famicom and Game Boy music, plus register logs |
| Arcade → Load Arcade | `.vgm` `.vgz` `.m3u` | Arcade/X68000 register logs |
| SNES → Load SNES | `.spc` | Super Nintendo music programs |

VGM/VGZ are container formats, not a promise that every logged chip is
supported. PocketVGM checks the required chips before playback and asks for
the other core when appropriate. Known unsupported chips are reported rather
than silently omitted.

### Playlists and library indexing

Opening a single tune also makes its folder available through Left/Right and
the Select browser. APF gives a core no directory-listing command, so the
updater writes `Assets/pocketvgm/common/index.txt`.

After adding, removing or renaming music, run the included `pocketvgm` updater
without arguments and choose **Rebuild Music Index** in its interactive menu:

```sh
python3 pocketvgm
```

To rebuild the index directly without opening the menu:

```sh
python3 pocketvgm --index
```

Explicit `.m3u` playlists are supported as well. A selected M3U defines the
track order; otherwise the generated index is used. Large VGZ files that do
not fit the normal staging buffer use a separate streaming decompressor.

## Supported machines

### PocketVGM Console

| Machine | Formats | Sound hardware |
|---|---|---|
| Sega Mega Drive / Genesis | `.vgm` `.vgz` `.gym` | YM2612/YM3438 + SN76489 |
| Sega 32X | `.vgm` `.vgz` | YM2612 + SN76489 + PWM |
| Sega Mega CD | `.vgm` `.vgz` | YM2612 + SN76489 + RF5C164 |
| Sega Master System / Game Gear | `.vgm` `.vgz` | SN76489, including stereo panning |
| NES / Famicom | `.nsf` `.vgm` `.vgz` | 2A03 APU + DMC, VRC6, VRC7, Sunsoft 5B, FDS |
| Game Boy | `.gbs` `.vgm` `.vgz` | SM83 + DMG APU |
| Neo Geo Pocket | `.vgm` `.vgz` | T6W28 stereo PSG |
| PC Engine / TurboGrafx-16 | `.vgm` `.vgz` | HuC6280 PSG |
| Bandai WonderSwan / Color | `.vgm` `.vgz` | Four-channel WonderSwan sound, stereo |
| Sega Pico | `.vgm` `.vgz` | SN76489 + uPD7759 slave |
| MSX | `.vgm` `.vgz` | AY-3-8910, Konami SCC, YM2413 |
| Vectrex | `.vgm` `.vgz` | AY-3-8912 |
| ZX Spectrum | `.vgm` `.vgz` | AY-3-8910 |
| NEC PC-88 / PC-98 | `.vgm` `.vgz` | YM2203/YM2608 melodic FM and SSG |
| PC AdLib | `.vgm` `.vgz` | OPL2/OPL3 |

### PocketVGM Arcade

| Machine / board family | Formats | Sound hardware |
|---|---|---|
| Sharp X68000 | `.vgm` `.vgz` | YM2151 + MSM6258 |
| Sega Super Scaler / OutRun-family arcade | `.vgm` `.vgz` | YM2151 + SegaPCM with VGM bank mapping; MSM6258 where required |
| Capcom, Toaplan, NMK, Jaleco and other boards using OKIM6295 | `.vgm` `.vgz` | OKIM6295, including NMK112 sample-bank switching |
| Konami boards using K053260 | `.vgm` `.vgz` | K053260, two channels in the current build |

### PocketVGM SNES

| Machine | Formats | Sound hardware |
|---|---|---|
| Super Nintendo | `.spc` | SPC700 + S-DSP, using the nanoSPC/FpgaSnes RTL |

Support is chip-based, not a whitelist of games. A recording works when its
required chip combination is present in the running core. Some common hardware
(such as YM2612, SN76489 and OPL3) is shared across bitstreams; the larger
home-specific, arcade-specific and SNES-specific blocks are separated.

## Accuracy and current limits

Releases are checked with parser tests, RTL self-tests, Quartus builds and
playback on Pocket. Hardware recordings and reference emulators guide ongoing
calibration. Current implementation details and coverage limits:

- **YM2413 / VRC7:** a hardware register translator drives the OPL3/OPL2
  model with the appropriate instrument patches. It is not a standalone OPLL
  implementation; the OPLL DAMP phase before retrigger is not reproduced.
- **YM2203 / YM2608:** melodic FM and SSG are routed through JT12 and JT49.
  YM2608 rhythm-ROM playback and ADPCM-B are absent.
- **K053260:** instantiated with two of its four channels to fit the FPGA.
- **WonderSwan:** sound DMA and HyperVoice are not implemented; they are not
  used by the current VGM corpus.
- **uPD7759:** slave mode only; standalone master-ROM files are rejected.
- **Multiple chip instances:** a second instance of the same VGM chip is not
  currently supported.
- **SPC:** the separate SNES core accepts uncompressed `.spc` files; `.rsn`
  archives and SPC save-state resume are not supported.
- **CD audio:** Redbook/CDDA tracks are not VGM chip writes and are not played.
  For example, Sonic CD Past music is included in VGM packs, while most
  Present/Future music requires separate audio tracks.
- **Analog output stages:** Mega Drive, NES and PC Engine filters, mixer gains
  and the optional YM2612 ladder effect are digital approximations calibrated
  against hardware recordings and reference emulators.
- **Unsupported VGM chips:** YM2610, C140, K054539, QSound, C352 and other
  unimplemented devices are detected by the compatibility policy.

The detailed chip inventory and measured FPGA utilization are in
[`docs/chips.md`](docs/chips.md).

## Controls

| Input | Action |
|---|---|
| Left / Right | Previous / next file in the playlist or folder |
| Up / Down | Previous / next subsong inside NSF or GBS |
| Select | File browser, or numbered subsong browser for multi-song NSF/GBS |
| A / Right in a browser | Play the highlighted entry |
| B / Select in a browser | Close the browser |
| A during playback | Pause / resume |
| B during playback | Stop; the displayed clock resets to `00:00` |
| A or B after Stop | Restart the current tune |
| R, held | Fast forward |
| R in a browser | Cycle sequential, repeat track, repeat playlist and shuffle |

For VGM/VGZ/GYM/M3U, Pocket Sleep saves the current path and playback position.
Wake reopens the file and replays its register log up to that position; this is
a fast reseek, not a snapshot of every internal chip register. NSF/GBS save
states and SPC Sleep are not included in this release.

Core Settings also provides stereo/narrow/mono output, Mega Drive output
filter and FM DAC options, NES filtering and the optional PC Engine AV
Booster filter. Development prereleases include Developer info; stable
packages omit that diagnostic menu item.

## Updating

The release ZIP includes a Python 3 updater named `pocketvgm`. Run it without
arguments from the SD-card root to open its interactive menu:

```sh
python3 pocketvgm
```

The menu shows the installed version and the latest stable and prerelease
versions. **Update All** updates both cores and rebuilds the music index;
**Update Core** updates only the cores. The menu also offers index rebuilding,
reinstallation, installation of a specific tag and channel switching.

The same operations are available from the command line:

```sh
python3 pocketvgm --channel dev    # latest development prerelease
python3 pocketvgm --channel stable # latest stable release
python3 pocketvgm --force          # reinstall the selected version
python3 pocketvgm --index          # rebuild only the music index
```

The repository is public, so no GitHub token is required; an optional token
only raises API rate limits.

## Repository layout

- `core/target/pocket/` — openFPGA top level, chipbox sequencer/mixer and
  Quartus integration.
- `core/lang/rust/examples/player/` — Rust file loader, format dispatch,
  playback control and UI.
- `firmware/vgm-core/` — shared VGM parser, gzip/inflate and song-length MD5.
- `rtl/chipbox/` — project-specific sound hardware: VRC6, FDS, HuC6280,
  RF5C164, 32X PWM, MSM6258, GBS/SPC integration and the OPLL translator.
- `rtl/vendor/` — third-party RTL, with exact sources and local patches in
  [`VENDOR.md`](rtl/vendor/VENDOR.md).
- `sim/` — Verilator renderers and full-path self-tests.
- `scripts/` — release tooling, updater, test-vector generators, synthetic
  tests and audio/reference comparison tools.
- `.github/workflows/` — host tests, RTL simulation and Quartus bitstreams.

## Building and testing

PC simulation requires Verilator and zlib:

```sh
make -C sim/chipbox_tb
sim/chipbox_tb/chipbox_tb path/to/song.vgz -o out.wav -t 20
```

The standard host checks are:

```sh
cargo test --manifest-path firmware/vgm-core/Cargo.toml
rustc --edition=2021 --test \
  core/lang/rust/examples/player/src/apf_protocol.rs -o apf_protocol_test
./apf_protocol_test
rustc --edition=2021 --test \
  core/lang/rust/examples/player/src/sleep.rs -o sleep_test
./sleep_test
make -C sim/chipbox_tb chipbox_spc_compile CLK=57120000
sim/chipbox_tb/chipbox_spc_compile --spc-csr-selftest
```

Quartus 21.1 builds run in GitHub Actions using `raetro/quartus`; see
[`.github/workflows/build.yml`](.github/workflows/build.yml). Release packages
are assembled from the artifacts of one successful CI run by
`scripts/make_release.py`. A local firmware build is not mixed into a release
because a different Rust nightly can produce a different binary layout.

## Code sources and acknowledgements

PocketVGM combines original project code with open hardware from the
following projects. Exact revisions and local modifications are recorded in
[`rtl/vendor/VENDOR.md`](rtl/vendor/VENDOR.md).

### Sound chips and CPU cores

- **Jose Tejada / Jotego:**
  [jt51](https://github.com/jotego/jt51) (YM2151),
  [jt12](https://github.com/jotego/jt12) (YM2612/YM3438),
  [jt89](https://github.com/jotego/jt89) (SN76489),
  [jt49](https://github.com/jotego/jt49) (AY/YM2149),
  [jtoutrun](https://github.com/jotego/jtoutrun) (SegaPCM),
  [jt6295](https://github.com/jotego/jt6295) (OKIM6295),
  [jt7759](https://github.com/jotego/jt7759) (uPD7759), and
  [jtcores](https://github.com/jotego/jtcores) (jt053260/K053260).
- [MiSTer-devel/NES_MiSTer](https://github.com/MiSTer-devel/NES_MiSTer) —
  NES APU and DMC.
- [MiSTer-devel/C64_MiSTer](https://github.com/MiSTer-devel/C64_MiSTer) —
  development/simulation SID, with DAC/filter work based on Dag Lem's
  reSID/reDIP-SID; not included in current release bitstreams.
- [zephray/VerilogBoy](https://github.com/zephray/VerilogBoy) — SM83 CPU and
  Game Boy APU.
- [Arlet/verilog-6502](https://github.com/Arlet/verilog-6502) — 6502 CPU for
  NSF.
- [gtaylormb/opl3_fpga](https://github.com/gtaylormb/opl3_fpga) — OPL3/OPL2.
- [ika-musume/IKASCC](https://github.com/ika-musume/IKASCC) — Konami SCC.
- [agg23/openfpga-wonderswan](https://github.com/agg23/openfpga-wonderswan) —
  WonderSwan sound modules, adapted from VHDL to SystemVerilog.
- [nand2mario/nanospc](https://github.com/nand2mario/nanospc) — SPC700, S-DSP
  and SPC parser, based on [srg320/FpgaSnes](https://github.com/srg320/FpgaSnes).

Project-specific RTL implements VRC6, FDS audio, HuC6280 PSG, RF5C164,
32X PWM, MSM6258, the GBS player environment and the OPLL-to-OPL translator.

### openFPGA infrastructure and assets

- [agg23/openfpga-litex](https://github.com/agg23/openfpga-litex) — RISC-V
  SoC, APF bridge and base openFPGA core.
- [agg23/analogue-pocket-utils](https://github.com/agg23/analogue-pocket-utils) —
  PSRAM controller.
- [dhepper/font8x8](https://github.com/dhepper/font8x8) — public-domain UI
  font.
- [Freedoom](https://github.com/freedoom/freedoom) — GENMIDI instrument data
  for the experimental MIDI path.

### Reference models, recordings and measurements

- [libvgm](https://github.com/ValleyBell/libvgm) — reference VGM renderer,
  instrument/volume data and hardware-behavior references.
- [SameBoy](https://github.com/LIJI32/SameBoy) — Game Boy DAC behavior used
  to correct the VerilogBoy mixer.
- [Nuked OPL3](https://github.com/nukeykt/Nuked-OPL3) — OPL3 behavior used
  when correcting vibrato and envelope details.
- [MAME](https://www.mamedev.org/) — behavior references for several custom
  sound blocks.
- [MDFourier](https://junkerhq.net/MDFourier/) — real-console recordings used
  for frequency-response and level comparisons.
- [16-bit Audiophile Project](https://16bap.theclassicgamer.net/) —
  hardware-recorded Mega Drive references used for listening and analysis.

## License

Project code is released under [GPL-3.0](LICENSE). Third-party modules retain
their own licenses; see their directories and
[`rtl/vendor/VENDOR.md`](rtl/vendor/VENDOR.md).

[![Latest stable release downloads](https://img.shields.io/github/downloads/M4chanic/pocketvgm/latest/total?label=Latest%20stable%20downloads)](https://github.com/M4chanic/pocketvgm/releases/latest)
