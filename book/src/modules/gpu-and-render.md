# Embedded GLES3, DMA-BUF & CPU Rendering (`gpu`, `render`, `media`)

`libterm` ships three rendering backends sharing one screen model and media store:

1. **Embedded GLES 3.0+ Mode** (`gpu::open_embedded_gl` + `render::render_screen_embedded_gl[_ex]`) — renders into an offscreen premultiplied `GL_RGBA8` texture inside a host application's existing EGL/GLES3 context without mutating host GL state or owning the EGL context.
2. **Standalone DMA-BUF / Scanout Mode** (`gpu::open_dmabuf[_ex|_on_fd]` + `gpu::GpuTargetPair`) — opens a surfaceless Mesa EGL context over GBM/DRM for zero-copy Wayland `zwp_linux_dmabuf_v1` presentation or direct KMS scanout.
3. **CPU Software & PNG Renderers** (`render::render_screen_rgba[_media]`, `render::draw_screen_mmap[_ft]`, `render::write_png_file`) — headless RGBA8 rendering, stride-aware ARGB8888 mmap framebuffer rendering, and PNG screenshot encoding.

---

## Embedded GLES 3.0+ Mode (`gpu`)

Designed for compositors and browsers (such as `surf`) that already own an EGL/GLES 3.0+ context and want a live terminal rendered into a `GL_TEXTURE_2D` they can composite in their own shader pass.

### Lifecycle & Texture Contract

```fol
pro[exp] open_embedded_gl(width: int, height: int): GpuRenderer
pro[exp] embedded_texture(g[bor]: GpuRenderer): u32
pro[exp] embedded_fbo(g[bor]: GpuRenderer): u32
pro[exp] resize_embedded_gl(g[mut, bor]: GpuRenderer, width: int, height: int): bol
pro[exp] resize(g[mut, bor]: GpuRenderer, width: int, height: int): bol
pro[exp] invalidate_grid(g[mut, bor]: GpuRenderer): non
pro[exp] read_pixels_rgba(g[mut, bor]: GpuRenderer): vec[u8]
pro[exp] close(g[mut, bor]: GpuRenderer): non
```

- **Context Ownership**: `open_embedded_gl` sets `g.is_embedded = true` and attaches to whatever EGL/GLES 3.0+ context is currently bound on the calling thread. Calling `gpu::close` deletes only `libterm`'s GL objects (textures, FBOs, VBOs, VAOs, shader programs) and restores host GL state — it **never** calls `eglMakeCurrent(NO_SURFACE)`, `eglDestroyContext`, or `eglTerminate`.
- **Zero-CPU Storage Allocation**: `slot0` is allocated via `alloc_rgba_fbo_ex(w, h, false)` using `glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, w, h)` with `GL_LINEAR` filtering and `GL_CLAMP_TO_EDGE` wrapping. No CPU pixel buffer is allocated or uploaded.
- **Exact Texture Contract**:
  - Format: **Premultiplied `GL_RGBA8`** (`rgb` already multiplied by `a`).
  - Orientation: **Top-down (`v = 0.0` is the top row of the terminal, `v = 1.0` is the bottom row)**. Internally, `effective_flip_y` renders with `+1.0` when drawing directly to `slot0`, or renders with `-1.0` into `fbo_scene` (when post-processing shaders are active) followed by a Y-flipping `glBlitFramebuffer` onto `slot0`.
  - Host shaders sampling `embedded_texture` should therefore sample with unflipped UVs (`v = 0` at top) and premultiplied alpha blending (`GL_ONE, GL_ONE_MINUS_SRC_ALPHA`).
- **Dual Glyph Atlas**: `open_embedded_gl` initializes a `2048x2048` `GL_R8` monochrome atlas and a `1024x1024` `GL_RGBA8` color/LCD atlas, backed by an 8,192-slot open-addressed `glyph_tab` hash table plus fast-path ASCII and box-drawing LUTs.
- **Resize & Invalidation**: `resize_embedded_gl(g, w, h)` (or `resize(g, w, h)`) reallocates `slot0` and resets the VBO diff baseline so the next frame repaints cleanly. `invalidate_grid(g)` forces a full VBO re-upload on the next frame (useful after external palette or viewport changes). `read_pixels_rgba(g)` reads back `slot0` while preserving host GL state.

### Complete `HostGlState` Save / Restore Contract

Every embedded entry point (`open_embedded_gl`, `begin_frame`, `end_frame`, `resize_embedded_gl`, `read_pixels_rgba`, `close`) brackets its GL calls with `begin_host_gl_scope` / `end_host_gl_scope` (`save_host_gl_state` / `restore_host_gl_state` in `src/gpu/egl_ctx.fol`). The exact GL state saved and restored is:

| GL State | Queried / Restored API |
|---|---|
| `GL_FRAMEBUFFER_BINDING` | `glGetIntegerv` / `glBindFramebuffer(GL_FRAMEBUFFER, ...)` |
| `GL_VIEWPORT` | `glGetIntegerv` (4 ints) / `glViewport` |
| `GL_SCISSOR_BOX` | `glGetIntegerv` (4 ints) / `glScissor` |
| `GL_SCISSOR_TEST` | `glIsEnabled` / `glEnable` or `glDisable` |
| `GL_BLEND` | `glIsEnabled` / `glEnable` or `glDisable` |
| `GL_BLEND_SRC_RGB`, `GL_BLEND_DST_RGB` | `glGetIntegerv` / `glBlendFuncSeparate` |
| `GL_BLEND_SRC_ALPHA`, `GL_BLEND_DST_ALPHA` | `glGetIntegerv` / `glBlendFuncSeparate` |
| `GL_BLEND_EQUATION_RGB` | `glGetIntegerv` / `glBlendEquation` |
| `GL_CURRENT_PROGRAM` | `glGetIntegerv` / `glUseProgram` |
| `GL_VERTEX_ARRAY_BINDING` | `glGetIntegerv` / `glBindVertexArray` |
| `GL_ARRAY_BUFFER_BINDING` | `glGetIntegerv` / `glBindBuffer(GL_ARRAY_BUFFER, ...)` |
| `GL_UNPACK_ALIGNMENT` | `glGetIntegerv` / `glPixelStorei` |
| `GL_PACK_ALIGNMENT` | `glGetIntegerv` / `glPixelStorei` |
| `GL_ACTIVE_TEXTURE` | `glGetIntegerv` / `glActiveTexture` |
| `GL_TEXTURE_BINDING_2D` on `GL_TEXTURE0` | `glActiveTexture(GL_TEXTURE0)` + `glBindTexture` |
| `GL_TEXTURE_BINDING_2D` on `GL_TEXTURE1` | `glActiveTexture(GL_TEXTURE1)` + `glBindTexture` |
| `GL_TEXTURE_BINDING_2D` on `GL_TEXTURE2` | `glActiveTexture(GL_TEXTURE2)` + `glBindTexture` |

---

## High-Level Embedded Renderers (`render`)

For typical host loops, `src/render/gpu.fol` provides two single-call entry points that synchronize graphics state, upload dirty cells, render all layers/overlays, clear dirty flags, and return the texture ID:

```fol
pro[exp] render_screen_embedded_gl(
    gpu[mut, bor]: pgpu::GpuRenderer,
    store[mut, bor]: media::MediaStore,
    face[mut, bor]: pfont::FontFace,
    cfg: app::Config,
    screen[mut, bor]: grid::Screen,
    focused: bol,
    show_cursor: bol,
): u32

pro[exp] render_screen_embedded_gl_ex(
    gpu[mut, bor]: pgpu::GpuRenderer,
    store[mut, bor]: media::MediaStore,
    face[mut, bor]: pfont::FontFace,
    cfg: app::Config,
    screen[mut, bor]: grid::Screen,
    focused: bol,
    show_cursor: bol,
    scale_120: int,
    full_upload: bol,
): u32
```

What `render_screen_embedded_gl_ex` handles automatically on every frame:

1. **Kitty & Sixel Media Sync**: Drains `screen.take_gfx_ops()`, runs `sync_kitty_media(store, gpu, ops)` (decoding PNG/RGBA/RGB frames and evicting deleted GPU textures), and runs `sync_kitty_dims(screen, store, ops)` so placement layout sees decoded pixel dimensions immediately.
2. **HiDPI Fractional Scaling**: `scale_120` encodes scale in 1/120th units (`120` = 1.0x, `150` = 1.25x, `180` = 1.5x, `240` = 2.0x), matching Wayland `wp_fractional_scale_v1`. `render_screen_embedded_gl` calls `_ex` with `scale_120 = 120` and `full_upload = false`.
3. **Config Signature Auto-Invalidation (`last_cfg_sig`)**: Computes `gpu_cfg_sig` over `fg_rgb`, `bg_rgb`, `bold_is_bright`, `bold_color`, `url_style`, `url_color`, `screen.default_fg`, `screen.default_bg`, `screen.pal_gen`, and `reverse_video`. Whenever the signature changes (e.g., OSC 4/10/11 or `session::apply_palette`), the renderer automatically promotes the frame to a full VBO upload.
4. **Incremental Dirty-Row VBO Uploads**: Packs only rows where `screen.row_dirty(r)` is set, diffs packed instances against `vbo_prev` via SIMD (`vbo_diff_pack_row` in `src/gpu/vbo_simd.asm`), uploads only the minimal `[vbo_dirty_lo..vbo_dirty_hi]` byte span via `glBufferSubData`, and calls `screen.clear_dirty()`.
5. **Software Cursor & Post-Processing**:
   - `gpu::set_software_cursor(g, x, y, shape, visible)` renders an anti-aliased cursor (`0` = arrow, `1` = I-beam, `2` = pointer) inside the framebuffer for KMS or cursor-less compositors.
   - `gpu::set_shaders`, `gpu::set_cursor_trail`, `gpu::set_bg_image`, and `gpu::begin_frame_scroll_blit` expose Shadertoy/Ghostty-compatible post-processing passes, animated cursor trails, wallpapers, and fast scroll-blit optimization.
   - On GLES 3.1 contexts with compute shader support (`g.has_compute`), `src/gpu/compute.fol` can optionally render the cell grid in 8x8 compute workgroups.

---

## Standalone DMA-BUF & KMS Scanout Mode (`gpu`)

When `libterm` runs inside a standalone terminal emulator (such as `term`), it owns a surfaceless Mesa EGL 3.1/3.0 context backed by GBM DMA-BUF buffers.

### Opening Standalone Contexts

```fol
pro[exp] open_dmabuf(width: int, height: int): GpuRenderer
pro[exp] open_dmabuf_ex(width: int, height: int, fb_tier: int): GpuRenderer
pro[exp] open_dmabuf_on_fd(drm_fd: int, width: int, height: int, scanout: bol, fb_tier: int): GpuRenderer
pro[exp] finish(g[mut, bor]: GpuRenderer): non
```

- `open_dmabuf` / `open_dmabuf_ex` probe `/dev/dri/renderD128`..`renderD130` via `drmOpenRender`, create a surfaceless EGL display, and allocate a double-buffered pair of GBM BOs imported via `EGL_LINUX_DMA_BUF_EXT`.
- `open_dmabuf_on_fd(drm_fd, w, h, scanout, fb_tier)` reuses a caller-owned DRM file descriptor (for example, the primary KMS `/dev/dri/card0` fd) **without** closing `drm_fd` on `gpu::close`. When `scanout == true`, buffers are allocated with `GBM_BO_USE_SCANOUT | GBM_BO_USE_RENDERING` using scanout-compatible formats (`XRGB2101010` or `XRGB8888`).
- `fb_tier` selects framebuffer precision: `0` = 8-bit (`ARGB8888` / `XRGB8888`), `1` = 10-bit (`ARGB2101010` / `XRGB2101010`), `2` = 16-bit half-float (`ABGR16161616F`, falling back gracefully if unsupported).
- `gpu::finish(g)` issues `glFinish()` to ensure all rendering completes before KMS page-flip or DMA-BUF handoff without syncobjs.

DMA-BUF export accessors for `zwp_linux_dmabuf_v1` and `drmModeAddFB2WithModifiers`:

```fol
fun[exp] dmabuf_fd(g[bor]: GpuRenderer, slot: int): int
fun[exp] dmabuf_handle(g[bor]: GpuRenderer, slot: int): int
fun[exp] dmabuf_stride(g[bor]: GpuRenderer, slot: int): int
fun[exp] dmabuf_mod_hi(g[bor]: GpuRenderer, slot: int): int
fun[exp] dmabuf_mod_lo(g[bor]: GpuRenderer, slot: int): int
fun[exp] dmabuf_format(g[bor]: GpuRenderer, slot: int): int
fun[exp] gpu_caps_json(g[bor]: GpuRenderer): str
```

### Multi-Window Target Pairs (`GpuTargetPair`) & Explicit DRM Syncobjs

Multiple Wayland windows can share a single `EGLContext`, shader set, and glyph atlas by swapping lightweight `GpuTargetPair` structs in O(1) with zero `eglMakeCurrent` calls:

```fol
fun[exp] empty_target_pair(): GpuTargetPair
pro[exp] alloc_target_pair(g[mut, bor]: GpuRenderer, width: int, height: int): GpuTargetPair
pro[exp] resize_target_pair(g[mut, bor]: GpuRenderer, p[mut, bor]: GpuTargetPair, width: int, height: int): bol
pro[exp] swap_target_pair(g[mut, bor]: GpuRenderer, p[mut, bor]: GpuTargetPair): non
pro[exp] free_target_pair(g[mut, bor]: GpuRenderer, p[mut, bor]: GpuTargetPair): non
```

For Wayland `wp_linux_drm_syncobj_v1` explicit synchronization:

| Procedure | Behavior |
|---|---|
| `syncobj_init_pair(g, p)` | Creates per-slot acquire/release DRM timeline syncobjs and exports syncobj fds |
| `syncobj_wait_slot(g, slot)` | Imports release sync file into `EGL_SYNC_NATIVE_FENCE_ANDROID` + `eglWaitSync` (or falls back to `drmSyncobjTimelineWait`) before drawing to `slot` |
| `syncobj_signal_acquire(g, slot)` | Exports `eglDupNativeFenceFDANDROID` -> `drmSyncobjImportSyncFile` -> `drmSyncobjTransfer` (or `glFinish` + `drmSyncobjTimelineSignal`) after `end_frame` |

---

## CPU Software, Mmap & PNG Renderers (`render`, `media`)

### Headless RGBA8 & PNG Screenshots (`src/render/screenshot.fol`)

```fol
typ[exp] RgbaFrame: rec = {
    width: int,
    height: int,
    pixels: vec[u8], // top-down RGBA8, width * height * 4 bytes
};

pro[exp] render_screen_rgba(
    screen[bor]: grid::Screen,
    face[mut, bor]: pfont::FontFace,
    has_face: bol,
    cfg: app::Config,
    show_cursor: bol,
): RgbaFrame

pro[exp] render_screen_rgba_media(
    screen[bor]: grid::Screen,
    store[bor]: media::MediaStore,
    face[mut, bor]: pfont::FontFace,
    has_face: bol,
    cfg: app::Config,
    scale_120: int,
    show_cursor: bol,
): RgbaFrame

pro[exp] encode_rgba_png(rgba[bor]: vec[u8], width: int, height: int, flip_y: bol): vec[u8]
pro[exp] write_png_file(path: str, width: int, height: int, rgba[bor]: vec[u8]): bol
pro[exp] write_screen_png(path: str, screen[bor]: grid::Screen, cfg: app::Config): bol
pro[exp] write_screen_png_ft(path: str, screen[bor]: grid::Screen, cfg: app::Config, face[mut, bor]: pfont::FontFace, has_face: bol, scale_120: int, show_cursor: bol): bol
pro[exp] write_screen_png_ft_media(path: str, screen[bor]: grid::Screen, store[bor]: media::MediaStore, cfg: app::Config, face[mut, bor]: pfont::FontFace, has_face: bol, scale_120: int, show_cursor: bol): bol
pro[exp] write_screen_png_gpu_media(path: str, screen[bor]: grid::Screen, store[bor]: media::MediaStore, cfg: app::Config, face[mut, bor]: pfont::FontFace, has_face: bol, scale_120: int, show_cursor: bol): bol
```

`render_screen_rgba_media` renders the full visual stack on CPU: optional linear-light sRGB compositing LUTs with dark-background gamma boost, Kitty z-index tiers (below background, between background and text, above text), OSC 44200 layers (underlays and overlays), OSC 66 sized text spans, OSC 44500–44600 native overlays (UIKit, pills, popovers, menus, toasts), OSC 9;4 progress bar, and banners. `write_screen_png_gpu_media` opens a temporary standalone DMA-BUF context, renders via the GPU pipeline, reads back `slot0`, and falls back to `write_screen_png_ft_media` if no DRM render node is available.

### Stride-Aware Mmap Framebuffer Renderer (`src/render/mmap.fol`)

Used for Wayland SHM buffers and KMS dumb-buffer fallback:

```fol
pro[exp] draw_screen_mmap_ft(
    fb_addr: int, stride: int, fb_w: int, fb_h: int,
    atlas[bor]: FontAtlas, face[mut, bor]: pfont::FontFace,
    cfg: app::Config, screen[bor]: grid::Screen,
    store[bor]: media::MediaStore, ...
): non

pro[exp] draw_screen_mmap(
    fb_addr: int, stride: int, fb_w: int, fb_h: int,
    atlas[bor]: FontAtlas, cfg: app::Config, screen[bor]: grid::Screen, ...
): non
```

- Writes premultiplied `ARGB8888` (`0xAARRGGBB`) directly into `fb_addr`.
- Clears the full `stride * fb_h` pitch via `std::unix::mmap_fill_u32` (never assuming `stride == fb_w * 4`), preventing garbage pixels on aligned KMS dumb buffers.
- Supports `DECDWL`/`DECDHL` double-width/double-height rows, LCD subpixel blending, Kitty image tiers, layers, IME preedit overlays, progress bars, and banners.

### Media Store & Image Decoding (`media`, `render`)

`media::MediaStore` (`src/media/lib.fol`) holds decoded `RGBA8`/`RGB8` animation frames keyed by Kitty `storage_id`:

| Constant | Value | Meaning |
|---|---|---|
| `MEDIA_MAX_DIM` | `16384` | Maximum width or height per image |
| `MEDIA_MAX_BYTES` | `335544320` (320 MiB) | Total decoded pixel quota |
| `MEDIA_MAX_FRAMES` | `4096` | Maximum frames per animated image |

- **SIMD Acceleration (`src/media/png_simd.asm`)**: Runtime-dispatched SSE2/AVX2 PNG scanline unfiltering (`simd_png_unfilter_sse2`/`avx2`), premultiplied RGBA compositing (`simd_blend_premul_rgba`), solid-color row blending (`simd_blend_solid_rgba_row`), and fast byte copies (`simd_copy_bytes`).
- **Format Decoding**: `render::sync_kitty_media` / `render::sync_kitty_media_cpu` decode raw RGB (`f=24`), RGBA (`f=32`), zlib-compressed payloads (`lt_zlib`), PNG (`f=100` + iTerm2 OSC 1337), JPEG (`lt_tjpeg` / TurboJPEG), BMP, and GIF payloads into `MediaStore` frames (`upload_root_raw`, `upload_rgba`, `upload_rgba_ex`, `compose_frame`, `delete_image`, `delete_frames`, `clear`).
