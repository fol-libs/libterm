# Acknowledgments

`libterm` is extracted and decoupled from the [`term`](https://github.com/termworks/term) GPU-accelerated terminal emulator to provide a reusable, embeddable terminal library for FOL applications.

## Standards & Protocols

- **VT100 / VT220 / VT500 & XTerm Control Sequences** (DEC / Thomas E. Dickey) — CSI, DCS, OSC, margins, SGR, and mouse reporting semantics.
- **WHATWG Encoding Standard** — streaming UTF-8 decoder behavior and replacement rules.
- **Unicode Annex #9 (UAX #9)** & **UAX #11 / #29** — BiDi reordering, East Asian width, and grapheme cluster segmentation.
- **Kitty Terminal Protocols** (Kovid Goyal) — Kitty keyboard protocol, Kitty graphics protocol (`APC G...`), OSC 99 notifications, OSC 66 text sizing, OSC 5522 multi-MIME clipboard, and OSC 5113 file transfer.
- **Sixel Graphics** (DEC VT340) — DCS `q` raster graphics decoding.
- **OSC 133 Shell Integration** (FinalTerm / iTerm2 / WezTerm / Ghostty) — prompt, command, and output semantic marks.
- **Slug Algorithm** (Eric Lengyel) — GPU Bezier curve glyph rendering concepts.
- **`term` OSC 44XXX Extensions** (MIT, Copyright (c) 2026 bresilla) — capability discovery, cell introspection, palette namespaces, per-cell opacity, dynamic palette tones, multi-layer compositing, vector canvas, UIKit chrome, gestures, and glyph transforms.

## Native Library Ecosystem

- **FreeType**, **Fontconfig**, **HarfBuzz** (via [`libbuzz`](https://github.com/fol-libs/libbuzz)), **zlib**, **libjpeg-turbo**, **OpenGL ES 3.1 / EGL / Mesa GBM / libdrm**.
