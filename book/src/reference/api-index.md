# Complete API & Module Index

`src/lib.fol` exports `VERSION: str = "0.1.0"` and re-exports all **16 top-level modules**. Four additional nested sub-modules live beneath `app/` and `input/`, plus native C-library binding helpers in `binds.fol`.

---

## Build Bindings (`binds.fol`)

| Procedure | C-Import Aliases Bound | Target Use Case |
|---|---|---|
| `attach_render(app)` | `lt_zlib`, `lt_tjpeg`, `lt_gl`, `lt_ft2` | Embedded GLES3 hosts (`surf`) and headless/CPU renderers |
| `attach_dmabuf(app)` | `lt_drmcore`, `lt_gbm`, `lt_egl` | Standalone surfaceless Mesa EGL / GBM / DRM scanout |
| `attach(app)` | Calls both `attach_render` and `attach_dmabuf` | Standalone terminals (`term`) and full test suites |

---

## Top-Level Modules (`src/lib.fol`)

### 1. `app` (`src/app/lib.fol`, `src/app/ui_theme.fol`)
Configuration model, default themes, and UIKit theme presets.
- **Types**: `Config`, `VisualConfig`, `UiTheme`, `UiPalette`
- **Constants**: `PROG_BAR_HIDDEN`, `PROG_BAR_TOP`, `PROG_BAR_BOTTOM`, theme preset IDs (`pixel`, `tsugumori`, `material`)
- **Procs**: `default_config()`, `resolve_ui_theme(...)`

### 2. `vt` (`src/vt/`)
Core VT500 parser, screen grid, scrollback, modes, SGR, CSI/DCS/OSC dispatch, Sixel, ReGIS, and OSC 44xxx state engines.
- **Types**: `Screen`, `Cell`, `ResolvedLayerPass`, `LayerState`, `CanvasState`, `LifecycleState`, `ToneState`, `BorderState`, `SliceState`, `StretchState`, `NsPaletteState`
- **Constants**: `FLAG_BOLD`, `FLAG_FAINT`, `FLAG_ITALIC`, `FLAG_UNDERLINE`, `FLAG_BLINK`, `FLAG_INVERSE`, `FLAG_HIDDEN`, `FLAG_STRIKE`, `FLAG_WIDE_LEAD`, `FLAG_WIDE_TAIL`, `CELL_QUERY_OFF`, `CELL_QUERY_STYLE`, `CELL_QUERY_FULL`
- **Procs**: `new_screen(cols, rows)`, `feed`, `feed_bytes`, `resize`, `clear_dirty`, `row_dirty`, `take_reply`, `take_gfx_ops`, `take_title`, `take_cwd`, `take_pointer_shape`, `set_palette`, `apply_palette`, `char_width`, `blank_cell`, `grid_cell_unpack`, `osc_uikit_active`, `osc_menu_active`, `osc_toasts_active`, `osc_popover_active`, `osc_pills_active`

### 3. `osc` (`src/osc/`)
Zero-allocation parsers for standard OSCs and the full OSC 44xxx extension suite.
- **Constants**: `TERM_EXT_OSC_SPEC`, OSC numeric IDs (`44000`–`44800`)
- **Types / Parsers**: `OscMsg`, `CanvasCmd`, `LayerShaderCmd`, `MenuCmd`, `ToastCmd`, `PopoverCmd`, `PillCmd`, `UiKitCmd`, `GestureCmd`, `parse_osc`, `parse_ext_osc`

### 4. `kitty` (`src/kitty/`)
Kitty Graphics Protocol command parser, placement resolver, animation scheduler, and `U+10EEEE` Unicode placeholder decoder.
- **Constants**: `KITTY_MAX_BYTES` (`335544320`), `KITTY_Z_BG_ABS`, `GFX_OP_UPLOAD_FRAME`, `GFX_OP_DELETE_IMAGE`, `GFX_OP_DELETE_FRAMES`, `GFX_OP_COMPOSE_FRAME`
- **Types**: `KittyState`, `KittyGfxOp`, `KittyResolvedDraw`
- **Procs**: `new_kitty_state`, `handle_apc`, `resolve_draws`, `clip_draw_to_viewport`, `decode_placeholder_diacritic`

### 5. `input` (`src/input/lib.fol`)
Keyboard, Kitty keyboard protocol (`CSI u`), `modifyOtherKeys`, mouse (X10/UTF-8/SGR/urxvt/SGR-pixels), focus, and bracketed paste encoders.
- **Constants**: Modifier bitmasks (`MOD_SHIFT`, `MOD_ALT`, `MOD_CTRL`, `MOD_SUPER`), key action constants (`KEY_PRESS`, `KEY_REPEAT`, `KEY_RELEASE`)
- **Procs**: `encode_key`, `encode_key_kitty`, `encode_mouse`, `encode_paste`, `encode_focus`, `encode_inband_resize`

### 6. `proc` (`src/proc/lib.fol`)
Linux `/proc` inspection for foreground process groups, working directory tracking, and child process queries.
- **Procs**: `fg_pid(pty_fd)`, `pid_cwd(pid)`, `pid_comm(pid)`, `pid_cmdline(pid)`

### 7. `session` (`src/session/lib.fol`)
High-level PTY + `vt::Screen` lifecycle controller with non-blocking I/O, timers, and typed event queue.
- **Types**: `Session`, `SessionOpts`, `SessionEvent`
- **Constants**: `SYNC_TIMEOUT_MS` (`250`), `EVENT_TITLE`, `EVENT_CWD`, `EVENT_BELL`, `EVENT_OPEN_URL`, `EVENT_CLIPBOARD_WRITE`, `EVENT_CLIPBOARD_READ`, `EVENT_POINTER_SHAPE`, `EVENT_PROGRESS`, `EVENT_NOTIFY`, `EVENT_CHILD_EXIT`, `EVENT_UIKIT_ACTION`
- **Procs**: `default_opts`, `spawn`, `pty_fd`, `poll_read`, `write_pty`, `resize`, `tick`, `next_tick_ms`, `drain_events`, `send_key`, `send_key_ex`, `send_mouse`, `send_mouse_ex`, `send_paste`, `send_focus`, `reply_clipboard`, `apply_palette`, `cwd`, `title`, `is_alive`, `close`, `mods_from_xkb`, `button_from_x11`

### 8. `font` (`src/font/lib.fol`)
Zero-dependency 8x16 monospace bitmap fallback font.
- **Constants**: `FONT_W` (`8`), `FONT_H` (`16`)
- **Types**: `BitmapFont`
- **Procs**: `new_bitmap_font`, `(BitmapFont)glyph_alpha`, `box_alpha_sized`

### 9. `sprites` (`src/sprites/`)
Analytical pixel-exact terminal symbols and GPU shader encoding.
- **Procs**: `sprite_has(cp)`, `sprite_rasterize_u8(cp, w, h)`, `sprite_rasterize_u8_scaled(cp, w, h, thin_x10, norm_x10, thick_x10)`, `analytical_encode(cp)`

### 10. `slug` (`src/slug/lib.fol`)
Public-domain Slug GPU quadratic Bezier outline compiler and CPU winding verifier.
- **Constants**: `SLUG_H_BANDS` (`8`), `SLUG_V_BANDS` (`8`)
- **Types**: `QuadCurve`, `SlugOutline`, `SlugCompiled`
- **Procs**: `decompose_ft_contour`, `finalize_slug_outline`, `compile_slug_glyph`, `eval_slug_winding_cpu`

### 11. `colrv1` (`src/colrv1/lib.fol`)
Pure-FOL SFNT/TTC table extractor and OpenType `COLR` v1 / `CPAL` / `fvar` engine.
- **Constants**: `PAINT_COLR_LAYERS`, `PAINT_SOLID`, `PAINT_VAR_SOLID`, `PAINT_LINEAR_GRADIENT`, `PAINT_RADIAL_GRADIENT`, `PAINT_SWEEP_GRADIENT`, `PAINT_GLYPH`, `PAINT_COLR_GLYPH`, `PAINT_TRANSFORM`, `PAINT_TRANSLATE`, `PAINT_SCALE`, `PAINT_SCALE_UNIFORM`, `PAINT_COMPOSITE`, `EXTEND_PAD`, `EXTEND_REPEAT`, `EXTEND_REFLECT`
- **Procs**: `sfnt_extract_table`, `parse_fvar`, `resolve_var_coords`, `parse_cpal`, `parse_colr_header`, `colr_find_base_glyph`

### 12. `media` (`src/media/lib.fol`, `src/media/png_simd.asm`)
Kitty/Sixel decoded RGBA8/RGB8 frame store with SSE2/AVX2 SIMD PNG unfiltering and compositing.
- **Constants**: `MEDIA_MAX_DIM` (`16384`), `MEDIA_MAX_BYTES` (`335544320`), `MEDIA_MAX_FRAMES` (`4096`)
- **Types**: `MediaStore`, `MediaImage`, `MediaFrame`
- **Procs**: `new_media_store`, `find_image_idx`, `has_frame`, `frame_width`, `frame_height`, `upload_root_raw`, `upload_rgba`, `upload_rgba_ex`, `compose_frame`, `delete_image`, `delete_frames`, `clear`, `simd_media_has_avx2`, `simd_png_unfilter_sse2`, `simd_png_unfilter_avx2`, `simd_blend_premul_rgba`, `simd_blend_solid_rgba_row`, `simd_copy_bytes`

### 13. `dynlib` (`src/dynlib/lib.fol`)
Runtime shared-library loader resolving `libEGL`, `libGLESv2`, `libgbm`, `libdrm`, `libz`, and `libturbojpeg` across NixOS, standard FHS, and `LD_LIBRARY_PATH`.
- **Procs**: Library open/symbol lookup helpers used internally by `gpu` and `render`.

### 14. `pfont` (`src/pfont/lib.fol`, `src/pfont/ft_ext.fol`)
Primary font system wrapping `libbuzz` + `lt_ft2` variable axes, LCD subpixel filtering, COLRv1 paint evaluation, and Slug outline extraction.
- **Constants**: `GLYPH_NONE` (`0`), `GLYPH_MONO` (`1`), `GLYPH_COLOR` (`2`), `GLYPH_LCD` (`3`), `MAX_LIGATURE_SPAN` (`8`)
- **Types**: `FontFace`, `RasterResult`, `ShapedGlyph`
- **Procs**: `open`, `close`, `set_size`, `set_size_pt`, `set_family`, `set_style_fonts`, `set_force_ltr`, `set_raster_opts`, `set_features`, `set_variations`, `set_symbol_map`, `set_adjust`, `cell_w`, `cell_h`, `px_size`, `has_harfbuzz`, `has_custom_features`, `has_narrow_cell_adjust`, `narrow_symbol_width`, `is_narrow_symbol`, `primary_has_cp`, `debug_face`, `list_families`, `rasterize_cell_subpx`, `rasterize_cell`, `rasterize_cell_overflow`, `rasterize_u8`, `rasterize`, `shape_run`, `rasterize_shaped_cell`, `rasterize_shaped_u8`, `rasterize_cluster`, `rasterize_sized_rgba`, `extract_slug_outline`

### 15. `gpu` (`src/gpu/`)
GLES 3.0+/3.1 instanced cell, Slug vector, Kitty image, layer, and post-processing renderer supporting embedded host contexts and standalone GBM/DMA-BUF/KMS scanout.
- **Types**: `GpuRenderer`, `GpuTargetPair`, `HostGlState`
- **Procs**:
  - Embedded: `open_embedded_gl`, `embedded_texture`, `embedded_fbo`, `resize_embedded_gl`, `resize`, `invalidate_grid`, `read_pixels_rgba`, `begin_host_gl_scope`, `end_host_gl_scope`, `close`
  - Standalone DMA-BUF/KMS: `open_dmabuf`, `open_dmabuf_ex`, `open_dmabuf_on_fd`, `finish`, `empty_target_pair`, `alloc_target_pair`, `resize_target_pair`, `swap_target_pair`, `free_target_pair`, `syncobj_init_pair`, `syncobj_wait_slot`, `syncobj_signal_acquire`, `dmabuf_fd`, `dmabuf_handle`, `dmabuf_stride`, `dmabuf_mod_hi`, `dmabuf_mod_lo`, `dmabuf_format`, `gpu_caps_json`
  - Draw/Effects: `begin_frame`, `end_frame`, `begin_frame_scroll_blit`, `clear_atlas`, `set_typography`, `set_software_cursor`, `set_shaders`, `set_cursor_trail`, `set_bg_image`, `draw_kitty_ex`, `kitty_evict`, `kitty_evict_extra_frames`, `read_slot_rgba`

### 16. `render` (`src/render/`)
High-level GPU, CPU RGBA8, stride-aware mmap, and PNG screenshot bridges combining `vt`, `media`, `pfont`, `font`, and `gpu`.
- **Types**: `FontAtlas`, `RgbaFrame`
- **Procs**:
  - Embedded & GPU: `render_screen_embedded_gl`, `render_screen_embedded_gl_ex`, `render_screen_gpu_media_ex`, `draw_screen_gpu_ui`, `draw_screen_gpu_ui_clipped`, `apply_font_config`, `apply_gpu_config`, `reload_gpu_font_if_changed`
  - Media sync: `sync_kitty_media`, `sync_kitty_media_cpu`, `sync_kitty_dims`
  - CPU RGBA & PNG: `render_screen_rgba`, `render_screen_rgba_media`, `encode_rgba_png`, `write_png_file`, `write_screen_png`, `write_screen_png_ft`, `write_screen_png_ft_media`, `write_screen_png_gpu_media`
  - Mmap & Atlas: `build_atlas_fallback`, `build_atlas_ft`, `load_font_atlas`, `load_font_atlas_cfg`, `draw_screen_mmap`, `draw_screen_mmap_ft`

---

## Nested Sub-Modules

| Sub-Module | Path | Role |
|---|---|---|
| `app/layout` | `src/app/layout/lib.fol` | Pane split tree (horizontal/vertical splits, focus navigation, resize ratios, zoom) |
| `app/ui` | `src/app/ui/lib.fol` | Retained host UI overlay state (`LuaUiState`, tabs, bars, custom popups) consumed by `draw_screen_gpu_ui` |
| `app/hooks` | `src/app/hooks/lib.fol` | Structured hook/event dispatch descriptors for host automation and OSC `44401` events |
| `input/gesture` | `src/input/gesture/lib.fol` | Stateful recognizer for OSC `44700` hold, tap-dance, combo, sequence, layer, wheel, stage, and prior-idle gestures |
