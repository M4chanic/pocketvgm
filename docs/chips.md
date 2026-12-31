# Sound hardware and FPGA budget

PocketVGM is an FPGA audio-player core. The RISC-V/Rust side reads files and
controls playback, while dedicated FPGA cores implement the sound chips, VGM
command sequencer, NSF/GBS CPUs, mixer and output stages.

The Analogue Pocket Cyclone V cannot hold every supported block at once, so
the package contains three bitstreams. This document describes what is actually
in each one and which parts remain approximate.

## Console core

| Hardware | Typical machines | Implementation |
|---|---|---|
| YM2612 / YM3438 | Mega Drive / Genesis, 32X, Mega CD | Jotego JT12; optional YM2612 quantization/ladder effect |
| SN76489 / T6W28 | Mega Drive, Master System, Game Gear, Neo Geo Pocket, Pico | Jotego JT89 with configurable noise and per-side attenuation |
| AY-3-8910 / YM2149 / 5B | MSX, ZX Spectrum, Vectrex, Famicom | Jotego JT49 with reference volume curves |
| NES 2A03 APU + DMC | NES / Famicom | NES_MiSTer APU, PSRAM-backed DMC |
| VRC6 | Famicom expansion audio | Project-specific RTL: two pulse channels and one saw channel |
| YM2413 / VRC7 | MSX-Music, Lagrange Point | Hardware OPLL-to-OPL translator driving opl3_fpga |
| Game Boy DMG APU + SM83 | Game Boy / GBS | VerilogBoy CPU/APU and project GBS integration |
| FDS audio | Famicom Disk System | Project-specific wavetable/modulation RTL |
| Konami SCC / K051649 | MSX cartridges | IKASCC |
| HuC6280 PSG | PC Engine / TurboGrafx-16 | Project-specific six-channel wavetable RTL |
| OPL3 / OPL2 subset | PC AdLib, OPLL/VRC7 backend | opl3_fpga, one bank and no hardware timers for area |
| YM2203 / YM2608 melodic parts | NEC PC-88/98 | JT12 FM + JT49 SSG routing |
| RF5C164 / RF5C68 | Mega CD and related recordings | Project-specific eight-channel PCM RTL, PSRAM sample RAM |
| 32X PWM | Sega 32X | Project-specific stereo PWM RTL |
| uPD7759 slave | Sega Pico | Jotego JT7759 |
| WonderSwan sound | WonderSwan / Color | openfpga-wonderswan sound adapted to SystemVerilog |

## Arcade core

| Hardware | Typical machines | Implementation |
|---|---|---|
| YM2151 | Sega/Konami/Namco/Taito boards, X68000 | Jotego JT51 |
| SegaPCM | Sega Super Scaler / OutRun family | Jotego jtoutrun, VGM bank shift/mask support |
| MSM6258 | X68000 and Sega arcade recordings | Project-specific ADPCM RTL and PSRAM stream reader |
| OKIM6295 | Capcom, Toaplan and other arcade boards | Jotego JT6295, PSRAM sample ROM, NMK112 bank switching |
| K053260 | Konami arcade boards | Jotego jt053260, currently built with two channels |

## SNES core

| Hardware | Typical machines | Implementation |
|---|---|---|
| SPC700 + S-DSP | Super Nintendo SPC files | nanoSPC/FpgaSnes RTL; project `spcbox` supplies ARAM, clocking and mixer integration |

YM2612, SN76489 and OPL3 are shared with the Arcade bitstream. The larger
home-only blocks listed above are not. Conversely, Console does not contain
the large arcade-only blocks. The firmware checks chip clocks before playback,
checks actual commands during playback and names the required core or an
unsupported chip.

## Known approximations and omissions

These limits are intentional and visible in the source; they should not be
mistaken for complete hardware support:

- OPLL/VRC7 uses register translation rather than a dedicated OPLL core.
  Instrument ROM, channel volume, F-number width and key-off behavior are
  translated, but the DAMP phase before retrigger is not reproduced.
- YM2608 melodic FM and SSG play, while rhythm-ROM samples and ADPCM-B do not.
- K053260 uses `NUMCH=2` instead of four channels to reduce FPGA area.
- WonderSwan sound DMA and HyperVoice are omitted. The current VGM corpus does
  not use them.
- uPD7759 is supported only in the Sega Pico slave configuration.
- A second instance of the same VGM chip is rejected by the compatibility
  policy.
- Redbook/CDDA audio is outside the VGM register-log path and is not played.
- SPC playback is an experimental separate SNES bitstream based on
  nanoSPC/FpgaSnes. The SPC700/S-DSP path passes real-file Verilator testing
  and the bitstream fits at 99% ALM utilization. Reported setup slack is still
  negative, and Pocket playback needs verification.
- Analog filters and mixer levels are calibrated digital models, not analog
  circuit simulations.

The compatibility policy also detects unsupported YM2610, Y8950, YMF278B,
YMF271, YMZ280B, MultiPCM, K054539, C140, Pokey, QSound, SCSP, VSU, SAA1099,
ES5503, ES5506, X1-010, C352 and GA20 content. Files that require both home-
and arcade-only blocks are reported as split-core recordings.

## Why multiple cores are necessary

The target device is a Cyclone V **5CEBA4F23C8**. FPGA area is spent not only
on sound chips but also on the RISC-V SoC, SDRAM/PSRAM controllers, APF bridge,
video output and file-loading machinery. The large home and arcade sets do not
fit together with usable placement and timing.

APF variants were not used: the mechanism was not available as a working
selection path in the target framework. The package therefore installs three
independently selectable cores with a shared platform and music directory.

## Measured resources

Latest detailed fitter inventory: **0.3.3, Quartus 21.1, seed 23**. SNES is
a separate bitstream. ALMs are the post-fit count, not the higher pre-packing
estimate.

| Core | ALMs | M10K | DSP | Worst setup slack |
|---|---:|---:|---:|---:|
| Console | **16,877 / 18,480 (91%)** | **235 / 308 (76%)** | **64 / 66 (97%)** | **−0.663 ns** |
| Arcade | **13,107 / 18,480 (71%)** | **182 / 308 (59%)** | **43 / 66 (65%)** | **−0.396 ns** |
| SNES | **18,190 / 18,480 (98%)** | **225 / 308 (73%)** | **37 / 66 (56%)** | **−0.135 ns** |

The Console has approximately 1,603 ALMs and 73 M10K blocks unallocated by the
fitter. DSP is its tightest resource by percentage. Negative reported slack is
a remaining engineering limitation. The SPC clock is constrained to its actual
34.9 ns minimum interval: its setup slack is +0.056 ns in the slow 85°C model
and −0.073 ns in the slow 0°C model. Console/Arcade have prior Pocket coverage;
the SNES bitstream passes simulation but still needs Pocket testing.

### Major Console consumers

Children listed separately are already included in the whole-chipbox figure;
they must not be added together.

| Entity | ALMs | M10K | DSP |
|---|---:|---:|---:|
| Entire chipbox / sound subsystem | 9,982 | 120 | 57 |
| LiteX SoC | 5,666 | 87 | 4 |
| VexRiscv cluster within LiteX | 3,102 | 23 | 4 |
| Game Boy SM83 + APU | 1,304 | 49 | 2 |
| OPL3 | 828 | 10 | 1 |
| YM2612 / JT12 | 770 | 10 | 1 |
| FDS | 749 | 0 | 7 |
| HuC6280 | 558 | 1 | 3 |
| RF5C164 | 509 | 0 | 4 |
| NES APU | 489 | 0 | 0 |
| WonderSwan | 299 | 16 | 8 |
| SCC | 295 | 4 | 0 |
| OPLL translator | 270 | 2 | 0 |
| uPD7759 | 172 | 0 | 0 |
| 32X PWM | 127 | 0 | 2 |

## Memory and area decisions

- Large sample memories live in PSRAM rather than M10K. This includes RF5C164
  sample RAM, SegaPCM/OKIM/K053260 ROM and NSF/GBS data.
- The GBS ROM/debug RAM is a single true-dual-port 32 KiB memory, avoiding a
  second 32-M10K copy.
- The video FIFO is 4,096 words rather than 16,384. This recovered 49 M10K in
  each core. A hardware underflow counter guards the smaller FIFO.
- OPL3 uses one bank and no hardware timers.
- HuC6280 scans channels through shared wave memory.
- The old SID block is not in release bitstreams; it cost roughly 1,577 ALMs.
  The RISC-V FPU was also removed earlier because the player is RV32IMAC and
  does not execute floating-point instructions.

Any new chip should first be built as a separate experimental bitstream. A
successful Verilator test alone does not establish that the block fits or that
the resulting core meets timing on the Pocket.

## Verification references

Functional tests use project-specific synthetic VGMs, real library files and
RTL self-tests. Audio behavior is compared against libvgm, SameBoy, Nuked OPL3,
MAME and hardware recordings from MDFourier and the 16-bit Audiophile Project.
See the acknowledgements in the main README and exact vendored revisions in
[`rtl/vendor/VENDOR.md`](../rtl/vendor/VENDOR.md).
