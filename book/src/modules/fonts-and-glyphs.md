# Fonts, Shaping, COLRv1, Slug & Sprites (`pfont`, `font`, `colrv1`, `slug`, `sprites`)

`libterm` layers five modules to cover glyph discovery, shaping, rasterization, GPU vector curves, analytical terminal graphics, and headless fallback:

| Module | Path | Role |
|---|---|---|
| `pfont` | `src/pfont/` | Primary font engine wrapping `libbuzz` (FreeType2 + Fontconfig + HarfBuzz 8-tier fallback) plus direct `lt_ft2` extensions for variable axes, COLRv1 paint evaluation, LCD subpixel filtering, and vector outline extraction |
| `colrv1` | `src/colrv1/` | Pure-FOL SFNT/TTC table extractor and OpenType `COLR` v1 / `CPAL` / `fvar` parser, gradient evaluator, and Porter-Duff / separable blend compositor |
| `slug` | `src/slug/` | Public-domain Slug GPU Bezier vector glyph compiler (em-space quadratic decomposition, 8x8 horizontal/vertical acceleration bands, `RGBA32F` curve texture + `RG16UI` band texture packing) |
| `sprites` | `src/sprites/` | Analytical pixel-exact rasterizer and GPU shader encoder for Box Drawing, Block Elements, Braille, Powerline, FiraCode progress bars, sextants, and octants |
| `font` | `src/font/` | Zero-dependency pure-FOL 8x16 `BitmapFont` fallback used by both CPU and GPU renderers when no system font is installed |

---

## Primary Font Engine (`pfont`)

`pfont::FontFace` wraps `libbuzz`'s `bfontdb::FontSystem` (8-tier fallback: primary -> style override -> symbol map -> bold/italic/bold-italic -> Fontconfig matched fallbacks -> system emoji/symbol fallbacks) and `bshape::Shaper` (HarfBuzz shaping), paired with an internal `FtExtStore` (`src/pfont/ft_ext.fol`) bound to `lt_ft2` (`freetype2`: `freetype.h`, `ftmm.h`, `ftlcdfil.h`, `ftoutln.h`).

### Rasterization Result & Constants

```fol
con[exp] GLYPH_NONE:  int = 0;
con[exp] GLYPH_MONO:  int = 1;  // 1 byte/px grayscale alpha
con[exp] GLYPH_COLOR: int = 2;  // 4 bytes/px RGBA8 (CBDT/CBLC, SBIX, or COLRv1)
con[exp] GLYPH_LCD:   int = 3;  // 4 bytes/px RGB subpixel coverage + average alpha
con[exp] MAX_LIGATURE_SPAN: int = 8;

typ[exp] RasterResult: rec = {
    kind: int,       // GLYPH_NONE, GLYPH_MONO, GLYPH_COLOR, or GLYPH_LCD
    mono: vec[u8],   // width * height coverage bytes when kind == GLYPH_MONO
    rgba: vec[u8],   // width * height * 4 bytes when kind == GLYPH_COLOR or GLYPH_LCD
};
```

> **Note on Slug vector glyphs**: GPU Slug vector curves are not returned inside `RasterResult`; instead, `pfont::extract_slug_outline` produces a `slug::SlugOutline` directly from FreeType's unscaled outline (`FT_LOAD_NO_SCALE | FT_LOAD_NO_BITMAP`), which `gpu` compiles and uploads into its dedicated Slug curve/band textures.

### Lifecycle & Configuration

```fol
pro[exp] open(family: str, px_size: int): FontFace
pro[exp] close(f[mut, bor]: FontFace): non
pro[exp] set_size(f[mut, bor]: FontFace, px_size: int): int           // clamped to 8..256 px
pro[exp] set_size_pt(f[mut, bor]: FontFace, pt_x10: int, dpi: int): int
pro[exp] set_family(f[mut, bor]: FontFace, family: str): int
pro[exp] set_style_fonts(f[mut, bor]: FontFace, bold: str, italic: str, bold_italic: str): non
pro[exp] set_force_ltr(f[mut, bor]: FontFace, force: bol): non
pro[exp] set_raster_opts(f[mut, bor]: FontFace, antialias_mode: int, hint_mode: int, stem_darkening: bol): non
pro[exp] set_features(f[mut, bor]: FontFace, features: str): non       // e.g. "calt=1,liga=1,ss01=1"
pro[exp] set_variations(f[mut, bor]: FontFace, variations: str): non   // e.g. "wght=500,opsz=14"
pro[exp] set_symbol_map(f[mut, bor]: FontFace, symbol_map: str, narrow_symbols: str): non
pro[exp] set_adjust(f[mut, bor]: FontFace, cw_delta: int, ch_delta: int, baseline_delta: int): int
```

Inspection helpers:

| Procedure | Returns | Purpose |
|---|---|---|
| `cell_w(f)` / `cell_h(f)` / `px_size(f)` | `int` | Active cell width, cell height, and nominal pixel size |
| `has_harfbuzz(f)` | `bol` | Whether HarfBuzz shaping is active |
| `has_custom_features(f)` | `bol` | Whether custom OpenType features are configured |
| `has_narrow_cell_adjust(f)` / `is_narrow_symbol(f, cp)` / `narrow_symbol_width(f, cp)` | `bol` / `int` | Symbol-map and narrow-symbol width overrides |
| `primary_has_cp(f, cp)` | `bol` | Checks whether the primary face directly covers `cp` |
| `debug_face(f, cp, style)` | `str` | Human-readable face/path diagnostic for a codepoint |
| `list_families()` | `vec[str]` | Installed font family names via Fontconfig |

### Rasterization & Shaping Entry Points

```fol
pro[exp] rasterize_cell_subpx(f[mut, bor]: FontFace, cp: int, style: int, span: int, subpx_phase: int): RasterResult
pro[exp] rasterize_cell(f[mut, bor]: FontFace, cp: int, style: int, span: int): RasterResult
pro[exp] rasterize_cell_overflow(f[mut, bor]: FontFace, cp: int, style: int, span: int): RasterResult
pro[exp] rasterize_u8(f[mut, bor]: FontFace, cp: int, style: int): vec[u8]
pro[exp] rasterize(f[mut, bor]: FontFace, cp: int, style: int): vec[int]
pro[exp] shape_run(f[mut, bor]: FontFace, cps[bor]: vec[int], style: int): vec[ShapedGlyph]
pro[exp] rasterize_shaped_cell(f[mut, bor]: FontFace, sg: ShapedGlyph, style: int): RasterResult
pro[exp] rasterize_shaped_u8(f[mut, bor]: FontFace, sg: ShapedGlyph, style: int): vec[u8]
pro[exp] rasterize_cluster(f[mut, bor]: FontFace, cps[bor]: vec[int], style: int, span: int): RasterResult
pro[exp] rasterize_sized_rgba(f[mut, bor]: FontFace, cp: int, style: int, target_w: int, target_h: int): RasterResult
pro[exp] extract_slug_outline(f[mut, bor]: FontFace, cp: int, style: int): slug::SlugOutline
```

`style` bitmask: bit `0` = bold, bit `1` = italic (`0` regular, `1` bold, `2` italic, `3` bold-italic).

### FreeType2 Extensions (`src/pfont/ft_ext.fol`)

`FtExtStore` handles capabilities that require raw FreeType face handles beyond `libbuzz`'s default rasterizer:

- **Variable Axes (`ftmm.h`)**: Reads `fvar` via `colrv1::sfnt_extract_table`, computes 16.16 fixed design coordinates with `colrv1::resolve_var_coords` (automatic `opsz` from point size, bold `wght`, italic `ital`/`slnt`, and user overrides from `set_variations`), and applies them with `FT_Set_Var_Design_Coordinates`.
- **4-Phase Subpixel Translation**: Translates outlines in 26.6 fixed-point coordinates (`subpx_phase * 16`, i.e., `0`, `0.25`, `0.50`, `0.75` px) via `FT_Outline_Translate` for smooth fractional positioning.
- **LCD Subpixel Filtering**: Configures `FT_Library_SetLcdFilter` when `GLYPH_LCD` antialiasing is enabled.
- **Overflow Rasterization**: `ft_ext_try_overflow` renders double-width (`2 * cell_w`) bitmaps for glyphs (such as overhanging italics or wide Nerd Font symbols) whose advance/bearing exceeds a single cell.
- **COLRv1 Recursive Evaluation**: Extracts `COLR` and `CPAL` tables from the underlying font file and evaluates paint trees up to recursion depth 32 (`ft_ext_eval_colr_paint`), rasterizing each leaf glyph mask with FreeType and compositing with `colrv1`.
- **Outline Extraction (`ftoutln.h`)**: Loads glyphs with `FT_LOAD_NO_SCALE | FT_LOAD_NO_BITMAP` (up to 8,192 contour points) and hands raw FreeType contours, tags, and `units_per_EM` directly to `slug::decompose_ft_contour`.

---

## COLRv1 Vector Color Glyphs (`colrv1`)

`src/colrv1/lib.fol` is a pure-FOL OpenType `COLR` v1 + `CPAL` + `fvar` engine. It requires no external SVG or Skia runtime.

### Table Extraction & Parsing

- `sfnt_extract_table(font_bytes, face_index, tag)` — Reads standalone SFNT (`\x00\x01\x00\x00`, `OTTO`) and TrueType Collection (`ttcf`) containers by 4-byte table tag (`"COLR"`, `"CPAL"`, `"fvar"`).
- `parse_fvar(data)` / `resolve_var_coords(fvar, pt_size, is_bold, is_italic, user_axes)` — Resolves variable font axes to 16.16 fixed coordinates.
- `parse_cpal(data, prefer_dark)` — Parses palette entries and selects a dark-background palette when `prefer_dark` is true and the font exposes `CPAL` v1 palette type flags.
- `parse_colr_header(data)` / `colr_find_base_glyph(data, hdr, glyph_id)` — Binary-searches the `COLR` v1 `BaseGlyphList` for a glyph's root paint offset.

### Supported Paint Formats & Compositing

| Category | Paint Formats |
|---|---|
| Solid fills | `PAINT_SOLID` (2), `PAINT_VAR_SOLID` (3) |
| Gradients | `PAINT_LINEAR_GRADIENT` (4), `PAINT_RADIAL_GRADIENT` (6), `PAINT_SWEEP_GRADIENT` (8) with `EXTEND_PAD`, `EXTEND_REPEAT`, `EXTEND_REFLECT` |
| Layer & glyph refs | `PAINT_COLR_LAYERS` (1), `PAINT_GLYPH` (10), `PAINT_COLR_GLYPH` (11) |
| Affine transforms | `PAINT_TRANSFORM` (12), `PAINT_TRANSLATE` (14), `PAINT_SCALE` (16), `PAINT_SCALE_UNIFORM` (20) + 2x3 affine matrix composition |
| Compositing | `PAINT_COMPOSITE` (32): Porter-Duff (`CLEAR`, `SRC`, `DEST`, `SRC_OVER`, `DEST_OVER`, `SRC_IN`, `DEST_IN`, `SRC_OUT`, `DEST_OUT`, `SRC_ATOP`, `DEST_ATOP`, `XOR`, `PLUS`) and separable blend modes (`SCREEN`, `OVERLAY`, `DARKEN`, `LIGHTEN`, `MULTIPLY`) |

---

## Slug GPU Bezier Vector Glyphs (`slug`)

`src/slug/lib.fol` implements the public-domain Slug algorithm (Eric Lengyel) for resolution-independent GPU glyph rendering, paired with the GLES 3.0 fragment evaluator in `src/gpu/slug.fol`.

### Pipeline

1. **Contour Decomposition (`decompose_ft_contour`)**:
   - Converts TrueType on-curve/off-curve quadratic B-splines (including implied midpoints between consecutive off-curve points) directly into `QuadCurve { p1x, p1y, p2x, p2y, p3x, p3y }`.
   - Converts CFF/OpenType cubic Bezier segments into two quadratics via midpoint subdivision.
2. **Bounding Box (`finalize_slug_outline`)**: Computes em-space `[min_x, min_y, max_x, max_y]` and records `units_per_em`.
3. **Band Compilation (`compile_slug_glyph`)**:
   - Partitions the glyph bbox into `SLUG_H_BANDS = 8` horizontal bands and `SLUG_V_BANDS = 8` vertical bands.
   - Sorts curves descending by `max_x` (horizontal bands) and `max_y` (vertical bands) for early ray-exit in the fragment shader.
   - Packs geometry into two GPU textures:
     - **Curve texture** (`1024x256` `GL_RGBA32F`): 2 texels per `QuadCurve` (`(p1x, p1y, p2x, p2y)` and `(p3x, p3y, 0, 0)`).
     - **Band texture** (`1024x256` `GL_RG16UI`): band headers `(curve_count, list_offset)` followed by curve coordinate pointers.
4. **GPU Fragment Evaluation (`src/gpu/slug.fol`)**:
   - Evaluates exact quadratic roots along horizontal and vertical rays using the `0x2E74` root-eligibility bitmask, scaled by screen-space `fwidth` derivatives for sharp anti-aliasing at arbitrary zoom levels (including OSC 66 sized text).
5. **CPU Verification (`eval_slug_winding_cpu`)**: Reference winding evaluator used in tests to verify band compilation independently of the GPU.

---

## Analytical Pixel-Exact Sprites (`sprites`)

Box-drawing characters, powerline arrows, and mosaic blocks rasterized through fonts frequently suffer from subpixel seams, misaligned junctions, or stroke-weight mismatch across fonts. `src/sprites/` (`lib.fol`, `box.fol`, `ext.fol`) renders them mathematically on exact pixel grids for both CPU and GPU paths — delegating standard blocks (`U+2580..U+259F`), sextants (`U+1FB00..U+1FB3B`), core Powerline (`U+E0B0..U+E0BF`), and FiraCode progress (`U+EE00..U+EE0B`) to `libbuzz/sprites`, while retaining `libterm`-specific scaled box drawing, wedges, Unicode skip-table octants, Braille, Powerline extras, and analytical GPU shader encoding.

### API

```fol
fun[exp] sprite_has(cp: int): bol
pro[exp] sprite_rasterize_u8(cp: int, w: int, h: int): vec[u8]
pro[exp] sprite_rasterize_u8_scaled(
    cp: int, w: int, h: int,
    thin_x10: int, norm_x10: int, thick_x10: int,
): vec[u8]
fun[exp] analytical_encode(cp: int): int
```

`analytical_encode(cp)` packs a glyph descriptor as `(kind << 24) | data` (`0` if unsupported) so the GLES3 cell fragment shader can evaluate crisp vector coverage directly in-shader without consuming atlas space:

| Kind | Value | Coverage |
|---|---|---|
| Box arms | `1` | Straight/junction/double/heavy box drawing (`U+2500..U+257F`) |
| Special box | `2` | Rounded corners (`╭╮╯╰`), dashed/diagonal box variants |
| Blocks | `3` | Full/fractional/quadrant/shade blocks (`U+2580..U+259F`) |
| Sextants | `4` | Symbols for Legacy Computing 2x3 sextants (`U+1FB00..U+1FB3B`) |
| Octants | `5` | 2x4 octant blocks (`U+1CD00..U+1CDE5`) |
| Braille | `6` | 8-dot Braille patterns (`U+2800..U+28FF`) |
| Powerline | `7` | Powerline triangles, chevrons, semicircles, flames (`U+E0B0..U+E0C7`, `U+E0D2..U+E0D7`) |

Additional CPU/atlas sprite ranges handled by `sprite_rasterize_u8`:

- **Geometric Shapes**: `U+25C9..U+25E5` (circles, triangles, half-filled shapes)
- **FiraCode Progress & Spinners**: `U+EE00..U+EE0B`
- **Legacy Computing Wedges & Borders**: `U+1FB3C..U+1FBEF`
- **Legacy Computing Supplement**: `U+1CC1B..U+1CEAF`

---

## Built-In Pure-FOL Bitmap Fallback (`font`)

`src/font/lib.fol` embeds a zero-dependency 8x16 monospace bitmap font (`FONT_W = 8`, `FONT_H = 16`):

```fol
con[exp] FONT_W: int = 8;
con[exp] FONT_H: int = 16;

typ[exp] BitmapFont: rec = { cell_w: int, cell_h: int, ... };

fun[exp] new_bitmap_font(): BitmapFont
fun[exp] (BitmapFont[bor])glyph_alpha(cp: int, bold: bol): vec[int]
fun[exp] box_alpha_sized(cp: int, w: int, h: int): vec[int]
```

- Covers printable ASCII `U+0020..U+007E`, renders a crisp replacement box for unmapped codepoints, synthesizes bold via horizontal 1-pixel smear (`bits | (bits >> 1)`), and generates cell-sized box/block glyphs for `U+2500..U+259F` via `box_alpha_sized`.
- Used automatically in **both** rendering paths whenever `pfont::open` fails or the caller passes a closed `FontFace` (`has_face = false`):
  - **CPU path**: `render::build_atlas_fallback`, `render::render_screen_rgba_media`, and `render::draw_screen_mmap`.
  - **GPU atlas path**: `rasterize_bitmap_fallback_u8` in `src/gpu/atlas.fol` populates the GLES3 monochrome atlas with scaled 8x16 bitmaps so embedded GLES3 rendering works even in minimal containers without Fontconfig or TrueType fonts installed.
