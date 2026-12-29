# Input Encoders, Gestures & `/proc` (`input`, `proc`)

The `input` module (with its nested `input/gesture` sub-module) converts host keyboard, pointer, and paste events into standard and modern terminal escape sequences. The `proc` module inspects Linux `/proc` to identify the foreground process tree, terminal multiplexers, and SSH sessions. Both modules are 100% pure FOL with zero C dependencies.

## Modifier Bitmask (`MOD_*`)

`input` defines an 8-bit modifier bitmask (also re-exported by `session`):

| Constant | Bit Value | Meaning | Predicate |
| --- | --- | --- | --- |
| `MOD_SHIFT` | `1` | Shift | `has_shift(mods)` |
| `MOD_CTRL` | `2` | Control | `has_ctrl(mods)` |
| `MOD_ALT` | `4` | Alt / Option | `has_alt(mods)` |
| `MOD_SUPER` | `8` | Super / Meta / Command | `has_super(mods)` |
| `MOD_CAPS` | `16` | Caps Lock | `has_caps(mods)` |
| `MOD_NUM` | `32` | Num Lock | `has_num(mods)` |
| `MOD_HYPER` | `64` | Hyper | `has_hyper(mods)` |
| `MOD_META` | `128` | Meta (distinct from Super in Kitty) | `has_meta(mods)` |

`apply_modifier_remap(mods, spec)` supports comma-separated remapping rules such as `"alt:meta,super:ctrl"`. `vt_switch_target(evdev_code, mods)` detects `Ctrl+Alt+F1..F12` and returns the target VT number `1..12` (or `0`).

## Keyboard Encoders (`input/lib.fol`, `input/kitty_kbd.fol`)

The primary entry point is `input::encode_key_full(...)` (with simplified wrappers `encode_key_ex` and `encode_key`):

```fol
fun[exp] encode_key_full(
    evdev_code: int,
    text_cp: int,
    unshifted_cp: int,
    shifted_cp: int,
    base_cp: int,
    keysym: int,
    mods: int,
    event_type: int,      // KEY_EV_PRESS (1), KEY_EV_REPEAT (2), KEY_EV_RELEASE (3)
    app_cursor: bol,      // DECCKM (?1)
    app_keypad: bol,      // DECKPAM
    kitty_flags: int,     // Active Kitty progressive enhancement flags (0..31)
    mok: int,             // XTerm modifyOtherKeys level (0, 1, or 2)
    backarrow_bs: bol,    // DECBKM (?67): true -> 0x08 BS, false -> 0x7F DEL
    lnm: bol,             // LNM (mode 20): true -> CR+LF, false -> CR
): vec[int]
```

Encoding dispatches cleanly across four protocol modes:

1. **Legacy & Application Cursor Mode (`kitty_flags == 0`, `mok == 0`)**:
   - Releases (`KEY_EV_RELEASE`) return empty `{}`.
   - Arrows emit `ESC O A/B/C/D` when `app_cursor` is active and unmodified, `ESC [ A/B/C/D` otherwise, or `ESC [ 1 ; <mod> A/B/C/D` when modified (`csi_mod_param = 1 + shift + 2*alt + 4*ctrl`).
   - Navigation & function keys: `Home`/`End` (`ESC [ H/F`), `Insert`/`Delete`/`PageUp`/`PageDown` (`2~`/`3~`/`5~`/`6~`), `F1..F4` (`ESC O P/Q/R/S` or `ESC [ 1;<mod> P/Q/R/S`), `F5..F12` (`15~..24~`).
   - `Shift+Tab` emits `ESC [ Z`; `Backspace` honors `backarrow_bs` (`0x08` vs `0x7F`, flipped under `Ctrl`, prefixed with `ESC` under `Alt`); `Enter` honors `lnm` (`0x0D` vs `0x0D 0x0A`).
   - `Ctrl+a..z`, `Ctrl+@/Space`, `Ctrl+^`, `Ctrl+_/`, `Ctrl+?` map to C0 controls (`0x00..0x1F`, `0x7F`), with `ESC` prefix when `Alt` is held. Printable UTF-8 text passes through with `ESC` prefix when `Alt` is held.
2. **XTerm `modifyOtherKeys` (`mok == 1` or `2`)**:
   - Encodes modified keys as `CSI 27 ; <mod> ; <codepoint> ~`.
   - Level `1` disambiguates modified `Enter`/`Tab`/`Esc`/`Shift+Backspace`/`Ctrl+Shift+<key>`/`Ctrl+0..9`.
   - Level `2` encodes all `Ctrl`/`Alt`-modified keys plus `Shift+Enter`/`Tab`/`Backspace`/`Space`.
3. **Full Kitty Keyboard Protocol (`kitty_flags > 0`, `kitty_kbd.fol`)**:
   - Supports all five progressive enhancement flag bits:
     - `KITTY_DISAMBIGUATE = 1`
     - `KITTY_REPORT_EVENTS = 2` (appends `:2` repeat / `:3` release to modifiers)
     - `KITTY_REPORT_ALT_KEYS = 4` (appends `:shifted:base` codepoints)
     - `KITTY_REPORT_ALL_KEYS = 8` (reports modifiers, locks, and all keys as CSI sequences)
     - `KITTY_REPORT_TEXT = 16` (appends `;cp1:cp2` associated UTF-32 text; multi-codepoint IME commits use `encode_kitty_text_cps`)
   - Maps all 8 Kitty modifier bits (`kitty_mod_bits`: Shift=1, Alt=2, Ctrl=4, Super=8, Hyper=16, Meta=32, CapsLock=64, NumLock=128).
   - Emits full Kitty Private Use Area (PUA) functional key numbers: lock keys (`57358..57360`), `SysRq`/`Pause`/`Menu` (`57361..57363`), `F13..F35` (`57376..57398`), numpad digits/operators/nav (`57399..57427`, respecting `MOD_NUM`), media keys (`57428..57440`), and left/right modifier keys (`57441..57454`).

## Mouse Protocol Encoders (`input/mouse.fol`)

`mouse_format_for(sgr_pixels, sgr, urxvt, utf8)` selects the active coordinate encoding in priority order:

| Constant | Value | DEC Mode | Wire Format |
| --- | --- | --- | --- |
| `MOUSE_FMT_SGR_PIXELS` | `4` | `?1016` | `ESC [ < Cb ; px_x ; px_y M/m` (press `M`, release `m`, arbitrary pixel coords, supports extra buttons `>= 128`) |
| `MOUSE_FMT_SGR` | `3` | `?1006` | `ESC [ < Cb ; col+1 ; row+1 M/m` (1-based cells, no 223-column limit) |
| `MOUSE_FMT_URXVT` | `2` | `?1015` | `ESC [ (Cb+32) ; col+1 ; row+1 M` (release encoded as button `3`) |
| `MOUSE_FMT_UTF8` | `1` | `?1005` | `ESC [ M <utf8(Cb+32)> <utf8(col+33)> <utf8(row+33)>` (clamped to `2014`) |
| `MOUSE_FMT_LEGACY` | `0` | `?9` / `?1000` / `?1002` / `?1003` | 6-byte X10/VT200 `ESC [ M (Cb+32) (col+33) (row+33)` (clamped to `222`) |

Supporting mouse helpers:

- `encode_mouse_event(mouse_mode, fmt, button, mods, col, row, px_x, px_y, pressed)` — adds `mouse_mod_bits(mods)` (`Shift=4`, `Alt=8`, `Ctrl=16`), handles X10 `?9` press-only rules, and formats the wire bytes.
- `evdev_mouse_button(code)` — maps Linux evdev buttons `272`->`0` (left), `274`->`1` (middle), `273`->`2` (right), and side/extra buttons `275..278`->`128..131`.
- `wheel_mouse_button(axis, delta)` — maps vertical wheel to `64`/`65` and horizontal wheel to `66`/`67`.
- `encode_alt_scroll(up, app_cursor, lines)` — synthesizes Up/Down arrow sequences for alternate-screen scrollwheel mode (`?1007`).

## Bracketed Paste Sanitization (`input/lib.fol`)

`wrap_paste(text, bracketed)`:

- When `bracketed == false`, returns the raw UTF-8 byte vector.
- When `bracketed == true` (DEC mode `?2004`), strips any embedded `ESC [ 200 ~` and `ESC [ 201 ~` sequences via `sanitize_paste_bytes` to prevent paste-escape injection attacks, then wraps the sanitized payload in `ESC [ 200 ~ ... ESC [ 201 ~`.

## Temporal Gesture State Machine (`input/gesture`)

`input/gesture` provides a deterministic, timer-driven `GestureEngine` (`new_gesture_engine()`) with zero OS dependencies and an O(1) 256-bit evdev fast-path bitmap (`watched_w0..watched_w3`; `is_fast_path(evdev)` bypasses the entire engine for unbound keys).

### Gesture Kinds & Tap-Hold Flavors

| Kind Constant | Value | Behavior |
| --- | --- | --- |
| `GEST_HOLD` | `1` | Timed hold with optional multi-stage `HoldStage` thresholds and armed sub-key chords |
| `GEST_TAP_HOLD` | `2` | Dual-role key (tap vs hold, e.g. home-row modifiers or hold-for-layer) |
| `GEST_TAP_DANCE` | `3` | Multi-tap (`TapSlot` per `tap_count`) with per-tap hold variants |
| `GEST_COMBO` | `4` | Simultaneous multi-key chord within `combo_window_ms` |
| `GEST_BARE_MOD` | `5` | Standalone modifier tap cancelled automatically if any intervening key is pressed |
| `GEST_SEQUENCE` | `6` | Multi-step timed key sequence (`SeqStep` + `seq_timeout_ms`) |

Tap-hold resolution flavors: `FLAVOR_BALANCED` (`0`, permissive hold when an intervening key is pressed and released inside the hold), `FLAVOR_HOLD_PREFERRED` (`1`, promotes to hold immediately on any other key press), `FLAVOR_TAP_PREFERRED` (`2`, waits for full `hold_ms`), and `FLAVOR_EAGER` (`3`, passes initial press through without deferral).

### State Machine Lifecycle & Output Actions

Drive the engine from a host event loop with five methods:

- `engine.on_key_press(evdev, unshifted, utf32, base_mods, ctx, now_ms)` -> `GestureStepOut { consumed, suppress_repeat, actions }`
- `engine.on_key_release(evdev, unshifted, utf32, base_mods, ctx, now_ms)` -> `GestureStepOut`
- `engine.on_pointer(ptr_code, base_mods, now_ms)` -> `GestureStepOut` (matches `PTR_WHEEL_UP/DOWN/LEFT/RIGHT`, `PTR_BTN_LEFT/RIGHT/MIDDLE` bound as armed sub-keys)
- `engine.nearest_deadline_ms(now_ms)` -> next timeout in ms (`-1` if idle) for host `poll()`/`timerfd`
- `engine.tick(now_ms, ctx)` -> `vec[GestureAction]` (advances holds, stages, progress ticks, combo/tap-dance expiry, layer timeouts, and timed macro playback)
- `engine.reset_on_focus_loss(now_ms)` -> atomically cancels active holds, pending taps, momentary layers, and virtual modifiers

Each emitted `GestureAction` carries a `kind`: `GACT_EMIT_KEY` (`1`), `GACT_RUN_ACTION` (`2`), `GACT_INVOKE_LUA` (`3`), `GACT_LAYER_PUSH` (`4`), `GACT_LAYER_POP` (`5`), `GACT_LAYER_CLEAR` (`6`), `GACT_SEND_PTY` (`7`, used for OSC 44700 app gesture replies), `GACT_HOOK_EVENT` (`8`), or `GACT_REMAP_KEY` (`9`).

### Layers, Context Guards & Macros

- **Layer Stack (`layers.fol`)**: Supports `LAYER_LOCKED` (`0`), `LAYER_MOMENTARY` (`1`, released when `owner_evdev` lifts), and `LAYER_ONESHOT` (`2`, pops after one key) with optional `transparent` fallthrough and `timeout_ms` expiry (`push_layer`, `push_layer_owned`, `pop_layer`, `clear_layers`).
- **Context Guards (`ContextGuard`)**: Filter specs by `alt_screen`, `in_mux`, `has_selection`, `fg_procs` / `not_fg_procs` (with `*`/`?` globbing), `shell`, and `cwd_glob` evaluated against `GestureContext`.
- **Macro Recording & Playback (`macro.fol`)**: `macro_record_start(name, now_ms)`, `macro_record_stop()`, and `macro_play(name, speed_pct, instant, now_ms)`.

## Linux `/proc` Process Tree & Mux/SSH Inspector (`proc`)

`proc` reads `/proc/<pid>/comm`, `cmdline`, `exe`, `cwd`, `environ`, `stat`, and `statm` directly in pure FOL:

```fol
typ[exp] ProcEntry: rec = {
    pid: int,
    ppid: int,
    pgid: int,
    name: str,
    exe: str,
    cmdline: vec[str],
    cwd: str,
    depth: int,
};

typ[exp] ProcSnapshot: rec = {
    shell_pid: int,
    shell_name: str,
    shell_exe: str,
    shell_cmdline: vec[str],
    fg_pid: int,
    fg_pgid: int,
    fg_name: str,
    fg_exe: str,
    fg_cmdline: vec[str],
    fg_cwd: str,
    fg_is_shell: bol,
    in_mux: bol,
    mux_name: str,
    in_ssh: bol,
    ssh_target: str,
    tree: vec[ProcEntry],
};
```

### Exported `proc` API

| Routine | Behavior |
| --- | --- |
| `proc::snapshot(pty_master, child_pid, osc_cwd)` | Walks the child process tree, queries the PTY foreground process group via `std::term::getpgrp(pty_master)`, resolves foreground process details (preferring `osc_cwd` over `/proc/<fg>/cwd` when non-empty), and populates `in_mux`/`mux_name` and `in_ssh`/`ssh_target` |
| `proc::walk_process_tree(root_pid)` | BFS walk of descendants under `root_pid` (bounded to depth `8` and `64` entries) |
| `proc::tree_memory_bytes(root_pid)` | Sums resident set size (`read_rss_bytes` from `/proc/<pid>/statm` * 4096) across the entire subtree |
| `proc::read_comm` / `read_cmdline` / `read_exe` / `read_cwd` / `read_environ` / `read_rss_bytes` / `read_proc_entry` | Single-PID `/proc` accessors |
| `proc::detect_multiplexer(tree, fg_env)` | Detects `hexe`, `tmux`, `zellij`, `screen`, `dvtm`, `abduco`, or `byobu` from process names and `HEXE_FLOAT`/`HEXE_SESSION`/`TMUX`/`ZELLIJ`/`ZELLIJ_SESSION_NAME`/`STY` environment variables |
| `proc::detect_ssh(tree, fg_env)` | Detects `ssh`, `mosh`, `mosh-client`, `et`, or `waypipe` (extracting target argument from `cmdline`) or `SSH_CONNECTION` from environment |
| `proc::tree_has_process(tree, pat)` | Case-insensitive substring match against `name` or `exe` across the tree |
