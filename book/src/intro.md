# Introduction

`libterm` (`v0.2.0`) is an embeddable terminal emulator library written in **FOL** targeting `x86_64-linux`. Following a Ghostty-inspired decoupled architecture, it splits terminal emulation into three composable tiers — a pure-FOL VT/OSC engine, a non-blocking PTY session manager, and a vendor-agnostic GPU/CPU renderer — with **zero window-system dependencies**.

Host applications embed exactly the tier they need without pulling in Wayland, X11, XKB, KMS/DRM modesetting, `libseat`, `libudev`, or an embedded Lua runtime.

## Three-Tier Embeddable Design

| Tier | Modules | Native C Dependencies | Purpose |
| --- | --- | --- | --- |
| **Tier 1 — VT/OSC Engine & Input** | `vt`, `osc`, `kitty`, `input`, `app`, `proc`, `font`, `sprites`, `slug`, `colrv1`, `media` | **None** (`std`, pure-FOL `fol-libs`, + x86-64 `.asm` kernels) | Pure-FOL terminal state machine, scrollback, reflow, Kitty/Sixel/ReGIS graphics state, keyboard/mouse/gesture encoders, `/proc` inspector, and software media/vector primitives |
| **Tier 2 — PTY Session Manager** | `session` | **None** (`std::term` + `std::unix` only) | Non-blocking PTY lifecycle, host `poll()` integration, buffered writes, input translation, animation ticking, and structured `HostEvent` draining |
| **Tier 3 — Fonts & GPU/CPU Renderer** | `pfont`, `gpu`, `render`, `dynlib` | 9 dynamic `pkg-config` libraries (`lt_*` + `libbuzz`) | FreeType2/Fontconfig/HarfBuzz shaping, COLRv1 + Slug GPU curves, embedded GLES3 offscreen FBO texture rendering, standalone EGL/GBM DMA-BUF rendering, and CPU RGBA8/PNG capture |

Tiers 1 and 2 have **zero C library dependencies** beyond FOL's `std` and pure-FOL `fol-libs` packages (`libunic`, `libcolr`, `libregx`, `libcode`, `libhash`), compiling cleanly into headless harnesses, multiplexers, and server-side tools. Tier 3 attaches dynamic `pkg_config` C bindings with collision-free `lt_*` aliases (`lt_zlib`, `lt_tjpeg`, `lt_gl`, `lt_ft2`, `lt_drmcore`, `lt_gbm`, `lt_egl`) plus `libbuzz` (`ft`, `fc`, `hb`, and `libbuzz/sprites`), and resolves shared objects lazily at runtime via `dynlib`.

## Key Capabilities at a Glance

- **High-throughput VT500 & WHATWG UTF-8 engine (`vt`)**: Streaming parser with AVX2/SSE2 ASCII and APC scanners (`vt_simd.asm`), O(1) live-row ring buffer, compact `GridCell` storage, hot/cold LZ4-compressed scrollback pages with deferred reflow, full DECLRMM/DECSTBM margin support, UAX #29 grapheme clusters, UAX #9 BiDi visual reordering, rectangular/linear selection, HTML/ANSI export, and wrapped URL/file-path detection.
- **Complete standard & OSC 44xxx protocol stack (`osc`, `kitty`)**: Standard XTerm/Kitty/iTerm2/DEC sequences (OSC 0/2/4/7/8/9/21/22/52/66/72/99/133/777/5113/5522, Kitty graphics `APC G`, Sixel `DCS q`, ReGIS `DCS p`) alongside the full **OSC 44xxx** extension suite (44000 capabilities, 44001 cell queries, 44100–44105 namespaces/opacity/stretch/borders/slices/tones, 44200–44205 multi-layer compositing and shaders, 44300 vector canvas, 44400–44402 lifecycle/semantic events/transcripts, 44500–44503 native menus/toasts/popovers/pills, 44600 UIKit, 44700 temporal gestures, and 44800 glyph transforms).
- **Modern input, gestures & `/proc` introspection (`input`, `proc`)**: Legacy, application-cursor, `modifyOtherKeys`, and full Kitty Keyboard Protocol (flags 1–31, 8-bit modifiers, PUA keys); legacy, UTF-8, URXVT, SGR (`1006`), and SGR-pixel (`1016`) mouse protocols; bracketed paste injection sanitization; a deterministic temporal gesture state machine (`input/gesture`); and pure-FOL Linux `/proc` process-tree, multiplexer, and SSH detection.
- **Embeddable PTY session facade (`session`)**: One value-owned `Session` record exposing `pty_fd()`, bounded non-blocking reads (`poll_read` / `poll_wait`), non-blocking queued writes (`write_pty` / `flush_write`), XKB/X11/evdev input helpers, selection/scrollback controls, timer deadlines (`tick` / `next_tick_ms`), live themes, and 13 structured `HostEvent` kinds.
- **Embedded GLES3, DMA-BUF & CPU rendering (`gpu`, `render`, `pfont`, `media`)**: Render directly into an embedder's current GLES3/EGL context via `gpu::open_embedded_gl` (preserving and restoring host GL state, producing a top-down premultiplied `GL_RGBA8` texture), allocate double-buffered GBM DMA-BUF FBOs via `gpu::open_dmabuf`, or rasterize headlessly to CPU RGBA8 and PNG via `render::render_screen_rgba` and `render::write_png_file`.

## Target Consumers

`libterm` is engineered for four primary classes of consumers:

1. **Embedded browser & compositor surfaces (`surf`)** — Embeds `session::Session` + `gpu::open_embedded_gl` inside an existing GLES3/EGL compositor without conflicting with the host's own GL/EGL/GBM bindings, compositing the terminal texture with `u_flip_y = 0.0` and premultiplied RGBA8 alpha.
2. **Standalone terminal emulators (`term`)** — Combines `libterm` with a Wayland/KMS/seat/XKB display shell and optional Lua scripting layer while sharing the exact VT, OSC 44xxx, input, and GPU rendering core.
3. **Terminal multiplexers & remote agents** — Uses Tier 1 (`vt`, `osc`, `input`, `proc`) and Tier 2 (`session`) with zero GPU or font dependencies to drive PTY sessions, inspect foreground processes, and serialize ANSI/HTML state.
4. **Headless CI & protocol test harnesses** — Drives `session::open_headless` or `vt::new_screen` deterministically and captures pixel-accurate CPU or offscreen GPU PNG screenshots directly through `render::render_screen_rgba` and `render::write_png_file`.

## Where to Go Next

- [Installation & Dependencies](getting-started/installation.md) — Add `libterm` to `build.fol`, inspect the 9 dynamic C libraries and `lt_*` alias isolation, and run `oslo make`.
- [Quickstart](getting-started/quickstart.md) — Copy-pasteable FOL examples across Tier 1 (headless VT), Tier 2 (live PTY session), and Tier 3 (embedded GLES3 texture & CPU PNG capture).
- [3-Tier Architecture & Module Graph](architecture/overview.md) — Full module DAG, SIMD kernels, window-system boundary, and `memo` ownership model.
