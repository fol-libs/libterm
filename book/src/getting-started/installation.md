# Installation & Dependencies

`libterm` is a pure FOL library exporting its `root` module and `libterm` artifact (propagating its `lt_*` C-import declarations to consuming executables) alongside an integrated test runner (`libterm-test`, root `test/main.fol`), all compiled under FOL's `memo` ownership model.

## Platform Requirement (`x86_64-linux`)

`libterm` explicitly targets **`x86_64-linux`**:

- Four System V AMD64 assembly SIMD kernels (`src/vt/vt_simd.asm`, `src/kitty/b64_simd.asm`, `src/media/png_simd.asm`, `src/gpu/vbo_simd.asm`) are compiled unconditionally into the library. Each kernel performs runtime `CPUID`/`XGETBV` detection to dispatch between **AVX2** and baseline **SSE2** paths.
- Process inspection (`proc`) reads Linux `/proc/<pid>/*` virtual files, and PTY management (`session`) uses Linux POSIX PTY primitives through `std::term` and `std::unix`.

## Adding `libterm` in `build.fol`

Declare `libterm` as a Git dependency in your project's `build.fol`:

```fol
build.add_dep({
    alias = "libterm",
    source = "git",
    target = "git+https://github.com/fol-libs/libterm.git",
    version = "tag:v0.2.0",
});
```

Inside your FOL modules, import the library root or specific sub-modules:

```fol
use libterm: pkg = {"libterm"};
```

> **Note:** FOL automatically propagates `libterm`'s `lt_*` dynamic C imports (and transitive `libbuzz` `ft`/`fc`/`hb` imports) when a target links `libterm`. Because all `libterm` native imports are prefixed with `lt_*`, they never collide with a host application's own `gl`, `egl`, `gbm`, or `drm` C-import aliases.

## Pure-FOL `fol-libs` Dependencies (6 Packages)

`build.fol` pulls six `fol-libs` packages (all pinned at `tag:v0.1.0`):

| Package | Used By | Native C Deps | Role in `libterm` |
| --- | --- | --- | --- |
| `libunic` | `app`, `vt` | None | Unicode 16.0.0 UTF-8 codec, East Asian / Emoji display width, UAX #29 grapheme break classes, and UAX #9 BiDi resolution & mirroring |
| `libcolr` | `app`, `vt` | None | sRGB / OKLab / OKLCH color-space conversion, Bjorn Ottosson gamut mapping, and tone transfer curves powering OSC 44105 and UIKit themes |
| `libregx` | `vt` | None | Linear-time PikeVM + Lazy DFA regex compiler and matcher for scrollback search and custom link/hint patterns |
| `libcode` | `osc`, `vt` | None | RFC 4648 standard/unpadded/URL-safe Base64 encoding, decoding, and validation across OSC 52/99/1337/5113/5522/445xx and glyph protocols |
| `libhash` | `media` | None | Slicing-by-8 IEEE CRC-32 and deferred-modulo Adler-32 checksums for PNG chunk framing and stored-zlib encoding |
| `libbuzz` | `pfont`, `sprites` | `freetype2`, `fontconfig`, `harfbuzz` | 8-tier font fallback & OpenType shaping (`pfont`), plus shared block, sextant, core Powerline, and FiraCode progress sprite rasterizers (`sprites`) |

## Native C Dependencies (9 Unique Dynamic Libraries)

Tier 1 (`vt`, `osc`, `kitty`, `input`, `app`, `proc`, `font`, `sprites`, `slug`, `colrv1`, `media`) and Tier 2 (`session`) have **zero C dependencies** (excluding `libbuzz/sprites` pure-FOL routines). Tier 3 (`pfont`, `gpu`, `render`, `dynlib`) binds **9 unique dynamic C libraries** discovered via `pkg-config`: **7 direct `lt_*` imports** in `binds.fol` plus **3 transitive imports** from `libbuzz` (`tag:v0.1.0`), with `freetype2` deduplicated across `lt_ft2` and `ft`.

| # | `pkg-config` Name | C-Import Alias | Declared In | Headers Imported | Role in `libterm` |
| --- | --- | --- | --- | --- | --- |
| 1 | `zlib` | `lt_zlib` | `binds.fol` (`attach_render`) | `zlib.h` | `compress` / `uncompress` for PNG encoding/decoding and compressed Kitty media |
| 2 | `libturbojpeg` | `lt_tjpeg` | `binds.fol` (`attach_render`) | `turbojpeg.h` | Hardware-accelerated JPEG decoding (`TjHandle` / `tjDecompress2`) for background & Kitty images |
| 3 | `glesv2` | `lt_gl` | `binds.fol` (`attach_render`) | `GLES3/gl31.h` | OpenGL ES 3.0/3.1 shaders, VAOs/VBOs, instanced & compute passes, atlases, FBOs, `glReadPixels` |
| 4 | `freetype2` | `lt_ft2` / `ft` | `binds.fol` & `libbuzz` | `freetype/freetype.h`, `ftmm.h`, `ftlcdfil.h`, `ftoutln.h` *(+ `ftcolor.h`, `ftmodapi.h` in `libbuzz`)* | Vector outline extraction for Slug GPU curves & variable axes (`lt_ft2`); glyph loading, hinting, stem darkening, color/LCD rasterization (`libbuzz::ft`) |
| 5 | `libdrm` | `lt_drmcore` | `binds.fol` (`attach_dmabuf`) | `xf86drm.h` | Render-node `drmOpenRender`/`drmClose`, PRIME fd import, DRM timeline syncobjs |
| 6 | `gbm` | `lt_gbm` | `binds.fol` (`attach_dmabuf`) | `gbm.h` | GBM device & DMA-BUF buffer object allocation (`GbmDev`, `GbmBo`) |
| 7 | `egl` | `lt_egl` | `binds.fol` (`attach_dmabuf`) | `EGL/egl.h`, `EGL/eglext.h`, `GLES3/gl31.h`, `GLES2/gl2ext.h` | Surfaceless EGL context creation, `EGLImage` DMA-BUF binding (`glEGLImageTargetTexture2DOES`), native fences (`EglObj`) |
| 8 | `fontconfig` | `fc` | `libbuzz` | `fontconfig/fontconfig.h` | System font discovery, pattern matching, and 8-tier fallback resolution |
| 9 | `harfbuzz` | `hb` | `libbuzz` | `hb.h` | OpenType `GSUB`/`GPOS` shaping, ligatures, variable font axes, and complex script layout |

### Collision-Free `lt_*` Alias Propagation

In FOL, C-import aliases share a flat package-import namespace across an executable's link graph. A host compositor such as `surf` or `term` typically declares its own `gl`, `egl`, `gbm`, or `drm` bindings with host-specific handle layouts.

To guarantee zero symbol or alias collisions:

1. `binds.fol` splits bindings into `attach_render(app)` (`lt_zlib`, `lt_tjpeg`, `lt_gl`, `lt_ft2`) and `attach_dmabuf(app)` (`lt_drmcore`, `lt_gbm`, `lt_egl`), combined by `binds::attach(app)`.
2. Every import uses `provider_kind = "dynamic"` and `default_error = "infallible"`.
3. At runtime, `src/dynlib/lib.fol` lazily checks `<alias>::available()` and, if needed, locates and loads `libEGL.so.1` (or `libEGL_mesa.so.0`), `libGLESv2.so.2`, `libgbm.so.1`, `libdrm.so.2`, `libz.so.1`, and `libturbojpeg.so.0` across `LD_LIBRARY_PATH`, `NIX_LD_LIBRARY_PATH`, `/run/current-system/sw/lib`, `/run/opengl-driver/lib`, user Nix profiles, and standard Linux FHS paths.

As a result, an embedder using `gpu::open_embedded_gl` only loads `libGLESv2.so.2` and never touches `libgbm`, `libdrm`, or `libEGL`.

## Nix Development Shell (`flake.nix`)

`flake.nix` pins `fol` (`github:fol-lang/fol/v0.8.1`) and provisions all build tools (`clang`, `mold`, `pkg-config`, `git-cliff`, `fontconfig.bin`) alongside all 9 native development and runtime libraries (plus `libglvnd` and `mesa` drivers) for `x86_64-linux`:

```sh
nix develop --accept-flake-config
```

Entering the shell automatically exports:

- `PKG_CONFIG_PATH` — pointing to `freetype.dev`, `harfbuzz.dev`, `fontconfig.dev`, `libglvnd.dev`, `libgbm`, `libdrm.dev`, `zlib.dev`, and `libjpeg_turbo.dev`.
- `LD_LIBRARY_PATH` — pointing to all runtime shared objects.
- `__EGL_VENDOR_LIBRARY_DIRS`, `LIBGL_DRIVERS_PATH`, and `GBM_BACKENDS_PATH` — pointing into Mesa so headless EGL/GBM DMA-BUF rendering works immediately on systems with `/dev/dri/renderD128`.

## Build & Workflow Recipes (`.make.lua`)

`libterm` is managed by `oslo make` (`.make.lua`). Run `oslo make` to list all recipes:

| Recipe | Alias | Description |
| --- | --- | --- |
| `oslo make verify` | `v` | Full local quality gate: `fmt-check` -> `check` -> `test` |
| `oslo make test` | `t` | Run the VT, PTY session, and CPU/GLES3 render test suites (`fol code test`) |
| `oslo make test-release` | `tr` | Compile and run the test suite with `PROFILE=release` (`fol code --profile release test`) |
| `oslo make check` | `vet` | Typecheck and verify proofs without compiling binaries (`fol code check`) |
| `oslo make fmt` | — | Format `build.fol`, `binds.fol`, `src/**/*.fol`, and `test/**/*.fol` |
| `oslo make fmt-check` | — | Fail if any `.fol` source file is unformatted |
| `oslo make clean` | — | Remove `.fol` build artifacts |
| `oslo make version` | — | Print resolved checkout version (`libterm v0.2.0`) |
| `oslo make changelog` | — | Regenerate `CHANGELOG.md` via `git-cliff` |
| `oslo make release --type <kind>` | — | Cut a release (`patch`, `minor`, `major`, or `M.m.p`) via `git-rel` |

```sh
PROFILE=release oslo make test-release
```
