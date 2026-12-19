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
    id: timePage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: tp.implicitHeight

    ColumnLayout {
        id: tp
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        property string zone: ""
        property bool ntp: true
        property var zones: []
        property string timeError: ""
        function formatZone(z) {
            return String(z ?? "").replace(/_/g, " ").replace(/\//g, " / ");
        }
        // each preset sets the three formats the shell reads, so they never disagree
        readonly property var datePresets: [
            { value: "day", long: "ddd, dd/MM", short: "dd/MM", year: "dd/MM/yyyy" },
            { value: "month", long: "ddd, MM/dd", short: "MM/dd", year: "MM/dd/yyyy" },
            { value: "iso", long: "ddd, MM-dd", short: "MM-dd", year: "yyyy-MM-dd" },
            { value: "written", long: "ddd d MMM", short: "d MMM", year: "d MMM yyyy" }
        ]
        Process {
            id: readTime
            running: true
            command: ["timedatectl", "show", "-p", "Timezone", "-p", "NTP"]
            stdout: SplitParser {
                onRead: data => {
                    if (data.startsWith("Timezone="))
                        tp.zone = data.slice(9);
                    else if (data.startsWith("NTP="))
                        tp.ntp = data.slice(4) === "yes";
                }
            }
        }
        Process {
            running: true
            command: ["timedatectl", "list-timezones"]
            stdout: StdioCollector { onStreamFinished: tp.zones = text.split("\n").filter(z => z.length > 0) }
        }
        // timedated asks for the password through the shell's polkit window
        Process {
            id: setTime
            property string errText: ""
            onRunningChanged: if (running) { errText = ""; tp.timeError = ""; }
            stderr: StdioCollector { onStreamFinished: setTime.errText = text.trim() }
            onExited: code => {
                if (code !== 0) {
                    const low = setTime.errText.toLowerCase();
                    tp.timeError = low.includes("dismiss") || low.includes("cancel") || low.includes("not authorized") || low.includes("access denied")
                        ? "Authentication was cancelled. Time settings were not changed."
                        : "Couldn't update time settings. Nothing was changed.";
                }
                readTime.running = true;
            }
        }

        Summary {
            glyph: "schedule"
            eyebrow: tp.formatZone(tp.zone)
            title: DateTime.time
            subtitle: DateTime.longDate
        }
        // Translation.qml lists the languages it has files for; Settings' own words are not
        // translated yet, the rest of the desktop is.
        Group {
            title: "Language"
            ChoiceRow {
                glyph: "translate"
                label: "The desktop's language"
                description: "Applies to the desktop right away (Settings stays in English)"
                options: [{ value: "auto", label: `Same as the system (${Qt.locale().nativeLanguageName})` }]
                    .concat(Translation.availableLanguages.map(code => ({ value: code, label: root.languageName(code) })))
                current: Config.options.language.ui
                onPicked: value => Config.options.language.ui = value
            }
        }
        Group {
            title: "Format"
            ChoiceRow {
                glyph: "schedule"
                label: "Clock"
                options: [
                    { value: "hh:mm", label: `24-hour · ${Qt.locale().toString(new Date(2026, 0, 1, 14, 30), "hh:mm")}` },
                    { value: "h:mm AP", label: `12-hour · ${Qt.locale().toString(new Date(2026, 0, 1, 14, 30), "h:mm AP")}` }
                ]
                current: Config.options.time.format
                onPicked: value => Config.options.time.format = value
            }
            ChoiceRow {
                glyph: "calendar_today"
                label: "Date"
                options: tp.datePresets.map(p => ({ value: p.value, label: Qt.locale().toString(new Date(), p.year) }))
                current: (tp.datePresets.find(p => p.long === Config.options.time.dateFormat) ?? { value: Config.options.time.dateFormat }).value
                onPicked: value => {
                    const p = tp.datePresets.find(q => q.value === value);
                    Config.options.time.dateFormat = p.long;
                    Config.options.time.shortDateFormat = p.short;
                    Config.options.time.dateWithYearFormat = p.year;
                }
            }
        }
        Group {
            title: "Time zone"
            note: "Changing these asks for your password."
            S.TStratumBanner {
                Layout.fillWidth: true
                Layout.bottomMargin: shown ? 6 : 0
                inset: 0
                shown: tp.timeError.length > 0
                tone: "risk"
                text: tp.timeError
            }
            ChoiceRow {
                glyph: "public"
                label: "Time zone"
                enabled: !setTime.running
                options: tp.zones.map(z => ({ value: z, label: tp.formatZone(z) }))
                current: tp.zone
                onPicked: value => {
                    if (setTime.running) return;
                    setTime.command = ["timedatectl", "set-timezone", value];
                    setTime.running = true;
                }
            }
            SwitchRow {
                glyph: "sync"
                label: "Set the time automatically"
                description: setTime.running ? "Updating time settings…" : "From time servers on the internet"
                enabled: !setTime.running
                checked: tp.ntp
                onToggled: value => {
                    if (setTime.running) return;
                    setTime.command = ["timedatectl", "set-ntp", value ? "true" : "false"];
                    setTime.running = true;
                }
            }
        }
    }
}
