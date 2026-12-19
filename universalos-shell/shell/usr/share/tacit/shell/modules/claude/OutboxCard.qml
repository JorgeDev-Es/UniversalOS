import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Unified single-block Stratum approval card for actions needing explicit confirmation.
 * Flow top-to-bottom: header & recipient -> editable message -> bright irreversibility warning -> decision buttons at bottom.
 * - Zero 1px card strokes, zero box-in-box nesting, zero red left stripes.
 * - Obeys RULES.md card-key rule: no embedded key bindings; keyboard flows through key(k).
 * - Tier 3 items NEVER offer "Always allow" and always state "Can't be undone" in bright risk ink.
 */
Item {
    id: card

    property var item: ({})           // { id, source, tier, never_always, title, summary, target, recipient, detail, draft, items, service, reversible }
    property int stackIndex: 0        // 0-based position in Needs-you queue
    property int stackTotal: 1
    property string nextTitle: ""     // preview title of the next queued approval when stackTotal > 1
    property bool sent: false
    property bool detailsOpen: false
    property bool slipOpen: false
    property string draftText: ""
    property string driftWarning: ""
    property string driftTargetPath: ""
    property bool driftMissing: false
    readonly property string itemKey: String(card.item?.id ?? "")
    onItemChanged: card.sent = false
    onItemKeyChanged: card.detailsOpen = false

    signal approved(string id)
    signal forceApproved(string id)
    signal approvedForTask(string id)
    signal discarded(string id)
    signal reviewDriftTarget(string path)
    signal stepRequested(int delta)
    signal toggleSlipRequested()
    signal draftEdited(string text)

    readonly property bool isTier3: card.item?.tier === 3
        || card.item?.tier === "never_always"
        || card.item?.safety === "never_always"
        || card.item?.never_always === true
    readonly property bool irreversible: card.isTier3
        || card.item?.tier === 2
        || card.item?.tier === "outbox"
        || card.item?.safety === "outbox"
        || card.item?.can_undo === false
        || card.item?.reversible === false
    readonly property string destination: {
        const raw = String(card.item?.recipient || card.item?.target || "").trim();
        if (!raw.length) return "";
        const sum = String(card.item?.summary ?? "");
        const home = (typeof Quickshell !== "undefined" ? Quickshell.env("HOME") : "") || "";
        let nice = home && raw.startsWith(home + "/") ? raw.slice(home.length + 1) : raw;
        if (nice.startsWith("~/")) nice = nice.slice(2);
        if (sum.includes(nice) || sum.includes("~/" + nice)) return "";
        return nice.replace(/\//g, " / ");
    }
    readonly property string itemsPreview: {
        const list = card.item?.items;
        const n = list ? (list.length ?? 0) : 0;
        if (n <= 0) return "";
        const out = [];
        for (let i = 0; i < Math.min(n, 3); i++) out.push(String(list[i] ?? ""));
        return out.filter(Boolean).join("  ·  ") + (n > 3 ? ` (+${n - 3} more)` : "");
    }
    readonly property string detailText: String(card.item?.detail ?? "").trim()
    readonly property string serviceName: String(card.item?.service ?? (card.item?.source === "outbox" ? "Mail" : "Files"))
    readonly property bool isMailAction: {
        const svc = card.serviceName.toLowerCase();
        const act = String(card.item?.action ?? card.item?.title ?? "").toLowerCase();
        const tgt = String(card.item?.target ?? card.item?.recipient ?? "");
        return svc === "mail" || /mail|email|send/.test(act) || tgt.includes("@");
    }
    readonly property string actionOriginNote: card.isMailAction
        ? "Sends from your connected Mail account"
        : (Array.isArray(card.item?.items) && card.item.items.length > 0)
            ? `${card.item.items.length} attached file${card.item.items.length === 1 ? "" : "s"}`
            : "Stays inside your chosen folder"
    readonly property string tierLabel: card.isTier3
        ? `${card.actionOriginNote} · Needs your yes every time · Can't be undone`
        : card.irreversible
            ? `${card.actionOriginNote} · Waiting for your yes · Can't be undone`
            : "Needs your yes"

    // Pure computed action list: NEVER includes "always" / "Always allow" on Tier 3 (or Tier 2).
    // On irreversible Tier-3 actions, place the safe cancel choice FIRST (leftmost).
    readonly property var actions: card.isTier3
        ? [
            {
                id: "discard",
                label: card.item?.cancelLabel || (card.item?.source === "session" ? "Not now" : (card.serviceName === "Files" ? "Keep files" : "Don't allow")),
                accent: false,
                destructive: false
            },
            {
                id: "approve",
                label: card.item?.actionLabel || (card.item?.source === "session" ? "Allow once" : "Approve once"),
                accent: true,
                destructive: true
            }
        ]
        : [
            {
                id: "approve",
                label: card.item?.actionLabel || (card.item?.source === "session" ? "Allow once" : "Send it"),
                accent: true,
                destructive: false
            },
            // the person's browser or another app, step after step: one yes for the rest of this task (never for
            // anything that cannot be undone, which stays a yes every time above)
            ...(card.item?.source === "session" && card.item?.tool === "RunAction" && card.item?.never_always !== true
                ? [{ id: "approveTask", label: "Allow for this task", accent: false, destructive: false }] : []),
            {
                id: "discard",
                label: card.item?.cancelLabel || (card.item?.source === "session" ? "Not now" : "Skip"),
                accent: false,
                destructive: false
            }
        ]

    // Never auto-approve irreversible external/Tier 3 actions with bare Enter; Esc safely discards
    function key(k) {
        if (!card.visible || card.sent) return false;
        if (k === "esc") {
            card.sent = true;
            card.discarded(card.item?.id ?? "");
            return true;
        }
        return false;
    }

    implicitHeight: col.implicitHeight + 16

    // Subtle left amber accent bar directly on the raised work sheet (zero outer card, zero box-in-box!)
    Rectangle {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: 4; bottomMargin: 4 }
        width: 3
        radius: 1.5
        color: S.DS.accent
    }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 4 }
        spacing: 10

        // 1. Top meta row: amber "Needs you" + queue stepper | service
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Row {
                spacing: 6
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7; height: 7; radius: 3.5
                    color: S.DS.accent
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Needs you"
                    role: "meta"
                    size: 13
                    wght: 580
                    ink: "accent"
                }
            }

            // Quiet inline queue stepper when multiple items wait
            Row {
                visible: card.stackTotal > 1
                spacing: 6

                S.TButton {
                    text: "‹"
                    variant: "word"
                    compact: true
                    enabled: card.stackIndex > 0
                    onClicked: card.stepRequested(-1)
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: `${card.stackIndex + 1} of ${card.stackTotal}`
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: "meta"
                }
                S.TButton {
                    text: "›"
                    variant: "word"
                    compact: true
                    enabled: card.stackIndex < card.stackTotal - 1
                    onClicked: card.stepRequested(1)
                }
            }

            S.TText {
                visible: card.stackTotal > 1 && card.nextTitle.length > 0
                Layout.maximumWidth: 240
                text: `Next: ${card.nextTitle}`
                role: "meta"
                size: 13
                ink: "meta"
                elide: Text.ElideRight
            }

            Item { Layout.fillWidth: true }

            S.TButton {
                id: svcOpenBtn
                readonly property string rawPath: String(card.item?.recipient || card.item?.target || "")
                readonly property bool canOpenFiles: card.serviceName === "Files" && rawPath.startsWith("/")
                text: canOpenFiles ? "Open in Files" : card.serviceName
                variant: "word"
                compact: true
                muted: true
                enabled: canOpenFiles
                onClicked: Quickshell.execDetached([`${Directories.tacitBin}/files-open`, svcOpenBtn.rawPath])
            }
        }

        // 2. Subject headline + Recipient
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            S.TText {
                Layout.fillWidth: true
                text: card.item?.title || "Action waiting for approval"
                textFormat: Text.PlainText
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                role: "section"
                size: 16
                wght: 580
                ink: "main"
            }

            S.TText {
                Layout.fillWidth: true
                visible: card.itemsPreview.length > 0 || card.destination.length > 0
                text: card.itemsPreview.length > 0 ? card.itemsPreview : `To: ${card.destination}`
                textFormat: Text.PlainText
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                role: card.itemsPreview.length > 0 ? "mono" : "meta"
                size: 13
                ink: "sec"
            }
        }

        // 3. Quiet quoted message block (left quote rule, NO sunken dark box, NO lock line inside body!)
        Item {
            visible: card.slipOpen || String(card.item?.summary ?? "").length > 0
            Layout.fillWidth: true
            Layout.topMargin: 2
            implicitHeight: msgCol.implicitHeight + (card.slipOpen ? 8 : 4)

            Rectangle {
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: 2; bottomMargin: 2 }
                width: 2
                radius: 1
                color: draftEditArea.activeFocus ? S.DS.accent : S.DS.washActive
            }

            Rectangle {
                visible: card.slipOpen && draftEditArea.activeFocus
                anchors { fill: parent; leftMargin: 10 }
                radius: S.DS.rControl
                color: S.DS.washSubtle
            }

            ColumnLayout {
                id: msgCol
                anchors {
                    left: parent.left; right: parent.right
                    verticalCenter: parent.verticalCenter
                    leftMargin: 14
                    rightMargin: 4
                }
                spacing: 4

                S.TText {
                    visible: !card.slipOpen && String(card.item?.summary ?? "").length > 0
                    Layout.fillWidth: true
                    text: card.item?.summary ?? ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    role: "row"
                    size: 14
                    ink: "sec"
                }

                TextArea {
                    id: draftEditArea
                    visible: card.slipOpen
                    Layout.fillWidth: true
                    implicitHeight: Math.max(54, Math.min(140, contentHeight + 8))
                    text: card.draftText
                    onTextChanged: if (card.slipOpen && text !== card.draftText) card.draftEdited(text)
                    wrapMode: TextEdit.Wrap
                    color: S.DS.inkMain
                    font.family: S.DS.fontMain
                    font.pixelSize: 14
                    padding: 2
                    placeholderText: "Edit message before approving…"
                    placeholderTextColor: S.DS.inkMeta
                    background: Item {}
                }
            }
        }

        // Optional expanded technical detail (tonal well, zero 1px hairline)
        Item {
            visible: card.detailsOpen && card.detailText.length > 0
            Layout.fillWidth: true
            implicitHeight: detailLbl.implicitHeight + 16

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rControl
                color: S.DS.washWell
            }

            S.TText {
                id: detailLbl
                anchors { left: parent.left; leftMargin: 12; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                text: card.detailText
                textFormat: Text.PlainText
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                role: "mono"
                size: 13
                ink: "sec"
            }
        }

        // 4. Bright irreversibility / tier notice (APCA >= Lc 65 on dark sheet, directly above actions)
        S.TText {
            Layout.fillWidth: true
            Layout.topMargin: 2
            text: card.tierLabel
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            role: "meta"
            size: 13
            wght: card.irreversible ? 560 : 460
            color: card.irreversible
                ? ColorUtils.mix(S.DS.risk, S.DS.inkMain, 0.36)
                : S.DS.inkMeta
        }

        // 4b. Honest approval-drift notice when the target file changed or went missing after queueing
        ColumnLayout {
            visible: card.driftWarning.length > 0
            Layout.fillWidth: true
            spacing: 6

            S.TText {
                objectName: "outboxDriftNotice"
                Layout.fillWidth: true
                text: card.driftWarning
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                role: "meta"
                size: 13
                wght: 560
                color: ColorUtils.mix(S.DS.risk, S.DS.inkMain, 0.36)
            }

            RowLayout {
                visible: !card.driftMissing && card.driftTargetPath.length > 0
                Layout.fillWidth: true
                spacing: 8

                S.TButton {
                    objectName: "outboxReviewDriftBtn"
                    icon: "visibility"
                    text: "Review updated file"
                    variant: "subtle"
                    compact: true
                    onClicked: card.reviewDriftTarget(card.driftTargetPath)
                }

                Item { Layout.fillWidth: true }
            }
        }

        // 5. Decision buttons at the BOTTOM (never above the message!)
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 8

            Repeater {
                model: card.actions
                delegate: S.TButton {
                    id: actBtn
                    required property var modelData
                    readonly property bool isDriftConfirm: card.driftWarning.length > 0 && actBtn.modelData.id === "approve"
                    visible: !(card.driftMissing && actBtn.modelData.id === "approve")
                    objectName: actBtn.isDriftConfirm ? "outboxForceApproveBtn" : (actBtn.modelData.id === "approve" ? "outboxApproveBtn" : (actBtn.modelData.id === "approveTask" ? "outboxApproveTaskBtn" : "outboxDiscardBtn"))
                    text: actBtn.isDriftConfirm ? "Approve anyway after reviewing change" : actBtn.modelData.label
                    variant: actBtn.modelData.accent ? "primary" : "subtle"
                    compact: true
                    onClicked: {
                        if (card.sent) return;
                        card.sent = true;
                        if (actBtn.isDriftConfirm) card.forceApproved(card.item?.id ?? "");
                        else if (actBtn.modelData.id === "approve") card.approved(card.item?.id ?? "");
                        else if (actBtn.modelData.id === "approveTask") card.approvedForTask(card.item?.id ?? "");
                        else card.discarded(card.item?.id ?? "");
                    }
                }
            }

            Item { Layout.fillWidth: true }

            S.TButton {
                visible: card.item?.source !== "session"
                icon: card.slipOpen ? "expand_less" : "edit"
                text: card.slipOpen ? "Hide message" : "Edit message"
                variant: "word"
                compact: true
                onClicked: card.toggleSlipRequested()
            }

            S.TButton {
                visible: card.detailText.length > 0
                text: card.detailsOpen ? "Hide details" : "Show details"
                variant: "word"
                compact: true
                onClicked: card.detailsOpen = !card.detailsOpen
            }
        }
    }
}
