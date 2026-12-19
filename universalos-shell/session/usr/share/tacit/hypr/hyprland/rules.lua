-- ######## Window rules ########

-- Disable blur for xwayland context menus
hl.window_rule({match = {class = "^()$", title = "^()$" },                   no_blur = true })

-- Disable blur for every window
-- DISABLED: this catch-all killed blur on every window, so inactive_opacity
-- produced plain see-through instead of frost.
-- hl.window_rule({match = {class = ".*" }, no_blur = true })

-- Floating (consolidated per matcher to minimize per-window regex evaluations)
hl.window_rule({match = {title = "^(Open File)(.*)$" },                      float = true, center = true})
hl.window_rule({match = {title = "^(Select a File)(.*)$" },                  float = true, center = true})
hl.window_rule({match = {title = "^(Choose wallpaper)(.*)$" },               float = true, center = true, size = {"(monitor_w*0.60)", "(monitor_h*0.65)"} })
hl.window_rule({match = {title = "^(Open Folder)(.*)$" },                    float = true, center = true})
hl.window_rule({match = {title = "^(Save As)(.*)$" },                        float = true, center = true})
hl.window_rule({match = {title = "^(Library)(.*)$" },                        float = true, center = true})
hl.window_rule({match = {title = "^(File Upload)(.*)$" },                    float = true, center = true})
hl.window_rule({match = {title = "^(.*)(wants to save)$" },                  float = true, center = true})
hl.window_rule({match = {title = "^(.*)(wants to open)$" },                  float = true, center = true})
hl.window_rule({match = {class = "^(blueberry\\.py)$" },                     float = true})
hl.window_rule({match = {class = "^(pavucontrol)$" },                        float = true, center = true, size = {"(monitor_w*0.45)", "(monitor_h*0.45)"} })
hl.window_rule({match = {class = "^(org.pulseaudio.pavucontrol)$" },         float = true, center = true, size = {"(monitor_w*0.45)", "(monitor_h*0.45)"} })
hl.window_rule({match = {class = "^(nm-connection-editor)$" },               float = true, center = true, size = {"(monitor_w*0.45)", "(monitor_h*0.45)"} })
hl.window_rule({match = {class = ".*plasmawindowed.*" },                     float = true})
hl.window_rule({match = {class = "kcm_.*" },                                  float = true})
hl.window_rule({match = {class = ".*bluedevilwizard" },                      float = true})
hl.window_rule({match = {title = ".*Welcome" },                              float = true})
hl.window_rule({match = {title = ".*Shell conflicts.*" },                    float = true})
hl.window_rule({match = {class = "org.freedesktop.impl.portal.desktop.kde" }, float = true, size = {"(monitor_w*0.60)", "(monitor_h*0.65)"} })

-- Move
-- kde-material-you-colors spawns a window when changing dark/light theme. This is to make sure it doesn't interfere at all.
hl.window_rule({match = {class = "^(plasma-changeicons)$" }, float = true, no_initial_focus = true, move = {999999, 999999}})

-- Tiling

-- Picture-in-Picture
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, float = true, keep_aspect_ratio = true, pin = true, move = {"(monitor_w*0.73)", "(monitor_h*0.72)"}, size = {"(monitor_w*0.25)", "(monitor_h*0.25)"} })

-- Screen sharing
hl.window_rule({match = {title = ".*is sharing (a window|your screen).*" }, float = true, pin = true, move = {"(monitor_w*.5-window_w*.5)", "(monitor_h-window_h-12)"} })

-- --- Tearing ---
hl.window_rule({match = {title = ".*\\.exe" }, immediate = true})
hl.window_rule({match = {title = ".*minecraft.*" }, immediate = true})
hl.window_rule({match = {class = "^(steam_app).*" }, immediate = true})

-- No shadow for tiled windows
hl.window_rule({match = {float = 0 }, no_shadow = true})

-- ######## Workspace rules ########
hl.workspace_rule({ workspace = "special:special", gaps_out = 30 })

-- ######## Layer rules ########
hl.layer_rule({ match = { namespace = ".*" }, xray = true})
hl.layer_rule({ match = { namespace = "selection" }, no_anim = true})
hl.layer_rule({ match = { namespace = "overview" }, no_anim = true})
hl.layer_rule({ match = { namespace = "indicator.*" }, no_anim = true})
hl.layer_rule({ match = { namespace = "osk" }, no_anim = true})
hl.layer_rule({ match = { namespace = "hyprpicker" }, no_anim = true})

hl.layer_rule({ match = { namespace = "noanim" }, no_anim = true})
-- the boot backdrop (swaybg: the boot still, under everything until the shell's wallpaper): it appears over the
-- same picture, so any animation (layersIn overshoots) shows as the picture jumping
hl.layer_rule({ match = { namespace = "wallpaper" }, no_anim = true})
hl.layer_rule({ match = { namespace = "gtk-layer-shell" }, blur = true, ignore_alpha = 0})
hl.layer_rule({ match = { namespace = "launcher" }, blur = true, ignore_alpha = 0.5})
hl.layer_rule({ match = { namespace = "notifications" }, blur = true, ignore_alpha = 0.69})
hl.layer_rule({ match = { namespace = "logout_dialog" }, blur = true}) -- wlogout

-- Quickshell
-- Quickshell: illogical-impulse
hl.layer_rule({ match = { namespace = "quickshell:.*" }, blur = true, blur_popups = true, ignore_alpha = 0.79})
-- The catch-all above blurs EVERY quickshell layer at 3-4 passes. Layers with nothing to frost
-- (wallpaper, opaque frame/corners, and invisible fullscreen/edge input catchers) must opt out:
-- blurring a fullscreen transparent surface every frame is pure GPU waste for zero visible result.
-- NOTE: the field is `blur`, not `no_blur` - no_blur is a WINDOW rule only, and using it here
-- raises "unknown field", which aborts this module and (before safe_require) unregistered every keybind.
hl.layer_rule({ match = { namespace = "quickshell:background" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:screenframe.*" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:screenCorners" }, blur = false, animation = "fade"})
hl.layer_rule({ match = { namespace = "quickshell:bar" }, animation = "slide"})
hl.layer_rule({ match = { namespace = "quickshell:dock" }, animation = "slide bottom"})
hl.layer_rule({ match = { namespace = "quickshell:dockEdge" }, blur = false, no_anim = true})
-- made when something shows and gone after (NotificationPopup.qml): the panel unfolds and folds itself, as it did when
-- the window was always there
hl.layer_rule({ match = { namespace = "quickshell:notificationPopup" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:notificationAway" }, blur = false, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:islandAway" }, blur = false, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:overlay" }, no_anim = true, ignore_alpha = 1})
hl.layer_rule({ match = { namespace = "quickshell:overview" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:overviewAway" }, blur = false, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:osk" }, animation = "slide bottom", order = -1})
hl.layer_rule({ match = { namespace = "quickshell:polkit" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:popup" }, xray = false, ignore_alpha = 1}) -- No weird color for bar tooltips
hl.layer_rule({ match = { namespace = "quickshell:mediaControls" }, ignore_alpha = 1}) -- Same as above
hl.layer_rule({ match = { namespace = "quickshell:reloadPopup" }, animation = "slide"})
hl.layer_rule({ match = { namespace = "quickshell:regionSelector" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:session" }, blur = true, no_anim = true, ignore_alpha = 0})
hl.layer_rule({ match = { namespace = "quickshell:sidebarRight" }, animation = "slide right"})
hl.layer_rule({ match = { namespace = "quickshell:verticalBar" }, animation = "slide"})
-- Quickshell: the wallpaper filmstrip
hl.layer_rule({ match = { namespace = "quickshell:wallpaperSelector" }, animation = "slide top"})


-- Files (the shell's own file window): the compositor clips at the panel's own radius, so
-- the blur ends where the frost ends, and draws no border around it.
hl.window_rule({match = {class = "^(org\\.quickshell)$", title = "^(Files)$" }, rounding = 20, border_size = 0, float = true, center = true})
