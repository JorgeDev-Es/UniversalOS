# Playbook: Bug Fix

Use for any broken behavior, lag, hang, visual defect, or crash.

## Steps

1. **Read before touching.** Inspect the failing component, its callers, and the relevant `tools/factory/verify/verify_*.py` harness.
2. **Prove the failure in real runtime first.**
   - Run the matching verify suite:
     ```bash
     python3 tools/factory/verify/run_verify.py --target <pinax|praxis|ui>
     ```
   - If today's suite does not reproduce the bug, **add a new failing contract** to `verify_<app>.py` first (or create one via [`create-verification-skill.md`](create-verification-skill.md)).
   - Do not rely on Node `eval()` unit tests alone to prove a runtime bug is reproduced.
3. **Fix minimally at the root cause.**
   - Remove the broken mechanism; do not layer a workaround timer or fallback flag on top.
   - Keep diff surgical (`RULES.md` §2).
4. **Run mechanical + E2E gates.**
   ```bash
   ./tools/factory/gate.sh --full --verify <pinax|praxis|ui>
   ```
   Confirm the previously failing contract is now `[PASS]` and no other check regressed.
5. **Run `/unslop` and `/interrogate`.**
   - Strip orphaned helpers, dead flags, or debug logs ([`unslop.md`](unslop.md)).
   - Challenge edge cases (offline, cancel mid-flight, rapid repeat, narrow width, restart) via [`interrogate.md`](interrogate.md).
6. **Ratchet & commit.**
   - Keep the new regression contract in `tools/factory/verify/`.
   - If the bug class is syntactically detectable, add a rule to `tools/factory/anti-slop.mjs` + unit test in `tests/factory-v2.test.mjs`.
   - Stage explicitly by path (`git add -- <paths>`).
