# Quickstart

The three examples below walk through each tier of `libterm` using exact exported types and signatures: headless VT parsing (Tier 1), live PTY session management (Tier 2), and embedded GLES3 texture + CPU PNG rendering (Tier 3).

## Example 1: Tier 1 — Headless VT Parsing & Cell Inspection

Tier 1 requires zero PTYs, zero fonts, and zero C libraries. Create a `vt::Screen`, feed raw UTF-8/VT bytes via `feed_u8`, inspect cells, dirty row ranges, and export plain or ANSI text:

```fol
use std: pkg = {"std"};
use libterm: pkg = {"libterm"};

pro[] headless_vt_demo(): int = {
    // Allocate an 80x24 screen with default foreground/background RGB colors.
    var[mut] scr: libterm::vt::Screen = libterm::vt::new_screen(80, 24, 0xd8dee9, 0x0e1015);

    // Feed bold red text followed by a reset and plain text.
    var esc: str = .byte_to_str(27);
    var stream: str = esc + "[1;38;2;247;118;142mWARN" + esc + "[0m: ready\r\n";
    var raw: vec[u8] = .str_bytes(stream);
    scr.feed_u8([bor]raw);

    // Inspect cell (0, 0): 'W' with FLAG_BOLD and truecolor RGB 0xf7768e.
    var cell: libterm::vt::Cell = scr.cell_at(0, 0);
    var is_bold: bol = .bit_and(cell.flags, libterm::vt::FLAG_BOLD) != 0;
    var row0: str = scr.row_ascii_line(0);

    // Query inclusive dirty row range [r0, r1], then clear dirty bits.
    var dr: vec[int] = scr.dirty_row_range();
    scr.clear_dirty();

    // Serialize visible viewport without ANSI escapes (pass `true` for SGR sequences).
    var plain: str = scr.dump_viewport_ansi(false);
    std::io::echo_str(row0);
    std::io::echo_str("cp=" + std::fmt::int_to_str(cell.cp)
        + " fg=" + std::fmt::int_to_str(cell.fg)
        + " bold=" + std::fmt::int_to_str(.len(plain))
        + " dirty_r0=" + std::fmt::int_to_str(dr[0]));
    if (not is_bold) { return 1; } else {};
    return 0;
};
```

## Example 2: Tier 2 — Live PTY `Session`, `HostEvent` Draining & `send_key`

Tier 2 wraps `vt::Screen`, `input`, `proc`, and Linux PTY primitives inside `session::Session`. Spawn a shell or command with `session::spawn`, drive input with `send_key` / `write_str`, poll output with `poll_wait` (or integrate `sess.pty_fd()` into your own `poll`/`epoll` loop), and drain structured `HostEvent` records:

```fol
use std: pkg = {"std"};
use libterm: pkg = {"libterm"};

pro[] live_pty_session_demo(): int = {
    var[mut] opts: libterm::session::TermOptions = libterm::session::default_options();
    opts.cols = 100;
    opts.rows = 30;
    opts.shell = "/bin/sh";
    opts.args = { "-c", "printf '\\033]0;libterm-demo\\007hello from pty\\n'; read line; echo got:$line" };

    var[mut] sess: libterm::session::Session = libterm::session::spawn(opts);
    if (not sess.is_alive()) { return 1; } else {};

    // Read initial output (up to 100 ms timeout) and drain host events.
    var _n0: int = sess.poll_wait(100);
    var evs0: vec[libterm::session::HostEvent] = sess.drain_events();
    var[mut] i: int = 0;
    loop (i < .len(evs0)) {
        var ev: libterm::session::HostEvent = evs0[i];
        if (ev.kind == libterm::session::EVENT_TITLE) {
            std::io::echo_str("window title: " + ev.title);
        } else if (ev.kind == libterm::session::EVENT_CWD) {
            std::io::echo_str("cwd: " + ev.payload);
        } else {};
        i = i + 1;
    };

    // Send UTF-8 text and an X11 Return keysym (0xFF0D) via send_key.
    var _k1: int = sess.send_key(0x6f, 0, "ok", true);
    var _k2: int = sess.send_key(0xFF0D, 0, "", true);

    // Poll until the child exits and check EVENT_CHILD_EXIT.
    var[mut] tries: int = 0;
    loop (sess.is_alive() and tries < 20) {
        var _nr: int = sess.poll_wait(50);
        tries = tries + 1;
    };
    var evs1: vec[libterm::session::HostEvent] = sess.drain_events();
    var[mut] j: int = 0;
    loop (j < .len(evs1)) {
        if (evs1[j].kind == libterm::session::EVENT_CHILD_EXIT) {
            std::io::echo_str("child exited with code " + std::fmt::int_to_str(evs1[j].code));
        } else {};
        j = j + 1;
    };

    sess.close();
    return 0;
};
```

## Example 3: Tier 3 — Embedded GLES3 Texture & CPU RGBA8/PNG Capture

### 3a. Embedded GLES3 Offscreen Texture (for Host Compositors like `surf`)

When your host already owns a current GLES3/EGL context, call `gpu::open_embedded_gl` and `render::render_screen_embedded_gl`. `libterm` saves and restores host GL bindings around every render and resize call, syncs pending Kitty graphics ops automatically, clears `screen` dirty bits, and returns a `GL_TEXTURE_2D` handle containing top-down (`v = 0` at the top row), premultiplied `GL_RGBA8` pixels:

```fol
use libterm: pkg = {"libterm"};

pro[] embedded_gl_frame(sess[mut, bor]: libterm::session::Session): u32 = {
    // Open font face and allocate an offscreen GLES3 FBO + GL_RGBA8 texture on the current GL context.
    var[mut] face: libterm::pfont::FontFace = libterm::pfont::open("monospace", 15);
    var[mut] g: libterm::gpu::GpuRenderer = libterm::gpu::open_embedded_gl(640, 384);
    var[mut] store: libterm::media::MediaStore = libterm::media::new_media_store();

    // Render with incremental dirty-row VBO uploads.
    var tex_id: u32 = libterm::render::render_screen_embedded_gl(
        [mut, bor]g,
        [mut, bor]store,
        [mut, bor]face,
        sess.cfg,
        [mut, bor]sess.screen,
        true,
        true,
    );

    // Resize both the GL texture/FBO and the PTY grid when the host viewport changes.
    var _rc: int = libterm::gpu::resize([mut, bor]g, 800, 480);
    sess.resize_px(800, 480, libterm::pfont::cell_w([bor]face), libterm::pfont::cell_h([bor]face));

    // Re-render at explicit HiDPI scale (240 = 2.0x) with full_upload = true after resize.
    var tex_resized: u32 = libterm::render::render_screen_embedded_gl_ex(
        [mut, bor]g,
        [mut, bor]store,
        [mut, bor]face,
        sess.cfg,
        [mut, bor]sess.screen,
        true,
        true,
        240,
        true,
    );

    // Clean up GL objects and font handles when destroying the terminal pane.
    libterm::gpu::close([mut, bor]g);
    libterm::pfont::close([mut, bor]face);
    if (tex_resized != 0) { return tex_resized; } else {};
    return tex_id;
};
```

### 3b. Headless CPU RGBA8 Rasterization & PNG Export

For headless captures, thumbnails, or software fallback without any GPU context, use `render::render_screen_rgba` and `render::write_png_file`:

```fol
use libterm: pkg = {"libterm"};

pro[] capture_cpu_png(out_path: str): bol = {
    var[mut] opts: libterm::session::TermOptions = libterm::session::default_options();
    opts.cols = 80;
    opts.rows = 24;
    opts.theme = "tokyo-night";

    var[mut] sess: libterm::session::Session = libterm::session::open_headless(opts);
    sess.feed_str("libterm headless CPU screenshot\r\n");

    // Open a FreeType/HarfBuzz face (if face.ok is false, render_screen_rgba falls back to the built-in bitmap font).
    var[mut] face: libterm::pfont::FontFace = libterm::pfont::open("monospace", 15);
    var frame: libterm::render::RgbaFrame = libterm::render::render_screen_rgba(
        [bor]sess.screen,
        [mut, bor]face,
        face.ok,
        sess.cfg,
        true,
    );
    var ok: bol = libterm::render::write_png_file(out_path, frame.width, frame.height, [bor]frame.pixels);
    if (face.ok) { libterm::pfont::close([mut, bor]face); } else {};
    return ok;
};
```
