# Tacit Software Factory v2

Every change targeting `release-1.3` moves through this closed-loop pipeline. Mechanical checks reject UI slop and runtime footguns before review; real E2E harnesses (`tools/factory/verify/`) prove behavior against real Quickshell (`qs`), headless Weston, `strace`, and the real compiled `agent-host` binary.

**Core rule:** Node `eval()` extraction tests (`qmlFunction` / `inScope`) prove pure JS helpers only. They never count as proof that an app, IPC protocol, renderer, or UI surface works end to end.

## Playbooks

Pick the playbook that matches the change:

| Task | Playbook |
|---|---|
| Bug fix | [`playbooks/bug-fix.md`](playbooks/bug-fix.md) |
| New or redesigned UI surface | [`playbooks/ui-surface.md`](playbooks/ui-surface.md) |
| New end-to-end feature | [`playbooks/feature-e2e.md`](playbooks/feature-e2e.md) |
| Pre-review cleanup / de-slopping | [`playbooks/unslop.md`](playbooks/unslop.md) |
| Adversarial review (Proof-or-Dismiss) | [`playbooks/interrogate.md`](playbooks/interrogate.md) |
| Competing UI exploration before coding | [`playbooks/arena.md`](playbooks/arena.md) |
| Adding a new `verify_<app>.py` harness | [`playbooks/create-verification-skill.md`](playbooks/create-verification-skill.md) |

## Phase 0 — Spec, Playbook & Arena

- Answer the **7 Constitution Section 9 questions** (`RULES.md` §1) in the brief.
- For UI changes, complete the **Intentional Design Check** (`DESIGN.md` §4).
- For any new screen, redesigned workflow, or high-visibility surface, run [`playbooks/arena.md`](playbooks/arena.md) first: build 2–3 isolated QML prototypes, capture 1:1 on **Dusk** and **Moss**, and pick one winner before editing production files.
- Confirm scope: bug fixes proceed directly; new user-facing features or protected-chrome changes require explicit product-owner approval.

## Phase 1 — Risk Lane & Isolated Worktree

- Work exclusively in an isolated git worktree (`~/dev/tacit-fix/wt-1.3-*`). Never edit `~/.config/quickshell/tacit` or `~/dev/agent-host`.
- Compute the lane strictly from changed files via `tools/factory/lane.sh`:
  - **`fast`**: `docs/**`, `tests/**`, root `*.md` (except `RULES.md` and `DESIGN.md`).
  - **`ui`**: `modules/**`, root `*.qml`, `assets/**`, `DESIGN.md` (excluding `os-core` paths).
  - **`os-core`**: session/boot, `scripts/**`, `services/**`, Praxis security/host bridge (`modules/claude/{DoorCard,ProofLine,KeepBar,Host}.qml`), `tools/factory/**`, `RULES.md`, all `agent-host` Rust code, and any unknown path (fail-closed).
- Mixed diffs always inherit the strictest lane (`os-core > ui > fast`).

## Phase 2 — Failing-First Real Reproducer & 6-Path Contract

- Read target files, callers, and adjacent helpers before editing.
- Reproduce the bug or missing contract **in the real runtime harness first** (`tools/factory/verify/run_verify.py --target <pinax|praxis|ui|all>`), confirming it fails on the current code with concrete telemetry (timings, pixel counts, APCA `Lc`, `strace` fork counts, or ACP JSON-RPC logs).
- Every user-facing feature must implement and verify all **6 paths** (see [`playbooks/feature-e2e.md`](playbooks/feature-e2e.md)):
  1. Happy path (normal + narrow width)
  2. Loading / streaming / slow-I/O path (no blank-screen stall, truthful progress)
  3. Empty / first-run path
  4. Error / offline / degraded path (states what happened + what stayed unchanged)
  5. Interrupt / cancel / undo / close-and-reopen path (clean state, zero stuck pending cards)
  6. Hidden-window / 4 GB stillness path (zero idle CPU, zero background polling storms)

## Phase 3 — Mechanical Gate + Anti-Slop Compiler + Real E2E

Run before requesting review:

```bash
./tools/factory/gate.sh --full --verify <pinax|praxis|ui|all>
```

Use `--strict` on new files or refactored surfaces to check entire files rather than diff lines only.

`gate.sh` enforces:
1. Risk lane classification (`tools/factory/lane.sh`).
2. Conflict markers & CRLF check.
3. Packaging & OS safety hygiene (no hardcoded user home, `~/dev/`, bare `~/.local/bin/`, bare `qs -c tacit`, secret-key shapes, or X11 fallbacks).
4. QML runtime footguns (`Shortcut` in Praxis cards, ungated `Animation.Infinite`, advisory new window check).
5. **Anti-Slop Compiler (`tools/factory/anti-slop.mjs`)**: mechanically rejects opaque app grounds, `Qt5Compat.GraphicalEffects`, opacity-dimmed text, raw `Text {` bypassing `StyledText`, `StyledText` `wght` axis pinning, legacy widget regressions, hardcoded rail widths or hex colors, ungated repeating timers, synchronous `FileView { blockLoading: true }`, hidden live views without `Loader`/empty-model gating, broken `sequences:` regexes, and double-negative display tracking.
   - Legitimate exceptions require an inline `// factory-allow: <rule>` with a short reason.
6. **Smoothness gate (`tools/factory/smoothness-check.mjs`)**: enforces ungated animation limits, `ShaderEffectSource` caps, and a `1500ms` QML parse budget.
7. Static syntax/lint (`qmllint`, `py_compile`, `bash -n`, `luac -p`) and unit tests (`node --test`).
8. **Behavioral E2E verify (`tools/factory/verify/run_verify.py`)**: executes real `qs` in isolated headless Weston (`QT_QPA_PLATFORM=wayland`), `strace` `execve` profiling, Pillow pixel/APCA checks, and real compiled `agent-host` ACP IPC tests. Any skipped verify target is logged loudly as an unverified checkpoint.

## Phase 4 — `/unslop` Pass & Multi-State Visual Capture

- Run [`playbooks/unslop.md`](playbooks/unslop.md) on the diff before calling reviewers: delete dead legacy branches, remove redundant wrappers, and verify net complexity went down rather than up.
- For `ui` changes, capture 1:1 renders in isolated headless Weston across **Dusk** and **Moss** wallpapers, **normal** and **narrow** widths, and **all interactive states** (empty, populated, loading/streaming, error, hover/focus).

## Phase 5 — Adversarial `/interrogate` & Independent Review

Review depth is set by lane:

| Lane | Reviewers | Bar |
|---|---|---|
| `fast` | 1 independent verifier | Gate exit 0 + tests |
| `ui` | 1 adversarial verifier (`playbooks/interrogate.md`) + Blind Council | `gate.sh --full --verify ui` exit 0 + multi-state Dusk/Moss 1:1 captures + Blind Council **≥ 8.5/10** with zero unresolved contrast/clipping/slop findings |
| `os-core` | **2 independent skeptics** (Lens A: correctness, IPC/security boundaries, real E2E; Lens B: packaging, 4 GB RAM, upgrade/migration, regressions) | `gate.sh --full --verify <target>` exit 0 + adversarial/migration proof |

Verifiers operate under **Proof-or-Dismiss** (`playbooks/interrogate.md`): every claimed defect must cite exact `file:line` plus a reproducible failure (script, trace, or screenshot) or be dismissed as noise.

## Phase 6 — Closed-Loop Ratchet & Merge

- Fix every verified finding in explicit-path commits (`git add -- <paths>`). Never run `git commit -a`.
- **Ratchet rule:** Any bug discovered during `/interrogate`, QA, or dogfooding that passed `gate.sh` MUST graduate into a permanent check — either a new rule in `tools/factory/anti-slop.mjs` or a new contract in `tools/factory/verify/verify_<app>.py` — before the fix merges.
- Re-run `./tools/factory/gate.sh --full --verify <target>` and confirm exit 0.
- Record commit SHAs, exact verify suite results, and any remaining host-only checkpoints (`vm-smoke`, 20-min live soak, real-hardware matrix) in `docs/1.3/TRACKER.md`.
