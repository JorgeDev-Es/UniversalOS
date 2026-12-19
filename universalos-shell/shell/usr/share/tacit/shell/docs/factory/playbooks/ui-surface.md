# Playbook: UI Surface

Use for any new view, panel, settings page, card, or visual polish pass.

## Steps

1. **Design check before code.**
   - Complete Constitution Section 9 (`RULES.md` §1) and the 5-point Intentional Design Check (`DESIGN.md` §4).
   - Check `DESIGN.md` §3 protected owner decisions so deliberate chrome is never stripped.
2. **Run `/arena` for new or redesigned surfaces.**
   - For non-trivial UI work, build 2–3 competing prototypes in scratch QML, render 1:1 on **Dusk** and **Moss**, and choose one direction before modifying app files ([`arena.md`](arena.md)).
3. **Build on canonical Stratum Arena primitives (`modules/stratum`).**
   - **Dual-plane vs. monolithic law (Constitution §3):** Use **Plane -1 recessed translucent rail** vs **Plane 0 elevated matte reading sheet** (`S.MaterialWindow`) ONLY for multi-pane full apps (`Settings`, `Pinax`, `Viewer`, `Praxis`, `Help`, `Thyris`). Edge-docked shell panels (`Control Panel`, `Notch`, `Dock`, `Search Palette`, `DockSlabs`, `CaptureStrip`) MUST remain **monolithic** edge-integrated glass (`S.DS.panelGround`) — never stamp nested floating Plane 0 boxes inside them.
   - **Differential glass & theme-resilient rim:** Wire surfaces to reactive `S.DS.glassMode` (`Clear / Frosted / Solid` -> `bedAlpha`, `sheetAlpha`, `panelAlpha`) and never bind a `visible: false` `Image` directly to a `ShaderEffect` (always wrap in a manual-update `ShaderEffectSource` or `layer.enabled` so theme switches never drop GPU textures).
   - **Never attach dynamic `layer.enabled` FBOs to `Flickable`s containing `Loader`s** (blanks out multi-page views on Adreno GL) and **never place `radius: 0` sharp drawers over `S.MaterialWindow`** (use `S.MaterialWindow.inspectorWidth` for concentric G2 dual-sheet drawers).
   - **Enforce the Selection Weight Hierarchy** (owner-locked): Plane -1 active rail gets subtle wash + accent tick; subordinate ancestor columns get borderless `washSubtle`; active leaf rows get borderless `washActive`; segmented controls use recessed `S.TSegmented`. Never put accent box borders on list rows, column rows, or filter chips.
   - Keep **headers single-tier and serene** (52px on Praxis, zero duplicate sub-ribbons, zero `MultiEffect` blur smears over scrolling content); preserve Praxis's transparent backgroundless Composer and distinct harness-native inspector surfaces.
   - Use **APCA semantic inks** (`S.DS.inkMain`, `inkSec`, `inkMeta`, `inkFaint`, `accent`, `risk`, `success`), `S.TText` (variable `wght`, minimum `380` on dark display) and `S.TGlyph`, never `opacity` dimming on text, generic AI sparkle glyphs (`auto_awesome`), or legacy Material-3 widgets (`RippleButton`, `GroupButton`, `DialogButton`, `StyledSlider`).
   - Keep hidden views inactive (`Loader` or empty model when `!visible`), gate every repeating timer/animation on `visible`, and explicitly import `qs.modules.common.widgets` whenever using `Anim`, `DropShelf`, or `DockedRect`.
4. **Run `/unslop` + strict mechanical gate + full Wayland E2E verifiers.**
   ```bash
   node tools/factory/anti-slop.mjs --files <changed-files>
   ./tools/factory/gate.sh --full --verify all
   ```
   Zero unapproved anti-slop hits (all 34 rules); 100% pass across `ui`, `chrome`, `apps`, `settings`, `rounding`, `pinax`, and `praxis`.
5. **Capture real multi-state 1:1 GPU renders & complete a Surface Coverage Matrix.**
   - Use isolated headless Weston (`--renderer=gl` on Adreno GPU).
   - Enumerate EVERY user-visible surface, sub-page, modal, and state (normal, narrow, empty, active, glass modes, theme switches) in a Surface Coverage Matrix — zero unrendered assumptions.
6. **Blind Council review (≥ 9.0/10, 0 P0, 0 P1 across 100% of surfaces; ≥ 9.5/10 for flagships).**
   - Pass captures and diff to independent reviewers with no authoring context.
   - Fix every contrast, clipping, geometry, alignment, or voice finding and re-capture until 100% pass before merge.
