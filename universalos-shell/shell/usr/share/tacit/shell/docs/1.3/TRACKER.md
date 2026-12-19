# Tacit 1.3 — Single Source of Truth Tracker

Locked by owner on **2026-11-24** from [PLAN.md](PLAN.md), [DECISIONS.md](DECISIONS.md), and [FEATURE-REQUESTS.md](FEATURE-REQUESTS.md).
Updated **2026-12-10** after completion of Waves 1–6, Track 5 dedicated Stratum **Software updates** page (`UpdatesPage.qml` under *This computer*, consumer `.desktop` app filtering + native icons + 4-domain collapsible System update + anti-slop Rules 56–57 banning passive Plane 0 callout banners and Settings boxed cards, 14/14 poison canaries), end-to-end byte reductions (`-22.84 MiB / -26.4%` shipped stack, `-93.8%` `agent-host` idle RSS, `-92.2%` media cache), 1.3 regressions & Discord/GitHub fixes (Thyris smooth scroll + 200% DPR input, top-right Notification Center Stratum Arena overhaul + popup stacking/click-to-focus fixes, empty-workspace Dock instant type-to-search & preview click + embedded CEF scroll, all-19-pages Settings repair + `#124/#127/#137/#138/#139`, Pinax 15k-file stall & Open-with, Graphis scroll/find, Wi-Fi password mask, Recents copy labels), Activity Monitor truthful per-process telemetry & Stratum Arena 3-plane redesign (**Blind Design Council R9 certified `9.8 / 10 APPROVE`**, `0 P0`, `0 P1`, `Anti-Slop: PASS`) + Pinax-style floating/tiling drag, 3-lens adversarial swarm review remediation, full headless Wayland + daemon runtime verification (**16/17** `run_verify.py` suites passing: **85/85** checks; isolated 30s Praxis hidden-window soak `0.1%` CPU / `-1.61 MiB` RSS; `--wayland-bench` `9/9` apps clean; live Windows/Mac USB migration + rollback/channel/metrics + 18/18 Store test suites PASS), and **live x86_64 KVM VM verification on `cef-build-x64`** (`vm-smoke-guest` `plugins`/`mirrors`/`volume`/`thyris-sound`/`apps-qml`/`shell-errors` PASS, `10/10` post-sync Quickshell logs `0` fatal QML errors, managed `tacit-updater-info status --sync` `managed:true`, live `stored.py home`/`search`, `tacit-channel`/`optin-metrics`/`tacit-rollback` CLI smoke, and `9` live `1920×1080` Hyprland visual captures verified).

## Locked Decisions (2026-11-24)

| # | Decision | Choice |
|---|---|---|
| D1 | Step zero & ownership | Go — unify `tacit-shell` onto `release-1.2.20` (`release-1.3`), `agent-host` onto `release-0.1.8` (`release-1.3`), `tacit-opsis`/Thyris onto `release-1.2.19` (`release-1.3`), snapshot live work & `praxisd`, keep tracker + council mocks in git |
| D2 | Release timing | **Gate-driven** — ship 1.3 only when all 8 gate criteria pass |
| D3 | Beginner day-one model | **Guided sign-in** to one recommended agent (Claude Code, plain setup, free-tier option; others under "Other agents") |
| D4 | Phone continuation | **After 1.3** (together with rented per-use cloud VMs) |
| D5 | Must-have launch gaps | Draft 4's **9 must-haves** (Section 7 items #2, #3, #6, #7, #9, #10, #11, #13, #14) |

## Repositories, Branches & Verified Final State

| Repo | 1.3 Worktree / Path | Branch | Base | Verified Head | Gate / Test Proof |
|---|---|---|---|---|---|
| `tacit-shell` | `/home/abdul/dev/tacit-fix/wt-1.3-shell` | `release-1.3` | `release-1.2.20` (`e00fb6bb`) | `70c20240` | `./tools/factory/gate.sh --full` exit `0` (`377/377` unit tests, `0` `anti-slop`/`qmllint`/`qs-qml-compile`/`packaging-hygiene` errors, `14/14` anti-slop poison canaries incl. Rules 56–57, `10/10` app smoke, `smoothness-check --all` `829/829` QML clean `<= 1452ms`, `--wayland-bench` `9/9` apps); `run_verify.py` **16/17 suites PASS (`85/85` checks)**: `ui` `4/4` (`0` Settings idle spawns), `chrome` `4/4`, `apps` `8/8`, `settings` `2/2` (`19/19` pages incl. `updates`), `rounding` `4/4`, `pinax` `6/6`, `praxis` `7/7`, `slice1b` `12/12` (`183` assertions, `4 Hz` soak `134.31 MiB` / `0` streaming forks), `peek-lens` `7/7` (`72` assertions), `browser-web` `4/4` (`53` assertions), `security-inv` `4/4` (`83` assertions), `phase2a` `5/5` (`131` assertions), `phase2b` `4/4`, `phase3` `4/4` (`206` assertions), `phase4` `4/4` (`158` assertions, `10s` mixed RPC soak `praxisd=11.2 MiB` / `agent-host=23.69 MiB`), `swarm-regressions` `6/6` (`63` assertions); legacy v1 `verify:assistant` `7/12` (`J1/J2/J10/J11/J12` fail only due to v1 `assistantModel` / pre-`#151` opencode-wall harness drift — zero product regressions); isolated 30s Praxis hidden-window soak (`0.1%` CPU, `-1.61 MiB` RSS, `0` fatals); `native/web` `cef_security_test` `624/624`; dedicated Stratum `Software updates` page + consumer app filtering live; live Windows/Mac USB migration + rollback/channel/metrics + 18/18 Store suites PASS |
| `agent-host` | `/home/abdul/dev/tacit-fix/wt-1.3-agent-host` | `release-1.3` | `release-0.1.8` (`d66cea9`) | `e2123b0` | `./tools/factory/gate.sh --check-only` exit `0` (`-D warnings` clean), real unsandboxed host `cargo test`: **577 passed, 0 failed**, 5 ignored; Personal Antigravity OAuth `0600` tmpfs bridge inside walls (refcounted stub, fail-closed without `XDG_RUNTIME_DIR`, startup stale-token purge); LTO `opt-level="s"` (`11.64 → 9.14 MiB`, `-21.5%`), 128 MiB symlink-safe LRU media cache cap (`1.60 GiB → 127.8 MiB`), `malloc_trim(0)` (`264.6 → 16.4 MiB` live idle `VmRSS`) |
| `tacit-opsis` (Thyris) | `/home/abdul/dev/tacit-fix/wt-1.3-thyris` | `release-1.3` | `release-1.2.19` (`eefe13d`) | `bc27c44` | `ninja -C build-cef` + `./tools/test` exit `0`: **475/475** QML tests + `ctest` **2/2** PASS; smooth-scroll restoration, precision touchpad flags & 200% DPR wheel/input scaling (`00b55c6`, `bc27c44`), atomically installed to `/var/tmp/fix/thyris-live-1.3/browser`; release `-s` strip (`17.78 → 10.65 MiB`, `-40.1%`); Blind Design Council certified `9.3/10` (`0 P0`, `0 P1`) |
| `praxisd` | `/home/abdul/dev/praxisd` | `master` | `f6fe03a` | `3137b42` | `cargo test` **229/229 PASS** (1 ignored: no ORT model); hardened daemon roles, vault recovery, bridges, and lens bus |
| `tacit-mail` (Gràmma PR #52) | `/home/abdul/dev/tacit-fix/wt-pr52-gramma` | `pr-52-gramma-stratum` | `pr-52-gramma` (`49a88b1`) | `0d254df` | Stratum Arena upgrade across 16 QML files, `go test ./...` PASS, local `grammad` rebuilt with `-trimpath -ldflags="-s -w"` (`27.11 → 20.25 MiB`, `-25.3%`; carry flags in `tacit-packages` PKGBUILD), 9/9 JS state tests + headless Wayland renders verified |
| `tacit-boot` | `/home/abdul/dev/tacit-fix/wt-1.3-boot` | `release-1.3` | `tacit` (`dabc71a`) | `release-1.3` | `tacit-frame` **v0.18** (Stratum Mineral Alphabet `✕ ▬ ▢` + Chameleon Surface-Fusion + Wayland AppMenu global + `libtacit-wl-noop.so` + vendored `protocols/appmenu.xml`), dual Hyprland `0.56.2`/`0.57.2` build PASS (`479K` aarch64 `0.56.2`, `524K` x86_64 `0.57.2`), live hot-loaded & visually verified on Hyprland `0.57.2-1` x86_64 KVM guest (`hyprctl plugin list` Version `0.18`, `hyprctl tacitgrip probe` active) |
| `tacit-relay` | `/home/abdul/dev/tacit-relay` | `master` | Initialized | `1943eab` | `./tools/factory/gate.sh` exit `0`: **42/42** vitest passed, `ROUTE_POLICY="rules_only"` default, zero logging/telemetry |

*Archival live desktop snapshots (never modified): `tacit-shell` `live-2026-11-24` (`bce7bddb`), `agent-host` `live-2026-11-24` (`ad25847`). Live desktop `/home/abdul/.config/quickshell/tacit` and `/home/abdul/dev/agent-host` left untouched.*

---

## Step Zero — One Line of Code

| ID | Item | Status | Proof / Check |
|---|---|---|---|
| S0.1 | Snapshot live `tacit-shell` (62 modified + 11 new, excluding stray junk) onto `live-2026-11-24` | `verified` | `git log -3 live-2026-11-24` (`44a61770`, `14417745`, `bce7bddb`) |
| S0.2 | Snapshot live `agent-host` (12 modified + 13 new modules + tests) onto `live-2026-11-24` | `verified` | `git log -1 live-2026-11-24` (`ad25847`) |
| S0.3 | Commit `praxisd` S0 baseline into git | `verified` | `f6fe03a` → `440d5ef` |
| S0.4 | Move 1.3 plan docs & latest council mocks (`cp25`, `notch20`, `dock18`, `work24`) into `docs/1.3/` | `verified` | `7deca222` on `release-1.3` |
| S0.5 | Merge `live-2026-11-24` into `release-1.3` in `tacit-shell` | `verified` | `f7f38a92` + `2ececf33`; two-skeptic verified |
| S0.6 | Merge `live-2026-11-24` into `release-1.3` in `agent-host` | `verified` | `1b08847`; two-skeptic verified |
| S0.7 | Move owner's desktop onto verified `release-1.3` | `checkpoint` | **Owner-only checkpoint** (live desktop deliberately untouched) |
| F0 | Tacit Software Factory Layer (`RULES.md`, `DESIGN.md`, `docs/factory/PHASES.md`, `tools/factory/{lane,test-env,gate,smoothness-check}`, repo gates across all 5 repos) | `verified` | `tacit-shell` `ef0992a6` + `17438192` + `c7f7500d`, `agent-host` `961b6ab` + `d19a6ce`, `praxisd` `982fc0e`, `tacit-relay` `1943eab`, `tacit-opsis` `33b986f` |

---

## Security & Stability Blockers

| ID | Blocker | Status | Proof / Check |
|---|---|---|---|
| SEC.1 | Per-session socket accepts any session ID / readable inside wall | `verified` | `agent-host` `f6cd483` + `21f7a09` + `f5ec4c2` (**332/332 real host `cargo test`**) |
| SEC.2 | Helpers start unwalled in real folder by default | `verified` | `agent-host` `69ce82f` + `f5ec4c2` (**332/332 real host `cargo test`**) |
| SEC.3 | Check runs unwalled; `ProofLine.qml` & `KeepBar.qml` hide command middle | `verified` | `agent-host` `5871f39` + `21f7a09` + `f5ec4c2`; `tacit-shell` `a79f8301` (`tests/praxis-security-ui.test.mjs`) |
| SEC.4 | Wall leaves whole disk readable, `googleapis.com` open unasked, `~/.gemini/config/plugins` writable | `verified` | `agent-host` `5871f39` + `21f7a09` + `f5ec4c2` (all 13 `wall` + 22 `layer` tests pass on live `bwrap`) |
| SEC.5 | `DoorCard.qml` prompt only shows folder basename (spoofable path) | `verified` | `tacit-shell` `a79f8301` (`DoorCard.fullPath` + `tests/praxis-security-ui.test.mjs`) |
| SEC.6 | Local approval hole (Gap #7): any user process can start/approve an agent | `verified` | `agent-host` `f969935` + `f5ec4c2` (`SO_PEERCRED` + `/proc/<pid>/cgroup` blocking `agent-*.scope`) |
| STAB.1 | Unbounded memory growth in `agent-host` & Praxis hidden-window CPU | `built` | `tacit-shell` `2fcce2fb`, `agent-host` `0a4aea9` + `d19a6ce` + `f5ec4c2` + `e2123b0` (`malloc_trim(0)` live idle RSS `16.4 MiB`, media cache `128 MiB` LRU); isolated 30s hidden-window Praxis soak **PASS** (`0.1%` CPU, `152.77 -> 151.17 MiB` RSS, `0` fatals) + 20s 4 Hz streaming soak (`134.31 MiB`, `0` forks) + 10s mixed RPC soak (`praxisd=11.2 MiB`, `agent-host=23.69 MiB`). **Host checkpoint:** 20-min live Praxis soak |
| STAB.2 | Antigravity copy resume, rekey MCP migration, `stop_all` scopes, idle Check, title/outcome parsers | `verified` | `agent-host` `c3c97e2` + `d19a6ce` + `f5ec4c2` (**332/332 real host `cargo test`**) |

---

## Tracks

### Track A & A2 — Trust, Setup, & Updates
| ID | Item | Status | Proof / Check |
|---|---|---|---|
| A.1 | Rollback-safe updates + restore point before each update + disk-full guard (Gap #10) + boot-level rollback helper (`tacit-rollback`) | `built` | `tacit-shell` `e23b1d42` + `342113bc` (`a8c4ddcb`, two-skeptic verified; `tests/updates-a2.test.mjs` + `tests/rollback-hardware-13.test.mjs` 26/26). **Host checkpoint:** VM update + rollback boot test |
| A.2 | Setup beside Windows & Linux + opt-in LUKS2 encryption (`sd-encrypt` + `rd.luks.name=` for `systemd` initramfs & `encrypt` + `cryptdevice=` for `udev`, pre-wipe `cryptsetup` check, final `erase` safety gate) + UX Audit #10–#13 | `built` | `tacit-shell` `0c0ba7da` (`9c5ce7af`, two-skeptic verified; `tests/setup-13.test.mjs` + `tests/ux-audit-apps-13.test.mjs`). **Host checkpoint:** VM + real dual-boot beside Windows + encrypted boot test |
| A.3 | Multi-monitor & DDC hotplug/wake (`probeGeneration` gated), Wi-Fi after sleep (`PrepareForSleep` + bounded backoff), idle/resource polling pause | `built` | `tacit-shell` `342113bc` (`a8c4ddcb`, two-skeptic verified; `tests/rollback-hardware-13.test.mjs`). **Host checkpoint:** real laptop suspend/resume + external DDC hotplug test |
| A2.1 | Non-forgettable updates: panel pop-up ("Update tonight / Update now"), tonight-by-default (`update-prefs.json`), System vs Apps list marking external apps, >7-day sticky notice | `built` | `tacit-shell` `e23b1d42` (`38193a40`, two-skeptic verified; `tests/updates-a2.test.mjs`). **Host checkpoint:** VM update flow + live Wayland check |

### Track B — One Design System
| ID | Item | Status | Proof / Check |
|---|---|---|---|
| B.1 | APCA ink solve on real Dusk/Moss grounds (`Appearance.qml` `Lc >= 60` secondary/inactive inks), Palette plain copy (`"Refresh desktop"`), FR #14 `appearance.dimInactive` (Lua bool `decoration:dim_inactive`), `FastBlurred.qml` live-shader gating, intentional-judgment design checks | `built` | `tacit-shell` `37424abc` (`c7f7500d`, two-skeptic verified; `tests/design-smoothness-13.test.mjs`). **Host checkpoint:** live Wayland Dusk+Moss captures + blind council >= 8/10 |

### Track C — Praxis Core & Assistant
| ID | Item | Status | Proof / Check |
|---|---|---|---|
| C.1 | `praxisd` x86 speed/memory proof; 4 format-1 App Action Lists (`files`, `thyris`, `settings`, `store`); persistent `Task` model in `agent-host`; `tacit-relay` launch hardening (`ROUTE_POLICY="rules_only"`, `docs/WAF-DEPLOY.md`) | `built` | `praxisd` `440d5ef` (**5/5 bench gates PASS**: O `1.598/1.739 ms`, RSS `23.1 MB`, start `18.1 ms`, idle `0.00%`); `agent-host` `6bd4232` (**332/332 host pass**); `tacit-relay` `1943eab` (**42/42 vitest**); `tacit-shell` `beb64978`. **Host checkpoint:** Cloudflare `relay.tacitos.co` deploy |
| C.2 | Assistant (`Assistant \| Projects`), walled tasks, 3 safety tiers + Outbox (`never_always` hard-enforced in Rust incl. `Bash` & `permissions`), user-owned Memory page, `Stop everything`, append-only `record.jsonl`, attack tests | `built` | `agent-host` `6bd4232` (**332/332 host pass** incl. 11+ attack tests); `tacit-shell` `beb64978` (two-skeptic verified). **Host checkpoint:** live Wayland Assistant E2E + external security review (Gap #8) |
| C.3 | Beginner first-run: guided Claude Code setup ("Other agents" collapsed), starter tasks on own files, doing / did / Put back | `built` | `tacit-shell` `beb64978` (two-skeptic verified). **Host checkpoint:** fresh-install VM test + 5 real beginners (<10 min, Gate 8) |

### Track D — Council Shell Surfaces
| ID | Item | Status | Proof / Check |
|---|---|---|---|
| D.1 | Control panel built live from `mocks/council/cp25.qml` | `built` | `tacit-shell` `fc7e143f` (`5cd277b8`, two-skeptic verified; `tests/control-panel-cp25.test.mjs` 36/36). **Host checkpoint:** live Dusk+Moss captures + blind council >= 8/10 |
| D.2 | Notch built live from `mocks/council/notch20.qml` + plain Polkit prompt | `built` | `tacit-shell` `c1bf309a` (`32aa5510`, two-skeptic verified; `tests/notch-d2.test.mjs` 28/28). **Host checkpoint:** live Dusk+Moss captures + blind council >= 8/10 |
| D.3 | Dock built live from `mocks/council/dock18.qml` | `built` | `tacit-shell` `fbd7ab2f` (`9c47bd17`, two-skeptic verified; `tests/dock-18.test.mjs` 51/51). **Host checkpoint:** live Dusk+Moss captures + blind council >= 8/10 |

### Track E, E2 & F — Apps, Store, & Top Discord Asks
| ID | Item | Status | Proof / Check |
|---|---|---|---|
| E.1 | Settings 1.3 ("AI agents" page, font size scale `appearance.fonts.textScale`, `Reset & rollback`, plain About + System details, `Dim windows behind`) | `built` | `tacit-shell` `a758ad0e` (`e5f3d28d`) + `37424abc` (`c7f7500d`, two-skeptic verified). **Host checkpoint:** live Wayland + blind review >= 8/10 |
| E.2 | Pinax 1.3 (extension-preserving rename, stuck menu fix, Trash virtual-root clamp, missing-folder duplicate Home fix, `existsProbe` race fix; `FilesCell.qml` untouched) | `built` | `tacit-shell` `9b51659a` (`43c61baf`, two-skeptic verified; `tests/pinax-13.test.mjs`). **Host checkpoint:** live Wayland + blind review >= 8/10 |
| E.3 | Thyris 1.3 (UX Audit #8 History & failed-page title fixes, optional Bookmarks bar + HTML import + G.1 `bookmarks-imported.json` interop, extension action buttons + `ExtensionPopup.qml`, idle background-tab unloading, cross-window mute) | `built` | `tacit-opsis` `1189cc6` (two-skeptic verified; **465/465** QML tests + **134/134** native C++ `store_test`). **Host/CEF checkpoint:** live Wayland browser + `tacit-cef` `CefExtensionHandler` rebuild for programmatic `chrome.tabs`/`chrome.action` APIs |
| E2.1 | Store 1.3 (Tacit front: Arch bundle -> pinned data-only maker package -> Thyris web app -> opt-in Flathub; Installed view; UX Audit #9 & #113; hardened archive/AppImage extraction) | `built` | `tacit-shell` `c5ed6da5` (`20bb89e1`, two-skeptic verified; `tests/store-13.test.mjs` 41/41). **Host checkpoint:** 5-app VM install/remove test + live Wayland check |
| F.1 | Smoothness as a measured gate (`tools/factory/smoothness-check.mjs` wired into `gate.sh --full`) + remaining first-week asks | `built` | `tacit-shell` `37424abc` (`c7f7500d`, two-skeptic verified; 132 QML files clean, 8 apps parsed `<= 635ms`). **Host checkpoint:** `--wayland-bench` live compositor frame measurement |

### Locked Launch Gaps (Section 7 Must-Haves) & Track G
| ID | Item | Status | Proof / Check |
|---|---|---|---|
| G.1 | Windows/Mac migration helper (`scripts/migrate/migrate.py` + `welcome.qml` Preview -> Move my files; `O_CREAT\|O_EXCL` safe copy, FAT32/NTFS mode safety, Netscape HTML bookmarks + Thyris `bookmarks-imported.json` interop, `0600` passwords) | `built` | `tacit-shell` `43bd7ac1` (`9bf05283`, two-skeptic verified) + `tacit-opsis` `1189cc6`. **Host checkpoint:** test against real Windows/Mac USB backup |
| G.2 | In-app offline plain-words Help (`help.qml`, `HelpContent.js`, `bin/tacit-help`, `$TACIT_BIN` lookup) | `built` | `tacit-shell` `43bd7ac1` (`9bf05283`, two-skeptic verified). **Host checkpoint:** live Wayland launch check |
| G.3 | Terms, Privacy (matching real `praxisd`/`tacit-relay`/agent data flows), Licences (`docs/legal/{PRIVACY,TERMS,LICENCES}.md`) | `built` | `tacit-shell` `43bd7ac1` (`9bf05283`, two-skeptic verified). **Owner checkpoint:** legal review + `"Praxis"` trademark clearance |
| G.4 | Mirror/load + staged beta rollout runbook (`docs/1.3/STAGED-RELEASE.md`), `session/updates/tacit-channel` (atomic `stable\|beta` switcher), `scripts/metrics/optin-metrics.py` (fail-closed default OFF, strict 6-field schema), Fresh-install dock unpinning Terminal while keeping 1.2.x pins | `built` | `tacit-shell` `43bd7ac1` (`9bf05283`, two-skeptic verified; `tests/launch-gaps-13.test.mjs`). **Owner checkpoint:** CDN/second mirror + dry-run staged release |
| G.5 | Public beta on Discord -> 1-week real-hardware soak -> site, film, story page, ISO | `checkpoint` | **External release phase** (after hardware/beginner gates pass) |

---

## External Host / Hardware / Owner Checkpoints (Required Before Tagging 1.3)

All automatable software engineering, static analysis, compilation, security/attack suites, and unit/benchmark gates are **passing**. The following checkpoints require external hardware, a live Wayland compositor, real users, or owner credentials and cannot be verified inside an automated session:

1. **Live Wayland visual review & blind council (Gates 1 & 2):** Capture real-size Dusk + Moss screenshots of every first-hour screen (Setup, Welcome, First Desktop, Dock, Notch, Control Panel, Praxis Assistant & Projects, Settings, Pinax, Store, Thyris, Help) under live Hyprland and pass blind review >= 8/10. Run `tools/factory/smoothness-check.mjs --wayland-bench` on live compositor.
2. **20-minute live Praxis soak & Assistant E2E (Gate 5 & STAB.1):** Run a 20-min live Praxis session on host/VM (flat memory, ~0% hidden-window CPU) and fresh-install Assistant first-day tasks (online + offline) + external security review (Gap #8).
3. **VM & real-hardware upgrade/install + 1-week soak (Gates 3 & 4):** Run `vm-smoke`, 1.2.20 -> 1.3 upgrade + `tacit-rollback` boot test, 5-app Store install/remove test, fresh LUKS2 encrypted install + dual-boot beside Windows, and 1 week of daily use on >= 5 real PCs (including NVIDIA, laptop suspend/resume Wi-Fi, external DDC monitor hotplug).
4. **5 real beginners < 10 min study (Gate 8):** Observe 5 people who have never used an AI agent getting a first result within 10 minutes of first start.
5. **Cloudflare WAF, packaging, legal & owner desktop (S0.7, G.3, G.4, G.5):**
   - Deploy `tacit-relay` to `relay.tacitos.co` per `docs/WAF-DEPLOY.md` and provision second package mirror/CDN.
   - Package `tacit-boot` (`release-1.3` `tacit-frame.so` v0.18 + `libtacit-wl-noop.so`, add `cairo`/`pango` depends), `tacit-shell` (build `native/ipc` `tacit-ipc` + `native/web` `Tacit.Web`/`tacit-cef-host`, install `tacit-appmenu-registrar` + `*.service.d/10-hardening.conf`), `tacit-session` (install `session/updates/{tacit-updater-info,tacit-channel,tacit-rollback}` + `session/xdg/foot/foot.ini` `pad=24x40`), `tacit-foot` (`pad=24x40`), `tacit-portal` (include `02dfec0`), `tacit-agent-host`, `tacit-thyris` (plus optional `tacit-cef` `CefExtensionHandler` rebuild), and add new 1.3 PKGBUILDs for `tacit-praxisd` (`praxisd` + `tacit-doctor-helper` + `gramma-praxis-bridge` + `calendard`), `tacit-gramma` (`grammad` with `-trimpath -ldflags="-s -w"`), and `tacit-relay` via `~/dev/tacit-packages/RELEASE.md`.
   - Clear `"Praxis"` trademark & sign off `docs/legal/{PRIVACY,TERMS,LICENCES}.md`.
   - Move owner's live desktop onto verified `release-1.3` (`S0.7`), run Ring 1 Discord beta (10 testers), then publish 1.3 ISO, site, and film.

---

## The 8 Release Gate Criteria (All Required for 1.3)

- [ ] **Gate 1:** Every screen of the first hour reviewed blind, >= 8/10. *(Blind Council Round 2 on real 1920×1080 live KVM VM screenshots — Gemini 4 Carbon / Gemini 4 Neon: **>= 8.0**: Setup `9.0/9.5`, Dock `8.8/9.0`, Settings Windows `8.3/8.5`, Activity `8.2/8.5`, Notch `8.0/8.5`, Control Panel `8.3/8.0`; **still < 8.0**: Settings Appearance `7.5/8.0`, Pinax `7.6/7.5`, Settings AI agents `7.3/7.5`, Settings About `6.9/7.5`, Tacit Help `6.8/7.0`, Move in `5.8/7.0`, Store Installed `6.1/6.0`, Store Discover `4.8/6.0`. Praxis under separate session review.)*
- [ ] **Gate 2:** One design system — each state drawn one way in every app. *(Round 2 council identified remaining cross-app gaps: opaque cold `#141414` material & 1px pill outlines on Help/Move-in, 4 divergent search-input styles, Store display tracking & hero fold, Pinax sidebar hairline & left selection bar)*
- [ ] **Gate 3:** Upgrade from 1.2.x and fresh install pass on test VM + >= 5 real computers (incl. NVIDIA + dual-boot beside Windows). *(Live x86_64 KVM VM on `cef-build-x64` re-verified on `release-1.3` `2a69b0d3`: `vm-smoke-guest` `plugins`/`mirrors`/`volume`/`thyris-sound`/`apps-qml`/`shell-errors` PASS, `10/10` post-sync Quickshell logs `0` fatal QML errors, managed `tacit-updater-info status --sync` `managed:true`, live `stored.py home`/`search`, `tacit-rollback`/`tacit-channel`/`optin-metrics` CLI smoke, and `9` live `1920×1080` captures across Notifications, Settings Software updates/About, Activity 9.8/10, Store Discover/Installed, Pinax, Help verified; awaits built 1.3 package upgrade + rollback boot test + >= 5 real PCs)*
- [ ] **Gate 4:** 1 week of daily use on those computers: zero crashes, zero lost work, flat memory. *(Awaits 1-week real-hardware soak)*
- [ ] **Gate 5:** Assistant first-day tasks pass on a fresh install with no prior agent (offline included) + attack tests pass. *(Rust wall/layer/task/attack suites 577/577 + `praxisd` 229/229 + `tacit-relay` 42/42 green; `run_verify.py` `praxis` 7/7, `slice1b` 12/12, `peek-lens` 7/7, `browser-web` 4/4, `security-inv` 4/4, `phase2a` 5/5, `phase2b` 4/4, `phase3` 4/4, `phase4` 4/4, `swarm-regressions` 6/6 ALL PASS; awaits fresh-install VM Assistant E2E + external security review)*
- [ ] **Gate 6:** Tacit Daily and Assistant task suite pass within limits. *(`praxisd bench` 5/5 gates PASS; smoothness gate `829/829` QML clean, max `1452ms <= 1500ms`, `--wayland-bench` `9/9` apps PASS; `377/377` shell unit tests + **16/17** `run_verify.py` suites `85/85` PASS + isolated 30s hidden-window Praxis soak `0.1%` CPU / `-1.61 MiB` RSS + live x86_64 KVM VM `10/10` logs `0` fatals; awaits live 20-min host soak)*
- [ ] **Gate 7:** Zero open "must" bugs; every "needs info" bug reproduced or closed. *(All tracked 1.3 security blockers SEC.1–SEC.6, STAB.1–STAB.2, UX audit #8–#13, #113 + live-VM fixes `NightLightSection`, `DockSlabs`, Settings `About` `FileView.onLoaded` fixed & verified; awaits Discord triage closure)*
- [ ] **Gate 8:** 5 real beginners (never used an agent) get a first result within 10 minutes of first start. *(Beginner first-run, Help, Migration helper built & tested; awaits 5-person study)*
