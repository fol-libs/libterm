# 3-Tier Architecture & Module Graph

`libterm` separates terminal state emulation, OS PTY lifecycle management, and GPU/CPU rendering into three strict architectural tiers rooted at `src/lib.fol` (`VERSION = "0.2.1"`). Every module is compiled under FOL's `memo` memory model with zero window-system coupling.

## 3-Tier Dependency DAG

```text
                           ┌──────────────────────────────────────────────┐
                           │                 src/lib.fol                  │
                           │    Top-level facade & VERSION ("0.2.1")      │
                           └──────────────────────┬───────────────────────┘
                                                  │
        ┌─────────────────────────────────────────┴─────────────────────────────────────────┐
        │                  TIER 3 — FONTS & GPU/CPU RENDERER (Native FFI)                   │
        │                                                                                   │
        │   render ──▶ gpu ──▶ pfont ──▶ libbuzz (ft, fc, hb)                               │
        │     │         │        └──▶ [lt_ft2]                                              │
        │     │         ├──▶ [lt_gl, lt_egl, lt_gbm, lt_drmcore]  + vbo_simd.asm            │
        │     │         ├──▶ dynlib (lazy shared-object loader)                             │
        │     │         └──▶ font, sprites, slug                                            │
        │     └──▶ [lt_zlib, lt_tjpeg], media, colrv1, app/ui                               │
        └─────────────────────────────────────────┬─────────────────────────────────────────┘
                                                  │
        ┌─────────────────────────────────────────┴─────────────────────────────────────────┐
        │                  TIER 2 — PTY SESSION MANAGER (Pure FOL + std)                    │
        │                                                                                   │
        │   session ──▶ vt, osc, input, app, proc, std::term, std::unix                     │
        └─────────────────────────────────────────┬─────────────────────────────────────────┘
                                                  │
        ┌─────────────────────────────────────────┴─────────────────────────────────────────┐
        │                TIER 1 — VT/OSC ENGINE, INPUT & PRIMITIVES (Pure FOL)              │
        │                                                                                   │
        │   vt (+ vt_simd.asm) ──▶ osc, kitty (+ b64_simd.asm), slug, app, app/hooks        │
        │                          libunic, libcolr, libregx                                │
        │   osc ──▶ libcode        media (+ png_simd.asm) ──▶ libhash                       │
        │   input (+ input/gesture) ──▶ vt, app                                             │
        │   app (+ app/layout, app/ui, app/hooks) ──▶ libunic, libcolr    proc (/proc)      │
        │   font    sprites ──▶ libbuzz/sprites    slug    colrv1                           │
        └───────────────────────────────────────────────────────────────────────────────────┘
```

## Complete Module Inventory (16 Top-Level + 4 Nested Sub-Modules)

`src/lib.fol` re-exports all 16 top-level modules directly via `use[exp]`:

| Tier | Module | Path | Sub-Modules / ASM | Responsibility |
| --- | --- | --- | --- | --- |
| 1 | `app` | `src/app/` | `app/layout`, `app/ui`, `app/hooks` | Shared `Config`, padding & grid geometry (`PadRect`, `LayoutAdjust`), declarative overlay/modal state (`LuaUiState`), zero-cost VT protocol interception hooks (`ScreenHookState`) |
| 1 | `vt` | `src/vt/` | `vt_simd.asm` | VT500/UTF-8 parser, `Screen`, `GridCell`/`Cell`, hot/cold LZ4 scrollback, resize reflow, DECLRMM/DECSTBM, UAX #29 graphemes (`libunic`), UAX #9 BiDi (`libunic`), OKLab/OKLCH tones (`libcolr`), linear-time regex (`libregx`), selection, URL detection, ANSI/HTML export, OSC 44xxx state |
| 1 | `osc` | `src/osc/` | — | Pure parsers and reply formatters for standard OSCs, `libcode` Base64 helpers, OSC 5522 clipboard, file transfer, DnD, URL/file-path scanners, and the complete OSC 44000–44800 protocol suite |
| 1 | `kitty` | `src/kitty/` | `b64_simd.asm` | Kitty Graphics Protocol (`APC G`), chunked streaming Base64 decode, placement layout, virtual placeholders (`U+10EEEE`), animation frames, and `KittyGfxOp` emission |
| 1 | `input` | `src/input/` | `input/gesture` | `MOD_*` bits, legacy/app-cursor/`modifyOtherKeys`/Kitty keyboard encoders, mouse encoders (`9`/`1000`–`1016`), paste sanitization, and the temporal `GestureEngine` |
| 1 | `proc` | `src/proc/` | — | Pure-FOL Linux `/proc` process tree walker, PTY foreground process group lookup, RSS memory accounting, and multiplexer/SSH detection |
| 1 | `font` | `src/font/` | — | Embedded 8x16 fallback bitmap font and sized box-drawing alpha generator (zero FreeType required) |
| 1 | `sprites` | `src/sprites/` | — | Analytical pixel-exact procedural rasterizers (delegating blocks, sextants, core Powerline, and FiraCode progress to `libbuzz/sprites`, retaining scaled box drawing, wedges, octants, Braille, and GPU shader encoding) |
| 1 | `slug` | `src/slug/` | — | Quadratic Bezier outline extraction and band-table packing for resolution-independent GPU vector glyph rendering |
| 1 | `colrv1` | `src/colrv1/` | — | OpenType `COLR` v1 vector color glyph paint-tree evaluator and RGBA layer rasterizer |
| 1 | `media` | `src/media/` | `png_simd.asm` | Pure-FOL `MediaStore` holding decoded RGBA8/RGB frames, alpha compositing, PNG unfiltering, and `libhash`-backed PNG CRC32/Adler32 encoding |
| 2 | `session` | `src/session/` | — | Embeddable PTY `Session` manager: `open_headless`, `spawn`, `pty_fd`, non-blocking `out_buf`, bounded reads, input adapters, `tick`/`next_tick_ms`, and `HostEvent` queue |
| 3 | `dynlib` | `src/dynlib/` | — | Runtime shared-library path resolver and lazy loader for `lt_egl`, `lt_gl`, `lt_gbm`, `lt_drmcore`, `lt_zlib`, and `lt_tjpeg` |
| 3 | `pfont` | `src/pfont/` | — | Adapter over `libbuzz` (`fontdb`, `shape`, `raster`, `metrics`, `spec`) plus direct `lt_ft2` outline access for Slug and variable axes |
| 3 | `gpu` | `src/gpu/` | `vbo_simd.asm` | GLES3/EGL/GBM renderer (`GpuRenderer`), embedded GL context state save/restore, double-buffered DMA-BUF slots, instanced & compute passes, glyph atlases, custom shaders, backdrop blur |
| 3 | `render` | `src/render/` | — | High-level `Screen` render bridges: embedded GLES3 (`render_screen_embedded_gl`), full GPU UI pipeline (`draw_screen_gpu_ui_clipped`), CPU RGBA8 rasterizer (`render_screen_rgba`), and PNG export |

### Nested Sub-Modules

- **`app/layout`** (`src/app/layout/lib.fol`): `LayoutAdjust`, `AdjustedGrid`, and `amortize_axis` for padding amortization, cell/pixel insets, and resize hysteresis.
- **`app/ui`** (`src/app/ui/lib.fol`): Data-only records (`LuaUiState`, `LuaOverlay`, `LuaToast`, `LuaModal`, `InfoOverlay`) rendered by `render` with zero Lua runtime dependency.
- **`app/hooks`** (`src/app/hooks/lib.fol`): Bitmask-gated protocol hooks (`HOOK_OSC`, `HOOK_DCS`, `HOOK_APC`, `HOOK_CSI`, `HOOK_OUTPUT`, `HOOK_BELL`) with zero overhead when `mask == HOOK_NONE`.
- **`input/gesture`** (`src/input/gesture/`): Deterministic temporal gesture engine (`GestureEngine`) with 256-bit evdev fast-path bitmap, hold/tap-hold/tap-dance/combo/bare-mod/sequence recognition, layered keymaps, and timed macros.

## `lt_*` C-Import Isolation Strategy

All direct C FFI bindings live exclusively in `binds.fol` and are split into two composable helper procedures:

- `attach_render(app)` attaches `lt_zlib`, `lt_tjpeg`, `lt_gl`, and `lt_ft2`.
- `attach_dmabuf(app)` attaches `lt_drmcore`, `lt_gbm`, and `lt_egl`.
- `attach(app)` calls both.

Every import uses:
1. A collision-free `lt_*` package alias so host embedders keep their own `gl`, `egl`, `gbm`, and `drm` aliases untouched.
2. `provider_kind = "dynamic"` so shared objects are resolved at runtime rather than forcing static link dependencies.
3. Explicit handle lifecycles (`TjHandle`, `Ft2Library`, `Ft2Face`, `GbmDev`, `GbmBo`, `EglObj`) and buffer/slice read/write annotations checked by FOL's compiler.

## x86-64 AVX2 / SSE2 SIMD Kernels

Four System V AMD64 `.asm` files accelerate hot inner loops without external C intrinsics. Each file caches a one-time `CPUID` (leaf 1 OSXSAVE+AVX, `XGETBV` XCR0[2:1], leaf 7 EBX bit 5) check and falls back cleanly to SSE2/scalar on older x86-64 CPUs:

| Kernel File | Module | Key Exported Routines | Accelerated Workload |
| --- | --- | --- | --- |
| `src/vt/vt_simd.asm` | `vt` | `vt_cpuid_has_avx2`, `vt_scan_ascii` (`_sse2`/`_avx2`), `vt_scan_apc_stop` (`_sse2`/`_avx2`), `vt_scan_plain_ascii_cells` (`_sse2`/`_avx2`), `vt_stamp_ascii_cells` (`_sse2`/`_avx2`), `vt_copy_cells`, `vt_fill_cells` | Scanning printable ASCII runs, locating APC/ST boundaries, bulk-stamping `GridCell` spans, and cold-scrollback plain-ASCII classification |
| `src/kitty/b64_simd.asm` | `kitty` | `b64_cpuid_has_avx2`, `b64_scan_valid_scalar`/`_avx2`, `b64_decode_scalar`/`_avx2` | High-speed streaming Base64 validation and decoding for Kitty graphics payloads |
| `src/media/png_simd.asm` | `media` | `media_cpuid_has_avx2`, `png_unfilter_inplace_sse2`/`_avx2`, `media_blend_premul_rgba` (`_sse2`/`_avx2`), `media_blend_solid_rgba_row` (`_sse2`/`_avx2`), `media_copy_bytes` | PNG Sub/Up/Average/Paeth scanline unfiltering and premultiplied/solid RGBA8 blending |
| `src/gpu/vbo_simd.asm` | `gpu` | `vbo_cpuid_has_avx2`, `vbo_diff_pack_row` | Diffing 56-byte `CellInst` rows against `vbo_prev` and packing changed cells into 32-byte GPU instance records |

## Strict Window-System Boundary

`libterm` intentionally excludes all windowing, seat, input-device, and scripting host layers. Inside `libterm`, there is:

- **Zero Wayland** (`wl_display`, `wl_surface`, `xdg_shell`, `zwp_linux_dmabuf`).
- **Zero XKB / X11 / libinput** (`xkbcommon`, `xcb`, `libinput`) — hosts convert keysyms/modifiers/buttons via pure helpers (`session::mods_from_xkb`, `session::button_from_x11`, `session::button_from_evdev`).
- **Zero KMS / DRM modesetting** (`drmMode*`) — `lt_drmcore` only opens render nodes (`drmOpenRender`) and manages PRIME/syncobj fds.
- **Zero `libseat` / `libudev`** — device permissions and VT switching belong to the host compositor or display shell.
- **Zero embedded Lua runtime (`libluna`)** — `app/ui` and `input/gesture` expose plain FOL state records and callback IDs (`cb_id`) so hosts that want Lua can bind them externally without forcing Lua onto hosts like `surf`.

## FOL `memo` Ownership Contracts

All targets compile with `fol_model = "memo"`:

- **Value-owned state records (`vt::Screen`, `session::Session`, `media::MediaStore`)**: Mutated strictly through explicit `[mut, bor]` borrows and queried through read-only `[bor]` borrows.
- **Linear native handle containers (`pfont::FontFace`, `gpu::GpuRenderer`)**: Wrap non-copyable FFI handles (`opt[gbm::GbmDev]`, `opt[gbm::GbmBo]`, `opt[egl::EglObj]`, and single-element `sys_box`/`sh_box`/`ext_box` vectors holding `libbuzz` handles) that are moved out (`[mov]`) for mutations and deterministically released by `pfont::close([mut, bor]face)` and `gpu::close([mut, bor]g)`.
- **Explicit host GL state isolation**: In embedded GLES3 mode (`gpu.is_embedded == true`), `gpu::open_embedded_gl`, `gpu::resize_embedded_gl`, `render::draw_screen_gpu_ui_clipped`, `gpu::read_pixels_rgba`, and `gpu::close` save and restore the embedder's `HostGlState` (FBO, viewport, scissor, blend state, program, VAO, VBO, pixel-store alignments, active texture unit, and texture units 0–2) automatically.
