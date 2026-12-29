# PTY Session Manager (`session`)

`session` (`src/session/lib.fol`) is the Tier-2 embeddable terminal facade. It binds a `vt::Screen`, an `app::Config`, a non-blocking Linux PTY master fd, an output write queue, `input` encoders, `proc` inspection, animation timers, and a structured `HostEvent` queue into a single pure-FOL `Session` record with zero C dependencies.

## Configuration & Creation

### `TermOptions`

```fol
typ[exp] TermOptions: rec = {
    cols: int,           // Default: 80
    rows: int,           // Default: 24
    cell_w: int,         // Default: app::DEFAULT_CELL_WIDTH (8)
    cell_h: int,         // Default: app::DEFAULT_CELL_HEIGHT (16)
    scale_120: int,      // Fixed-point HiDPI scale (120 = 1.0x, 240 = 2.0x)
    scrollback: int,     // Default: vt::MAX_SCROLLBACK (1000)
    font_family: str,    // Default: "monospace"
    font_size: int,      // Default: 15
    theme: str,          // Optional built-in theme name (e.g. "tokyo-night")
    padding: int,        // Default: app::DEFAULT_PADDING (20)
    shell: str,          // Empty -> $SHELL -> "/bin/sh"
    args: vec[str],      // Command arguments passed to shell/executable
    cwd: str,            // Initial working directory
    env: vec[str],       // Extra "KEY=VAL" overrides
    term_env: str,       // Default: "xterm-256color"
};
```

### Constructors & Helpers

- `session::default_options(): TermOptions` — returns sensible defaults (`80x24`, `scale_120 = 120`, `xterm-256color`, `monospace` 15px).
- `session::options_to_config(opts: TermOptions): app::Config` — converts `TermOptions` into a full `app::Config` with computed pixel dimensions `(cols * cell_w + 2 * padding, rows * cell_h + 2 * padding)` and `beh.env_overrides = opts.env`.
- `session::open_headless(opts: TermOptions): Session` — creates an offline `Session` (`master_fd = -1`, `child_pid = -1`, `alive = false`) suitable for feeding VT streams directly via `feed_bytes` / `feed_str`, unit testing, or offline rendering. Automatically applies `opts.theme` if non-empty.
- `session::spawn(opts: TermOptions): Session` — calls `open_headless`, opens a PTY pair (`std::term::pty_open`), spawns the resolved shell with `app::pty_env_overrides_for(...)`, closes the slave fd in the parent, sets `O_NONBLOCK` on `master_fd`, and sets `alive = true`. Check `sess.is_alive()` to verify spawn success.

## Event Loop Integration, Non-Blocking I/O & Child Exit

A host compositor or event loop integrates `Session` without spawning background threads:

| Method | Signature | Behavior |
| --- | --- | --- |
| `pty_fd` | `(Session[bor])pty_fd(): int` | Returns the non-blocking PTY master fd (or `-1` if headless/closed) for inclusion in the host's `poll()`/`epoll()` set |
| `is_alive` | `(Session[bor])is_alive(): bol` | `true` while the spawned child process has not been reaped |
| `has_pending_write` | `(Session[bor])has_pending_write(): bol` | `true` when `out_buf` contains unsent bytes; host should monitor `POLL_OUT` on `pty_fd()` |
| `write_pty` | `(Session[mut, bor])write_pty(data[bor]: vec[u8]): int` | Appends bytes to `out_buf` and attempts an immediate non-blocking `flush_write()`; returns queued byte count or `-1` on fatal write error |
| `write_str` | `(Session[mut, bor])write_str(text: str): int` | Convenience wrapper converting `text` to UTF-8 bytes and calling `write_pty` |
| `flush_write` | `(Session[mut, bor])flush_write(): int` | Writes queued chunks (up to `32` iterations of `64 KiB` per call) until `EAGAIN`/`EWOULDBLOCK` or empty; compacts `out_buf` once `out_off > 4096` |
| `poll_read` | `(Session[mut, bor])poll_read(): int` | Flushes pending writes, reads up to `MAX_POLL_CHUNKS` (`16`) chunks of `64 KiB` (`POLL_CHUNK_BYTES`) into `screen.feed_u8`, flushes VT query replies back to the PTY, collects `HostEvent`s, sets `dirty = true`, and checks `poll_child_exit()`; returns bytes read (`>= 0`) or `-1` on EOF/exit with 0 bytes |
| `poll_wait` | `(Session[mut, bor])poll_wait(timeout_ms: int): int` | Calls `std::unix::poll` on `pty_fd()` with `POLL_IN` (plus `POLL_OUT` if `has_pending_write()`) for up to `timeout_ms`, then calls `poll_read()` |
| `poll_child_exit` | `(Session[mut, bor])poll_child_exit(): bol` | Checks `std::os::child_running(child_pid)`; if exited, drains up to `64` trailing PTY chunks, collects events, reaps via `await_child`, marks `alive = false`, and enqueues `EVENT_CHILD_EXIT` |
| `feed_bytes` / `feed_str` | `(Session[mut, bor])feed_bytes(data[bor]: vec[u8])` / `feed_str(text: str)` | Feeds raw bytes directly into `screen`, flushes any replies (if PTY open), collects `HostEvent`s, and marks `dirty = true` |

## Input Forwarding & Host Mapping Helpers

### Pure Host Translation Helpers

- `session::mods_from_xkb(xkb_mask: int): int` — maps XKB/Wayland modifier bits (`1`=Shift, `2`=Caps, `4`=Ctrl, `8`=Alt, `16`=Num, `64`=Super) to `libterm` `MOD_*` bits.
- `session::button_from_x11(btn: int): int` — maps X11 button numbering (`1`=left, `2`=middle, `3`=right) to terminal button indices (`0`, `1`, `2`).
- `session::button_from_evdev(btn: int): int` — maps Linux evdev mouse codes (`272`=left, `274`=middle, `273`=right) to `0`, `1`, `2`.
- `sess.px_to_cell(px_x: int, px_y: int): vec[int]` — converts viewport pixel coordinates (subtracting `cfg.padding`) into clamped `{ col, row }`.

### Keyboard, Mouse, Paste & Focus Methods

Constants exported by `session`:
- Key event types: `KEY_EV_PRESS = 1`, `KEY_EV_REPEAT = 2`, `KEY_EV_RELEASE = 3`.
- Mouse event kinds: `MOUSE_PRESS = 1`, `MOUSE_RELEASE = 2`, `MOUSE_MOTION = 3`, `MOUSE_WHEEL = 4`.
- Clipboard targets: `CLIP_TARGET_CLIPBOARD = 1`, `CLIP_TARGET_PRIMARY = 2`.

| Method | Signature | Behavior |
| --- | --- | --- |
| `send_key` | `send_key(keysym: int, mods: int, text: str, pressed: bol): int` | Forwards X11/Unicode keysym press or release via `send_key_ex` |
| `send_key_ex` | `send_key_ex(keysym: int, mods: int, text: str, ev_type: int): int` | Scrolls to bottom & clears selection on typing, handles multi-codepoint IME commits (raw UTF-8 or Kitty `KITTY_REPORT_TEXT`), maps X11 keysyms (`0xFF08..0xFFFF`, `0x01000000..0x0110FFFF`, ASCII) to evdev + unshifted/shifted/base codepoints, and encodes via `input::encode_key_full` using current `screen` modes |
| `send_evdev_key` | `send_evdev_key(evdev_code: int, cp: int, mods: int, pressed: bol): int` | Encodes a Linux evdev keycode + UTF-32 codepoint directly |
| `send_evdev_key_ex` | `send_evdev_key_ex(evdev_code: int, text: str, mods: int, ev_type: int): int` | Encodes a Linux evdev keycode + UTF-8 text string with press/repeat/release |
| `send_mouse` | `send_mouse(button, col, row, px_x, px_y, mods, kind): int` | Calls `send_mouse_ex(..., clicks = 1)` |
| `send_mouse_ex` | `send_mouse_ex(button, col, row, px_x, px_y, mods, kind, clicks): int` | Dispatches in order: (1) OSC 44600 UIKit pointer hover/click (emitting `EVENT_UIKIT_ACTION`), (2) terminal mouse reporting (`screen.mouse_mode > 0`, bypassed when `cfg.mouse_shift_capture` and `Shift` is held), (3) host-side `Ctrl+Click` URL opening (`EVENT_OPEN_URL`), 1/2/3-click & `Alt`-rect selection with edge autoscroll, hover URL tracking, and scrollback / `?1007` alt-scroll wheel handling |
| `send_paste` | `send_paste(text: str): int` | Resets scroll view, sanitizes & wraps in `ESC [ 200 ~ ... ESC [ 201 ~` when `screen.bracketed_paste` is enabled, and writes to PTY |
| `send_focus` | `send_focus(focused: bol): int` | Updates `self.focused`, marks dirty on change, and emits `ESC [ I` / `ESC [ O` when DEC mode `?1004` (`focus_reporting`) is active |
| `reply_clipboard` | `reply_clipboard(target: str, text: str, use_bel: bol): int` | Formats and sends an OSC 52 reply via `osc::format_osc52_reply` in response to `EVENT_CLIPBOARD_READ` |
| `set_clipboard_policy` | `set_clipboard_policy(read_allow: bol, write_allow: bol): non` | Configures whether OSC 52 clipboard reads and writes are permitted (default: write allowed, read denied) |

## Scrollback, Selection, Timers, Themes, Resize & Dirty State

### Scrollback & Selection

- `sess.view_offset(): int` — lines scrolled back into history (`0` = live bottom).
- `sess.scroll_up(lines: int)` / `sess.scroll_down(lines: int)` — scroll by exact line count.
- `sess.scroll_page_up()` / `sess.scroll_page_down()` — scroll by `max(1, rows - 1)` lines.
- `sess.scroll_to_bottom()` — snap back to `view_offset = 0`.
- `sess.selected_text(): str` — returns current selection text (empty if inactive).
- `sess.clear_selection()` — clears active selection and marks dirty.

### Animation & Synchronized Output Timers

- `sess.tick(now_ms: int): bol` — advances Kitty animations, OSC 44200 layer animations, OSC 44600 UIKit animations, OSC 44500–44503 toasts/menus/popovers/pills, and enforces the `SYNC_TIMEOUT_MS = 250` ms watchdog on DEC mode `?2026` synchronized output. Returns `true` (and sets `dirty = true`) if visual state changed.
- `sess.next_tick_ms(now_ms: int): int` — computes the shortest remaining millisecond deadline across all active animations, toasts, layer animations (`16 ms`), and `?2026` sync watchdog, or `-1` if no timer is pending.

### Live Themes, Palettes & Config

- `sess.apply_palette(fg_rgb, bg_rgb, cursor_rgb, ansi16[bor]: vec[int])` — updates `cfg` and applies the palette live to `screen` via `apply_full_theme`, flushing any mode `2031` color-scheme notifications.
- `sess.apply_theme(name: str)` — applies a built-in preset (`"tokyo-night"` / `"tokyonight"`, `"catppuccin-mocha"` / `"mocha"`, `"catppuccin-latte"` / `"latte"` / `"solarized-light"` / `"light"`, `"nord"`, `"dracula"`) or refreshes the current `cfg` palette.
- `sess.set_config(cfg: app::Config)` — replaces `sess.cfg`, reapplies theme, clipboard policy, and UIKit padding, flushes replies, and marks dirty.

### Resizing, Dirty Flag, `/proc` & Teardown

- `sess.resize(cols, rows, cell_w, cell_h)` — updates dimensions, reflows `screen`, calls `std::term::pty_resize` (`TIOCSWINSZ`), and emits an in-band resize report (`CSI 48 ; rows ; cols ; px_h ; px_w t`) when DEC mode `?2048` (`inband_resize`) is active.
- `sess.resize_px(px_w, px_h, cell_w, cell_h)` — computes `cols`/`rows` after subtracting `2 * cfg.padding` and delegates to `resize(...)`.
- `sess.is_dirty(): bol`, `sess.clear_dirty()`, `sess.mark_dirty()` — coarse session-level repaint flag (distinct from `screen.clear_dirty()`).
- `sess.proc_snapshot(): proc::ProcSnapshot` — delegates to `proc::snapshot(master_fd, child_pid, screen.cwd)`.
- `sess.close()` — graceful teardown: sends `SIGHUP` to `child_pid`, polls up to `150 ms` (`10 x 15 ms`), escalates to `SIGKILL` (`9`) if still running, reaps via `await_child`, closes `master_fd`, and clears `out_buf`.
- `sess.close_now()` — immediate teardown: sends `SIGHUP` + `SIGKILL`, reaps, closes `master_fd`, and clears `out_buf` with zero sleep.

## Structured Host Events (`HostEvent` & `EVENT_*`)

Drain queued events after `poll_read()`, `poll_wait()`, `feed_bytes()`, or `send_mouse_ex()` via `sess.drain_events(): vec[HostEvent]`:

```fol
typ[exp] HostEvent: rec = {
    kind: int,
    code: int,
    value: int,
    target: str,
    title: str,
    payload: str,
    flag: bol,
};
```

Every `EVENT_*` constant and the exact fields populated for each event kind:

| Constant | Value | `code` | `value` | `target` | `title` | `payload` | `flag` | Trigger |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `EVENT_NONE` | `0` | `0` | `0` | `""` | `""` | `""` | `false` | Sentinel / unused |
| `EVENT_TITLE` | `1` | `0` | `0` | `""` | New title | New title | `false` | OSC 0 / OSC 2 window title change |
| `EVENT_BELL` | `2` | `0` | Monotonic bell seq | `""` | `""` | `""` | `false` | BEL (`0x07`) received |
| `EVENT_CWD` | `3` | `0` | `0` | `""` | `""` | Normalized path | `false` | OSC 7 working directory change (`file://host/path` percent-decoded to `/path`) |
| `EVENT_CLIPBOARD_WRITE` | `4` | `CLIP_TARGET_CLIPBOARD` (`1`) or `CLIP_TARGET_PRIMARY` (`2`) | `0` | `"c"` or `"p"` | `""` | Decoded UTF-8 text | `false` | OSC 52 write (when `clipboard_write` allowed) |
| `EVENT_CLIPBOARD_READ` | `5` | Target bitmask | `0` | Selection string (e.g. `"c"`) | `""` | `""` | `use_bel` | OSC 52 `?` query (when `clipboard_read` allowed); respond via `sess.reply_clipboard(ev.target, text, ev.flag)` |
| `EVENT_HYPERLINK` | `6` | `0` | 1-based link index (`0` on close) | `""` | `""` | URI (`""` on close) | `false` | OSC 8 hyperlink opened or closed |
| `EVENT_OPEN_URL` | `7` | `0` | `0` | `""` | `""` | Resolved URL or path | `false` | `Ctrl+Click` on an OSC 8 link, detected URL, or file path in `send_mouse_ex` |
| `EVENT_NOTIFY` | `8` | Urgency level | Monotonic notify seq | Notification ID | Title | Body text | `false` | OSC 9 / OSC 99 / OSC 777 desktop notification |
| `EVENT_PROGRESS` | `9` | Progress state (`0`–`4`) | Progress value (`0`–`100`) | `""` | `""` | `""` | `false` | OSC 9;4 ConEmu/Windows Terminal progress bar state change |
| `EVENT_UIKIT_ACTION` | `10` | `0` | `0` | Widget ID | `""` | `"click"` | `false` | Interactive click on an OSC 44600 UIKit widget |
| `EVENT_LAYER_DIRTY` | `11` | `0` | Layer signature hash | `""` | `""` | `""` | `false` | OSC 44200–44205 layer or OSC 44600 UIKit generation changed |
| `EVENT_CHILD_EXIT` | `12` | Child exit code | Reaped child PID | `""` | `""` | `""` | `false` | Spawned child exited and was reaped by `poll_child_exit()` |
| `EVENT_POINTER_SHAPE` | `13` | `0` | `0` | `""` | `""` | CSS cursor name (e.g. `"pointer"`, `""` reset) | `false` | OSC 22 pointer cursor shape changed |
