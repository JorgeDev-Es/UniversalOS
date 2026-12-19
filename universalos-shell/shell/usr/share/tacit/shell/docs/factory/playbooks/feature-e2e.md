# Playbook: Feature End-to-End (6-Path Contract)

Use for any new capability or multi-layer change (UI + service + `agent-host` / backend). A feature missing any of the 6 paths is incomplete and does not ship.

## The 6-Path Contract

Every feature must explicitly implement and verify all 6 paths:

1. **Happy path:** Primary action works end to end in real runtime (real `qs` / real `agent-host`) at both normal and narrow widths, via both pointer and keyboard.
2. **Loading / streaming / slow-I/O path:** First paint stays within budget (`<= 250ms` for interactive views); slow operations show truthful live progress without blanking existing content or freezing the UI thread.
3. **Empty / first-run path:** Clean, plain-language empty state with zero fake placeholder rows, zero broken layout, and a clear next action if applicable.
4. **Error / offline / degraded path:** Network off, missing binary, invalid input, or non-UTF-8/malformed backend data fails cleanly without hanging or deadlocking; UI states **what happened** and **what stayed unchanged**.
5. **Interrupt / cancel / undo / restart path:** Stopping mid-flight returns cleanly to `idle`, cancels backend work properly (no stuck pending cards, no orphaned permissions), and closing/reopening or restarting preserves valid state.
6. **Hidden-window & 4 GB stillness path:** When hidden or idle, the feature consumes ~0% CPU, runs zero ungated timers/animations, and stays within subprocess/RAM budgets.

## Execution Order

1. Write the Section 9 brief listing all 6 paths explicitly.
2. Add or extend a real behavioral harness in `tools/factory/verify/verify_<app>.py` covering the feature's critical paths (including at least happy, error/degraded, and cancel/idle paths).
3. Implement backend/service contracts first (Rust in `agent-host` for heavy work; never heavy parsing or shell loops on the QML UI thread), then wire the QML surface.
4. Run `./tools/factory/gate.sh --full --verify <target>` and confirm every contract passes.
5. Run [`unslop.md`](unslop.md) and [`interrogate.md`](interrogate.md) before merge.
