require("hyprland.lib")
require("hyprland.variables")
if is_file_exists(HOME .. "/.config/hypr/custom/variables.lua") then
    require("custom.variables")
end

local qsScripts = "$TACIT_SHELL/scripts"
local hyprScripts = "$TACIT_HYPR/hyprland/scripts"
local qsIpcCall = "qs -p $TACIT_SHELL ipc call"
local qsIsAlive = qsIpcCall .. " TEST_ALIVE"
-- A key the shell answers, with its own way when it does not. Quickshell's client waits for the answer with no end
-- (waitForReadyRead(-1), ipc.hpp) and a stuck shell's socket still takes the call, so such a key did nothing and its
-- presses landed together when the shell came back. It now gives the shell a second, with the time it was pressed: one
-- the shell reads later than that, its own way has made already (the ...At calls in Audio.qml and Brightness.qml).
local qsKeyCall = "timeout 1 " .. qsIpcCall
local pressedAt = " $(date +%s%3N)"

hl.bind("SUPER + SUPER_L", hl.dsp.global("quickshell:searchToggleRelease"), { description = "Shell: Palette" })
hl.bind("SUPER + SUPER_R", hl.dsp.global("quickshell:searchToggleRelease"))
hl.bind("SUPER + SUPER_L", hl.dsp.exec_cmd(qsIsAlive .. " || pkill fuzzel || fuzzel"))
hl.bind("SUPER + SUPER_R", hl.dsp.exec_cmd(qsIsAlive .. " || pkill fuzzel || fuzzel"))

hl.bind("SUPER_L", hl.dsp.global("quickshell:workspaceNumber"), { ignore_mods = true, transparent = true })
hl.bind("SUPER_R", hl.dsp.global("quickshell:workspaceNumber"), { ignore_mods = true, transparent = true })
hl.bind("SUPER_L", hl.dsp.global("quickshell:workspaceNumber"),
    { ignore_mods = true, transparent = true, release = true })
hl.bind("SUPER_R", hl.dsp.global("quickshell:workspaceNumber"),
    { ignore_mods = true, transparent = true, release = true })
hl.bind("SUPER + Tab", hl.dsp.global("quickshell:overviewWorkspacesToggle"), { description = "Shell: Workspaces overview" })
hl.bind("SUPER + V", hl.dsp.global("quickshell:overviewClipboardToggle"))
hl.bind("SUPER + Period", hl.dsp.global("quickshell:overviewEmojiToggle"))
hl.bind("SUPER + N", hl.dsp.global("quickshell:sidebarRightToggle"), { description = "Shell: Control panel" })
hl.bind("SUPER + Slash", hl.dsp.global("quickshell:cheatsheetToggle"), { description = "Shell: Keys list" })
hl.bind("SUPER + K", hl.dsp.global("quickshell:oskToggle"), { description = "Shell: On-screen keyboard" })
hl.bind("SUPER + M", hl.dsp.global("quickshell:mediaControlsToggle"), { description = "Shell: What is playing (the notch)" })
hl.bind("SUPER + G", hl.dsp.global("quickshell:overlayToggle"), { description = "Shell: Widget overlay" })
hl.bind("CTRL + ALT + Delete", hl.dsp.global("quickshell:sessionToggle"), { description = "Shell: Session (lock, log out, power)" })
hl.bind("CTRL + ALT + Delete", hl.dsp.exec_cmd(qsIsAlive .. " || pkill wlogout || wlogout -p layer-shell -b 5"))
-- Unbound (sweep D8): end-4's welcome window; all it offers is in Settings and the palette.
-- hl.bind("SHIFT + SUPER + ALT + Slash", hl.dsp.exec_cmd("qs -p $HOME/.config/quickshell/$qsConfig/welcome.qml"))

hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(qsKeyCall .. " brightness incrementAt" .. pressedAt .. " || { [ -x " .. qsScripts .. "/backlight-ctrl.sh ] && sh " .. qsScripts .. "/backlight-ctrl.sh set 5%+ || brightnessctl --class backlight -n2 set 5%+; }"),
    { locked = true, repeating = true, description = "Screen: Brightness up" })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(qsKeyCall .. " brightness decrementAt" .. pressedAt .. " || { [ -x " .. qsScripts .. "/backlight-ctrl.sh ] && sh " .. qsScripts .. "/backlight-ctrl.sh set 5%- || brightnessctl --class backlight -n2 set 5%-; }"),
    { locked = true, repeating = true, description = "Screen: Brightness down" })
-- through the shell (Audio.qml), which stops at "Loudest allowed"; wpctl only when the shell does not answer
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(qsKeyCall .. " audio volumeUpAt" .. pressedAt .. " || wpctl set-volume @DEFAULT_AUDIO_SINK@ 2%+ -l 1.0"),
    { locked = true, repeating = true, description = "Media: Volume up" })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(qsKeyCall .. " audio volumeDownAt" .. pressedAt .. " || wpctl set-volume @DEFAULT_AUDIO_SINK@ 2%-"),
    { locked = true, repeating = true, description = "Media: Volume down" })

hl.bind("CTRL + SUPER + T", hl.dsp.global("quickshell:wallpaperSelectorToggle"),
    { description = "Shell: Change wallpaper" })
hl.bind("CTRL + SUPER + ALT + T", hl.dsp.global("quickshell:wallpaperSelectorRandom"),
    { description = "Shell: Random wallpaper" })
-- Unbound: Tacit is dark only (CONTRIBUTING, "Design rules"), and there is no light/dark mode toggle key.
hl.bind("CTRL + SUPER + T", hl.dsp.exec_cmd(qsIsAlive .. " || " .. qsScripts .. "/colors/switchwall.sh"))
-- qs-supervise restarts the shell itself, and only the shell: the old fallback here ran
-- `killall qs quickshell`, which also killed the boot lock (a separate `qs -p` instance), and
-- that is what made the next boot fall back to hyprlock. Without the supervisor, say so.
hl.bind("CTRL + SUPER + R", hl.dsp.exec_cmd("killall ydotool; if [ -x $TACIT_BIN/qs-supervise ]; then exec $TACIT_BIN/qs-supervise; fi; hyprctl notify -1 10000 \"rgb(ff5555)\" \"qs-supervise is missing - the shell was not restarted\""),
    { description = "Shell: Restart" })
-- Removed: "quickshell:panelFamilyCycle" is registered by nothing, and this build ships only
-- the "ii" family, so cycling would set Config.options.panelFamily to a family with no modules
-- and leave an empty screen. The key was dead; it is now unbound.

--##! Utilities
--# Screenshot, Record, OCR, Color picker, Clipboard history
hl.bind("SUPER + V", hl.dsp.exec_cmd(
        qsIsAlive .. " || pkill fuzzel || cliphist list | fuzzel --match-mode fzf --dmenu | cliphist decode | wl-copy"),
    { description = "Utilities: Clipboard history >> clipboard" })
hl.bind("SUPER + Period", hl.dsp.exec_cmd(
        qsIsAlive .. " || pkill fuzzel || " .. hyprScripts .. "/fuzzel-emoji.sh copy"),
    { description = "Utilities: Emoji >> clipboard" })
hl.bind("SUPER + SHIFT + S", hl.dsp.global("quickshell:regionScreenshot"), { description = "Utilities: Screen snip" })
hl.bind("SUPER + SHIFT + S",
    hl.dsp.exec_cmd(qsIsAlive .. " || pidof slurp || hyprshot --freeze --clipboard-only --mode region --silent"))
hl.bind("SUPER + SHIFT + A", hl.dsp.global("quickshell:regionSearch"), { description = "Utilities: Google Lens (uploads the crop to a public site)" })
hl.bind("SUPER + SHIFT + A", hl.dsp.exec_cmd(qsIsAlive .. " || pidof slurp || " .. hyprScripts .. "/snip_to_search.sh"))
--# Ask Claude about a region. The shell registered "quickshell:regionClaude" with no key and no
--# IPC caller, so the feature was unreachable; SUPER+SHIFT+Space asks about the whole screen.
hl.bind("SUPER + SHIFT + ALT + Space", hl.dsp.global("quickshell:regionClaude"),
    { description = "Utilities: Ask Claude about a region" })
--# OCR
hl.bind("SUPER + SHIFT + X", hl.dsp.global("quickshell:regionOcr"),
    { description = "Utilities: Character recognition >> clipboard" })
-- Unbound (sweep D7): the screen translator needs a Google Cloud key, and none is stored. The code
-- stays in the shell; bind it again once Google Cloud is set up.
-- hl.bind("SUPER + SHIFT + T", hl.dsp.global("quickshell:screenTranslate"),
--     { description = "Utilities: Translate screen content" })
-- The fallback runs only when the shell is dead: in braces, because the bare `a || b || c && d`
-- ran d (tesseract | wl-copy) on every press and emptied the clipboard.
hl.bind("SUPER + SHIFT + X", hl.dsp.exec_cmd(
    qsIsAlive ..
    " || pidof slurp || { f=$(mktemp --suffix=.png) && grim -g \"$(slurp $SLURP_ARGS)\" \"$f\" && tesseract \"$f\" stdout -l $(tesseract --list-langs | awk 'NR>1{print $1}' | paste -sd+) | wl-copy; rm -f \"$f\"; }"
))
--# Color picker (routes through Tacit Notch for live swatch + #HEX copied feedback)
hl.bind("SUPER + SHIFT + C", hl.dsp.exec_cmd(qsKeyCall .. " island pickColor || hyprpicker -a"),
    { description = "Utilities: Pick color #RRGGBB >> clipboard" })
--# Recording stuff
hl.bind("SUPER + SHIFT + R", hl.dsp.global("quickshell:regionRecord"),
    { description = "Utilities: Record region (no sound)" })
hl.bind("SUPER + SHIFT + R", hl.dsp.exec_cmd(qsIsAlive .. " || " .. qsScripts .. "/videos/record.sh"))
hl.bind("SUPER + ALT + R", hl.dsp.global("quickshell:regionRecord"))
hl.bind("SUPER + ALT + R", hl.dsp.exec_cmd(qsIsAlive .. " || " .. qsScripts .. "/videos/record.sh"))
hl.bind("CTRL + ALT + R", hl.dsp.exec_cmd(qsScripts .. "/videos/record.sh --fullscreen"))
hl.bind("SUPER + SHIFT + ALT + R", hl.dsp.exec_cmd(qsScripts .. "/videos/record.sh --fullscreen --sound"),
    { description = "Utilities: Record screen (with sound)" })
--# Fullscreen screenshot
local grimhyprctl = "grim -o \"$(hyprctl activeworkspace -j | jq -r '.monitor')\""
hl.bind("Print", hl.dsp.exec_cmd(grimhyprctl .. " - | wl-copy"),
    { description = "Utilities: Screenshot >> clipboard" })
hl.bind("CTRL + Print", hl.dsp.exec_cmd(
    "d=\"$(jq -r '.screenSnip.savePath // empty' \"${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json\" 2>/dev/null)\"; " ..
    "case \"$d\" in '~') d=\"$HOME\";; '~/'*) d=\"$HOME/${d#~/}\";; esac; " ..
    "[ -n \"$d\" ] || d=\"$(xdg-user-dir PICTURES)/Screenshots\"; mkdir -p \"$d\" && " ..
    grimhyprctl .. " \"$d/Screenshot_$(date '+%Y-%m-%d_%H.%M.%S').png\""
), { non_consuming = true, description = "Utilities: Screenshot >> clipboard & file" })
hl.bind("CTRL + Print", hl.dsp.exec_cmd(grimhyprctl .. " - | wl-copy"), { non_consuming = true })
--# AI
-- (sweep D5) The selected text goes to Ask in the notch as an attachment; nothing is sent until
-- you press send. It asked ollama before, which is not installed.
hl.bind("SUPER + SHIFT + ALT + mouse:273", hl.dsp.exec_cmd(hyprScripts .. "/ask-selection.sh"),
    { description = "Utilities: Ask Claude about the selected text" })

--##! Screen
--# Zoom
local function zoomfunction(value)
    local zoomvalue = hl.get_config("cursor:zoom_factor")
    if (zoomvalue + value) > 3.0 then
        hl.config({ cursor = { zoom_factor = 3.0 } })
    elseif (zoomvalue + value) < 1.0 then
        hl.config({ cursor = { zoom_factor = 1.0 } })
    else
        hl.config({ cursor = { zoom_factor = zoomvalue + value } })
    end
end
hl.bind("SUPER + Minus", function() zoomfunction(-0.3) end, { repeating = true, description = "Screen: Zoom out" })
hl.bind("SUPER + Equal", function() zoomfunction(0.3) end, { repeating = true, description = "Screen: Zoom in" })

--# Zoom with keypad
hl.bind("SUPER + code:82", function() zoomfunction(-0.3) end, { repeating = true })
hl.bind("SUPER + code:86", function() zoomfunction(0.3) end, { repeating = true })

--##! Media
local mediaNextCommand =
"playerctl next || playerctl position `bc <<< \"100 * $(playerctl metadata mpris:length) / 1000000 / 100\"`"
hl.bind("SUPER + SHIFT + N", hl.dsp.exec_cmd(mediaNextCommand), { locked = true, description = "Media: Next track" })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd(mediaNextCommand), { locked = true, description = "Media: Next track" })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true, description = "Media: Previous track" })
hl.bind("SUPER + SHIFT + ALT + mouse:275", hl.dsp.exec_cmd("playerctl previous"), { description = "Media: Previous track" })
hl.bind("SUPER + SHIFT + ALT + mouse:276", hl.dsp.exec_cmd(mediaNextCommand), { description = "Media: Next track" })
hl.bind("SUPER + SHIFT + B", hl.dsp.exec_cmd("playerctl previous"),
    { locked = true, description = "Media: Previous track" })
hl.bind("SUPER + SHIFT + P", hl.dsp.exec_cmd("playerctl play-pause"),
    { locked = true, description = "Media: Play/pause media" })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Media: Play/pause" })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Media: Play/pause" })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SINK@ toggle"), { locked = true, description = "Media: Mute" })
hl.bind("SUPER + SHIFT + M", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SINK@ toggle"),
    { locked = true, description = "Media: Toggle mute" })
hl.bind("ALT + XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SOURCE@ toggle"), { locked = true, description = "Media: Mute the mic" })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SOURCE@ toggle"), { locked = true, description = "Media: Mute the mic" })
hl.bind("SUPER + ALT + M", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_SOURCE@ toggle"),
    { locked = true, description = "Media: Toggle mic" })

--#!
--##! Window
--# Focusing
-- Moving or resizing also cancels the palette's release: Hyprland's drag action shadows every bind made
-- after the drag bind on the same chord, so a separate interrupt bind is never reached once the drag
-- starts. Without it Super raised the dock when it was let go after a move or a resize
-- (session/hypr/tacit/keybinds.lua says what the interrupt is for).
local function drag_and_interrupt(dispatcher)
    return function()
        hl.dispatch(hl.dsp.global("quickshell:searchToggleReleaseInterrupt"))
        hl.dispatch(dispatcher)
    end
end
hl.bind("SUPER + mouse:272", drag_and_interrupt(hl.dsp.window.drag()), { mouse = true, description = "Window: Move" })
-- the press that begins a drag: a maximised Files window floats under the hand first
hl.bind("SUPER + mouse:272", hl.dsp.exec_cmd("qs -p $TACIT_SHELL ipc call files dragstart")) -- # [hidden]
-- letting go of a dragged window: Files judges the drop (edge -> tile there, top -> maximise)
hl.bind("SUPER + mouse:272", hl.dsp.exec_cmd("qs -p $TACIT_SHELL ipc call files drop"), { release = true }) -- # [hidden]
hl.bind("SUPER + mouse:274", drag_and_interrupt(hl.dsp.window.drag()), { mouse = true })
hl.bind("SUPER + mouse:273", drag_and_interrupt(hl.dsp.window.resize()), { mouse = true, description = "Window: Resize" })
--#/# bind = SUPER + ←/↑/→/↓,, -- Focus in direction (scrolls columns in Scrolling layout)
local function is_scrolling_layout()
    return hl.get_config("general:layout") == "scrolling"
end
for i = 1, 4 do
    local arrowkey = { "Left", "Right", "Up", "Down" }
    local focusdir = { "l", "r", "u", "d" }
    local dir = focusdir[i]
    if dir == "l" or dir == "r" then
        hl.bind("SUPER + " .. arrowkey[i], function()
            if is_scrolling_layout() then
                hl.dispatch(hl.dsp.layout("focus " .. dir))
            else
                hl.dispatch(hl.dsp.focus({ direction = dir }))
            end
        end, { description = "Window: Focus " .. arrowkey[i] })
    else
        hl.bind("SUPER + " .. arrowkey[i], hl.dsp.focus({ direction = dir }),
            { description = "Window: Focus " .. arrowkey[i] })
    end
end
for i = 1, 2 do
    local arrowkey = { "BracketLeft", "BracketRight" }
    local focusdir = { "l", "r" }
    local dir = focusdir[i]
    hl.bind("SUPER + " .. arrowkey[i], function()
        if is_scrolling_layout() then
            hl.dispatch(hl.dsp.layout("focus " .. dir))
        else
            hl.dispatch(hl.dsp.focus({ direction = dir }))
        end
    end)
end
--#/# bind = SUPER + SHIFT, ←/↑/→/↓,, -- Move in direction (swaps columns in Scrolling layout)
for i = 1, 4 do
    local arrowkey = { "Left", "Right", "Up", "Down" }
    local focusdir = { "l", "r", "u", "d" }
    local dir = focusdir[i]
    if dir == "l" or dir == "r" then
        hl.bind("SUPER + SHIFT + " .. arrowkey[i], function()
            if is_scrolling_layout() then
                hl.dispatch(hl.dsp.layout("swapcol " .. dir))
            else
                hl.dispatch(hl.dsp.window.move({ direction = dir }))
            end
        end, { description = "Window: Move " .. arrowkey[i] })
    else
        hl.bind("SUPER + SHIFT + " .. arrowkey[i], hl.dsp.window.move({ direction = dir }),
            { description = "Window: Move " .. arrowkey[i] })
    end
end

-- Alt+F4 still reaches the app, which may close on it; the tip that Super+Q closes any window is shown once, as a mark
-- in the state folder says, and not as Hyprland's: every Alt+F4 looked like a message about a window that went wrong.
hl.bind("ALT + F4",
    function()
        hl.exec_cmd([[f=${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/alt-f4-tip; [ -e "$f" ] || { mkdir -p "${f%/*}" && : >"$f" && notify-send -a Tacit "Tip: Super+Q closes any window" "Alt+F4 closes only the apps that take it."; }]])
    end,
    { non_consuming = true })
hl.bind("SUPER + Q", hl.dsp.window.close(), { description = "Window: Close" })
-- Super+Q only asks a window to close; one that never does is offered Force quit after a few seconds (bin/window-close-watch).
-- It runs beside the close above, takes the window before the close can change it, and a fault in it cannot stop the close.
hl.bind("SUPER + Q", function()
    local ok, w = pcall(hl.get_active_window)
    if ok and w and w.address and tonumber(w.pid) then
        local cls = tostring(w.class or ""):gsub("[^%w._-]", "")
        hl.dispatch(hl.dsp.exec_cmd(string.format("$TACIT_BIN/window-close-watch %s %d '%s'", w.address, tonumber(w.pid), cls)))
    end
end, { non_consuming = true })
hl.bind("SUPER + SHIFT + ALT + Q", hl.dsp.exec_cmd("hyprctl kill"), { description = "Window: Forcefully zap a window" })

--# Window split ratio (or column width in Scrolling layout)
--#/# binde = SUPER, ;/',, -- Adjust split ratio
hl.bind("SUPER + Semicolon", function()
    hl.dispatch(hl.dsp.layout(is_scrolling_layout() and "colresize -conf" or "splitratio -0.1"))
end, { repeating = true })
hl.bind("SUPER + Apostrophe", function()
    hl.dispatch(hl.dsp.layout(is_scrolling_layout() and "colresize +conf" or "splitratio +0.1"))
end, { repeating = true })
--# Positioning mode
hl.bind("SUPER + ALT + Space", hl.dsp.window.float({ action = "toggle" }), { description = "Window: Float/Tile" })
hl.bind("SUPER + D", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }),
    { description = "Window: Maximize" })
hl.bind("SUPER + F", hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }),
    { description = "Window: Fullscreen" })
hl.bind("SUPER + ALT + F", hl.dsp.window.fullscreen_state({ internal = 0, client = 3, action = "toggle" }),
    { description = "Window: Fullscreen spoof" })
hl.bind("SUPER + P", hl.dsp.window.pin(), { description = "Window: Pin" })

--#/# bind = SUPER+ALT, Hash,, -- Send to workspace -- (1, 2, 3,...)
for i = 1, 10 do
    hl.bind("SUPER + ALT + " .. (i % 10), function()
        hl.dispatch(hl.dsp.window.move({ workspace = workspace_in_group(i), follow = false }))
    end, { description = "Window: Send to workspace " .. i })
end
--# We also use raw keycodes because some keyboard layouts register number keys as different chars. The codes can be verified with `wev`
for i = 1, 10 do
    local numberkey = { 10, 11, 12, 13, 14, 15, 16, 17, 18, 19 }
    hl.bind("SUPER + ALT + code:" .. numberkey[i], function()
        hl.dispatch(hl.dsp.window.move({ workspace = workspace_in_group(i), follow = false }))
    end)
end
--# keypad numbers
for i = 1, 10 do
    local numpadkey = { 87, 88, 89, 83, 84, 85, 79, 80, 81, 90 }
    hl.bind("SUPER + ALT + code:" .. numpadkey[i], function()
        hl.dispatch(hl.dsp.window.move({ workspace = workspace_in_group(i), follow = false }))
    end)
end

--# #/# bind = SUPER+SHIFT, Scroll ↑/↓,, -- Send to workspace left/right
for i = 1, 4 do
    local key = { "SUPER + SHIFT + mouse_", "SUPER + ALT + mouse_" }
    local keycombos = { key[1] .. "down", key[1] .. "up", key[2] .. "down", key[2] .. "up" }
    local prefix = { "r-", "r+", "r-", "r+" }
    hl.bind(keycombos[i], hl.dsp.window.move({ workspace = prefix[i] .. "1" }))
end

--#/# bind = SUPER+SHIFT, Page_↑/↓,, -- Send to workspace left/right
for i = 1, 2 do
    local keydirs = { "Up", "Down" }
    local prefix = { "r-", "r+" }
    local descdir = { "left", "right" }
    hl.bind("SUPER + SHIFT + Page_" .. keydirs[i], hl.dsp.window.move({ workspace = prefix[i] .. "1" }), {description = "Window: Send to workspace " .. descdir[i]})
end
for i = 1, 4 do
    local key = { "SUPER + ALT + Page_", "CTRL + SUPER + SHIFT + " }
    local keycombos = { key[1] .. "down", key[1] .. "up", key[2] .. "Right", key[2] .. "Left" }
    local prefix = { "r+", "r-", "r+", "r-" }
    hl.bind(keycombos[i], hl.dsp.window.move({ workspace = prefix[i] .. "1" })) -- # [hidden]
end

hl.bind("SUPER + ALT + S",
    hl.dsp.window.move({ workspace = "special:special", follow = false }), { description = "Window: Send to scratchpad" })
hl.bind("CTRL + SUPER + S", hl.dsp.workspace.toggle_special("special"), { description = "Workspace: Toggle scratchpad" })

--##! Workspace
--# Switching
--#/# bind = SUPER, Hash,, -- Focus workspace -- (1, 2, 3,...)
for i = 1, 10 do
    hl.bind("SUPER + " .. (i % 10), function()
        hl.dispatch(hl.dsp.focus({ workspace = workspace_in_group(i) }))
    end, { description = "Workspace: Focus " .. i })
end
--# We also use raw keycodes because some keyboard layouts register number keys as different chars. The codes can be verified with `wev`
for i = 1, 10 do
    local numberkey = { 10, 11, 12, 13, 14, 15, 16, 17, 18, 19 }
    hl.bind("SUPER + code:" .. numberkey[i], function()
        hl.dispatch(hl.dsp.focus({ workspace = workspace_in_group(i) }))
    end)
end
--# keypad numbers
for i = 1, 10 do
    local numpadkey = { 87, 88, 89, 83, 84, 85, 79, 80, 81, 90 }
    hl.bind("SUPER + code:" .. numpadkey[i], function()
        hl.dispatch(hl.dsp.focus({ workspace = workspace_in_group(i) }))
    end)
end

--#/# bind = CTRL+SUPER, ←/→,, -- Focus left/right
--#/# bind = CTRL+SUPER+ALT, ←/→,, -- # [hidden] Focus busy left/right
for i = 1, 2 do
    local keys = { "Left", "Right" }
    local prefix = { "r-", "r+" }
    local descdir = { "left", "right" }
    hl.bind("CTRL + SUPER + " .. keys[i], hl.dsp.focus({ workspace = prefix[i] .. "1" }), {description = "Workspace: Focus " .. descdir[i]})
end
for i = 1, 2 do
    local keys = { "Left", "Right" }
    local prefix = { "m-", "m+" }
    hl.bind("CTRL + SUPER + ALT + " .. keys[i], hl.dsp.focus({ workspace = prefix[i] .. "1" }))
end
--#/# bind = SUPER, Page_↑/↓,, -- Focus left/right
for i = 1, 4 do
    local key = { "SUPER + Page_Down", "SUPER + Page_Up" }
    local keycombos = { key[1], key[2], "CTRL + " .. key[1], "CTRL + " .. key[2] }
    local prefix = { "r+", "r-", "r+", "r-" }
    hl.bind(keycombos[i], hl.dsp.focus({ workspace = prefix[i] .. "1" }))
end
--#/# bind = SUPER, Scroll ↑/↓,, -- Focus left/right
for i = 1, 4 do
    local key = { "SUPER + mouse_up", "SUPER + mouse_down" }
    local keycombos = { key[1], key[2], "CTRL + " .. key[1], "CTRL + " .. key[2] }
    local prefix = { "+", "-", "r+", "r-" }
    hl.bind(keycombos[i], hl.dsp.focus({ workspace = prefix[i] .. "1" }))
end
--## Special
-- Super+S opens Search directly (familiar Windows Win+S behavior) instead of toggling an empty
-- invisible special:special scratchpad overlay that dimmed the desktop with no visible indicator.
-- The scratchpad stays available on Ctrl+Super+S (and Super+Alt+S sends a window to it).
hl.bind("SUPER + S", hl.dsp.global("quickshell:searchOpenToggle"), { description = "Shell: Search" })
hl.bind("SUPER + S", hl.dsp.exec_cmd(qsIsAlive .. " || pkill fuzzel || fuzzel"))
hl.bind("SUPER + mouse:275", hl.dsp.workspace.toggle_special("special"))
for i = 1, 4 do
    local key = { "BracketLeft", "BracketRight", "Up", "Down" }
    local prefix = { "-1", "+1", "r-5", "r+5" }
    hl.bind("CTRL + SUPER + " .. key[i], hl.dsp.focus({ workspace = prefix[i] }))
end

--##! Virtual machines
hl.define_submap("virtual-machine", function()
    hl.bind("SUPER + ALT + F1", function()
        local currentsubmap = hl.get_current_submap()
        if currentsubmap == "virtual-machine" then
            hl.dispatch(hl.dsp.exec_cmd(
                "notify-send 'Exited Virtual Machine submap' 'Keybinds re-enabled' -a 'Hyprland'"))
            hl.dispatch(hl.dsp.submap("reset"))
        elseif currentsubmap == "" then
            hl.dispatch(hl.dsp.exec_cmd(
                "notify-send 'Entered Virtual Machine submap' 'Keybinds disabled. hit SUPER+ALT+F1 to escape' -a 'Hyprland'"))
            hl.dispatch(hl.dsp.submap("virtual-machine"))
        end
    end, { submap_universal = true })
end)


--#!
-- Unbound (sweep D6): end-4's test notifications, kept as comments.
-- --# Testing
-- hl.bind("SUPER + ALT + F11",
--     hl.dsp.exec_cmd(
--         "bash -c 'RANDOM_IMAGE=$(find ~/Pictures -type f | shuf -n 1); ACTION=$(notify-send \"Test notification with body image\" \"This notification should contain your user account <b>image</b> and <a href=\\\"https://discord.com/app\\\">Discord</a> <b>icon</b>. Oh and here is a random image in your Pictures folder: <img src=\\\"$RANDOM_IMAGE\\\" alt=\\\"Testing image\\\"/>\" -a \"Hyprland\" -p -h \"string:image-path:/var/lib/AccountsService/icons/$USER\" -t 6000 -i \"discord\" -A \"openImage=Profile image\" -A \"action2=Open the random image\" -A \"action3=Useless button\"); [[ $ACTION == *openImage ]] && xdg-open \"/var/lib/AccountsService/icons/$USER\"; [[ $ACTION == *action2 ]] && xdg-open \"$RANDOM_IMAGE\"'")
-- ) -- # [hidden]
-- hl.bind("SUPER + ALT + F12",
--     hl.dsp.exec_cmd(
--         "bash -c 'RANDOM_IMAGE=$(find ~/Pictures -type f | shuf -n 1); ACTION=$(notify-send \"Test notification\" \"This notification should contain a random image in your <b>Pictures</b> folder and <a href=\\\"https://discord.com/app\\\">Discord</a> <b>icon</b>.\n<i>Flick right to dismiss!</i>\" -a \"Discord (fake)\" -p -h \"string:image-path:$RANDOM_IMAGE\" -t 6000 -i \"discord\" -A \"openImage=Profile image\" -A \"action2=Useless button\"); [[ $ACTION == *openImage ]] && xdg-open \"/var/lib/AccountsService/icons/$USER\"'")
-- )                                                                                                        -- # [hidden]
-- hl.bind("SUPER + ALT + Equal",
--     hl.dsp.exec_cmd("notify-send 'Urgent notification' 'Ah hell no' -u critical -a 'Hyprland keybind'")) -- # [hidden]

--##! Session
hl.bind("SUPER + L", hl.dsp.exec_cmd("qs -p $TACIT_SHELL ipc call lock activate || pidof hyprlock || hyprlock"), { locked = true, description = "Session: Lock" })
hl.bind("SUPER + SHIFT + L", hl.dsp.exec_cmd("systemctl suspend || loginctl suspend"),
    { locked = true, description = "Session: Sleep" }) -- Sleep
-- hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd("systemctl suspend || loginctl suspend"), {locked = true} ) -- # [hidden] Suspend when laptop lid is closed, uncomment if for whatever reason it's not the default behavior

hl.bind("CTRL + SHIFT + ALT + SUPER + Delete", hl.dsp.exec_cmd("systemctl poweroff || loginctl poweroff"),
    { description = "Session: Shut down" }) -- # [hidden] Power off


--##! Apps
hl.bind("SUPER + Return", hl.dsp.exec_cmd(terminal), { description = "App: Terminal" })
hl.bind("SUPER + T", hl.dsp.exec_cmd(terminal), { description = "App: Terminal" })
hl.bind("CTRL + ALT + T", hl.dsp.exec_cmd(terminal), { description = "App: Terminal" })
hl.bind("SUPER + E", hl.dsp.exec_cmd(fileManager), { description = "Shell: Files" })
hl.bind("SUPER + SHIFT + E", hl.dsp.global("quickshell:filesNew"), { description = "Shell: another Files window" })
hl.bind("SUPER + W", hl.dsp.exec_cmd(browser), { description = "App: Browser" })
hl.bind("SUPER + C", hl.dsp.exec_cmd(codeEditor), { description = "App: Code editor" })
hl.bind("CTRL + SUPER + SHIFT + ALT + W", hl.dsp.exec_cmd(officeSoftware), { description = "App: Office software" })
hl.bind("SUPER + X", hl.dsp.exec_cmd(textEditor), { description = "App: Text editor" })
-- (sweep D4) the control panel on its sound section; pavucontrol-qt when the shell is dead
hl.bind("CTRL + SUPER + V", hl.dsp.exec_cmd(qsIpcCall .. " sidebarRight openSound || " .. volumeMixer), { description = "Shell: Sound (control panel)" })
hl.bind("SUPER + I", hl.dsp.exec_cmd(settingsApp), { description = "App: Settings app" })
hl.bind("CTRL + SHIFT + Escape", hl.dsp.exec_cmd(taskManager), { description = "App: Task manager" })

-- Unbound (sweep D6): end-4's "make window not amogus large" resize.
-- hl.bind("CTRL + SUPER + Backslash", hl.dsp.window.resize({ x = 640, y = 480, "exact" }))
