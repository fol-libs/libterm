# Host Embedding Guide (`surf` & `term`)

`libterm` is engineered for two primary consumption models:

1. **Embedded inside an existing Wayland + GLES3 host** (such as the `surf` browser compositor) — the host owns the window, EGL context, input loop, and compositor shader pass; `libterm` provides a PTY `Session` and renders into a premultiplied `GL_RGBA8` texture.
2. **Standalone terminal emulator** (such as `term`) — the application layers configuration, Lua scripting, Wayland/KMS display backends, and multi-window management directly on top of `libterm`'s modules.

---

## Embedding in `surf` (Wayland + GLES3 Browser Compositor)

### 1. Build Wiring (`build.fol`) — Zero C-Import Collisions

`libterm/binds.fol` prefixes every C header binding with `lt_` (`lt_gl`, `lt_ft2`, `lt_zlib`, `lt_tjpeg`, `lt_drmcore`, `lt_gbm`, `lt_egl`). A host that already imports its own `gl` or `egl` pkg-config modules can attach `libterm` without duplicate symbol or alias clashes.

For an embedded GLES3 host that owns its own EGL context, call `attach_render(app)` (skipping `libdrm`/`gbm`/`egl`):

```fol
use libterm_binds: pkg = {"libterm/binds"};

pro build(graph[mut, bor]: build::Graph): non = {
    var libterm_dep = graph.add_git_dep(
        "libterm",
        "https://github.com/fol-libs/libterm.git",
        "tag:v0.1.0",
    );
    var app = graph.add_exe("surf", "src/main.fol");
    app.add_dep("libterm", libterm_dep);
    libterm_binds::attach_render([mut, bor]app);
};
```

### 2. Creating a Terminal Tab & Joining `poll()`

```fol
use lt: pkg = {"libterm"};
use sess: pkg = {"libterm/session"};
use pfont: pkg = {"libterm/pfont"};
use pgpu: pkg = {"libterm/gpu"};
use media: pkg = {"libterm/media"};
use render: pkg = {"libterm/render"};
use appcfg: pkg = {"libterm/app"};

// Inside surf's EGL context:
var[mut] cfg: appcfg::Config = appcfg::default_config();
var[mut] face: pfont::FontFace = pfont::open(cfg.font_family, cfg.font_size);
render::apply_font_config([mut, bor]face, cfg);

var[mut] term_gpu: pgpu::GpuRenderer = pgpu::open_embedded_gl(tab_w, tab_h);
render::apply_gpu_config([mut, bor]term_gpu, cfg);
var[mut] store: media::MediaStore = media::new_media_store();

var[mut] opts: sess::SessionOpts = sess::default_opts();
opts.cols = cols;
opts.rows = rows;
opts.cell_w = pfont::cell_w([bor]face);
opts.cell_h = pfont::cell_h([bor]face);
var[mut] s: sess::Session = sess::spawn(opts);
```

Add `s.pty_fd()` to `surf`'s `poll()` fd set (`POLLIN`):

- When `s.pty_fd()` is readable, call `s.poll_read()` to feed bytes into `vt::Screen` and automatically flush any VT query replies (DA1/DA2, CPR, XTGETTCAP, OSC 44xxx replies) back to the PTY.
- Compute the `poll()` timeout from `s.next_tick_ms(now_ms)` (covers `?2026` synchronized-output 250 ms safety timeout, Kitty animation frames, cursor blink, and overlay TTLs).
- On every wakeup, call `s.tick(now_ms)`.

### 3. Forwarding Wayland Input

Translate XKB modifiers and X11/Wayland mouse buttons with `session`'s built-in helpers:

```fol
// Keyboard event from Wayland/XKB:
var mods: int = sess::mods_from_xkb(shift, alt, ctrl, super_key);
s.send_key_ex(keysym, mods, text_utf8, action, shifted_cp, base_cp);

// Pointer event (x, y relative to terminal tab origin in pixels):
var btn: int = sess::button_from_x11(x11_btn);
s.send_mouse_ex(btn, mods, x_px, y_px, cell_w, cell_h, press_or_release);

// Bracketed paste & focus reporting (?1004 / ?2004):
s.send_paste(clipboard_utf8);
s.send_focus(is_focused);
```

### 4. Draining Session Events (`drain_events()`)

Call `s.drain_events()` after `poll_read()` and `tick(now_ms)`:

| Event Constant | Host Action in `surf` |
|---|---|
| `sess::EVENT_TITLE` | Update tab title bar from `ev.text` |
| `sess::EVENT_OPEN_URL` | Open `ev.text` (from OSC 8 hyperlink click) in a new `surf` browser tab |
| `sess::EVENT_CLIPBOARD_WRITE` | Write `ev.text` to Wayland `wl_data_device` / primary selection (`ev.arg0`) |
| `sess::EVENT_CLIPBOARD_READ` | Read Wayland clipboard and return it via `s.reply_clipboard(ev.arg0, text)` |
| `sess::EVENT_POINTER_SHAPE` | Pass `ev.text` directly to `wl.set_cursor_name(ev.text)` (OSC 22) |
| `sess::EVENT_CHILD_EXIT` | Close the terminal tab or show exit status (`ev.arg0`) |
| `sess::EVENT_BELL` | Visual tab bell indicator or urgency hint |
| `sess::EVENT_PROGRESS` | Render tab progress bar (`ev.arg0` state, `ev.arg1` percent) |
| `sess::EVENT_NOTIFY` | Forward OSC 9 / 99 / 777 desktop notification |
| `sess::EVENT_UIKIT_ACTION` | Dispatch OSC 44600 UIKit interaction if handled by host |

### 5. Live Theme Reload (`pywal` / Dynamic Palettes)

When `surf` reloads a `pywal` or user theme, push the updated palette directly into each live session:

```fol
s.apply_palette(fg_rgb, bg_rgb, cursor_rgb, [bor]ansi16);
```

Because `render_screen_embedded_gl_ex` hashes `screen.default_fg`, `screen.default_bg`, and `screen.pal_gen` into `gpu.last_cfg_sig`, the next rendered frame automatically invalidates the VBO cache and repaints with the new palette.

### 6. Rendering & Sampling in `surf`'s Compositor (`quad_prog`)

On each Wayland frame (with `surf`'s EGL context current):

```fol
// Resize if tab pixel dimensions changed:
if (tab_w != term_gpu.width or tab_h != term_gpu.height) {
    pgpu::resize_embedded_gl([mut, bor]term_gpu, tab_w, tab_h);
    s.resize(new_cols, new_rows, cell_w, cell_h);
} else {};

// Render dirty rows & sync Kitty/Sixel media; scale_120 = 120 (1x), 180 (1.5x), 240 (2x):
var tex: u32 = render::render_screen_embedded_gl_ex(
    [mut, bor]term_gpu, [mut, bor]store, [mut, bor]face,
    cfg, [mut, bor]s.screen, tab_focused, show_cursor,
    scale_120, false,
);
```

`libterm` saves and restores all host GL state across this call (see [Embedded GLES3, DMA-BUF & CPU Rendering](../modules/gpu-and-render.md#complete-hostglstate-save--restore-contract)). Bind `tex` in `surf`'s `quad_prog` with:

- **`u_flip_y = 0.0`** — `embedded_texture` is already top-down (`v = 0.0` at top).
- **`u_swap_rb = 0`** (standard `GL_RGBA8` channel order, premultiplied alpha) — or **`u_swap_rb = 2`** if `surf`'s `quad_prog` uses `2` to select premultiplied `RGBA8` mode without R/B swizzle.
- Blend state: `glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)`.

When closing a tab, call `pgpu::close([mut, bor]term_gpu)` while `surf`'s EGL context is current; `libterm` frees only its own GL objects and leaves `surf`'s EGL context untouched.

### 7. SHM / Software Fallback in `surf`

If GLES3 is unavailable (e.g., headless software Wayland SHM mode), render directly to CPU pixels with the same `Session` and `MediaStore`:

```fol
var ops = s.screen.take_gfx_ops();
render::sync_kitty_media_cpu([mut, bor]store, [mut, bor]ops);
render::sync_kitty_dims([mut, bor]s.screen, [bor]store, [bor]ops);

var frame: render::RgbaFrame = render::render_screen_rgba_media(
    [bor]s.screen, [bor]store, [mut, bor]face, face.ok, cfg, scale_120, show_cursor,
);
// Or render::render_screen_rgba([bor]s.screen, [mut, bor]face, face.ok, cfg, show_cursor) when no media is needed.
```

---

## Building `term` (Standalone Wayland + KMS + Lua Terminal) on `libterm`

`term` cleanly delegates all core terminal emulation, rendering, font, and PTY mechanics to `libterm`, retaining only its Wayland/KMS display drivers, Lua configuration runtime, and window chrome.

### Exact Module Mapping

| Legacy `term/src/` Module | `libterm` Replacement |
|---|---|
| `core/screen` | `libterm/vt` |
| `core/screen/osc` | `libterm/osc` |
| `core/kitty` | `libterm/kitty` |
| `core/input` | `libterm/input` & `libterm/input/gesture` |
| `core/proc` | `libterm/proc` |
| `core/font` | `libterm/font` & `libterm/pfont` |
| `core/sprites` | `libterm/sprites` |
| `core/slug` | `libterm/slug` |
| `core/colrv1` | `libterm/colrv1` |
| `core/media` | `libterm/media` |
| `core/gpu` | `libterm/gpu` |
| `core/render` | `libterm/render` |
| `core/app` | `libterm/app`, `libterm/app/layout`, `libterm/app/ui`, `libterm/app/hooks` |

Attach full standalone native bindings in `term`'s `build.fol` via `libterm/binds::attach([mut, bor]app)` (which binds both `attach_render` and `attach_dmabuf`).

### Layering Standalone `TermConfig` Around `libterm::app::Config`

Keep standalone-only settings (Wayland decorations, KMS connector preference, Lua plugin paths, keybinding tables) in a wrapper record embedding `libterm::app::Config`:

```fol
typ TermConfig: rec = {
    core: appcfg::Config,    // passed directly to libterm renderers and pfont
    lua_init: str,
    kms_connector: str,
    wayland_csd: bol,
};
```

### Wayland Multi-Window Rendering (`GpuTargetPair` + Explicit DRM Syncobjs)

1. Open one shared surfaceless DMA-BUF renderer with `pgpu::open_dmabuf_ex(w, h, fb_tier)`.
2. For each additional Wayland window, allocate a `pgpu::GpuTargetPair` via `pgpu::alloc_target_pair([mut, bor]gpu, w, h)` and initialize explicit sync with `pgpu::syncobj_init_pair([mut, bor]gpu, [mut, bor]pair)`.
3. Before rendering a window:
   - `pgpu::swap_target_pair([mut, bor]gpu, [mut, bor]win.pair)` (O(1) slot pointer swap, zero `eglMakeCurrent`)
   - `pgpu::syncobj_wait_slot([mut, bor]gpu, slot)`
   - Render with `render::draw_screen_gpu_ui(...)`
   - `pgpu::syncobj_signal_acquire([mut, bor]gpu, slot)`
   - Export `dmabuf_fd`, `dmabuf_stride`, `dmabuf_format`, `dmabuf_mod_hi/lo` to `zwp_linux_dmabuf_v1` and attach acquire/release timeline points via `wp_linux_drm_syncobj_v1`.
4. Swap back or destroy with `pgpu::resize_target_pair` / `pgpu::free_target_pair`.

### KMS Direct GPU Scanout

When running directly on a Linux DRM/KMS console without Wayland:

```fol
// Reuse the DRM primary card fd owned by term's KMS driver (not closed by gpu::close):
var[mut] gpu: pgpu::GpuRenderer = pgpu::open_dmabuf_on_fd(drm_fd, mode_w, mode_h, true, fb_tier);

// Draw software mouse cursor inside the scanout buffer when hardware cursor plane is absent:
pgpu::set_software_cursor([mut, bor]gpu, ptr_x, ptr_y, cursor_shape, ptr_visible);

// Render active slot and flush GPU command stream before drmModePageFlip / atomic commit:
render::draw_screen_gpu_ui(...);
pgpu::finish([mut, bor]gpu);
```

Register each GBM BO handle (`pgpu::dmabuf_handle([bor]gpu, slot)`) with `drmModeAddFB2WithModifiers` using `dmabuf_format`, `dmabuf_stride`, and `dmabuf_mod_hi/lo`.

### KMS Dumb-Buffer Fallback

On DRM devices without Mesa/EGL acceleration, map a dumb buffer (`DRM_IOCTL_MODE_CREATE_DUMB`) and render directly into its linear address with full stride awareness:

```fol
var[mut] atlas: render::FontAtlas = render::build_atlas_ft([mut, bor]face); // or build_atlas_fallback()
render::draw_screen_mmap_ft(
    fb_addr, fb_stride, mode_w, mode_h,
    [bor]atlas, [mut, bor]face, cfg.core, [bor]screen, [bor]store, ...
);
// Or render::draw_screen_mmap(...) when running purely on the 8x16 built-in BitmapFont.
```

Because `draw_screen_mmap_ft` / `draw_screen_mmap` clear `fb_stride * mode_h` rather than `mode_w * 4 * mode_h`, hardware-aligned dumb-buffer pitches remain artifact-free.
