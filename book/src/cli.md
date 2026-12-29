# Diagnostic CLI (`libterm`)

`libterm` includes a standalone diagnostic CLI built from [`cmd/main.fol`](../../cmd/main.fol) (version `0.1.0`). It is intended for inspecting environment capabilities, dumping VT screen output in CI, capturing headless CPU or GPU PNG screenshots, and running an inline smoke self-test.

---

## Invocation

```sh
libterm <command> [options]
```

Or via `oslo` from the repository root (`.make.lua`):

```sh
oslo make run -- info
oslo make run -- selftest
```

---

## Commands & Flags

| Command / Flag | Description |
|---|---|
| `-h`, `--help` | Print usage summary and exit `0` |
| `-V`, `--version` | Print `libterm 0.1.0` and exit `0` |
| `info` | Print library version, default font/cell metrics, Fontconfig status, and GPU / DRM render-node capabilities |
| `dump` | Feed VT bytes (from `stdin` or `--cmd CMD`) into a headless screen and print plain trimmed lines to `stdout` |
| `screenshot` | Render VT output (from `stdin` or `--cmd CMD`) to a PNG image via CPU software rendering or `--gpu` DMA-BUF rendering |
| `selftest` | Run inline VT parser, `Session`, `FontFace`/fallback, RGBA software renderer, and PNG encoder smoke checks |

### Options for `dump` and `screenshot`

| Option | Default | Description |
|---|---|---|
| `--cols N` | `80` | Terminal width in columns |
| `--rows N` | `24` | Terminal height in rows |
| `--cmd CMD` | *(none)* | Spawn `/bin/sh -c CMD` inside a real PTY via `session::spawn` (5,000 ms deadline) instead of reading `stdin` |
| `-o PATH`, `--out PATH` | *(required for `screenshot`)* | Output PNG file path |
| `--gpu` | off | (`screenshot` only) Render via `render::write_screen_png_gpu_media` (standalone Mesa DMA-BUF, auto-falling back to CPU if no DRM render node is present) |

### Input Mode: Stdin vs `--cmd`

- **Stdin headless mode** (default when `--cmd` is omitted): Reads raw VT/ANSI/OSC/Kitty bytes from `stdin` directly into `vt::Screen` without allocating a PTY. Ideal for deterministic snapshot testing of escape sequences.
- **PTY command mode** (`--cmd CMD`): Spawns `/bin/sh -c CMD` through `session::spawn`, pumps `poll_read()` and `tick()` until the child exits or a 5,000 ms deadline elapses, and then dumps or captures the resulting screen state.

---

## Exit Codes

| Exit Code | Meaning |
|---|---|
| `0` | Success (`--help`, `--version`, `info`, `dump`, successful `screenshot`, passing `selftest`) |
| `1` | Runtime failure (PNG write error, session failure, or failing `selftest` check) |
| `2` | CLI usage error (unknown command, missing required `-o`/`--out`, invalid `--cols`/`--rows`) |

---

## Examples

Inspect environment and GPU capabilities:

```sh
libterm info
```

Parse ANSI sequences from `stdin` and dump plain text:

```sh
printf '\033[1;32mhello\033[0m world\r\n' | libterm dump --cols 40 --rows 4
```

Capture a CPU PNG screenshot of a shell command:

```sh
libterm screenshot --cols 100 --rows 30 --cmd "ls --color=always -la" -o listing.png
```

Capture a GPU-rendered PNG screenshot of OSC 44xxx / Kitty graphics from `stdin`:

```sh
cat demo_scene.vt | libterm screenshot --cols 80 --rows 24 --gpu -o scene.png
```

Run the quick smoke self-test:

```sh
libterm selftest
```
