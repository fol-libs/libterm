# VT Engine & Screen Grid (`vt`, `osc`, `kitty`)

The `vt` module implements `libterm`'s pure-FOL VT500/UTF-8 terminal emulator (`Screen`), paired with protocol parsers in `osc` and the Kitty Graphics Protocol state machine in `kitty`.

## Core Grid Types (`Screen`, `GridCell`, `Cell`)

`Screen` stores its active and scrollback rows in compact 32-byte-class `GridCell` records and unpacks them to `Cell` on read (`grid_cell_unpack` / `cell_at`):

```fol
typ[exp] Cell: rec = {
    cp: int,          // Unicode scalar value (or base codepoint if cluster_id > 0)
    fg: int,          // 24-bit RGB foreground (0xRRGGBB)
    bg: int,          // 24-bit RGB background (0xRRGGBB)
    flags: int,       // FLAG_* attribute bitmask
    ul_color: int,    // 24-bit RGB underline color, or -1 for default (matches fg)
    cluster_id: int,  // 1-based index into Screen.cluster_off/cluster_len, or 0
    link_id: int,     // 1-based index into Screen.link_uris, or 0
    color_meta: int,  // 60-bit packed metadata (palette tags, namespace, opacity, tones, glyph xform)
};

typ[exp] GridCell: rec = {
    cp: u32,
    fg: u32,
    bg: u32,
    flags: u32,
    ul_color: i32,
    cluster_id: u16,
    link_id: u16,
    color_meta: int,
};
```

Construct a screen via `vt::new_screen(cols, rows, default_fg, default_bg)` and feed bytes through:

- `screen.feed_u8(bytes[bor]: vec[u8])` / `screen.feed_u8_n(bytes, count)` — primary high-speed byte stream entry point with SIMD ASCII run stamping, fast-path CSI SGR/cursor dispatch, and single-pass Kitty APC continuation decoding.
- `screen.feed(bytes[bor]: vec[int])` — integer-byte stream entry point.

### Cell `flags` Bitmask

| Constant | Value | Meaning |
| --- | --- | --- |
| `FLAG_BOLD` | `1` | Bold text (brightens ANSI 0–7 if `bold_is_bright`) |
| `FLAG_DIM` | `2` | Faint / dimmed foreground |
| `FLAG_ITALIC` | `4` | Italic face |
| `FLAG_UNDERLINE` | `8` | Single underline (or styled when combined with bits below) |
| `FLAG_INVERSE` | `16` | Swaps foreground and background |
| `FLAG_STRIKE` | `32` | Strikethrough |
| `FLAG_CURLY_UL` | `64` | Curly underline (`4:3`) |
| `FLAG_WIDE_LEAD` | `256` | Leading cell of a 2-column CJK/emoji glyph |
| `FLAG_WIDE_TAIL` | `512` | Trailing continuation cell of a 2-column glyph |
| `FLAG_SEARCH_MATCH` | `1024` | Highlighted search match |
| `FLAG_SEARCH_CUR` | `2048` | Active/current search match |
| `FLAG_DOUBLE_UL` | `4096` | Double underline (`4:2`) |
| `FLAG_DOTTED_UL` | `8192` | Dotted underline (`4:4`) |
| `FLAG_DASHED_UL` | `16384` | Dashed underline (`4:5`) |
| `FLAG_BLINK` | `32768` | Blinking text (`SGR 5`) |
| `FLAG_CONCEAL` | `65536` | Concealed / hidden text (`SGR 8`) |
| `FLAG_OVERLINE` | `131072` | Overline (`SGR 53`) |
| `FLAG_WIDE_SPACER` | `262144` | End-of-row spacer inserted before a wrapped wide glyph |
| `FLAG_FG_ANSI8` | `524288` | Foreground originated from ANSI 0–7 (enables `bold_is_bright`) |
| `FLAG_FG_IDX_SHIFT` / `MASK` | `20` / `7340032` | 3-bit ANSI 0–7 index stored in bits 20–22 |
| `FLAG_SIZED_TEXT` | `8388608` | Cell covered by an OSC 66 sized text span |
| `FLAG_MARK1` / `MARK2` / `MARK3` | `16777216` / `33554432` / `67108864` | Search / annotation markers |
| `FLAG_PROTECTED` | `134217728` | DECSCA character protection against selective erase (`CSI ? J/K`) |
| `GPU_FLAG_LINE_DW` / `DH_TOP` / `DH_BOT` | `268435456` / `536870912` / `1073741824` | DECDWL / DECDHL double-width & double-height line attributes injected at GPU upload |

### Packed `color_meta` Bit Layout

Every cell stores palette provenance, OSC 44100 namespace, OSC 44101 opacity, OSC 44105 dynamic tone, and OSC 44800 glyph transform inside a single 64-bit `color_meta` integer (`pack_color_meta_full` + `pack_color_meta_with_xform`):

| Bit Range | Width | Accessor | Meaning |
| --- | --- | --- | --- |
| `0..8` | 9 bits | `color_meta & 511` | `fg_tag`: `COLOR_TAG_RGB` (`0`), palette index `1..256` (ANSI `0..255`), or `COLOR_TAG_DEFAULT` (`257`) |
| `9..17` | 9 bits | `(color_meta >> 9) & 511` | `bg_tag`: `0` (RGB), `1..256` (palette), or `257` (default) |
| `18..22` | 5 bits | `color_meta_ns(meta)` | OSC 44100 palette namespace slot (`0..31`) |
| `23..29` | 7 bits | `color_meta_fg_trans(meta)` | OSC 44101 foreground transparency (`0..100`, where `0` = 100% opaque) |
| `30..36` | 7 bits | `color_meta_bg_trans(meta)` | OSC 44101 background transparency (`0..100`, where `0` = 100% opaque) |
| `37..45` | 9 bits | `color_meta_fg_tone(meta)` | OSC 44105 foreground tone (`0` = untouched, `1..256` = tone `0..255`) |
| `46..54` | 9 bits | `color_meta_bg_tone(meta)` | OSC 44105 background tone (`0` = untouched, `1..256` = tone `0..255`) |
| `55..56` | 2 bits | `color_meta_tone_mode(meta)` | Tone curve mode (e.g. `TONE_MODE_OKLAB`) |
| `57..59` | 3 bits | `color_meta_glyph_xform(meta)` | OSC 44800 glyph transform (`0..7`: none, flip H/V, rot 90/180/270, transpose, anti-diag) |

Because `fg_tag` and `bg_tag` retain palette provenance, runtime theme swaps (`apply_full_theme`, OSC 4/10/11, and OSC 44100) recolor existing scrollback and viewport cells dynamically without mutating cell storage.

## O(1) Live Ring & Hot/Cold Compressed Scrollback

### O(1) Live Row Ring

Full-screen scrolling (when `scroll_top == 0`, `scroll_bottom == rows - 1`, and full-width margins) does not `memmove` the live grid. Instead, `Screen` advances `live_head = (live_head + n) % rows`, maps logical row `r` to physical storage via `phys_row(r)`, clears only `live_used[pr]` columns via `vt_fill_cells`, and increments `lifecycle.scroll_blit_delta` so the GPU renderer can perform a hardware scroll blit. Partial-region and margin-constrained scrolls call `normalize_live_ring()` first.

### Two-Tier Hot/Cold Scrollback (`scrollback.fol`, `scrollback_cold.fol`)

Default scrollback capacity is `MAX_SCROLLBACK = 1000` (configurable up to `100,000` rows via `set_scrollback_cap(lines)`):

1. **Hot Ring (`SB_HOT_CAP = 128` rows)**: Recent scrolled-off lines remain in flat `sb_cells` (`vec[GridCell]`) ring storage for zero-decode lookup and fast Kitty unscroll (`CSI + T` -> `unscroll_rows`).
2. **Cold Archive (`ColdScrollback`, `COLD_CHUNK_ROWS = 256` rows/page)**: Rows evicted from the hot ring spill into `ColdChunk` pages. Each row is:
   - Trailing-blank trimmed against default attributes,
   - Style-deduplicated into `styles: vec[ColdStyle]`,
   - Classified with SIMD (`vt_scan_plain_ascii_cells`) to pack plain ASCII runs at **1 byte per cell** into `ascii_bytes` and run-length encode (`RLE`) repeated/non-ASCII cells,
   - Sealed into a compressed binary `slab: vec[u8]` once a page reaches 256 rows (`seal_cold_chunk`), incrementing `sealed_pages`, and recycled across ring wraparound (`recycled_pages`).
3. **Stable Page Pins (`PagePin`)**: `sb_cold.pin_at(idx, col)` and `sb_cold.resolve_pin(pin)` allow bookmarks and markers to survive eviction with O(1) page-ID arithmetic.
4. **Viewport Pinning**: When `view_offset > 0` (the user is scrolled into history), incoming output advances `view_offset` by the number of pushed rows so the viewport stays pinned on the same historical content.

## Resize Reflow & Deferred Cold Reflow (`reflow.fol`)

When the primary screen resizes (`screen.resize(new_cols, new_rows)`):

- Logical wrapped lines (rows linked by `wrapped[r] == 1`) across cold scrollback, hot scrollback, and live rows are concatenated, stripped of `FLAG_WIDE_SPACER` placeholders and trailing default blanks, and re-wrapped cleanly to `nc` columns.
- Cursor position (`cur_col`, `cur_row`, `wrap_next`), saved cursor, `view_offset`, OSC 133 `prompt_marks`, and OSC 44102 stretch rows are remapped continuously to their new line positions.
- Double-width glyphs split across column boundaries insert `FLAG_WIDE_SPACER` and wrap cleanly to the next row (or degrade gracefully when `nc < 2`).
- **Interactive Drag Resize (`resize_interactive`)**: Passes `defer_cold = true`, reflowing only the hot ring and live screen immediately while recording `sb_cold.deferred_reflow = true` and `deferred_cols`. Cold pages are reflowed on demand when the user scrolls past the hot ring or calls `flush_deferred_reflow()`.
- **Alt Screen Resize**: Preserves the main screen snapshot (`alt_cells`, `alt_cols`, `alt_rows`) and triggers `reflow_resize` automatically upon `leave_alt_screen()` if dimensions changed while in alt screen.

## Margins, Line Attributes & Alt Screen (`margins.fol`, `state.fol`)

- **Vertical & Horizontal Margins**: Supports both `DECSTBM` (`scroll_top..scroll_bottom`) and `DECLRMM` (`?69` left/right margins `margin_left..margin_right`), with `DECOM` origin mode (`origin_mode`), horizontal scrolling (`CSI Ps SP @` / `A` -> `scroll_left`/`scroll_right`), and column insert/delete (`DECIC`/`DECDC` -> `insert_cols`/`delete_cols`). Every margin-edge edit cleans up any bisected `FLAG_WIDE_LEAD`/`FLAG_WIDE_TAIL` pair.
- **Line Attributes**: Per-row `LINE_ATTR_NORMAL` (`0`), `LINE_ATTR_DECDWL` (`1`), `LINE_ATTR_DECDHL_TOP` (`2`), and `LINE_ATTR_DECDHL_BOT` (`3`) via `set_line_attr` / `vis_row_line_attr`, automatically halving effective right margin for double-width rows.
- **Alt Screen Isolation**: `enter_alt_screen()` / `leave_alt_screen()` cleanly isolate cells, wrap flags, line attributes, Kitty keyboard stack, pointer shape stack, extra cursors, OSC 66 sized text, Kitty graphics placements, and all OSC 44xxx layers/borders/slices/canvas/stretch stores.

## Grapheme Clusters & UAX #9 BiDi (`grapheme.fol`, `bidi.fol`)

### UAX #29 Extended Grapheme Clusters (`grapheme.fol`)

- `char_width(cp)` classifies control/combining/ZWJ/variation-selector codepoints (width 0), East Asian wide & default-wide emoji (width 2), and standard narrow codepoints (width 1).
- Multi-codepoint sequences (combining diacritics, VS15/VS16 presentation shifts, Fitzpatrick skin tones, ZWJ emoji sequences, regional indicator flag pairs, and keycap sequences, up to `MAX_CLUSTER_CPS = 16` codepoints per cell) are stored in pooled `cluster_cps` / `cluster_off` / `cluster_len` arrays indexed by 1-based `cell.cluster_id`, queried via `screen.cluster_cps_of(cell)` or `screen.cell_cps(col, row)`.
- Automatic compaction (`ClusterCompactor`, threshold `CLUSTER_COMPACT_THRESH = 4096`) garbage-collects dead clusters across live cells, layers, and cold scrollback chunks.

### UAX #9 Bidirectional Reordering (`bidi.fol`)

- Controlled by `screen.bidi_enabled` (default `true`).
- `bidi_reorder_cps(cps)` and `screen.row_bidi_map(view_off, row)` return a `BidiRowMap { active, para_rtl, vis_to_log, mirror }`.
- **O(N) LTR/ASCII Fast Path**: Rows containing no RTL characters (`U+0590..U+08FF`, `U+FB1D..U+FEFF`) or BiDi format controls (`U+200F`, `U+202A..U+202E`, `U+2066..U+2069`) immediately return `active = false` with zero allocations.
- **Full UAX #9 Resolution**: Resolves paragraph direction (P2/P3), explicit embeddings/overrides/isolates (`LRE`/`RLE`/`LRO`/`RLO`/`PDF`/`LRI`/`RLI`/`FSI`/`PDI`), weak types (W2–W7), paired brackets and neutrals (N0–N2), implicit levels, L2 visual reordering, and paired delimiter mirroring (`bidi_mirror_cp`).

## Selection, Export, URL Detection & Dirty Tracking

### Selection (`selection.fol`, `url_select.fol`)

- `start_selection(col, row, clicks, rect)` — supports 1-click drag, 2-click word (`select_word`, honoring `sel_word_chars`), 3-click line (`select_line`), and `Alt`-drag rectangular block selection (`rect = true`).
- `extend_selection(col, row)` and `autoscroll_drag(dir, col, lines)` — update selection across viewport edges while scrolling history.
- `is_selected(col, row)` — O(1) cell membership test.
- `selected_text()` / `selected_text_ext(trim_trailing)` — extracts scrollback-safe, wrap-aware, layer-composited UTF-8 text.

### ANSI & HTML Serialization (`export.fol`)

- `dump_viewport_ansi(include_ansi)` and `dump_scrollback_ansi(include_ansi, last_cmd_only)` — emit plain text or minimal truecolor SGR (`38;2`, `48;2`, `58;2`, `4:2..5`) transitions; `last_cmd_only = true` slices the most recent OSC 133 command block.
- `selected_html(trim_trailing, font_family)` — generates an inline-styled `<pre>` snippet for rich `text/html` clipboard copy.
- `dump_scrollback_html(last_cmd_only, font_family)` — exports a complete standalone UTF-8 HTML document with exact colors and text decorations.

### URL, Hyperlink & Prompt Navigation (`url_select.fol`)

- `url_at(col, row)` checks topmost visible layer or base cell OSC 8 `link_id` first, then scans unwrapped logical lines (up to 16 wrapped rows in each direction) via `osc::find_url_span_ex`, custom `url_opts.link_patterns` regexes, and `osc::find_file_path_span` (resolving relative paths against OSC 7 `cwd`).
- `set_hover_url(col, row, active)` updates hover underline bounds (`hover_row`, `hover_col0..hover_col1`, `hover_link_id`, `hover_url`, `hover_toast_row`) and marks only affected rows dirty.
- `record_prompt_mark()` and `jump_prompt(dir)` navigate between OSC 133 semantic prompt marks in scrollback.

### Dirty-Row Tracking (`edit.fol`, `scrollback.fol`)

- Per-row `dirty: vec[int]`, plus coarse flags `all_dirty`, `gfx_dirty`, and `lifecycle.layers_dirty`, plus monotonic counters `lifecycle.z0_gen` and `lifecycle.pal_gen` for GPU backdrop-blur and VBO caches.
- Query methods: `has_any_row_dirty()`, `has_dirty()`, and `dirty_row_range()` (returns `{ r0, r1 }` inclusive viewport row indices, or `{ -1, -1 }` when clean).
- Mutation methods: `mark_row(row)`, `mark_all_dirty()`, `mark_gfx_dirty()`, `mark_layer_dirty(is_underlay)`, and `clear_dirty()`.
