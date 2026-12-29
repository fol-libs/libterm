# Testing, Verification & Acknowledgments

## Test Architecture

`libterm` ships a **53-test** suite compiled as `libterm-test` (`test/main.fol`), covering the VT engine, PTY session lifecycle, font rasterization, CPU RGBA/PNG rendering, live Mesa GLES 3.0 embedded FBO rendering, and all six `fol-libs` integrations.

| Test File | Count | Coverage |
|---|---|---|
| `test/main.fol` | 1 | Top-level library smoke & `VERSION` export check |
| `test/vt_tests.fol` | 17 | VT500 parser, SGR truecolor/underline, `DECSTBM`/`DECLRMM`, alt screen `?1049`, DA1/DA2/XTVERSION, Kitty keyboard stack, Sixel, ReGIS, Kitty graphics APC, OSC 44xxx (`44000`–`44800`), plus `libunic` width/BiDi, `libcolr` OKLab/OKLCH tones, `libregx` regex/ReDoS safety, and `libcode` Base64 |
| `test/session_tests.fol` | 9 | Real PTY spawn (`session::spawn`), `pty_fd` non-blocking read, resize + `?2048` in-band resize, `?2026` 250 ms sync timeout in `tick`, OSC 7 CWD `%XX` decoding, OSC 8 URL / OSC 22 pointer / OSC 52 clipboard events, `apply_palette`, and clean `EVENT_CHILD_EXIT` |
| `test/render_tests.fol` | 26 | **3 `pfont` tests** (face open/fallback, shaping, metrics), **6 CPU RGBA8, `libhash` PNG CRC32/Adler32 & `libbuzz/sprites` tests**, and **17 live Mesa GLES 3.0 embedded FBO tests** |

### Live Mesa GLES 3.0 Embedded FBO Verification

The 17 embedded GLES 3.0 tests create a real headless EGL/GLES 3.0 context (hardware Intel/AMD GPU or Mesa `llvmpipe`) and verify the exact contract required by host compositors like `surf`:

- Full `HostGlState` save/restore across `open_embedded_gl`, `render_screen_embedded_gl[_ex]`, `resize_embedded_gl`, `read_pixels_rgba`, and `close` (verifying `GL_FRAMEBUFFER_BINDING`, `GL_VIEWPORT`, `GL_SCISSOR_BOX/TEST`, `GL_BLEND*`, `GL_CURRENT_PROGRAM`, `GL_VERTEX_ARRAY_BINDING`, `GL_ARRAY_BUFFER_BINDING`, `GL_UNPACK/PACK_ALIGNMENT`, `GL_ACTIVE_TEXTURE`, and `GL_TEXTURE0/1/2` bindings remain byte-for-byte identical).
- Zero-CPU `glTexStorage2D` premultiplied `GL_RGBA8` top-down (`v = 0` at top) pixel verification via `read_pixels_rgba`.
- Automatic Kitty/Sixel graphics upload and texture eviction via `render_screen_embedded_gl`.
- `invalidate_grid`, `last_cfg_sig` auto-invalidation on palette changes, and incremental dirty-row VBO uploads with `screen.clear_dirty()`.
- Software cursor rendering (`set_software_cursor`), HiDPI fractional scaling (`scale_120 = 240`), and closed-`FontFace` 8x16 `BitmapFont` fallback inside the GPU monochrome atlas.
- Dynamic `resize` / `resize_embedded_gl`, clean `gpu::close`, and proof that the host's EGL context remains current and usable afterward.

### Dual-GL Consumer Probe

In addition to the unit suite, integration verification builds an external consumer executable that binds its own `glesv2`/`egl` C headers alongside `libterm/binds::attach_render(app)` to confirm that `libterm`'s `lt_*`-prefixed C imports (`lt_gl`, `lt_ft2`, `lt_zlib`, `lt_tjpeg`) produce zero symbol or C-import alias collisions.

---

## Running Verification

From the repository root, `.make.lua` defines the standard `oslo make` recipes:

```sh
# Full CI verification pipeline: format check -> compile check -> 53-test suite
oslo make verify

# Individual steps:
oslo make fmt-check
oslo make check
oslo make test

# Run the suite in release profile:
oslo make test-release
```

---

## Acknowledgments

`libterm` builds upon the work of open-source projects, specifications, and authors across the terminal and graphics ecosystem (see [`ACKNOWLEDGMENT.md`](../../ACKNOWLEDGMENT.md)):

- **Eric Lengyel** — Public-domain [Slug algorithm](https://sluglibrary.com/) for GPU quadratic Bezier glyph rendering (`src/slug/`, `src/gpu/slug.fol`).
- **Paul Williams** — DEC VT500-series state machine specification (`vt100.net`) informing `src/vt/`.
- **Kovid Goyal & Kitty contributors** — Kitty Keyboard Protocol, Kitty Graphics Protocol (`src/kitty/`), Kitty Color Protocol (OSC 21), Kitty Text Sizing (OSC 66), and Desktop Notifications (OSC 99).
- **Mitchell Hashimoto & Ghostty contributors** — Synchronized output (`?2026`), in-band resize (`?2048`), color-scheme reporting (`?2031`), and Shadertoy-compatible terminal post-processing shader conventions (`src/gpu/post.fol`).
- **FreeType, Fontconfig, HarfBuzz & `libbuzz`** — Font discovery, OpenType shaping, variable font axes, glyph rasterization, and shared terminal sprites powering `src/pfont/` and `src/sprites/`.
- **`fol-libs` (`libunic`, `libcolr`, `libregx`, `libcode`, `libhash`)** — Pure-FOL Unicode 16.0.0 tables & UAX #9 BiDi, OKLab/OKLCH color science, linear-time regex engine, RFC 4648 Base64 codecs, and slicing-by-8 CRC32/Adler32 checksums.
- **OpenType `COLR` v1 / `CPAL` & Unicode Consortium** — Vector color glyph tables (`src/colrv1/`), Unicode grapheme clusters (`?2027`), and Symbols for Legacy Computing (`src/sprites/`).
- **Mesa 3D, libdrm, GBM, zlib & libjpeg-turbo** — EGL/GLES 3.0+, DMA-BUF/syncobj scanout, zlib inflation, and JPEG decoding.
- **FOL Language & Standard Library** — Systems language, build graph, and inline assembly integration powering the entire library.

## License

`libterm` is released under the **MIT License**.
