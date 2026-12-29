# Standard VT, CSI, DCS, OSC & Graphics Specification

This document specifies the standard terminal emulation protocols implemented in `libterm` (`src/vt/`, `src/osc/`, `src/kitty/`). For the `44xxx` extension suite, see [OSC 44xxx Extended Protocol Specification](osc44xxx-spec.md).

---

## VT500 Parser & Core Control Sequences

`vt::Screen` implements a Paul Williams / DEC VT500 state machine with full UTF-8 decoding, East Asian wide-character cell pairing (`FLAG_WIDE_LEAD` / `FLAG_WIDE_TAIL`), grapheme cluster attachment (`?2027`), and BiDi layout support (`?2501`).

### Line & Screen Controls (`ESC`)

| Sequence | Name | Behavior |
|---|---|---|
| `ESC 7` / `ESC 8` | `DECSC` / `DECRC` | Save / restore cursor position, SGR attributes, charset G0–G3, origin mode, pending wrap |
| `ESC D` / `ESC M` | `IND` / `RI` | Index (down with scroll) / Reverse Index (up with scroll) |
| `ESC E` | `NEL` | Next Line (CR + IND) |
| `ESC H` | `HTS` | Set horizontal tab stop at current column |
| `ESC c` | `RIS` | Full terminal reset |
| `ESC # 3` / `# 4` | `DECDHL` | Double-height line (top half / bottom half) |
| `ESC # 5` / `# 6` | `DECSWL` / `DECDWL` | Single-width / double-width line |
| `ESC # 8` | `DECALN` | Screen alignment test (fill with `E`) |
| `ESC =` / `ESC >` | `DECKPAM` / `DECKPNM` | Application / normal keypad mode |

---

## CSI Sequences (`src/vt/csi.fol`)

### Cursor, Editing & Margins

- **Movement**: `CUU` (`A`), `CUD` (`B`), `CUF` (`C`), `CUB` (`D`), `CNL` (`E`), `CPL` (`F`), `CHA` (`G`), `CUP` (`H`), `CHT` (`I`), `HVP` (`f`), `VPA` (`d`), `CBT` (`Z`), `TBC` (`g`).
- **Erase & Edit**: `ED` (`J`), `EL` (`K`), `DECSED` (`?J`), `DECSEL` (`?K`), `IL` (`L`), `DL` (`M`), `DCH` (`P`), `ICH` (`@`), `SU` (`S`), `SD` (`T`), `ECH` (`X`), `SL` (`SP @`), `SR` (`SP A`), `DECIC` (`'}`), `DECDC` (`'~`), `REP` (`b`).
- **Scroll Regions**:
  - `CSI Pt ; Pb r` (`DECSTBM`): Sets top/bottom scrolling margins. When an OSC `44201` layer is active with `own_cursor`, `DECSTBM` scopes scrolling (`IL`, `DL`, `SU`, `SD`, `IND`, `RI`) directly inside that layer.
  - `CSI Pl ; Pr s` (`DECSLRM`): Sets left/right scrolling margins when `?69` (`DECLRMM`) is enabled; otherwise saves cursor (`SCOSC`, paired with `CSI u` `SCORC`).
- **Cursor Style**: `CSI Ps SP q` (`DECSCUSR` — 0/1 blinking block, 2 steady block, 3/4 underline, 5/6 bar).
- **Soft Reset**: `CSI ! p` (`DECSTR`).
- **Multi-Cursor**: `CSI > ... SP q` (extended multi-cursor positions/shapes).
- **Kitty Unscroll**: `CSI Ps + T` (restore lines from scrollback).

### Device Attributes & Queries

| Query | Reply | Notes |
|---|---|---|
| `CSI c` / `CSI 0 c` (`DA1`) | `CSI ? 62 ; 4 ; 6 ; 22 ; 28 c` | VT220 class, `;4` = Sixel, `;6` = selective erase, `;22` = ANSI color, `;28` = rectangular area ops |
| `CSI > c` (`DA2`) | `CSI > 0 ; 10 ; 1 c` | Secondary device attributes |
| `CSI = c` (`DA3`) | `DCS ! \| 00000000 ST` | Tertiary device ID |
| `CSI > q` (`XTVERSION`) | `DCS > \| term 0.1.0 ST` | Terminal version identification |
| `CSI 5 n` (`DSR`) | `CSI 0 n` | Operating status OK |
| `CSI 6 n` / `CSI ? 6 n` (`CPR`) | `CSI row ; col R` | 1-based cursor position (respects `DECOM` on `?6n`) |
| `CSI ? 996 n` | `CSI ? 997 ; 1 n` (dark) or `2 n` (light) | Color-scheme preference query |
| `CSI Ps $ p` / `CSI ? Ps $ p` (`DECRQM`) | `CSI [?] Ps ; Pm $ y` | Mode status (`0` unknown, `1` set, `2` reset, `3` perm set, `4` perm reset) |
| `CSI 14 t` / `16 t` / `18 t` (`XTWINOPS`) | `CSI 4;h;w t` / `6;ch;cw t` / `8;rows;cols t` | Window pixels, cell pixels, grid size |
| `CSI 22 t` / `23 t` | — | Push / pop title stack |

### Attribute & Palette Stacks

- `CSI # {` / `CSI # }` (`XTPUSHSGR` / `XTPOPSGR`): Push/pop full SGR state.
- `CSI # P` / `CSI # Q` / `CSI # R` (`XTPUSHCOLORS` / `XTPOPCOLORS` / `XTREPORTCOLORS`): Push, pop, and report palette stack depth.
- `CSI ? Ps s` / `CSI ? Ps r` (`XTSAVE` / `XTRESTORE`): Save/restore DEC private mode values.
- `CSI > 4 ; Nm` / `CSI ? 4 m` (`modifyOtherKeys`): XTerm modified-key encoding level (`0`, `1`, `2`).

---

## SGR Attributes (`src/vt/sgr.fol`)

- **Text Styles**: `0` reset, `1` bold, `2` faint/dim, `3` italic, `4` underline, `5`/`6` blink, `7` inverse, `8` invisible/conceal, `9` strikethrough, `21` double underline, `22` normal intensity, `23`–`29` cancel individual styles, `53`/`55` overline on/off, `221`/`222` custom intensity/script flags.
- **Underline Styles (`4:n`)**: `4:0` none, `4:1` single, `4:2` double, `4:3` curly, `4:4` dotted, `4:5` dashed.
- **Colors**:
  - Standard 16-color: `30..37`, `40..47`, `90..97`, `100..107`, defaults `39`, `49`, `59`.
  - 256-color: `38;5;N`, `48;5;N`, `58;5;N` (underline color) and colon form `38:5:N[:tone[:mode]]` (integrating with OSC `44105` dynamic palette tones).
  - 24-bit Truecolor: `38;2;R;G;B`, `48;2;R;G;B`, `58;2;R;G;B` and ITU T.416 colon form `38:2:CS:R:G:B` (optional colorspace ID `CS`).

---

## DEC Private Modes (`src/vt/modes.fol`)

| Mode | Name / Behavior |
|---|---|
| `?1` | `DECCKM` — Application cursor keys (`SS3` vs `CSI`) |
| `?5` | `DECSCNM` — Reverse video screen |
| `?6` | `DECOM` — Origin mode (cursor constrained to `DECSTBM`/`DECSLRM`) |
| `?7` | `DECAWM` — Auto-wrap mode |
| `?9` | X10 mouse press reporting |
| `?12` | Cursor blinking |
| `?25` | `DECTCEM` — Cursor visibility (layer-local when an OSC `44201` layer has `own_cursor=1`) |
| `?45` | Reverse wraparound |
| `?47`, `?1047`, `?1049` | Alternate screen buffer (`?1049` also saves/restores cursor and clears alt screen) |
| `?66` | `DECNKM` — Application numeric keypad |
| `?67` | `DECBKM` — Backarrow sends BS (`0x08`) vs DEL (`0x7F`) |
| `?69` | `DECLRMM` — Enable left/right margins (`DECSLRM`) |
| `?80` | Sixel scrolling mode |
| `?1000`, `?1002`, `?1003` | Mouse tracking: normal press/release, button-event drag, any-event motion |
| `?1004` | Focus reporting (`CSI I` focus-in, `CSI O` focus-out) |
| `?1005`, `?1006`, `?1015`, `?1016` | Mouse wire encodings: UTF-8, SGR (`CSI < b;x;y M/m`), urxvt, SGR-pixels |
| `?1007` | Alternate scroll mode (wheel translates to Up/Down arrows on alt screen) |
| `?1036`, `?1039` | Meta sends `ESC` prefix |
| `?1048` | Save/restore cursor (`DECSC`/`DECRC`) |
| `?2004` | Bracketed paste (`CSI 200 ~` ... `CSI 201 ~`, inner `CSI 201 ~` stripped by `input::encode_paste`) |
| `?2026` | Synchronized output (buffers frames until `?2026l`, with `SYNC_TIMEOUT_MS = 250` ms safety auto-flush in `Session::tick`) |
| `?2027` | Unicode grapheme cluster width/clustering mode |
| `?2031` | Unsolicited color-scheme change reporting (`CSI ? 997 ; 1/2 n`) |
| `?2048` | In-band resize reporting (`CSI 48 ; rows ; cols ; px_h ; px_w t`) |
| `?2501` | BiDi reordering toggle |
| `?5522` | Rich multi-MIME paste events |
| `?8452` | Sixel leaves cursor to the right of the graphic instead of next line |

---

## Kitty Keyboard Protocol (`CSI ... u`)

Implements the full progressive enhancement stack (max depth 64, 5-bit flag field `0..31`, separate stacks for main and alt screens):

| Sequence | Operation |
|---|---|
| `CSI > flags u` | Push `flags` onto keyboard mode stack |
| `CSI < n u` | Pop `n` entries (default `1`) |
| `CSI = flags ; mode u` | Update top of stack: `mode=1` set, `2` bitwise OR, `3` bitwise AND-NOT |
| `CSI ? u` | Query active flags -> replies `CSI ? flags u` |

| Bit | Value | Enhancement |
|---|---|---|
| 0 | `1` | Disambiguate escape codes |
| 1 | `2` | Report event types (press `:1`, repeat `:2`, release `:3`) |
| 2 | `4` | Report alternate keys (shifted / base layout) |
| 3 | `8` | Report all keys as escape codes |
| 4 | `16` | Report associated text |

---

## DCS Sequences (`src/vt/dcs.fol`, `src/vt/sixel.fol`, `src/vt/regis.fol`)

| DCS Sequence | Protocol | Behavior |
|---|---|---|
| `DCS + q <hex-names> ST` | `XTGETTCAP` | Queries terminfo capabilities (`TN`, `RGB`, `Tc`, `Smulx`, `Setulc`, `colors`, etc.); replies `DCS 1+r <name>=<hex> ST` or `0+r` |
| `DCS $ q <Pt> ST` | `DECRQSS` | Reports active SGR (`m`), `DECSTBM` (`r`), `DECSLRM` (`s`), `DECSCUSR` (` q`), `DECSCA` (`"q`), `DECSACE` (`*x`) |
| `DCS @term-cmd ... ST` | Internal command channel | Host-defined command hook |
| `DCS P1 ; P2 ; P3 q ... ST` | **Sixel Graphics** | Decodes up to `4096x4096` images into Kitty storage; supports RGB (`2;r;g;b`) and VT340 HLS (`1;h;l;s`) palettes, RLE repeats (`!count ch`), CR (`$`), NL (`-`), raster attributes (`"Pan;Pad;Ph;Pv`), and `?80`/`?8452` cursor placement |
| `DCS [0-9;]* p ... ST` | **ReGIS Vector Graphics** | Compiles up to 256 primitives (`S` screen, `W` write, `P` position, `V` vector, `C` curve/circle/arc, `T` text, `F` filled polygon) plus macrographs (`@:<A..Z>...@`, max recursion depth 8) directly into `canvas_main`/`canvas_alt` with `regis_` IDs |

---

## Standard OSC Sequences (`src/osc/lib.fol`, `src/vt/osc_dispatch.fol`)

| OSC | Protocol | Details |
|---|---|---|
| `0`, `2` | Window Title | Sets window title (`0` also icon title); emits `EVENT_TITLE` |
| `4`, `104` | Indexed Palette | `4;idx;spec` sets/queries (`?`) ANSI/256 color `idx`; `104[;idx]` resets |
| `7` | Working Directory | `7;file://host/path`; `Session` decodes `%XX` escapes and updates `cwd()` |
| `8` | Explicit Hyperlinks | `8;params;uri` (`id=` parameter groups spans across cells/lines); empty URI closes link |
| `9;4` | Progress Bar | `9;4;state;value` (`0` hidden, `1` normal, `2` error, `3` indeterminate, `4` paused; `0..100`) |
| `9`, `99`, `777` | Desktop Notifications | iTerm2 `9;msg`, Kitty `99;meta;payload` (chunked `d=0/1`, `p=title/body`, `i=id`), urxvt `777;notify;title;body` |
| `10`–`19`, `110`–`119` | Dynamic Colors | Query (`?`), set, or reset (`110..119`) foreground (`10`), background (`11`), cursor (`12`), highlight bg (`17`), highlight fg (`19`) |
| `21` | Kitty Color Protocol | Batch key-value color get/set (`foreground`, `background`, `cursor`, `selection_foreground`, `selection_background`, `color0..255`) |
| `22` | Pointer Shapes | CSS/XCursor shape stack (`22;>name` push, `22;<` pop, `22;name` set, `22;?name` query); emits `EVENT_POINTER_SHAPE` |
| `52` | Clipboard | `52;sel;b64` (`c` clipboard, `p` primary) and `52;sel;?` query, gated by configurable read/write policies (`allow`, `deny`, `ask`) |
| `66` | Kitty Text Sizing | Scales cell runs horizontally/vertically (`s=1..7`, `w=`, `n=`, `d=`, `v=`, `h=`) rendered via Slug GPU curves or sized CPU rasterization |
| `72` | Drag & Drop | Drag-and-drop initiation/target metadata |
| `133` | Semantic Shell Marks | FinalTerm/FTCS marks: `133;A` prompt start, `B` prompt end / command start, `C` command executed, `D[;exit]` command finished |
| `1337` | iTerm2 Extensions | `SetUserVar=key=b64val` (stored on `Screen`) and `File=name=...;inline=1:<b64>` inline image decoding into Kitty/MediaStore |
| `5113` | File Transfer | Kitty file transfer protocol hook |
| `5522` | Rich Clipboard | Multi-MIME clipboard read/write (`type=read/write/rlist/wdata`, chunked base64) |
| `7501` | Program Status | Structured program status metadata |
| `30001`, `30101` | Kitty Color Stack | Push (`30001`) and pop (`30101`) full dynamic color + palette state |

---

## Kitty Graphics Protocol (`APC G ... ST`, `src/kitty/`)

Full implementation of the Kitty graphics protocol inside `src/kitty/lib.fol` and `src/kitty/place.fol`:

- **Actions (`a=`)**:
  - `t` — transmit image data only
  - `T` — transmit and immediately place
  - `q` — query support (replies `OK` without storing)
  - `p` — display/place previously transmitted image
  - `d` — delete images/placements (`d=a/A/i/I/n/N/p/P/c/C/x/X/y/Y/z/Z/r/R/f/F`)
  - `f` — transmit animation frame
  - `a` — control animation state (`s=1` stop, `2` loading, `3` loop, `r=`, `v=`, `z=` gap ms, `c=` target frame)
  - `c` — compose rectangle from one animation frame onto another
- **Formats & Compression**:
  - `f=24` (RGB), `f=32` (RGBA), `f=100` (PNG)
  - `o=z` (zlib decompression via `lt_zlib`)
  - Chunked transfers (`m=1` more chunks, `m=0` final chunk) decoded with SIMD Base64 (`src/kitty/b64_simd.asm`)
- **Transmission Mediums (`t=`)**: `d` (direct inline), `f` (file path), `t` (temp file, unlinked after read), `s` (POSIX shared memory object).
- **Memory Quota**: `KITTY_MAX_BYTES = 335544320` (320 MiB) enforced with LRU eviction.
- **Z-Index Tiers (`z=`)**:
  - `z < -1073741824` (`-2^30`): Tier 0 — drawn beneath cell backgrounds
  - `-2^30 <= z < 0`: Tier 1 — drawn above cell backgrounds, beneath text glyphs
  - `z >= 0`: Tier 2 — drawn above text glyphs
- **Relative Placements**: `P=` / `Q=` parent image/placement anchoring with horizontal/vertical cell offsets (`H=`, `V=`), resolved up to chain depth 8 with cycle detection.
- **Unicode Placeholders (`U+10EEEE`)**: Supports virtual placements (`U=1`) referenced by `U+10EEEE` cells carrying image ID in foreground color, placement ID in underline color, and row/column diacritics (`src/kitty/place.fol`).
