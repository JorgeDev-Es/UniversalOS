# Tacit 1.3 — Mirror Load & Staged Release Runbook

Covers Plan §7 **Gap #11** (package server & mirror load on launch day) and **Gap #13** (beta channel and staged 10-user -> full rollout).

## 1. Mirror & Infrastructure Readiness (Gap #11)

1. **Separate public domains and quotas:**
   - Package downloads live on `download.tacitos.co` behind CDN/edge caching.
   - Optional Clef relay lives on its own custom domain (`relay.tacitos.co`, `workers_dev: false` in `tacit-relay/wrangler.jsonc`) so relay traffic can never exhaust `download.tacitos.co` quotas.
2. **Cache rules for immutable artifacts:**
   - `.pkg.tar.zst` and `.pkg.tar.zst.sig` are immutable per version -> `Cache-Control: public, max-age=31536000, immutable`.
   - Repository databases (`tacit.db`, `tacit.db.tar.gz`, `tacit.files`) -> short TTL (`max-age=60`) so new releases propagate quickly without hammering origin.
3. **Second mirror & signing-key resilience (Gap #12):**
   - Configure a secondary read-only mirror synced from origin before launch day and list it as the second `Server =` entry in `[tacit]` / `[tacit-beta]`.
   - Maintain an offline backup of the Tacit package signing key plus a designated second maintainer key in `tacit-keyring` so a lapsed single sign-in never blocks an emergency fix.
4. **Pre-launch load check:**
   - Before lifting the public beta gate, verify `download.tacitos.co` handles >= 200 concurrent ISO/package fetches with CDN cache hit ratio > 95% and zero 5xx responses.

## 2. Staged Rollout Rings (Gap #13)

Every Tacit 1.3 release moves through three rings using `session/updates/tacit-channel`:

| Ring | Channel | Audience | Minimum Soak | Promotion Gate |
|---|---|---|---|---|
| **Ring 0** | Internal build | Test VM + 5 real computers (x86, NVIDIA, dual-boot, ARM) | 24 hours | 100% gate pass, zero crashes, flat idle RAM |
| **Ring 1** | `beta` (`[tacit-beta]`) | 10 opt-in Discord beta testers (`sudo tacit-channel set beta`) | 48–72 hours | Zero boot/update regressions, zero rollback triggers, first-day Assistant suite green |
| **Ring 2** | `stable` (`[tacit]`) | All Tacit users | Continuous | Signed promotion of identical Ring 1 artifacts |

### Switching channels on a computer

```bash
# Check current channel (stable | beta | unconfigured)
tacit-channel status

# Opt into the 10-user beta ring
sudo tacit-channel set beta
sudo pacman -Sy

# Return to stable
sudo tacit-channel set stable
sudo pacman -Sy
```

`tacit-channel` updates `/etc/pacman.conf` atomically (temporary file in `/etc`, matching permissions, `mv -f`) and records the active channel in `/var/lib/tacit/channel` without modifying any other section or user setting.

## 3. Abort & Rollback Criteria

Halt promotion from Ring 1 (`beta`) to Ring 2 (`stable`) immediately if ANY of the following occurs:

- Any machine fails to boot or fails offline update installation (`tacit-update install`).
- Any package conflict or signature verification error in `tacit-fetch-updates`.
- Any reproducible crash in `shell.qml`, `claude.qml`, `tacit-settings.qml`, `agent-host`, or `praxisd`.
- Memory leak or sustained idle CPU > 1% on a 4 GB machine.

### Recovery procedure

1. Keep `stable` untouched (never overwrite `stable` until Ring 1 is green).
2. Affected beta testers reboot and select the automatic **pre-update restore point** from the startup menu, then run `sudo tacit-channel set stable`.
3. Publish a fixed build to `[tacit-beta]` and restart the 48-hour Ring 1 soak clock before promoting to `stable`.
