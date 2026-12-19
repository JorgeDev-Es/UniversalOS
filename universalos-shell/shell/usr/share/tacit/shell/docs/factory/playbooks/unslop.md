# Playbook: `/unslop` (Pre-Review Laziness Protocol)

Run on every non-trivial diff before requesting review. The goal is simple: remove generic UI bloat, dead code, speculative wrappers, and leftover fallbacks so the diff is smaller and sharper than when you started.

## Mechanical Pass

Run the strict anti-slop check on all touched files:

```bash
node tools/factory/anti-slop.mjs --strict --files <touched-files>
```

Every hit must be **fixed**, not silenced. Only add `// factory-allow: <rule>` when a protected exception applies (`DESIGN.md` §3) and state the exact reason inline.

## Manual Audit Checklist (Delete Aggressively)

Check `git diff` against every item:

- **Duplicate abstractions:** Did you add a local helper, card, button, or color formula when `Tacit.qml`, `Tacit.Kit`, or an existing service already provides it? Delete yours and reuse the canonical one.
- **Orphaned code:** Did your change make an older branch, flag, timer, import, or legacy widget unreachable? Delete what your change orphaned.
- **Speculative config / dead knobs:** Remove options, booleans, or fallback branches that no caller exercises.
- **Visual clutter & Stratum invariants:** Remove decorative borders, stacked cards on window ground, `opacity` text dimming, accent box borders on list/column rows, double-encoded status cues, hover-expand jitter, negative-margin `MaterialSurface` inside `clip: true`, and `MultiEffect` blur smears over scrolling headers (`anti-slop.mjs` enforces all 24 rules mechanically, including `ksyntax-theme-no-fallback`, `reactive-chip-binding-loop`, `clipped-negative-margin-card`, `header-blur-smear`, and `non-atomic-thumb-save`).
- **Copy voice:** Strip marketing fluff, exclamation marks, `"OK"` buttons, and raw technical jargon (`DESIGN.md` §2).
- **Silent UI-thread work:** Move directory walks, JSON/log scans, or subprocess loops out of QML JS into native helpers or `agent-host`.

## Exit Criterion

`git diff --stat` has zero unnecessary lines, `anti-slop.mjs --strict` exits 0 on touched files, and `gate.sh --full` stays green.
