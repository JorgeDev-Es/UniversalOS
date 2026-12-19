# Playbook: Creating a Verification Harness (`verify_<app>.py`)

Every core Tacit surface (Pinax, Praxis, Settings, Store, Mail, Notch/Bar, etc.) should have a fast, deterministic behavioral harness under `tools/factory/verify/` that runs in isolated headless Weston or on a private temp socket.

## Building Blocks (`tools/factory/verify/harness.py`)

Reuse the shared primitives — do not reinvent Wayland, `strace`, or pixel tooling:

- `IsolatedWayland`: launches a private `weston --backend=headless` with an isolated `HOME` / `XDG_*` tree (`QT_QPA_PLATFORM=wayland`, `QT_QUICK_BACKEND=software`). Never touches `~/.config/quickshell/tacit` or the live compositor.
- `make_shell_overlay(repo_root, scratch_root)`: creates a symlinked `shell/` copy of the worktree where probe `.qml` files can live and import `qs`, `qs.modules.*`, and `qs.services` with zero untracked files left in git.
- `run_traced(cmd, env, timeout, trace_execve=True)`: runs a real process under `strace -f -qq -e trace=execve` and returns exact subprocess counts (`execve`, `total_spawns`), stdout/stderr, elapsed ms, and timeout status.
- `apca_lc(fg_rgb, bg_rgb)`, `analyze_png(path)`, `compare_pngs(a, b)`: real APCA-W3 luminance contrast and Pillow pixel diffing against `grabToImage` 1:1 renders.
- `SuiteReport(name)`: prints standardized `[PASS]` / `[FAIL]` lines and `--json` output, returning exit code `0` iff all contracts pass.

## Requirements for Any New `verify_<app>.py`

1. **Real runtime, zero mocks of the code under test.** Run real `qs` QML components or the real compiled `agent-host` binary. Only external third-party backends (like cloud LLM CLIs or network endpoints) may be swapped for deterministic local protocol peers on temp `PATH`.
2. **Zero side effects.** All fixtures, caches, sockets, and screenshots live inside the scratch temp dir and are deleted on exit.
3. **Deterministic timing & clear telemetry.** Prefer signal-driven probes (`onStatusChanged`, `onWaitingChanged`, socket `wait_for`) over blind sleeps. Every check's detail string must print measured values alongside the threshold (e.g., `bash_forks=22 (budget: 0)`).
4. **Prove it catches a real failure.** Before wiring it in, confirm the new contract actually fails when the bug is present and passes when fixed.
5. **Register in `tools/factory/verify/run_verify.py`.** Add the script to `SUITES` so `./tools/factory/gate.sh --verify <name>` and `--verify all` invoke it automatically.
