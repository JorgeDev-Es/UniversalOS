-- Material 3 Expressive material model.
--
-- M3 puts background blur on SYSTEM SURFACES -- notification shade, quick
-- settings, lock screen, app drawer, recents -- so the colour of what is behind
-- shimmers through, instead of the flat opaque panels it moved away from. It
-- never makes an application window translucent; focus is elevation and
-- outline, not opacity.
--
-- This config had that backwards: windows were translucent (inactive_opacity
-- 0.9) while every shell surface was a flat opaque matugen tone with no blur
-- rule at all. These rules put the frost where M3 actually specifies it.
--
-- ignore_alpha is the threshold below which a pixel is left unblurred, so the
-- fully transparent margin around each surface stays clear and only the panel
-- body frosts.

-- ignore_alpha = the panel's own alpha minus a hair (caelestia services/Colours.qml:94:
-- `ignore_alpha = transparency.base - 0.03`). Hyprland masks the blur by surface alpha,
-- so every anti-aliased edge pixel below the threshold is composited over the RAW
-- backdrop and blends smoothly into it; only the body (full frost alpha) sits on the
-- blur. With the old 0.1 the edge pixels sat on blurred backdrop while the pixel next
-- to them showed the raw one, and every curve was a staircase with a bright or dark
-- fringe (bleed from windows under the idle notch, wallpaper-vs-window when open).
-- colPanelFrost is surfaceContainerHigh at 1 - 0.24 * seeThroughScale
-- (shell modules/common/Appearance.qml:270): 0.76 on a dark wallpaper, 0.79 where the
-- wallpaper scales the glass to 0.871. TACIT_GLASS is that scale (hyprland.lua:61) and
-- tacit_glass() applies it, so the threshold follows the frost instead of staying at the
-- 0.64 the comment used to name. At scale 1 it is 0.73, not 0.64.
-- Stratum differential glass keeps panelAlpha >= 0.50 across Frosted and Clear (1.0 in Solid),
-- so 0.42 guarantees lush Hyprland dual-kawase blur on Control Center, Notifications, Notch, and Dock
-- while keeping rounded anti-aliased edges crisp (and overview uses 0.52 so its 0.50 backdrop scrim stays crisp).
local frost_ignore_alpha = 0.72
hl.layer_rule({ match = { namespace = "quickshell:island" },            blur = true, ignore_alpha = frost_ignore_alpha })
-- no_anim: these three draw their own edge reveal (caelestia's model, see
-- shell-fusion-motion-plan.md). Left on layersIn they would get Hyprland's popin on
-- top of the shell's slide. The island keeps riding layersIn.
-- The Desktop folder's tags are the notch's pills on the wallpaper: same frost, same threshold.
hl.layer_rule({ match = { namespace = "quickshell:desktopIcons" },      blur = true, ignore_alpha = frost_ignore_alpha })
hl.layer_rule({ match = { namespace = "quickshell:overview" },          blur = true, ignore_alpha = frost_ignore_alpha, no_anim = true })
hl.layer_rule({ match = { namespace = "quickshell:windowSwitcher" },    blur = true, ignore_alpha = frost_ignore_alpha, no_anim = true })
hl.layer_rule({ match = { namespace = "quickshell:sidebarRight" },      blur = true, ignore_alpha = frost_ignore_alpha, no_anim = true })
hl.layer_rule({ match = { namespace = "quickshell:notificationPopup" }, blur = true, ignore_alpha = frost_ignore_alpha })
hl.layer_rule({ match = { namespace = "quickshell:session" },           blur = true, ignore_alpha = 0.1 })
-- Password & pairing prompts drawn as the notch opening (PolkitContent, KeyringContent, BluetoothPairContent):
-- notch frost and threshold, own spring opening (no_anim), and no_screen_share for credential privacy (INV-13).
hl.layer_rule({ match = { namespace = "quickshell:polkit" },            blur = true, ignore_alpha = frost_ignore_alpha, no_anim = true, no_screen_share = true })
hl.layer_rule({ match = { namespace = "quickshell:keyring" },           blur = true, ignore_alpha = frost_ignore_alpha, no_anim = true, no_screen_share = true })
hl.layer_rule({ match = { namespace = "quickshell:btpair" },            blur = true, ignore_alpha = frost_ignore_alpha, no_anim = true, no_screen_share = true })
-- The reload popup is drawn in the notch's shape and frost and grows out of it (ReloadPopup.qml).
hl.layer_rule({ match = { namespace = "quickshell:reloadPopup" },       blur = true, ignore_alpha = frost_ignore_alpha, no_anim = true })
-- Save As draws on a near-solid surface (m3surfaceContainer at 0.04 transparency), not the notch
-- frost, so it keeps its own threshold.
hl.layer_rule({ match = { namespace = "quickshell:saveAs" },          blur = true, ignore_alpha = 0.64, no_anim = true })

-- ---------------------------------------------------------------------------
-- Windows: frosted, not passthrough.
--
-- hyprland/rules.lua:7 sets no_blur on class ".*", so blur was off for EVERY
-- window. Combined with inactive_opacity 0.9 that gave transparency with
-- nothing behind it -- raw content showing through, which is the "passthrough"
-- look, not frosted glass. custom.rules is required at hyprland.lua:43, after
-- hyprland.rules at :32, so this override wins.
--
-- decoration:blur:xray stays true (general.lua:72): blur samples the wallpaper
-- rather than the windows behind, which is both cheaper on this SoC and gives
-- the clean single-layer frost rather than a busy stack of blurred windows.

-- ---------------------------------------------------------------------------
-- Frosted in BOTH states, less so when unfocused -- matching what foot does.
--
-- foot draws its own background with alpha (colors-dark.alpha=0.85), so its
-- surface is translucent whether focused or not: 0.85 focused, 0.85*0.82 ~ 0.70
-- unfocused. Blur renders in both states; only the amount changes.
--
-- Firefox/Chromium render opaque, so the compositor has to create the
-- translucent region for them. These give the same pair of values.
-- opacity takes {active, inactive}. This build's window_rule does not accept
-- active_opacity/inactive_opacity as separate fields, despite the stub listing
-- them -- the installed lua wrapper is older than /usr/share/hypr/stubs.
-- Each pair is the design on dusk; tacit_glass (hyprland.lua) scales its see-through for a bright wallpaper.
local glass = tacit_glass or function(o) return o end
local function pair(active, inactive) return string.format("%.3f %.3f", glass(active), glass(inactive)) end
hl.window_rule({ match = { class = "firefox" },   opacity = pair(0.85, 0.77) })
hl.window_rule({ match = { class = "thorium.*" }, opacity = pair(0.85, 0.77) })
hl.window_rule({ match = { class = "[cC]hromium" }, opacity = pair(0.85, 0.77) })
hl.window_rule({ match = { class = "zen" },       opacity = pair(0.85, 0.77) })
hl.window_rule({ match = { class = "[hH]elium" }, opacity = pair(0.85, 0.77) })
-- "browser" is the legacy browser build's class. Thyris is browser-cef and has no rule here: it stays opaque, not
-- frosted, and fades only as any unfocused window does.
hl.window_rule({ match = { class = "browser" },   opacity = pair(0.85, 0.77) })
-- Helium's compact tab strip starts 4px in; the global 22px corner cuts the first tab.
hl.window_rule({ match = { class = "[hH]elium" }, rounding = 16 })

-- foot and kitty draw their surface at alpha 0.85 (colors-dark.alpha / background_opacity),
-- so the compositor must NOT fade them further on focus, and only to 0.906 when
-- unfocused: 0.85 * 0.906 = 0.77, the same effective pair as the browsers.
hl.window_rule({ match = { class = "^(foot|footclient|kitty)$" }, opacity = pair(1.0, 0.906) })

-- Praxis keeps its own opacity: the global inactive 0.82 turned its text grey-on-grey
hl.window_rule({ match = { class = "^(praxis)$" }, opacity = "1.0 override 1.0 override" })

-- Activity opens floating at 1040 x 720 centred and supports Pinax-style Super+drag between floating and tiling.
hl.window_rule({ match = { class = "^(activity)$" }, float = true, size = { "1040", "720" }, center = true, opacity = "1.0 override 1.0 override" })
-- Apps (store.qml): floating, at the size its pages are laid out for: 1528 x 928 on a 1920 x 1080 screen, as a share of
-- the screen (logical pixels: a screen at scale 1.25 or a 1366 x 768 laptop is smaller than its panel, and a fixed
-- 928 hung off the bottom). store.qml scales its content to the window and holds it to 1120 x 760 at least.
hl.window_rule({ match = { class = "^(store)$" }, float = true, size = { "(monitor_w*0.8)", "(monitor_h*0.86)" }, center = true })
-- The viewer floats in the middle at its own 1280 x 820 (viewer.qml): Files floats, and a floating window stays above
-- every tiled one, so a picture opened from Files came up tiled behind it (Discord 2026-10-21). Focused, it is on top.
-- not faded when another window has focus: a picture or a video is watched while typing elsewhere, and its window draws
-- its own glass (viewer.qml: solid under a file shown on its own)
hl.window_rule({ match = { class = "^(viewer)$" }, float = true, center = true, opacity = "1.0 override 1.0 override" })

-- Tacit Help (help.qml): floating, opaque solid/frosted reader at 1100 x 720, centred.
hl.window_rule({ match = { class = "^(help)$" }, float = true, size = { "1100", "720" }, center = true, opacity = "1.0 override 1.0 override" })

-- Move in to Tacit (welcome.qml): floating, centred dark card at 820 x 680.
hl.window_rule({ match = { class = "^(welcome)$" }, float = true, size = { "820", "680" }, center = true, opacity = "1.0 override 1.0 override" })

-- Tacit setup's practice run (setup.qml with TACIT_SETUP_WINDOWED=1): a 16:9 window in the middle, the shape it is
-- drawn for: three quarters of the screen's width and 9/16 of that high (1440 x 810 on 1920 x 1080; setup.qml scales
-- to any size). On the stick it is full screen and this never applies.
hl.window_rule({ match = { class = "^(tacit-setup)$" }, float = true, size = { "(monitor_w*0.75)", "(monitor_w*0.421875)" }, center = true })

-- Private credential managers, keyrings, and admin prompts: excluded from screen capture & sharing (INV-13).
hl.window_rule({ match = { class = "(?i)^(org\\.keepassxc\\.keepassxc|keepassxc|1password|bitwarden|org\\.gnome\\.seahorse|pinentry.*|tacit-keyring|polkit.*)$" }, no_screen_share = true })
