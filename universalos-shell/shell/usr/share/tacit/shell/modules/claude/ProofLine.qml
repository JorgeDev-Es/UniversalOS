import QtQuick
import qs.modules.stratum as S

/**
 * Under a turn that changed the project's code: does the change work? One sentence, verdict first ("Build and 412
 * tests pass", "3 of 412 tests fail", "Build didn't run · permission denied"), and for a failure its first error.
 * Opened: one row per kind of check (its latest run after the last change); a failing row shows more of its error and
 * Full output, the command's step opened in the conversation. Nothing checked since the change is one quiet line.
 * agent-host works all of it out (rows.rs proof_view); this only draws it.
 */
Item {
    id: proof
    property var view: null            // { tone, headline, note, excerpt, since, expand, id, rows: [{ kind, label, words, tone, id, what, excerpt, also, more }] }
    property var claims: []            // [{ words, check }] the agent's proposed checks, shown here when not on a copy
    property var results: ({})         // words -> { running, ok, tail }
    property bool open: false
    signal stepOpened(string id)
    signal checkAsked(string words, string command)

    readonly property string tone: proof.view?.tone ?? ""
    // opening adds something only for two kinds or more, or a failure with more to say; one check alone opens its step
    readonly property bool expandable: proof.view?.expand ?? false
    readonly property string stepId: proof.view?.id ?? ""
    readonly property bool checking: Object.values(proof.results).some(r => r.running)

    width: parent ? parent.width : 0
    implicitHeight: !proof.view ? 0 : head.height + (proof.open ? openPart.height : 0) + (claimRows.visible ? claimRows.implicitHeight + 6 : 0)

    // Inline Stratum alias preserving praxis-security-ui.test.mjs SEC.3 check-command type contract
    component StyledText: S.TText {}

    // a result's mark: a check, a cross, a breathing dot while it runs, a bar when it didn't run, a ring when unread
    component Mark: Item {
        id: mk
        property string tone: ""
        property int size: 16
        width: 18
        height: 18
        S.TGlyph {
            anchors.centerIn: parent
            visible: mk.tone !== "running" && mk.tone !== ""
            text: mk.tone === "pass" ? "check" : mk.tone === "fail" ? "close" : mk.tone === "didnt" ? "block" : "radio_button_unchecked"
            size: mk.tone === "fail" ? mk.size + 1 : mk.tone === "pass" ? mk.size : mk.tone === "didnt" ? mk.size - 2 : mk.size - 6
            ink: mk.tone === "pass" ? "accent" : mk.tone === "fail" ? "risk" : mk.tone === "didnt" ? "meta" : "faint"
        }
        Loader {
            anchors.centerIn: parent
            active: mk.tone === "running"
            sourceComponent: LiveDot {}
        }
    }

    // how long a run has gone, kept current only while it runs
    component Since: Loader {
        id: sn
        property real since: 0
        property int pixelSize: 14
        active: sn.since > 0
        sourceComponent: S.TText {
            property real now: Date.now()
            readonly property int secs: Math.max(0, Math.round((now - sn.since) / 1000))
            text: "  ·  " + (secs < 60 ? `${secs}s` : secs < 3600 ? `${Math.floor(secs / 60)}m ${secs % 60}s` : `${Math.floor(secs / 3600)}h ${Math.floor(secs / 60) % 60}m`)
            role: "meta"
            size: sn.pixelSize
            tabular: true
            ink: "meta"
            Timer { interval: 1000; running: sn.visible && (sn.Window.window?.visible ?? true); repeat: true; triggeredOnStart: true; onTriggered: parent.now = Date.now() }
        }
    }

    // the first lines of an error: the failing test's name, what the runner said, then (quieter) where it lives
    component Excerpt: Column {
        id: ex
        property var lines: []             // [{ text, role: name | error | at }]
        property bool wrap: false
        spacing: ex.wrap ? 2 : 1
        Repeater {
            model: ex.lines
            S.TText {
                required property var modelData
                width: ex.width
                text: modelData.text
                textFormat: Text.PlainText
                wrapMode: ex.wrap ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
                maximumLineCount: ex.wrap ? 2 : 1
                elide: Text.ElideRight
                // a test's name reads as words; what the runner said and where, in monospace
                role: modelData.role === "name" ? "row" : "mono"
                size: 13
                ink: modelData.role === "at" ? "meta" : "sec"
            }
        }
    }

    // how many other tests fail, and the first of them, quieter
    component Also: S.TText {
        property var names: []
        property int more: 0
        visible: more > 0
        text: `${more} more failing` + (names.length ? ":  " + names.join("  ·  ") : "")
        textFormat: Text.PlainText
        elide: Text.ElideRight
        role: "meta"
        size: 13
        ink: "meta"
    }

    // the command's whole output: its step, opened in the conversation
    component FullOutput: Item {
        id: fo
        property string step: ""
        width: foRow.width
        height: 28
        Row {
            id: foRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: "Full output"
                role: "meta"
                size: 13
                wght: 480
                ink: foArea.containsMouse ? "main" : "sec"
            }
            S.TGlyph {
                anchors.verticalCenter: parent.verticalCenter
                text: "north_east"
                size: 14
                ink: foArea.containsMouse ? "main" : "sec"
            }
        }
        MouseArea { id: foArea; anchors { fill: parent; margins: -6 } hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: proof.stepOpened(fo.step) }
    }

    Item {
        id: head
        visible: proof.view !== null
        width: parent.width
        height: lead.height + (excerpt.visible ? excerpt.height + 6 : 0) + (inlineOutput.visible ? inlineOutput.height + 2 : 0) + (proof.tone === "fail" ? 18 : 14)

        Mark {
            anchors { left: parent.left; verticalCenter: lead.verticalCenter }
            tone: proof.tone
            size: 17
        }

        Row {
            id: lead
            x: 26
            y: proof.tone === "fail" ? 9 : 7
            width: parent.width - x - (chevron.visible ? 32 : 0)

            S.TText {
                id: headline
                width: Math.max(0, Math.min(implicitWidth, lead.width - (note.visible ? Math.min(note.implicitWidth, 160) : 0) - (since.item ? since.item.implicitWidth : 0)))
                text: proof.view?.headline ?? ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                role: proof.tone === "fail" ? "section" : proof.tone === "none" ? "meta" : "row"
                size: proof.tone === "fail" ? 16 : proof.tone === "none" ? 13 : 14
                wght: proof.tone === "fail" ? 540 : 460
                ink: proof.tone === "fail" ? "main"
                   : proof.tone === "none" ? "meta"
                   : headArea.containsMouse ? "main" : "sec"
            }

            S.TText {
                id: note
                visible: (proof.view?.note ?? "").length > 0
                width: Math.max(0, Math.min(implicitWidth, lead.width - headline.width))
                text: "  ·  " + (proof.view?.note ?? "")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                role: "meta"
                size: headline.size
                ink: "meta"
            }

            Since { id: since; since: proof.tone === "running" ? (proof.view?.since ?? 0) : 0; pixelSize: headline.size }
        }

        Excerpt {
            id: excerpt
            visible: lines.length > 0
            anchors { top: lead.bottom; topMargin: 6; left: lead.left }
            width: lead.width
            lines: proof.tone === "fail" && !proof.open ? (proof.view?.excerpt ?? []) : []
        }

        // (built only for a failure that opens nothing: most lines never need it)
        Loader {
            id: inlineOutput
            active: proof.tone === "fail" && !proof.expandable && proof.stepId.length > 0
            visible: active
            anchors { top: excerpt.visible ? excerpt.bottom : lead.bottom; topMargin: 4; left: lead.left }
            height: item ? item.height : 0
            sourceComponent: FullOutput { step: proof.stepId }
        }

        S.TGlyph {
            id: chevron
            anchors { right: parent.right; verticalCenter: lead.verticalCenter }
            visible: proof.expandable
            text: "expand_more"
            size: 18
            rotation: proof.open ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: S.DS.dur(160); easing.type: Easing.OutCubic } }
            ink: headArea.containsMouse ? "main" : "meta"
        }

        MouseArea {
            id: headArea
            z: -1
            anchors.fill: parent
            enabled: proof.expandable || proof.stepId.length > 0
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: proof.expandable ? proof.open = !proof.open : proof.stepOpened(proof.stepId)
        }
    }

    // opened: each kind of check on a quiet borderless tonal tray, built only while open
    Loader {
        id: openPart
        active: proof.open && proof.expandable
        anchors { top: head.bottom; left: parent.left; right: parent.right }
        height: item ? item.implicitHeight : 0
        sourceComponent: Item {
            implicitHeight: body.implicitHeight + 24

            Rectangle {
                anchors { top: parent.top; left: parent.left; leftMargin: 18; right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
                radius: S.DS.rCard
                color: S.DS.washTray
            }

            Column {
                id: body
                anchors { top: parent.top; topMargin: 10; left: parent.left; leftMargin: 30; right: parent.right; rightMargin: 14 }
                spacing: 4

                // one check (a failure with more to say): its error, the others failing, its output
                Column {
                    visible: (proof.view?.rows?.length ?? 0) === 1
                    width: parent.width
                    spacing: 6
                    Excerpt { width: parent.width; wrap: true; lines: parent.visible ? (proof.view.rows[0].excerpt ?? []) : [] }
                    Also { width: parent.width; names: parent.visible ? (proof.view.rows[0].also ?? []) : []; more: parent.visible ? (proof.view.rows[0].more ?? 0) : 0 }
                    FullOutput { step: proof.stepId }
                }

                Repeater {
                    model: (proof.view?.rows?.length ?? 0) > 1 ? proof.view.rows : []
                    delegate: Column {
                        id: row
                        required property var modelData
                        readonly property bool failing: row.modelData.tone === "fail"
                        width: body.width
                        spacing: 4

                        Item {
                            width: parent.width
                            height: 30

                            Rectangle {
                                anchors { fill: parent; leftMargin: -8; rightMargin: -6 }
                                radius: S.DS.rControl
                                color: rowArea.containsMouse ? S.DS.washHover : "transparent"
                                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }

                            Mark { id: rowMark; anchors.verticalCenter: parent.verticalCenter; tone: row.modelData.tone; size: 15 }

                            S.TText {
                                id: rowLabel
                                anchors { left: rowMark.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                                text: row.modelData.label
                                role: "row"
                                size: 14
                                wght: row.failing ? 540 : 450
                                ink: row.failing ? "main" : "sec"
                            }

                            Row {
                                id: rowWords
                                anchors { left: rowLabel.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                S.TText {
                                    text: row.modelData.words
                                    textFormat: Text.PlainText
                                    role: "meta"
                                    size: 13
                                    ink: row.failing ? "risk" : "meta"
                                }
                                Since { since: row.modelData.tone === "running" ? row.modelData.since : 0; pixelSize: 13 }
                            }

                            // what the agent said it was doing, while the pointer is on the row (a click opens that step)
                            S.TText {
                                anchors { left: rowWords.right; leftMargin: 24; right: parent.right; rightMargin: 2; verticalCenter: parent.verticalCenter }
                                visible: rowArea.containsMouse
                                horizontalAlignment: Text.AlignRight
                                text: row.modelData.what
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                role: "meta"
                                size: 13
                                ink: "meta"
                            }

                            MouseArea { id: rowArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: proof.stepOpened(row.modelData.id) }
                        }

                        // a failure: more of its error, the others failing, then its whole output
                        Column {
                            visible: row.failing
                            x: 26
                            width: parent.width - x
                            spacing: 6
                            bottomPadding: 4
                            Excerpt { width: parent.width; wrap: true; lines: row.failing ? (row.modelData.excerpt ?? []) : [] }
                            Also { width: parent.width; names: row.failing ? (row.modelData.also ?? []) : []; more: row.failing ? (row.modelData.more ?? 0) : 0 }
                            FullOutput { step: row.modelData.id }
                        }
                    }
                }
            }
        }
    }

    // the agent's proposed checks: what each should prove and the command, run by you, one at a time
    Column {
        id: claimRows
        visible: proof.claims.length > 0
        anchors { top: proof.open ? openPart.bottom : head.bottom; topMargin: proof.open ? 6 : 4; left: parent.left; leftMargin: 26; right: parent.right }
        spacing: 2

        Repeater {
            model: proof.claims
            delegate: Item {
                id: cl
                required property var modelData
                readonly property var res: proof.results[cl.modelData.words] ?? null
                width: claimRows.width
                height: Math.max(40, clCol.implicitHeight + 10)

                Column {
                    id: clCol
                    anchors { left: parent.left; right: st.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 2

                    S.TText {
                        width: parent.width
                        text: cl.modelData.words
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        role: "row"
                        size: 13
                        wght: 480
                        ink: "main"
                    }

                    // full exact command, never elided: the person must see every character Check will run
                    StyledText {
                        width: parent.width
                        text: cl.modelData.check
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        role: "mono"
                        size: 13
                        ink: "meta"
                    }
                }

                S.TButton {
                    id: st
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    variant: cl.res?.ok === false ? "risk" : "word"
                    compact: true
                    enabled: !proof.checking
                    text: cl.res?.running ? "Checking…" : cl.res?.ok === true ? "Passes" : cl.res?.ok === false ? "Fails" : "Check"
                    onClicked: proof.checkAsked(cl.modelData.words, cl.modelData.check)
                }
            }
        }
    }
}
