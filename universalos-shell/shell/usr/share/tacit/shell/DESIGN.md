# Tacit Design System & Anti-Slop Rules

Shared design language for `tacit-shell` UI work.

## 1. Relationship to `Tacit.Kit`

`Tacit.Kit` (reference guide: `tacit-kit/docs/agents.md`, full docs: `https://design.tacitos.co`) is **experimental and incomplete**.

- **Use kit parts where they genuinely fit** — standard rows, grids, settings controls, focus rings, tokens (`modules/common/Tacit.qml`). Do not duplicate `tacit-kit/docs/agents.md` here; read it when using kit components.
- **Where the kit is incomplete or fights the app's job** (Praxis conversations/cards/maps, Mail, custom shell surfaces like the notch, dock, or control panel), **design intentionally in Tacit's visual language**. Never force a clumsy generic kit widget onto a specialized surface, and never fall back to generic AI UI slop (card grids of grey boxes, gratuitous borders, marketing badges, modal dialogs).

## 2. Shared Visual Language

- **Dark only.** Every surface derives its palette from the active wallpaper (`Appearance` / `Tacit` tokens) and must be verified on multiple wallpapers (Dusk and Moss at minimum).
- **APCA contrast — never opacity-faded text.** Use semantic ink tokens (`inkMain`, `inkSec`, `inkMeta`, `inkFaint`, `accent`, `risk`) solved for APCA contrast on the true ground. Never dim text with `opacity`.
- **Typography & symbols:** Tacit Sans (`Appearance.font.family.main` / `compact`), Tacit Display, Tacit Code (`monospace`), tabular numerals (`numbers`) for counts/timers, and Tacit Symbols (`MaterialSymbol` / `K.Symbol` drawn from Tacit's symbol set).
- **Two materials only:**
  1. **App window ground** (`WindowGround` / see-through ground): apps live directly on their translucent window ground — no stacked grey cards, no drop shadows, no decorative dividers/hairlines used as "polish".
  2. **Shell frost**: shell surfaces (notch, dock, control panel, overlays) live on frosted ground.
- **Motion that lands and stops:** Spatial/effects curves that settle cleanly with no overshoot jitter; stop immediately when `Kit.reducedMotion` is on or the window is hidden.
- **One signal per state:** Each state (selected, running, waiting, failed, empty) has one clear visual cue — never double-encode with badge + border + tint + icon all at once.
- **No thick filled red/peach risk pills:** Destructive or risk states use risk ink (`kitRisk` / `colClay`) with a warning glyph or quiet text confirmation, never garish filled red pill buttons.
- **No hover-expand** (except the notch): elements do not resize or shift neighbors under a passing pointer.
- **Plain, concrete, everyday voice:**
  - Sentence case; slightly dry; zero fluff or self-praise.
  - No technical jargon, no raw `~/path` or internal counts in casual labels (except security/permission prompts like `DoorCard` where an unambiguous path is required to prevent spoofing).
  - Never use `"OK"` as an action label (name the action: `"Rename"`, `"Keep"`, `"Move to trash"`), and no exclamation marks (`!`).
  - Errors state **what happened** and **what stayed unchanged**, right where the person is looking.

## 3. Protected Owner Decisions

Do not "clean up" or override these deliberate owner-approved choices without explicit owner sign-off:

| Surface | Protected Decision |
|---|---|
| Praxis composer | Rounded outline around the message composer box (exception to the no-outlined-field rule). |
| Notch drop target | Dashed drop outline when dragging files/content onto the notch. |
| Praxis header & Files side panel | Icon tools with clear `StyledToolTip` labels on hover (keep compact header chrome). |
| Dock | Pill shape, sand active tick (`accent`), and filled search trigger. |
| Control panel | Ink-only on/off states (no heavy filled toggle boxes) and no resting `›` chevrons on rows. |

## 4. Required Pre-Code Intentional Design Check

Before writing UI code, verify all five points:

1. **Purpose & hierarchy:** What is the single primary thing the person looks at first, and what steps down to secondary/meta ink?
2. **Kit vs intentional custom:** Which parts cleanly use `Tacit.Kit`, and where custom QML is needed, does it obey every Section 2 & Section 3 rule?
3. **Every state & width:** Empty, loading, working, waiting, error, long text, and narrow window widths all lay out cleanly without clipping or overflow.
4. **Keyboard & focus:** Every pointer action has a keyboard path (`Tab`, arrows, `Enter`, `Escape`); no hidden `Shortcut` conflicts.
5. **Hidden-window stillness:** Zero animations or timers run when the window is hidden.

## 5. Render Harness & Blind Council Bar

Every user-facing UI change (`ui` lane) must be verified visually before sign-off:

- Capture at **1:1 scale** in an isolated headless/hidden session (never touching the owner's live desktop).
- Verify real **Dusk** and **Moss** wallpaper palettes (confirm actual rendered palette pixels, not fallback grey/black).
- Capture both **normal** and **narrow** widths (1 shot per changed screen/state, across empty, populated, loading, and error states).
- Pass **mechanical anti-slop + pixel verification** (`./tools/factory/gate.sh --full --strict --verify ui`, enforcing `tools/factory/anti-slop.mjs` and `tools/factory/verify/verify_ui_feel.py`).
- Run `/arena` (`docs/factory/playbooks/arena.md`) before building new surfaces and `/unslop` (`docs/factory/playbooks/unslop.md`) before review.
- Pass **blind council review ≥ 8.5/10** with zero unresolved contrast, clipping, weight-hierarchy, or anti-slop findings.
