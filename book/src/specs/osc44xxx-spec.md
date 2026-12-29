# OSC 44xxx Extended Protocol Specification

The `44xxx` OSC suite extends standard VT emulation with rich compositing, per-cell styling, dynamic OKLab/OKLCH palette tones, vector graphics, native overlays, themed UIKit widgets, gesture bindings, and glyph transforms. All 25 codes are parsed by `src/osc/` and applied to `vt::Screen` in `src/vt/`.

Every OSC follows standard framing: `ESC ] <code> ; <payload> ST` (where `ST` is `ESC \` or `BEL` `0x07`). Replies from the terminal back to the PTY use `ESC ] <code> ; <reply> ESC \`.

---

## Capability Discovery (`44000`)

Applications should probe `44000` before emitting extended sequences.

- **Query**: `OSC 44000 ; ask ST` (also accepts `have`, `?`, or empty payload).
- **Reply**: `OSC 44000 ; have ; <TERM_EXT_OSC_SPEC> ST`

Exact `TERM_EXT_OSC_SPEC` advertised by `libterm` (`src/osc/lib.fol`):

```text
44000:1,44001:1,44100:1,44101:1,44102:1,44103:1,44104:1,44105:1,44200:1,44201:1,44202:1,44203:1,44204:1,44205:1,44300:1,44400:1,44401:1,44402:1,44500:1,44501:1,44502:1,44503:1,44600:1,44700:1,44800:1
```

---

## Cell & Rect Introspection (`44001`)

Inspects live cell colors, attributes, borders, layer stack contributions, and optionally text content. Governed by host security policy (`CELL_QUERY_OFF = 0`, `CELL_QUERY_STYLE = 1`, `CELL_QUERY_FULL = 2` in `src/vt/cell_query.fol`).

- **Query Capabilities**: `OSC 44001 ; ask ST`
  - Reply: `OSC 44001 ; have ; 1 ; style,layers,borders,final ST` (appends `,text` when policy is `CELL_QUERY_FULL`).
- **Single Cell**: `OSC 44001 ; get ; col=<c> ; row=<r> [; layer=<N|name|*|final>] [; fields=<list>] [; id=<req>] ST`
- **Rectangle**: `OSC 44001 ; rect ; x=<c> ; y=<r> ; w=<w> ; h=<h> [; layer=...] [; fields=...] [; id=<req>] ST` (max area `w * h <= 512` cells).
- **Fields**: Comma-separated subset of `fg`, `bg`, `fa`, `ba`, `flags`, `src`, `borders`, `layers`, `cp`, `ch`, `all` (`cp`/`ch` require `CELL_QUERY_FULL`).
- **Reply**: One `OSC 44001 ; cell ; [id=<req>;] col=<c> ; row=<r> ; <kv pairs> ST` per queried cell.

---

## Cell Styling & Dynamic Color (`44100`–`44105`)

### `44100` — Palette Namespaces (`src/vt/ns_palette.fol`)

Provides 32 isolated 16-color palette namespaces (`0..31`; slot `0` is the base terminal palette, slot `1` is reserved and rejected; active stack depth max 16).

- `ask` -> `OSC 44100 ; have ; 44100 ; 31 ST`
- `set ; <slot|*> ; <k>=<color> [; ...]` — sets palette entry `k` (`0..15`, `fg`, `bg`, `cursor`) in `slot` (or `*` for all non-reserved slots).
- `use ; <slot>` — pushes `slot` onto the namespace stack.
- `select ; <slot>` — replaces top of namespace stack.
- `end` — pops top namespace.
- `reset [; <slot>]` — resets one slot or clears the namespace stack.

### `44101` — Per-Cell Opacity

Sets independent foreground and background opacity percentages (`0..100`) on subsequently written cells.

- `ask` -> `OSC 44101 ; have ; 1 ; fg,bg ST`
- `use | set | select ; fg=<0..100> ; bg=<0..100>` (or a bare `<0..100>` applying to both)
- `end` / `reset` / `refresh`

### `44102` — Stretch Lines (`src/vt/stretch.fol`)

Marks horizontal rules or separator patterns that dynamically reflow and re-fill when the terminal is resized (up to 256 tracked rows, 64 distinct patterns; survives scrollback).

- `ask` -> `OSC 44102 ; have ; 1 ST`
- `begin` — starts recording stretch region
- `fill ; <pattern>` — repeats a 1..8 codepoint pattern across the remaining row width
- `end` — terminates stretch region

### `44103` — Per-Cell Borders (`src/vt/borders.fol`)

Draws crisp pixel-accurate borders around individual cells or grids without consuming character columns (max 65,536 bordered cells).

- `ask` -> `OSC 44103 ; have ; 1 ; trbl,box,line,grid,styles,dp,layer ST`
- **Verbs**: `set`, `box`, `hline`, `vline`, `grid`, `use`, `end`, `del`, `clear`.
- **Keys**: `x`, `y`, `w`, `h`, `sides=trbl|all`, `style=solid|dashed|dotted|double`, `px=<1..15>` or `dp=<1..15>`, `color=<spec>`, `outer=<spec>`, `inner=<spec>`, `a=<0..100>`, `layer=<id|name>`.

### `44104` — Cell Slices (`src/vt/slices.fol`)

Subdivides cell backgrounds vertically into fractional top, bottom, mid-stripe, or split-color regions.

- `ask` -> `OSC 44104 ; have ; 1 ; top,bottom,mid,split,h,bg,a,layer ST`
- **Verbs**: `use`, `set`, `select`, `end`, `reset`, `span`, `del`, `clear`.
- **Keys**: `pos=full|top|bottom|mid|split`, `h=<1..100>` (default `15` for `mid`), `top=<1..50>`, `bot=<1..50>`, `bg=<spec>`, `top_bg=<spec>`, `bot_bg=<spec>`, `a=<0..100>`, `layer=<id|name>`.

### `44105` — Dynamic Palette Tones (`src/vt/color_tone.fol`)

Computes perceptual tint/shade ramps (`0..255`, where `0 = #ffffff`, `128 = base` in OKLab/sRGB, `255 = #000000`) directly from the live terminal palette using a lazy 774-slot LUT (3 spaces x 258 slots: indices `0..255` plus `DEF_FG = 256` and `DEF_BG = 257`).

- `ask` -> `OSC 44105 ; have ; 1 ; oklab,oklch,srgb ST`
- **Verbs**: `use`, `set`, `select`, `end`, `reset`, `mode ; <oklab|oklch|srgb>`, `query ; <spec>` -> `OSC 44105 ; color ; <spec> ; #rrggbb ST`.
- **Color Token Syntax**: `pN/tone[:mode]` (e.g., `p4/96:oklab`, `fg/160`, `bg/140:oklch`), usable across OSC `44103`, `44104`, `44200`, `44300`, `44500..44600`, and SGR colon form `38:5:N:tone[:mode]`.

---

## Multi-Layer Compositing (`44200`–`44205`)

Provides up to **128 compositing layers** (`0..127`, total budget 131,072 sparse cells, active layer draw stack max 16) with parent hierarchy, clipping, panels, shadows, backdrop blur, smooth animations, and per-layer custom shaders (`src/vt/layers.fol`, `src/osc/layer_shader.fol`).

### `44200` — Layer Lifecycle & Panel Styling

- **Verbs**: `alloc`, `free`, `cfg`, `clear`, `reset`.
- **Planes & Stacking**: `plane=underlay(-10)|content(0)|overlay(10)|float(20)|hud(40)|modal(50)`, `z=<int>`, `parent=<id|name>`, `isolate=<0|1>`.
- **Geometry & Clipping**: `rx`, `ry`, `rw`, `rh`, `clip=<0|1>`, `clip_parent=<0|1>`, `overflow=clip|visible`, `local=<0|1>`, `pin=<0|1>`, `sticky=<0|1>`, `pad_x`, `pad_y`.
- **Visibility & Chrome**: `vis=<0|1>`, `a=<0..100>`, `panel_bg`, `panel_bg2`, `panel_grad`, `panel_a`, `border`, `border_a`, `border_w`, `radius`, `shadow`, `shadow_x`, `shadow_y`, `shadow_blur`, `shadow_a`, `backdrop_blur`, `backdrop_dim`, `backdrop_rgb`, `backdrop_a`, `blend`, `pointer=<0|1>`.
- **Layer Cursor**: `cursor_vis=<0|1>`, `cursor_shape`, `cursor_rgb`, `cursor_x`, `cursor_y`.

### `44201` — Layer Drawing

- **Verbs**: `use ; <id|name> [; own_cursor=1]`, `select ; <id|name>`, `end`, `put`, `fill`, `del`.
- While a layer is active on the draw stack, standard VT cursor movement, SGR text, `DECTCEM` (`?25` when `own_cursor=1`), `DECSTBM` (`CSI r`), `IL`, `DL`, `SU`, and `SD` operate directly inside the layer.

### `44202` — Layer Transforms & Animations

- **Verbs**: `shift`, `scroll`, `cfg`.
- **Keys**: `tx`, `ty`, `sx`, `sy`, `scale`, `anchor`, `scroll_x`, `scroll_y`, `dur=<ms>`, `ease=linear|out|in|inout|spring`.

### `44203` — Layer Cell Operations

- **Verbs**: `move`, `copy`, `style`, `swap`, `merge` (operates on rectangles between layers or within a layer).

### `44204` — Layer Queries

- **Verbs**: `list`, `info ; <id|name>`, `hit ; col=<c> ; row=<r>` — replies with layer IDs, bounds, plane/z-order, and top-most interactive hit layer.

### `44205` — Custom Layer Shaders

- `ask` -> `OSC 44205 ; have ; 1 ; set,uniform,del,iTime,iResolution,iChannel0,iChannel1,iUser ST`
- `set ; layer=<id|name> ; (src=<b64|inline> | path=<file>) [; animate=<0|1>]` — attaches a GLSL ES 3.00 fragment shader to a layer.
- `uniform ; layer=<id|name> ; u0=<f> ; u1=<f> ; u2=<f> ; u3=<f>` — sets the `vec4 iUser` uniform.
- `del ; layer=<id|name>` — removes the layer shader.

---

## Vector Canvas & Charts (`44300`)

Retained-mode 2D vector drawing and live streaming charts (`src/osc/canvas.fol`, `src/vt/canvas.fol`, max 512 shapes per screen). Also serves as the backend for ReGIS (`DCS p`).

- `ask` -> `OSC 44300 ; have ; 1 ; rect,line,circle,ring,polyline,polygon,path,chart,push,shadow,gradient,hit,layer,pin,px,regis,svg ST`
- **Primitives**: `rect`, `line`, `circle`, `ring` / `arc`, `hit` (invisible hit-test region), `polyline`, `polygon`, `path` / `svg` (SVG path `M/L/H/V/C/Q/Z`), `chart` (`type=line|area|bar|spark|gauge|scatter` + streaming `push ; id=<id> ; v=<val>`).
- **Management**: `del ; id=<id>`, `clear [; layer=<id>]`.
- **Styling & Coordinates**: Cell or pixel coordinates (`px=1`), `layer=`, `pin=`, `fill`, `stroke`, `stroke_w`, `radius`, `gradient`, `shadow`, `hit=1`.
- **Click Reply**: `OSC 44300 ; click ; <id> ; <btn> ; <col> ; <row> ST`.

---

## Lifecycle, Semantic Events & Transcripts (`44400`–`44402`)

| OSC | Purpose | Protocol |
|---|---|---|
| `44400` | **Lifecycle Status** | `ask`/`have` -> `44400;have;1`; `set ; state=<idle\|working\|blocked\|done> [; note=<max 160B>]`; `clear` |
| `44401` | **Semantic Event Bus** | `ask`/`have` -> `44401;have;1`; `[emit\|event;] <topic> ; <json_object>` (max 4,096 bytes) forwarded to host/hooks |
| `44402` | **Transcript Frames** | `ask` -> `44402;have;1`; structured command/output frame capture and replay (`Screen.lifecycle.replay`) |

---

## Native Overlays (`44500`–`44503`)

Rendered directly by `libterm`'s GPU and CPU renderers with full keyboard/mouse routing.

### `44500` — Menus (`src/osc/menu.fol`, `src/vt/osc_menu.fol`)

Stack depth max 8, up to 4,096 items.

- **17 Kinds**: `fuzzy`, `list`, `confirm`, `input`, `context`, `tree`, `grid`, `form`, `keybind`, `progress`, `color`, `table`, `file`, `dir`, `date`, `hints`, `message`.
- **Verbs**: `ask`, `open`, `push`, `item`, `items`, `action`, `show`, `replace`, `preview`, `update`, `patch`, `pop`, `close`.
- **Replies**: `select`, `submit`, `action`, `query`, `focus`, `submenu`, `pop`, `cancel`.

### `44501` — Toasts (`src/osc/toast.fol`, `src/vt/osc_toast.fol`)

Visible stack max 8, history ring 32.

- **Verbs**: `ask`, `show`, `dismiss`, `history`.
- **Keys**: 6 anchors (`top-left`, `top-center`, `top-right`, `bottom-left`, `bottom-center`, `bottom-right`), `level=info|ok|warn|error`, `title`, `body`, `ttl=<ms>`, `progress=<0..100>`, `action1`, `action2`, `bell=<0|1>`, `bounds`.
- **Replies**: `click`, `action`, `dismiss`.

### `44502` — Popovers (`src/osc/popover.fol`, `src/vt/osc_popover.fol`)

- **Verbs**: `ask`, `show`, `scroll`, `close`.
- **Keys**: 6 anchors (`cursor`, `pointer`, `cell`, `top-right`, `bottom-right`, `center`), Markdown body rendering, automatic viewport edge flip, `ttl=<ms>`.
- **Replies**: `click`, `close`.

### `44503` — Pills (`src/osc/pill.fol`, `src/vt/osc_pill.fol`)

Up to 24 stored pills (12 advertised).

- **Verbs**: `ask`, `set`, `remove`.
- **Keys**: 8 anchors (6 edges + `cell` and `pane-center`), `icon`, `label`, `value`, `ttl=<ms>`, `clickable=<0|1>`, `bounds`.
- **Reply**: `OSC 44503 ; click ; <id> ST`.

---

## Themed UIKit (`44600`)

Declarative, theme-aware widget primitives (`src/osc/uikit.fol`, `src/vt/osc_uikit.fol`, `src/app/ui_theme.fol`) supporting up to 128 elements, 16 ghosts, 32 particles, and 16 glides.

- **Query**: `OSC 44600 ; ask ST`
  - Reply: `OSC 44600 ; have ; 1 ; theme=<name> ; glass=<0|1> ; motion=<full|reduced|none> ; pad=<px> ST`
- **Theme Presets**: `pixel`, `tsugumori`, `material`.
- **27 Semantic Roles**:
  - Containers: `card`, `panel`, `box`, `float`, `bar`, `prompt`, `prompt_right`, `modal`, `drawer`, `toast`, `popover`, `header`
  - Controls: `button`, `icon_btn`, `toggle`, `tab`, `seg`, `tab_group`, `seg_group`, `input`
  - Indicators: `pill`, `badge`, `chip`, `progress`, `divider`, `status_dot`, `kpi`
- **States (7)**: `normal`, `hover`, `pressed`, `active`, `focused`, `unfocused`, `disabled`.
- **Intents (7)** & **Variants (5)**: Semantic color intents and visual emphasis levels resolved against the active theme and palette tones.
- **Verbs**: `ask`, `set`, `state`, `select`, `draw`, `del`, `clear`, `watch`.
- **Events**: `OSC 44600 ; ev ; id=<id> ; kind=<kind> [; <extra>] ST` (e.g. `kind=click`, `kind=hover`, `kind=theme`).

---

## Gestures (`44700`)

Registers stateful keyboard and pointer gesture recognizers (`src/osc/gesture.fol`, `src/input/gesture/lib.fol`).

- `ask` -> `OSC 44700 ; have ; 1 ; hold,tap-dance,combo,sequence,layer,wheel,stages,prior-idle ST`
- **Verbs**: `bind`, `unbind`, `enable`, `clear`, `layer`, `push`, `pop`, `clear_layers`.
- **Event Reply**: `OSC 44700 ; ev ; id=<id> ; kind=<kind> [; <extra>] ST`.

---

## Glyph Transforms (`44800`)

Applies lossless 2D dihedral ($D_4$) reflections and 90-degree rotations to cell glyphs (`src/vt/glyph_xform.fol`), encoded in `color_meta` bits `57..59` and GPU instance flags bits `20..22`.

- `ask` -> `OSC 44800 ; have ; 1 ; h,v,hv,r90,r180,r270,d1,d2 ST`
- **Verbs**: `once ; <xf>` (next glyph only), `put ; <xf> ; <ch>`, `use ; <xf>` (push onto stack, max depth 16), `select ; <xf>`, `end` (pop), `reset`.
- **Transform Codes**:

| Value | Name | Operation |
|---|---|---|
| `0` | `none` | Identity |
| `1` | `h` | Horizontal mirror |
| `2` | `v` | Vertical mirror |
| `3` | `hv` / `r180` | 180-degree rotation (both axes) |
| `4` | `d1` | Main diagonal transpose |
| `5` | `r90` | 90-degree clockwise rotation |
| `6` | `r270` | 270-degree clockwise rotation |
| `7` | `d2` | Anti-diagonal transpose |
