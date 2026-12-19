pragma Singleton

import QtQuick
import Quickshell

/**
 * The Settings app's pages and setting-level search index.
 * Read by tacit-settings.qml and by PaletteSearch so both agree cleanly.
 */
Singleton {
    readonly property var categories: [
        { key: "look",     name: "Appearance",    glyph: "palette",        cluster: 0, note: "Wallpaper, colours, type and how much shows through", words: "wallpaper change slideshow folder lock screen picture colours colors palette accent theme gtk qt kde terminal transparency see through blur dim inactive windows behind font type text size smaller larger interface monospace screen frame border edges" },
        { key: "notch",    name: "Notch",         glyph: "call_to_action", cluster: 0, note: "What the notch shows, and for how long", words: "notch island hover scroll wheel full-screen hello greeting volume brightness battery network workspace timers downloads screenshots agents claude jobs music waveform paused developer alerts git pull requests" },
        { key: "desktop",  name: "Desktop",       glyph: "desktop_windows", cluster: 0, note: "The corners, the overview and widgets", words: "corners hot corner rounded corners square overview workspaces super tab grid widgets placement drag calm busy wallpaper clock weather openweather city fahrenheit" },
        { key: "windows",  name: "Windows",       glyph: "select_window",  cluster: 0, note: "Layout, spacing and motion", words: "tiling layout split main master scrolling dwindle gaps space border rounding corners opacity transparent inactive dim windows behind blur animations window controls close hide fill window line band handle" },
        { key: "notifications", name: "Notifications", glyph: "notifications", cluster: 0, note: "Do not disturb, and how pop-ups behave", words: "do not disturb dnd quiet silent pop-up popup position timeout" },
        { key: "network",  name: "Network",       glyph: "wifi",           cluster: 1, note: "Wi-Fi and VPN", words: "wifi wi-fi wireless join password saved forget trusted vpn internet ethernet wired cable ip address" },
        { key: "bluetooth",name: "Bluetooth",     glyph: "bluetooth",      cluster: 1, note: "The adapter and the devices you have kept", words: "pair devices headphones headset speaker connect forget visible" },
        { key: "sound",    name: "Sound",         glyph: "volume_up",      cluster: 1, note: "Output, input and protecting your ears", words: "volume output speakers headphones input microphone mic ear protection alert sounds battery sounds charger timer finishing" },
        { key: "display",  name: "Display & power", glyph: "brightness_6", cluster: 2, note: "Brightness, scale, night light and battery", words: "brightness scale text size font size smaller larger resolution refresh rate monitor screen external mirror arrange night light warmth colour temperature battery power mode saver performance sleep suspend" },
        { key: "input",    name: "Keyboard & touchpad", glyph: "keyboard", cluster: 2, note: "Layout, shortcuts, scrolling, pointer and dictation", words: "keyboard shortcuts keys hotkeys keybinds change keys layout language num lock repeat touchpad trackpad natural scrolling tap to click right-click scroll speed pointer mouse speed focus follows dictation flow words copilot key" },
        { key: "lock",     name: "Lock & sleep",  glyph: "lock",           cluster: 2, note: "What happens when you step away", words: "lock screen password shut down keyring idle timeout screen off sleep login music media" },
        { key: "access",   name: "Accessibility", glyph: "accessibility_new", cluster: 2, note: "Text size, motion and the pointer", words: "accessibility text size larger font reduce motion animations cursor size pointer" },
        { key: "updates",  name: "Software updates", glyph: "system_update", cluster: 2, note: "System updates, apps, schedule and cleanup", words: "updates software upgrade check for updates restart tonight beta stable channel cache cleanup old update files unused helper items what's new release notes" },
        { key: "apps",     name: "Apps & services", glyph: "apps",         cluster: 3, note: "What opens at login, and which app opens what", words: "startup login autostart default apps browser files terminal mail pictures images video music pdf text editor screenshots recordings folder" },
        { key: "palette",  name: "Palette & search", glyph: "search",      cluster: 3, note: "What the palette finds, and its shortcuts", words: "search launcher sections files calculator clipboard emoji symbols actions keyboard shortcuts dictations claude shell commands web search typos prefix" },
        { key: "time",     name: "Language & time", glyph: "translate",    cluster: 3, note: "Language, clock, date format and time zone", words: "language translation locale date time clock 24-hour 12-hour format time zone timezone automatic ntp" },
        { key: "account",  name: "Your account",  glyph: "account_circle", cluster: 3, note: "Your name, picture and password", words: "name user picture avatar photo password" },
        { key: "agents",   name: "AI agents",     glyph: "diamond",        cluster: 3, note: "Set up an AI agent and manage sign-ins and keys", words: "ai agents accounts claude anthropic codex openai chatgpt antigravity agy pi opencode openrouter google gemini copilot zen api key sign in log in login subscription plan account work personal provider install agent model keyring" },
        { key: "about",    name: "About",         glyph: "info",           cluster: 3, note: "This computer, reset, and move in", words: "version model processor cpu graphics gpu memory ram storage disk system kernel hostname uptime reset rollback restore point defaults migrate windows mac move in transfer files backup usb bookmarks passwords" }
    ]

    // Setting-level search index: gives instant direct jumps with breadcrumb context (Page > Section)
    readonly property var settingItems: [
        { page: "look", section: "Wallpaper", label: "Desktop wallpaper", note: "Choose a wallpaper, rotation interval, or folder", words: "wallpaper background picture slideshow folder photo" },
        { page: "look", section: "Colour", label: "Accent & colour style", note: "Pick an accent colour or follow the wallpaper", words: "color colour accent palette scheme theme fidelity tone" },
        { page: "look", section: "See-through", label: "Window translucency & blur", note: "Solid, Frosted, or Clear window translucency", words: "blur transparency see-through frosted glass solid clear" },
        { page: "look", section: "Type", label: "Text size & fonts", note: "Adjust interface text size and typography", words: "font text size smaller larger interface monospace type" },
        { page: "desktop", section: "Corners", anchor: "corners", label: "Hot corners & screen rounding", note: "Screen corner actions and rounded corners", words: "corners hot corner rounded corners square desktop" },
        { page: "desktop", section: "Overview", anchor: "overview", label: "Workspace overview", note: "Show every workspace on Super + Tab", words: "overview workspaces super tab grid desktop" },
        { page: "desktop", section: "Widgets", anchor: "widgets", label: "Desktop widgets & weather", note: "Wallpaper widgets, clock placement, and weather city", words: "widgets clock weather openweather city fahrenheit celsius placement desktop" },
        { page: "windows", section: "Window layout", label: "New window arrangement", note: "Choose Split, Main, or Scrolling layouts", words: "tiling layout split main scrolling windows gaps space" },
        { page: "windows", section: "Look and motion", label: "Blur behind see-through windows", note: "Blur behind see-through windows, dimming, and animations", words: "blur dim windows animate motion opacity" },
        { page: "notch", section: "Notch", label: "Notch opening & scroll volume", note: "Hover or click to open, scroll for volume", words: "notch island hover click volume scroll full-screen greeting" },
        { page: "notch", section: "Tells", anchor: "tells", label: "What the notch tells you about", note: "Battery, network, timers, downloads, and agent alerts", words: "notch tells alerts battery network workspace timers downloads screenshots agents" },
        { page: "notch", section: "Reminders", anchor: "reminders", label: "Uncommitted work & pull request reminders", note: "Watched folders and GitHub pull request alerts", words: "reminders git pull requests uncommitted work folders repos" },
        { page: "notch", section: "Music", anchor: "music", label: "Notch music & waveform", note: "Now playing controls and paused song duration", words: "music waveform paused media player now playing" },
        { page: "notifications", section: "Notifications", label: "Do not disturb & pop-ups", note: "Silence pop-ups or change how long they stay", words: "do not disturb dnd notifications silent pop-up timeout position" },
        { page: "network", section: "Wi-Fi & VPN", label: "Wi-Fi networks & VPN", note: "Join wireless networks, hidden Wi-Fi, saved passwords, and VPN", words: "wifi wi-fi wireless hidden vpn ethernet password network internet" },
        { page: "bluetooth", section: "Devices", label: "Bluetooth devices & pairing", note: "Connect headphones, speakers, or pair nearby devices", words: "bluetooth pair headphones speaker audio connect" },
        { page: "sound", section: "Output & Input", label: "Volume, speakers & microphone", note: "Choose audio devices, volume, and ear protection", words: "sound volume speakers headphones microphone mic mute ear protection" },
        { page: "display", section: "Screen", label: "Brightness, scale & resolution", note: "Screen brightness, display scale, and refresh rate", words: "brightness scale resolution refresh rate monitor screen external retina hidpi" },
        { page: "display", section: "Night light", label: "Night light warmth", note: "Warmer evening screen colours", words: "night light warmth blue light amber evening temperature" },
        { page: "display", section: "Power", label: "Battery & power mode", note: "Power saver, balanced, performance, and low-battery sleep", words: "battery power mode saver performance sleep suspend" },
        { page: "input", section: "Keyboard", label: "Keyboard layout & style", note: "Change keyboard language, Standard/Mac style, and key repeat", words: "keyboard layout mac standard pc keymap repeat num lock" },
        { page: "input", section: "Shortcuts", anchor: "shortcuts", glyph: "keyboard_command_key", label: "Keyboard shortcuts", note: "View and customize key combinations", words: "shortcuts keybinds hotkeys keys keyboard" },
        { page: "input", section: "Touchpad", label: "Tap to click, scrolling & speed", note: "Natural scrolling, pointer speed, and palm rejection", words: "touchpad trackpad tap to click natural scrolling scroll speed pointer acceleration mouse" },
        { page: "lock", section: "Lock & sleep", label: "Auto-lock & screen timeout", note: "When the screen dims, locks, or sleeps", words: "lock sleep idle timeout screen off password" },
        { page: "access", section: "Accessibility", label: "Reduce motion & pointer size", note: "Calm animations, larger text, and cursor size", words: "accessibility reduce motion animations cursor pointer text size" },
        { page: "apps", section: "Default apps", label: "Default & startup apps", note: "Choose apps for web, files, mail, and login startup", words: "default apps startup autostart browser mail files terminal" },
        { page: "palette", section: "Palette & search", label: "Launcher sections & shortcuts", note: "Configure what the command palette searches", words: "palette search launcher calculator clipboard emoji" },
        { page: "time", section: "Language & time", label: "Language, 24-hour clock & time zone", note: "System language, clock format, and region", words: "language time clock 24-hour date timezone locale" },
        { page: "account", section: "Your account", label: "Name, profile picture & password", note: "Update your display name, avatar, and login password", words: "account name avatar picture photo password user" },
        { page: "agents", section: "AI agents", label: "Claude Code, Codex, Antigravity & others", note: "Sign in to AI agents and manage accounts", words: "ai agents claude codex antigravity opencode pi sign in" },
        { page: "agents", section: "API keys", anchor: "keys", glyph: "key", label: "API keys", note: "Manage saved provider API keys for your agents", words: "api key keys anthropic openai google openrouter provider" },
        { page: "about", section: "This computer", glyph: "memory", label: "Version, hardware & system specs", note: "Tacit version, processor, graphics, memory, and storage", words: "about version model processor cpu graphics gpu memory ram storage disk system kernel hostname uptime specs hardware" },
        { page: "updates", section: "Software updates", glyph: "system_update", label: "Software updates & release channel", note: "Check for updates, install, schedule tonight, or clean up old files", words: "updates software check for updates restart tonight beta stable channel cleanup cache" },
        { page: "about", section: "Reset & rollback", anchor: "reset", glyph: "restart_alt", label: "Restore points & reset settings", note: "View pre-update restore point or reset Tacit settings", words: "reset rollback restore point defaults" },
        { page: "about", section: "Move in", glyph: "move_to_inbox", label: "Move in from Windows or Mac", note: "Bring over files, browser bookmarks, and passwords", words: "move in migrate windows mac transfer files backup usb bookmarks passwords" }
    ]
}
