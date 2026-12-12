# Sound chip roadmap

Priorities are derived from the [vgmrips.net top packs](https://vgmrips.net/packs/top)
(top 200 packs surveyed). Counts are how many of those 200 packs use the chip.

Chips are split into **home** (consoles + home computers) and **arcade**. The
current focus is home systems: those chips are smaller (or reuse silicon we
already have), so they fit the FPGA alongside the RISC-V with healthy timing.
Arcade PCM chips are large and overflow the device — that work is kept but
deferred to a possible separate "arcade" build variant (see *FPGA area*).

VGM often pairs two chips per system, so a missing "partner" chip means the
game plays but is incomplete — those cases are called out.

## Implemented

### Home (consoles + home computers)

| Chip | ~packs | Used by | RTL |
|---|---|---|---|
| YM2612 / YM3438 (OPN2) | ~41 | Mega Drive / Genesis | jt12 |
| SN76489 (PSG, incl. T6W28) | ~38 | Mega Drive, Master System, Game Gear | jt89 |
| NES APU (2A03) + VRC6 | ~24 | NES / Famicom | NES_MiSTer + custom |
| AY-3-8910 / YM2149 | ~14 | MSX, ZX Spectrum, Famicom 5B, Vectrex | jt49 |
| Game Boy DMG APU | ~4 | Game Boy (GBS) | VerilogBoy |
| SCC / K051649 | ~6 | MSX (Konami) | IKASCC |
| YMF262 (OPL3) | ~1 | PC AdLib; YM2413/VRC7 through a translator | opl3_fpga |
| YM2203 (OPN) | ~5 | PC-88/98, MSX | jt12 + jt49 |
| YM2608 (OPNA) | ~11 | NEC PC-8801/98 | jt12 + jt49 |
| HuC6280 PSG | ~7 | PC Engine / TG-16 | custom |
| Famicom Disk System | ~2 | FDS | custom |
| RF5C164 / RF5C68 | ~2 | Sega Mega CD / CD 32X | custom |
| PWM (32X) | ~1 | Sega 32X | custom |
| YM2413 (OPLL) / VRC7 | ~5 | MSX-Music, NES (Lagrange Point) | opl3_fpga + custom register translator |
| uPD7759 (slave) | — | Sega Pico | jt7759 |
| WonderSwan | — | WonderSwan / Color | openfpga-wonderswan, adapted to SystemVerilog |

### Arcade

| Chip | ~packs | Used by | RTL |
|---|---|---|---|
| YM2151 (OPM) | ~53 | Sega/Konami/Namco/Taito arcade, **Sharp X68000** | jt51 |
| OKIM6258 (MSM6258 ADPCM) | ~15 | Sega arcade, **X68000** | custom |
| SegaPCM | ~7 | Sega Super Scaler arcade | jtoutrun |
| OKIM6295 | ~10 | Capcom / Toaplan arcade | jt6295 (**sim only**) |
| K053260 | ~5 | Konami arcade | jt053260 (**sim only**) |

YM2151 + OKIM6258 also cover the Sharp X68000 (a home computer), so X68000
music already plays through the arcade FM/ADPCM path.

## To implement

### Home (current focus)

Nothing queued. WonderSwan uses the adapted openFPGA sound path: four channels,
stereo, sweep, noise and channel-2 voice; sound DMA and HyperVoice are not used
by the current VGM corpus. Its gain is 240, matched to libvgm on the opening
track of each of the seven games in the local corpus; hardware balance still
needs confirmation.

The OPLL is served by a register translator in front of the OPL3: instrument
ROM, 4-bit channel volume, 9-bit F-number and the OPLL key-off rules (sustain
release rate 5, percussive 7, frozen modulator) are rewritten into OPL2
operator registers; the DAMP phase before a retrigger is not reproduced.

### Arcade (deferred — progress preserved)

- **OKIM6295, K053260** — fully integrated and self-tested, currently built for
  simulation only (gated behind `M4_SIM` in `chipbox.sv`). Ready to ship in an
  arcade build variant once area allows. Unlock Battle Garegga (#3),
  Street Fighter II, The Simpsons, TMNT: Turtles in Time.
- **C140 / C219** (Namco: Dragon Saber #1, Rolling Thunder 2) and **K054539**
  (Konami: X-Men, Xexex) — no open RTL exists; would need a custom core from
  the MAME model.
- QSound, YM2610 (Neo Geo), C352 (Namco), YMF278B — larger/harder.

The RF5C164 keeps its 64 KB of sample RAM in PSRAM, not in block RAM: 64 KB
would take 64 M10K blocks. The module drives an address and waits for a byte;
the chipbox arbiter serves it, as with OKIM6295 and K053260.

## FPGA area

The Cyclone V 5CEBA4F23C8 is nearly full with the RISC-V SoC plus the
implemented chips. Measurements (Quartus 21.1):

- All three arcade partners (SCC + OKIM6295 + K053260) overflow the device by
  ~1% even at maximum area optimization.
- Even two of them (SCC + OKIM6295) do not fit at speed-optimized settings
  (1962 vs 1848 LABs); they fit only with area optimization, which drops the
  system-clock slack to about −4 ns — worse than a normal build.

The package installs **two separate cores**; APF variants were not usable:

| Core | Chips | Covers |
|---|---|---|
| **Console** (default) | YM2612, SN76489, AY, NES APU + VRC6 + VRC7, Game Boy, OPL3 (AdLib and OPLL), SCC, HuC6280, FDS, RF5C164, PWM, uPD7759 (slave), WonderSwan | Mega Drive, 32X, Mega CD, NES, MSX, Game Boy, PC Engine, PC AdLib, Sega Pico, WonderSwan |
| **Arcade + X68k** | YM2151, SegaPCM, MSM6258, OKIM6295, K053260 | arcade boards and the Sharp X68000 |

### Measured resources

Quartus 21.1, seed 23. ALMs needed are shown, not the higher pre-packing
placement estimate. Both 0.2.56 measurements come from CI 48964166362.

| Core | ALMs | M10K | DSP | Worst setup slack |
|---|---:|---:|---:|---:|
| Console 0.2.56 | **16 961 / 18 480 (92%)** | **234 / 308 (76%)** | **64 / 66 (97%)** | **−0.423 ns** |
| Arcade 0.2.56 | **13 611 / 18 480 (74%)** | **175 / 308 (57%)** | **43 / 66 (65%)** | **−0.085 ns** |

The 0.2.56 video FIFO reduction recovered **49 M10K blocks in each core** versus
0.2.55: Console 283 → 234 and Arcade 224 → 175. Console now has 1 519 ALMs and
**74 free M10K blocks**. Its ALM count increased by 106 through placement, while
worst slack improved from −0.607 to −0.423 ns; Arcade improved from −0.307 to
−0.085 ns. The worst Console paths remain in the LiteX/SDRAM output path, not
inside a sound chip.

Top-level consumers in Console (children listed separately are already included
in their parent and must not be added together):

| Entity | ALMs | M10K | DSP |
|---|---:|---:|---:|
| Whole chipbox / sound subsystem | 9 982 | 120 | 57 |
| LiteX SoC | 5 666 | 87 | 4 |
| VexRiscv cluster inside LiteX | 3 102 | 23 | 4 |
| Game Boy box (SM83 + APU) | 1 304 | 49 | 2 |
| OPL3 | 828 | 10 | 1 |
| YM2612 (JT12) | 770 | 10 | 1 |
| FDS | 749 | 0 | 7 |
| HuC6280 | 558 | 1 | 3 |
| RF5C164 | 509 | 0 | 4 |
| NES APU | 489 | 0 | 0 |
| WonderSwan | 299 | 16 | 8 |
| SCC | 295 | 4 | 0 |
| OPLL translator | 270 | 2 | 0 |
| uPD7759 | 172 | 0 | 0 |
| PWM | 127 | 0 | 2 |

The 17 190 / 18 480 ALMs (93%) sometimes mentioned in old notes describe an
**early Console build with the FPU and SID**, not 0.2.38. The FPU cost 2 564
ALMs and was removed in 0.2.2; the later SID cost 1 577 ALMs and is also gone.
Those savings are already spent.

Already applied: OPL3 uses one bank and no hardware timers, PWM has a
sequential divider, HuC6280 scans channels through shared wave memory, and
large sample memories use PSRAM.

### Optimization candidates

1. **GBS ROM deduplication is done in 0.2.39.** One true-dual-port 32 KB RAM
   serves both the SM83 and debug readback; the fitter reports 32 M10K rather
   than two independent copies. Keep the `ramstyle = "M10K, no_rw_check"`
   attribute and the GBS self-tests when changing this path.
2. **Video FIFO reduction is done in 0.2.56.** The framebuffer DMA FIFO now
   has 4 096 × 34-bit entries instead of 16 384 and recovered **49 M10K** in
   each core. `APF_VIDEO_UNDERFLOW_COUNT` counts active-pixel underflow cycles;
   check it during large-VGZ loads before reclaiming more buffer space.
3. **Measure a smaller command FIFO** against dense DPCM streams. Its current
   4 096 × 32-bit buffer costs 16 M10K. Do not shrink the framework audio FIFO
   without an APF compatibility test.
4. **Put file-bridge snapshots and debug counters behind a debug option** after
   the APF path is stable. The three snapshot arrays cost one M10K each and
   intentionally trade away hardware diagnostics.
5. FDS spends seven DSP blocks on several parallel multipliers. A shared or
   sequential multiplier is possible, but DSP is not the current bottleneck;
   do not trade it for a large timing or ALM regression.
6. Avoid global AREA settings as the first response. Historically they produced
   about −4 ns system slack. SPEED, physical register duplication and logic
   duplication are deliberate timing choices; change them only after comparing
   both area and worst slack.
