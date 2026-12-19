# Playbook: `/interrogate` (Adversarial Proof-or-Dismiss Review)

Use for independent verification (`@verifier`, `@verifier-2`) after `gate.sh --full` passes. The reviewer's job is to try to break the change — not to write style nits or speculative essays.

## Proof-or-Dismiss Rule

Every finding MUST meet one of two standards or be dismissed:

1. **Proven defect:** Exact `file:line` citation + executable reproducer (command, mock ACP trace, `strace` log, or 1:1 screenshot showing the failure).
2. **Concrete contract breach:** Exact `file:line` violating a hard rule in `RULES.md`, `DESIGN.md`, or a Constitution invariant (e.g., hidden-window CPU leak, Tier 3 bypass, X11 fallback, hardcoded personal path).

Speculative "what if" comments without a concrete failure path are noise — test the theory or drop it.

## Attack Checklist

Probe the change along these axes:

- **Protocol & concurrency (`agent-host` / IPC):** Non-UTF-8 output, rapid interrupt during pending permission, orphaned permission on `end_turn`, double-submit, reconnect mid-stream, daemon restart.
- **Subprocess & I/O storms (`strace`):** Open/revisit folder, toggle views, idle 6.5s — check total `execve` forks (`bash`, `magick`, `hyprctl`).
- **UI geometry & visual reality (isolated Weston GL):** Narrow width (`640px`/`740px`/`820px`), long filenames/labels, empty state, error state, Dusk + Glaze + Moss wallpapers, Clear/Frosted/Solid glass switching, theme-switch rim glow stability, real `Font.DemiBold` vs `Font.Normal` stroke rendering, APCA `Lc` on actual ground pixels, capture scrim cutout luminance ratio, and 100% Surface Coverage Matrix completeness (every Settings page, modal, popup, and sub-view rendered — never assume an uninspected child view is migrated).
- **Hidden-window stillness & real-Wayland instantiation:** Hide the window; confirm animations, timers, and polling drop to zero. Instantiate touched QML components on real Wayland `qs` (never trust `qmllint --unresolved-type disable` alone — missing `import qs.modules.common.widgets` crashes only at runtime).
- **Upgrade & isolation:** Clean config dir, 1.2.x persisted state, offline (no network), 4 GB RAM budget, installed-OS path portability (no `~/dev`).

## Ratchet Rule (Mandatory)

Every proven defect caught by `/interrogate` that slipped past `gate.sh` MUST be added to `tools/factory/anti-slop.mjs` or `tools/factory/verify/verify_<app>.py` before the fix merges, so the factory catches that class permanently.
