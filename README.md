# libterm

Embeddable terminal emulator library in FOL (`x86_64-linux`) providing a decoupled VT/OSC engine, PTY session manager, and GPU/CPU renderer (including embedded GLES3 offscreen FBO rendering for host compositors such as `surf`).

## Architecture (3 Tiers)

1. **Tier 1 — Pure-FOL VT/OSC Engine & Input (`vt`, `osc`, `kitty`, `input`, `app`, `proc`, `font`, `sprites`, `slug`, `colrv1`, `media`)**
   - Zero C dependencies beyond FOL's `std`. x86-64 AVX2/SSE2 SIMD assembly kernels (`vt_simd.asm`, `b64_simd.asm`, `png_simd.asm`) are compiled unconditionally (target architecture: `x86_64-linux`).
   - Full VT500/WHATWG UTF-8 parser, scrollback with hot/cold LZ4-compressed pages and resize reflow, SGR truecolor/underlines, DECLRMM/DECSTBM margins, alt screen, grapheme clusters, and UAX #9 BiDi reordering.
   - Standard & extended OSC suite (`osc`): OSC 0/2/4/7/8/9/21/22/52/66/72/99/133/777/5113/5522 plus the full **OSC 44xxx** protocol suite (44000 caps, 44001 cell query, 44100 palette namespaces, 44101 cell opacity, 44105 dynamic palette tones, 44200–44205 multi-layer compositing, 44300 canvas, 44400 lifecycle, 44500–44503 menu/toast/popover/pill, 44600 UIKit, 44700 gestures, 44800 glyph transforms).
   - Graphics protocols: Kitty graphics (`kitty`, `APC G...`), Sixel raster graphics (`DCS q...`), and DEC VT340 ReGIS vector graphics (`DCS p...`).
   - Legacy, `modifyOtherKeys`, and Kitty keyboard encoders, SGR/SGR-pixel/legacy mouse encoders, and bracketed paste sanitization.
   - Linux `/proc` foreground process tree and multiplexer/SSH inspector (`proc`).

2. **Tier 2 — PTY Session Manager (`session`)**
   - Pure-FOL wrapper around `vt::Screen`, `input`, `proc`, and `std::term` PTY primitives (zero C deps).
   - `TermOptions`, `options_to_config`, `open_headless`, and `spawn` for non-blocking PTY management.
   - Exposes `pty_fd()` directly for host `poll()` loops, `poll_read()` / `poll_wait()` / `poll_child_exit()` with bounded read budgets, non-blocking `write_pty()` / `flush_write()` queue, `send_key()` / `send_key_ex()` (X11/Unicode keysyms with press/repeat/release), `send_evdev_key()` / `send_evdev_key_ex()`, `send_mouse()` / `send_mouse_ex()`, `send_focus()`, `send_paste()`, `reply_clipboard()`, `scroll_up()` / `scroll_down()` / `scroll_to_bottom()`, `resize()` / `resize_px()` / `px_to_cell()`, `tick()` / `next_tick_ms()`, `apply_palette()` / `apply_theme()` / `set_config()`, `is_dirty()` / `clear_dirty()`, `proc_snapshot()`, and graceful `close()` or instant `close_now()`.
   - Host event conversion helpers: `mods_from_xkb()`, `button_from_x11()`, and `button_from_evdev()`.
   - Structured `HostEvent` queue drained via `drain_events()`: `EVENT_TITLE`, `EVENT_BELL`, `EVENT_CWD`, `EVENT_CLIPBOARD_WRITE`, `EVENT_CLIPBOARD_READ`, `EVENT_HYPERLINK`, `EVENT_OPEN_URL`, `EVENT_NOTIFY`, `EVENT_PROGRESS`, `EVENT_UIKIT_ACTION`, `EVENT_LAYER_DIRTY`, `EVENT_CHILD_EXIT`, and `EVENT_POINTER_SHAPE`.

3. **Tier 3 — Font Rasterization & GPU/CPU Renderer (`pfont`, `gpu`, `render`, `dynlib`)**
   - FreeType2 + Fontconfig + HarfBuzz (`libbuzz`) glyph rasterization and shaping, COLRv1 color glyphs, Slug GPU Bezier vector curves, and custom box/block/powerline sprites.
   - **CPU RGBA8 software renderer** (`render`) + pure-FOL PNG export (`media`).
   - **Embedded GLES3 offscreen FBO renderer** (`gpu` + `render`): renders directly inside an embedder's existing GLES3/EGL context (e.g. `surf` WebView/compositor texture) without owning EGL or windowing state, supporting zero-copy GL texture binding and dynamic `gpu::resize()`.
   - **Standalone EGL/GBM/dmabuf renderer**: optional offscreen render-node context for headless GPU capture or compositor buffer sharing.
   - Zero window-system dependencies: no Wayland, XKB, KMS/DRM modesetting, `libseat`, `libudev`, or embedded Lua runtime.

## Library Usage

### Tier 2 — Live PTY Session

```fol
use libterm: pkg = {"libterm"};

var[mut] opts: libterm::session::TermOptions = libterm::session::default_options();
opts.cols = 100;
opts.rows = 30;
var[mut] sess: libterm::session::Session = libterm::session::spawn(opts);

var _w: int = sess.write_str("echo hello from libterm\n");
var _n: int = sess.poll_wait(100);
var evs: vec[libterm::session::HostEvent] = sess.drain_events();
sess.close();
```

### Tier 3 — Embedded GLES3 Texture in a Host Compositor (e.g. `surf`)

FOL automatically propagates `libterm`'s `lt_*`-prefixed C imports (`lt_zlib`, `lt_tjpeg`, `lt_ft2`, `lt_gl`, `lt_egl`, `lt_gbm`, `lt_drmcore`) into consuming builds without colliding with a host application's own `gl`, `egl`, or `gbm` C-import aliases.

The rendered `embedded_texture` uses **top-down UV orientation (`v = 0` at the top row)** and **premultiplied `GL_RGBA8`** pixels (matching `surf`'s `u_flip_y = 0.0`, `u_swap_rb = 0` compositor shader contract):

```fol
use libterm: pkg = {"libterm"};

// Inside a host app with a current GLES3/EGL context:
var[mut] face: libterm::pfont::FontFace = libterm::pfont::open("monospace", 15);
var[mut] gpu_ctx: libterm::gpu::GpuRenderer = libterm::gpu::open_embedded_gl(640, 384);
var[mut] store: libterm::media::MediaStore = libterm::media::new_media_store();

// Forward host XKB/X11 input, focus, clipboard, animations, and live themes:
var mods: int = libterm::session::mods_from_xkb(xkb_mod_mask);
var btn: int = libterm::session::button_from_x11(x11_button);
var _k: int = sess.send_key(keysym, mods, utf8_text, true);
var _f: int = sess.send_focus(true);
var _c: int = sess.reply_clipboard("c", clip_text, true);
sess.apply_palette(0xcdd6f4, 0x1e1e2e, 0xf5e0dc, [bor]ansi16);
var _anim: bol = sess.tick(now_ms);
var wait_ms: int = sess.next_tick_ms(now_ms);

// Render into the embedded GL_RGBA8 texture (top-down v=0, premultiplied RGBA8):
var tex_id: u32 = libterm::render::render_screen_embedded_gl(
    [mut, bor]gpu_ctx, [mut, bor]store, [mut, bor]face, sess.cfg, [mut, bor]sess.screen, true, true,
);
// Or with explicit HiDPI scale_120 (120 = 1.0x, 240 = 2.0x) and full_upload flag:
var tex_hidpi: u32 = libterm::render::render_screen_embedded_gl_ex(
    [mut, bor]gpu_ctx, [mut, bor]store, [mut, bor]face, sess.cfg, [mut, bor]sess.screen, true, true, sess.scale_120, false,
);
// Bind `tex_id` as GL_TEXTURE_2D in the host compositor shader (u_flip_y = 0.0, u_swap_rb = 0).
```

## Build & Verification

Managed by [oslo](https://github.com/termworks/oslo) (`.make.lua`) and Nix (`flake.nix`):

```sh
nix develop --accept-flake-config
oslo make check        # typecheck and verify sources
oslo make test         # run VT, PTY session, and CPU/GLES3 render test suites
oslo make test-release # run the full test suite in release profile
oslo make verify       # fmt-check + check + test
```

## License

MIT. See [LICENSE](LICENSE).
