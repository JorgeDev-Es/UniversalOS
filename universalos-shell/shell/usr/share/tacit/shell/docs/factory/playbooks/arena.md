# Playbook: `/arena` (Visual Design Shootout Before Code)

Use before building any new app screen, redesigned workflow, or high-visibility shell surface. Exploring 2–3 layout directions up front in isolated prototypes prevents shipping the first generic layout an agent thinks of.

## Steps

1. **Frame the job in 3 lines.**
   - What is the person trying to do?
   - What is the single focal element on the screen?
   - What existing Tacit surface is the closest visual sibling?
2. **Build 2–3 distinct QML prototypes in scratch space.**
   - Place temporary prototypes inside an isolated scratch overlay (never pollute production `modules/` until a winner is picked).
   - Vary **structure and hierarchy**, not color skins (e.g., split-pane vs inline-sheet vs progressive disclosure). Every candidate must obey `DESIGN.md` §2 (dark only, translucent ground, APCA ink hierarchy, real `StyledText` weights, plain voice).
3. **Render all candidates 1:1 in isolated headless Weston.**
   - Use `tools/factory/verify/harness.py` (`IsolatedWayland` + `make_shell_overlay`) so the live desktop is never touched.
   - Capture every candidate on both **Dusk** and **Moss** palettes, at **normal** and **narrow** widths, with realistic populated data (never lorem ipsum).
4. **Score and pick one winner.**
   - Evaluate strictly against: focal clarity, visual calm (zero stacked-card slop), information density, keyboard flow, and narrow-width graceful degradation.
   - Discard the losing prototypes cleanly; carry only the winning structure into [`ui-surface.md`](ui-surface.md).
