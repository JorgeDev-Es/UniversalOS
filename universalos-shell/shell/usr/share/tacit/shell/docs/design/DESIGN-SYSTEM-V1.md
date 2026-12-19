# Tacit Design System v1

Complete visual language, material physics, component grammar, and application architecture for Tacit OS (`Tacit.Kit v1`). Supersedes the negative-only draft rules by defining the positive craft system shared across **Pinax**, **Settings**, **Graphis**, **Praxis**, **Store**, **Viewer**, **Activity**, **Help**, **Welcome**, and the **Shell** (Notch, Dock, Control Panel, Palette).

Every app keeps its own purposeful interface (`tacit-constitution.md` §3). The visual language, material lighting, spacing rhythm, controls, and motion physics are shared everywhere.

---

## 1. Material Physics & Chroma-Capped Surfaces

Tacit is **dark only**. Wallpaper palettes supply the accent and a *whisper* of atmospheric temperature — never muddy brown or heavily tinted dark slabs.

### Surface Chroma Ceiling (Anti-Mud Rule)
- Dark surfaces (`canvas`, `sidebar`, `surface`, `surfaceRaised`) MUST cap HSL saturation at **`<= 8%`** (or OKLCH chroma `<= 0.014`).
- Warm or vibrant wallpapers (Dune, Ember, Moss, Frost) tint the desktop through **real compositor blur** and the **semantic accent**, never by turning window grounds into peanut-butter brown or olive grey.

### Two Candidate Material Modes (Evaluated in Arena)

| Token | Mode A — Smoked Obsidian Glass | Mode B — Warm Architectural Carbon |
|---|---|---|
| `canvas` (window ground) | Deep obsidian `#0f1012` @ `82%` alpha over blurred wallpaper (max `6%` tint) | Deep matte carbon `#121213` @ `94%` alpha (max `7%` tint) |
| `sidebar` (rail material) | Translucent smoked glass `#17181c` @ `66%` alpha + `1px` specular rim | Quiet tonal step `#0d0d0e` @ `96%` alpha + `1px` hairline edge |
| `surface` (grouped card/table) | `#ffffff` @ `4.2%` over canvas (`~#1a1b1f` visual) | `#ffffff` @ `3.5%` over canvas (`~#19191b` visual) |
| `surfaceHover` | `#ffffff` @ `6.8%` | `#ffffff` @ `6.0%` |
| `surfaceRaised` (active pill / popover) | `#ffffff` @ `9.0%` (menus: solid `#1b1c20` @ `96%`) | `#ffffff` @ `8.0%` (menus: solid `#1c1c1e` @ `98%`) |
| `recessed` (inputs, search, tracks) | `#000000` @ `34%` fill + top shadow `rgba(0,0,0,0.45)` + bottom catchlight `rgba(255,255,255,0.06)` | `#000000` @ `28%` fill + `1px` subtle inner frame `rgba(255,255,255,0.07)` |

### Micro-Luminance Rim Lighting (Anti-Flat-Div Rule)
Elevated dark surfaces never use loud opaque grey borders. Instead they catch overhead light with directional micro-luminance:
- **`rimTop`:** `1px` inner top catchlight along the upper edge (`rgba(255,255,255,0.11)` center fading to `0.03` corners in Obsidian; `0.07` in Carbon).
- **`rimEdge`:** `1px` perimeter stroke (`rgba(255,255,255,0.07)` top fading to `0.03` bottom).
- **`insetDivider`:** `1px` `rgba(255,255,255,0.06)` inside grouped tables/lists, **indented** to align with the label column (`44px` when rows carry leading icons, `16px` otherwise) so eyes scan cleanly across wide rows without outer box noise.
- **No nested cards:** A grouped surface (`SurfaceGroup`) NEVER contains child cards. Use rows with `insetDivider`, inline controls, or a clean peer section separated by `24px`.

---

## 2. Semantic Ink & Color Ladder

Text hierarchy comes exclusively from **APCA luminance steps**, never `opacity` on text.

| Token | Target APCA `Lc` | Role |
|---|---|---|
| `inkMain` | `96–98 Lc` | Titles, primary labels, active tabs, user input |
| `inkSec` | `80–82 Lc` | Body prose, secondary values, inactive nav labels |
| `inkMeta` | `66–70 Lc` | Timestamps, byte sizes, keyboard hints, section labels |
| `inkFaint` | `48–54 Lc` | Disabled controls, placeholder hints |
| `accent` | Wallpaper-solved (`>= 75 Lc` on canvas) | Primary CTA fill, active switch track, active tick/selection ring, caret |
| `inkOnAccent` | `>= 85 Lc` on `accent` | Text/glyphs inside filled accent controls |
| `risk` | Palette error solved to `>= 75 Lc` | Destructive text/icon actions (never thick filled red pills) |
| `success` / `warn` | Muted emerald / warm amber (`>= 72 Lc`) | Quiet status dots only (1 signal per state) |

---

## 3. Typography & Optical Weight Ladder

Font families: `Tacit Sans` (UI), `Tacit Sans Display` (Hero/Page display `>= 26px`), `Tacit Sans Compact` (dense rail/metadata), `Tacit Code` (code, diffs, terminal, paths in security prompts). Always `Text.NativeRendering` + `Font.PreferNoHinting`.

Variable `wght` axis MUST track `font.weight` dynamically (`Normal` → `450`, `Medium` → `540`, `DemiBold` → `630`, `Bold` → `700`). Never pin `wght` statically.

| Role | Family | Size | Weight (`wght`) | Tracking / Features |
|---|---|---|---|---|
| `display` | Tacit Sans Display | `32px` | `540–630` | `0` (Display already bakes tight sidebearings) |
| `pageTitle` | Tacit Sans | `22px` | `630` | `-0.2px` |
| `section` | Tacit Sans | `13px` | `630` | `+0.2px`, `inkSec` or `inkMeta` |
| `body` | Tacit Sans | `15px` | `450` | line-height `1.45` |
| `row` | Tacit Sans | `14px` | `540` (primary) / `450` (value) | `tnum: 1` for numbers |
| `meta` | Tacit Sans Compact | `12px` | `450–540` | `tnum: 1` for counts/sizes/times |
| `code` | Tacit Code | `13px` | `450` | line-height `1.5`, `tnum: 1` |

---

## 4. Spatial Rhythm & Chrome Grammar

- **Grid:** Strict `4px` base unit (`4 / 8 / 12 / 16 / 20 / 24 / 32`).
- **Radii:** Concentric hierarchy — outer window `16–18px`, floating sidebar `12px` (inset `8px` from window edge), grouped surface `12px`, control/pill/row `8px`, compact chip/keycap `6px`.
- **Two Chrome Candidates (Evaluated in Arena):**
  - **Chrome A — Inset Floating Glass Rail:** `236px` translucent glass sidebar inset `8px` from top/left/bottom with `12px` radius + directional `rimTop`/`rimEdge`, paired with a `52px` unified top toolbar above the content canvas.
  - **Chrome B — Full-Bleed Split Rail:** `244px` edge-to-edge sidebar with tonal separation + `1px` hairline edge, paired with a `52px` top toolbar.
- **Rail Grammar (Shared Everywhere):**
  - Top bar: fold button (`236px` ↔ `56px`) + optional single primary action (`New thread`, `New file`) or recessed search well.
  - Section headers: `11.5px` Medium (`inkMeta`), `16px` top breathing room, zero heavy uppercase shouting.
  - Rows: `34px` height, `8px` radius, `8px` horizontal inset, `16px` optical icons, active row gets raised glass fill + subtle `rimTop` + `3×16px` accent tick on the left edge.
  - Account / identity badges derive from surface + accent tokens (never clashing Material lilac).
- **Content Column & Inspector:**
  - Reading/preferences pages center cleanly (`maxWidth: 720px`) with balanced `32px` vertical rhythm.
  - Workspace canvases (Pinax, Graphis, Praxis) expand full-bleed to use the whole window, with an optional collapsible `300–340px` right Inspector (`DockedPanel`) separated by a subtle tonal step + hairline.

---

## 5. Tactile Motion & Interaction Physics

- **Frequency rule:** Actions triggered `100×/day` (keyboard navigation, Palette toggle, Tab switching) use **0ms** latency (instant).
- **Press feedback:** Every pressable button, chip, segmented item, and rail row scales to **`0.97`** (`120ms` ease-out `[0.23, 1, 0.32, 1]`).
- **Popovers & menus:** Scale from **`0.96 -> 1.0`** + `opacity 0 -> 1` (`160ms` ease-out) anchored to their trigger origin (never `scale(0)`, never `ease-in`).
- **Switches & segmented pills:** Interruptible spring-curve slide (`180ms` `[0.22, 1, 0.36, 1]`).
- **Tooltips:** `350ms` initial hover delay, then **0ms** instant handoff across sibling toolbar icons.
- **Hidden stillness:** Every animation and repeating timer halts immediately when `!(Window.window?.visible ?? true)` or `Kit.reducedMotion`.

---

## 6. Canonical `Tacit.Kit v1` Component Catalog

All apps compose from these primitives (never hand-rolling duplicate boxes, switches, or search fields):

1. **`WindowShell` + `SidebarRail` + `ToolbarBar`:** Shared window ground, foldable rail, unified `52px` header bar with breadcrumbs/title, filters, view switch, and icon actions.
2. **`SurfaceGroup` + `SettingRow` / `SpecRow`:** Specular-rimmed grouped panel with `44px` rows, `insetDivider`, right-aligned tabular values or controls, zero nested cards.
3. **`RecessedSearch` + `FilterChip` + `SegmentedControl`:** Carved search well with keyboard shortcut hint (`Ctrl+F`), toggleable filter chips with active accent/glass state, sliding segmented switcher.
4. **`TacitButton`:** Four semantic variants (`primary` accent fill, `secondary` specular glass, `quiet` hover-wash ghost, `risk` error ink + warning glyph) with `0.97` tactile press.
5. **`TacitSwitch` & `TacitSlider`:** High-craft tactile switch (translucent off-track + catchlight rim, accent on-track + high-contrast crisp knob) and precision slider.
6. **`InspectorPanel` & `PopoverMenu` & `EmptyState`:** Collapsible right inspector, origin-aware menu, honest empty/error states stating what happened and what stayed unchanged.

---

## 7. App-Specific Architecture (One Language, Distinct Forms)

- **Settings:** Unified `SidebarRail` + clean preference canvases. `About` leads with a centered hardware/OS hero lockup, one `SurfaceGroup` spec table with inset dividers, and one clean `System` action group (Updates + Restore + Reset) — zero nested cards, zero duplicates, zero empty bars.
- **Pinax (Files & Pictures):** `SidebarRail` (Places, Pinned, Drives, Trash) + `ToolbarBar` (back/forward, interactive breadcrumb path, recessed search, `SegmentedControl` Pictures/List/Gallery) + crisp `FilterChip` bar (All, Pictures, Folders, Recent, Sort) + instant zero-blank masonry photo grid + live collapsible `InspectorPanel`.
- **Graphis (Editor):** `SidebarRail` (project switcher, file tree, changed-file badge) + clean tab strip with specular active tab + `Tacit Code` editor canvas with subtle line numbers & diff gutter + quiet collapsible bottom terminal/output strip.
- **Praxis (Agents):** `SidebarRail` (New thread CTA, live running dot, grouped sessions by agent/status) + conversation timeline with structured Antigravity / Claude Code tool execution rows & live diff blocks + clean permission/question card + **protected transparent rounded `Composer`** with model/mode/effort pills.
- **Shell (Notch, Dock, Control Panel, Palette):** Same obsidian glass, directional `rimTop`, APCA ink ladder, and zero-lag keyboard response.
