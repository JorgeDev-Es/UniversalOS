import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: palettePage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: _col.implicitHeight

    ColumnLayout {
        id: _col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        readonly property var prefixList: [
            { key: "app", name: "Apps", label: "Search apps with" },
            { key: "windows", name: "Open windows", label: "Search open windows with" },
            { key: "files", name: "Files", label: "Search files with" },
            { key: "math", name: "Calculator", label: "Calculate with" },
            { key: "clipboard", name: "Clipboard history", label: "Search clipboard with" },
            { key: "emojis", name: "Emoji", label: "Search emoji with" },
            { key: "symbols", name: "Symbols", label: "Search symbols with" },
            { key: "action", name: "Actions", label: "Search actions with" },
            { key: "keybinds", name: "Keyboard shortcuts", label: "Search keyboard shortcuts with" },
            { key: "dictation", name: "Past dictations", label: "Search past dictations with" },
            { key: "shellCommand", name: "Run a command", label: "Run a command with" },
            { key: "webSearch", name: "Web search", label: "Search the web with" }
        ]
        readonly property var searchEngines: [
            { value: "ddg", label: "DuckDuckGo", url: "https://duckduckgo.com/?q=%s", match: /^https?:\/\/(?:www\.)?duckduckgo\.com\/\?q=/ },
            { value: "google", label: "Google", url: "https://www.google.com/search?q=%s", match: /^https?:\/\/(?:www\.)?google\.com\/search\?q=/ },
            { value: "kagi", label: "Kagi", url: "https://kagi.com/search?q=%s", match: /^https?:\/\/(?:www\.)?kagi\.com\/search\?q=/ },
            { value: "brave", label: "Brave", url: "https://search.brave.com/search?q=%s", match: /^https?:\/\/search\.brave\.com\/search\?q=/ }
        ]
        readonly property string currentEngine: {
            const url = String(Config.options.search.engineBaseUrl ?? "");
            const hit = _col.searchEngines.find(e => e.match.test(url));
            return hit ? hit.value : "custom";
        }
        readonly property bool filesEnabled: Config.options.commandPalette.sections.files && Config.options.commandPalette.files.enable
        // The palette reads only a query's first character, so a prefix is one character and
        // no other section's (the hidden ones too); anything else goes back with the reason.
        function setPrefix(row, key, value) {
            const prefix = Config.options.search.prefix;
            const conflict = _col.prefixList.find(p => p.key !== key && prefix[p.key] === value);
            row.description = value.length !== 1 ? "Use one character" : conflict ? `Already used by ${conflict.name}` : "";
            if (row.description.length > 0)
                row.revert();
            else
                prefix[key] = value;
        }
        Group {
            title: "What the palette shows"
            note: "A hidden section is gone from the palette, its shortcut included."
            Repeater {
                model: [
                    { key: "apps", label: "Apps", glyph: "apps" },
                    { key: "windows", label: "Open windows", glyph: "select_window" },
                    { key: "files", label: "Files", glyph: "folder" },
                    { key: "calculator", label: "Calculator", glyph: "calculate" },
                    { key: "clipboard", label: "Clipboard history", glyph: "content_paste" },
                    { key: "emoji", label: "Emoji", glyph: "mood" },
                    { key: "symbols", label: "Symbols", glyph: "special_character" },
                    { key: "actions", label: "Actions", glyph: "bolt" },
                    { key: "system", label: "System", glyph: "power_settings_new" },
                    { key: "settings", label: "Settings", glyph: "settings" },
                    { key: "keybinds", label: "Keyboard shortcuts", glyph: "keyboard" },
                    { key: "flow", label: "Past dictations", glyph: "mic" },
                    { key: "claude", label: "Your agent", glyph: "chat" },
                    { key: "command", label: "Run a command", glyph: "terminal" },
                    { key: "web", label: "Web search", glyph: "public" }
                ]
                EyeRow {
                    required property var modelData
                    // its shortcut said under it (it was a second list of the same sections)
                    readonly property string prefix: ({
                        apps: Config.options.search.prefix.app, windows: Config.options.search.prefix.windows,
                        files: Config.options.search.prefix.files, calculator: Config.options.search.prefix.math,
                        clipboard: Config.options.search.prefix.clipboard, emoji: Config.options.search.prefix.emojis,
                        symbols: Config.options.search.prefix.symbols, actions: Config.options.search.prefix.action,
                        keybinds: Config.options.search.prefix.keybinds, flow: Config.options.search.prefix.dictation,
                        command: Config.options.search.prefix.shellCommand, web: Config.options.search.prefix.webSearch
                    })[modelData.key] ?? ""
                    glyph: modelData.glyph
                    label: modelData.label
                    description: prefix.length > 0 ? `Start with ${prefix} to search only here` : ""
                    checked: modelData.key === "files" ? _col.filesEnabled : (Config.options.commandPalette.sections[modelData.key] ?? true)
                    onToggled: value => {
                        Config.options.commandPalette.sections[modelData.key] = value;
                        if (modelData.key === "files")
                            Config.options.commandPalette.files.enable = value;
                    }
                }
            }
            SettingRow {
                id: lookIn
                visible: _col.filesEnabled
                clickable: false
                activeFocusOnTab: false
                glyph: "folder_open"
                label: "Look in"
                // the folder the palette searches (PaletteFiles.searchRoot): in one that is not there it finds no
                // file, and only the palette said so ("File search failed.")
                property bool missing: false
                description: lookIn.missing ? "No such folder" : ""
                Process {
                    id: lookInCheck
                    running: true
                    command: ["test", "-d", PaletteFiles.searchRoot]
                    onExited: code => lookIn.missing = code !== 0
                }
                Connections {
                    target: PaletteFiles
                    function onSearchRootChanged() { lookInCheck.running = true; }
                }
                control: RowLayout {
                    spacing: 6
                    LineField {
                        id: lookInField
                        implicitWidth: 210
                        clearOnEscape: false
                        placeholder: "Your home folder"
                        text: Config.options.commandPalette.files.root
                        onAccepted: Config.options.commandPalette.files.root = text.trim()
                        onEditingFinished: if (text.trim() !== Config.options.commandPalette.files.root) Config.options.commandPalette.files.root = text.trim()
                    }
                    S.TButton {
                        icon: "folder_open"
                        text: "Choose…"
                        variant: "subtle"
                        compact: true
                        onClicked: root.pickFolder("Folder for palette file search", PaletteFiles.searchRoot || Quickshell.env("HOME"), path => {
                            Config.options.commandPalette.files.root = path;
                        })
                    }
                }
            }
        }
        Group {
            title: "Search"
            SwitchRow {
                label: "Forgive typos"
                description: "Finds apps even when a name is misspelled; clipboard search then covers your last 100 items"
                checked: Config.options.search.sloppy
                onToggled: value => Config.options.search.sloppy = value
            }
            ChoiceRow {
                label: "Web search engine"
                options: _col.searchEngines.map(e => ({ value: e.value, label: e.label }))
                    .concat([{ value: "custom", label: "Custom" }])
                current: _col.currentEngine
                onPicked: value => {
                    const hit = _col.searchEngines.find(e => e.value === value);
                    if (hit)
                        Config.options.search.engineBaseUrl = hit.url;
                    else if (value === "custom")
                        engineRow.focusInput();
                }
            }
            FieldRow {
                id: engineRow
                label: "Web search address"
                description: "For example https://duckduckgo.com/?q=%s"
                text: Config.options.search.engineBaseUrl
                // the words are added to it as they are: with none, a web search opened nothing
                onCommitted: value => {
                    if (value.length === 0)
                        engineRow.revert();
                    else
                        Config.options.search.engineBaseUrl = value;
                }
            }
        }
        // the characters that start a search in one section, rarely changed
        Advanced {
            Repeater {
                model: _col.prefixList
                FieldRow {
                    id: pfxRow
                    required property var modelData
                    label: modelData.label
                    compact: true
                    text: Config.options.search.prefix[modelData.key] ?? ""
                    onCommitted: value => _col.setPrefix(pfxRow, modelData.key, value)
                }
            }
        }
    }
}
