import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Plain-language field origin and leaving-computer disclosure (kit-v0 A2UI primitive: PrivacyDiff).
// Supports both Rust compiler canonical fields (recipient_canonical, warning_line, fields[].included/source_label/value_preview)
// and legacy QML-native fields (destination, summary, level, fields[].leavesMachine/redacted/status).
Item {
    id: root

    property string nodeId: ""
    property string title: "Privacy review"
    property string summary: ""
    property string warningLine: ""
    property string destination: ""
    property string recipientCanonical: ""
    property string level: "clean"       // "clean" | "private_local" | "untrusted_file" | "untrusted_web" | "mixed"
    property var fields: []
    property var a2uiModel: null

    property bool _hasLeavingFields: false

    readonly property string resolvedDestination: root.recipientCanonical.length > 0 ? root.recipientCanonical : root.destination
    readonly property string resolvedSummary: root.warningLine.length > 0 ? root.warningLine : root.summary

    readonly property string headerMeta: {
        if (root.resolvedDestination.length > 0) return "Shared with " + root.resolvedDestination;
        if (root._hasLeavingFields) return "Shared externally";
        if (root.level === "mixed" || root.level === "untrusted_web" || root.level === "untrusted_file") {
            return "Needs review";
        }
        return "Stays on this computer";
    }

    readonly property string headerInk: (root.level === "mixed" || root.resolvedDestination.length > 0 || root._hasLeavingFields)
        ? "attention"
        : "meta"

    implicitWidth: parent ? parent.width : 560
    implicitHeight: col.implicitHeight

    ListModel {
        id: fieldModel
    }

    function humanizeOrigin(rawOrigin) {
        var s = String(rawOrigin ?? "").trim();
        if (s === "local_private") return "Local file";
        if (s === "external") return "External source";
        return s;
    }

    function syncFields() {
        var raw = root.fields;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        var src = [];
        if (raw && typeof raw.count === "number" && typeof raw.get === "function") {
            for (var i = 0; i < raw.count; i++) src.push(raw.get(i));
        } else if (Array.isArray(raw)) {
            src = raw;
        }
        var anyLeaving = false;
        for (var j = 0; j < src.length; j++) {
            var f = src[j] || {};
            // Security invariant: NEVER invert included: true or leavesMachine: true into "Kept private".
            var leaves = false;
            if (f.included === true || f.leavesMachine === true || f.leaves_machine === true) {
                leaves = true;
            } else if (f.leavesMachine !== undefined || f.leaves_machine !== undefined) {
                leaves = Boolean(f.leavesMachine ?? f.leaves_machine);
            } else if (f.included !== undefined) {
                leaves = Boolean(f.included);
            }
            if (leaves) anyLeaving = true;

            var redacted = !leaves && Boolean(f.redacted ?? false);
            var rawStatus = (f.status !== undefined && f.status !== null) ? String(f.status).trim() : "";
            var statusLabel = rawStatus.length > 0
                ? rawStatus
                : (leaves ? "Leaves computer" : (redacted ? "Redacted" : "Kept private"));

            var srcLabel = String(f.source_label ?? f.sourceLabel ?? f.source ?? "").trim();
            var preview = String(f.value_preview ?? f.valuePreview ?? f.detail ?? "").trim();
            var originText = humanizeOrigin(f.origin);
            var primaryMeta = srcLabel.length > 0 ? srcLabel : originText;
            var combinedSource = "";
            if (primaryMeta.length > 0 && preview.length > 0 && preview !== primaryMeta) {
                combinedSource = primaryMeta + " · " + preview;
            } else {
                combinedSource = preview.length > 0 ? preview : primaryMeta;
            }

            var entry = {
                fieldName: String(f.field ?? f.label ?? f.title ?? ""),
                fieldSource: combinedSource,
                fieldStatus: statusLabel,
                leavesComputer: leaves,
                isRedacted: redacted
            };
            if (j < fieldModel.count) {
                var cur = fieldModel.get(j);
                if (cur.fieldName !== entry.fieldName) fieldModel.setProperty(j, "fieldName", entry.fieldName);
                if (cur.fieldSource !== entry.fieldSource) fieldModel.setProperty(j, "fieldSource", entry.fieldSource);
                if (cur.fieldStatus !== entry.fieldStatus) fieldModel.setProperty(j, "fieldStatus", entry.fieldStatus);
                if (cur.leavesComputer !== entry.leavesComputer) fieldModel.setProperty(j, "leavesComputer", entry.leavesComputer);
                if (cur.isRedacted !== entry.isRedacted) fieldModel.setProperty(j, "isRedacted", entry.isRedacted);
            } else {
                fieldModel.append(entry);
            }
        }
        while (fieldModel.count > src.length) {
            fieldModel.remove(fieldModel.count - 1, 1);
        }
        if (root._hasLeavingFields !== anyLeaving) {
            root._hasLeavingFields = anyLeaving;
        }
    }

    Component.onCompleted: syncFields()
    onFieldsChanged: syncFields()

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 12

            S.TText {
                Layout.fillWidth: true
                text: root.title
                role: "section"
                size: 16
                wght: 600
                ink: "main"
                elide: Text.ElideRight
            }

            S.TText {
                text: root.headerMeta
                role: "meta"
                size: 13
                wght: 500
                ink: root.headerInk
                elide: Text.ElideRight
            }
        }

        S.TText {
            visible: root.resolvedSummary.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            text: root.resolvedSummary
            role: "row"
            size: 14
            wght: 430
            ink: "sec"
            wrapMode: Text.WordWrap
            lineHeight: 1.5
        }

        ListView {
            Layout.fillWidth: true
            Layout.preferredHeight: contentHeight
            implicitHeight: contentHeight
            interactive: false
            reuseItems: true
            cacheBuffer: 320
            boundsBehavior: Flickable.StopAtBounds
            spacing: 2
            model: fieldModel

            delegate: Item {
                id: pRow
                required property string fieldName
                required property string fieldSource
                required property string fieldStatus
                required property bool leavesComputer
                required property bool isRedacted

                width: ListView.view ? ListView.view.width : root.width
                implicitHeight: Math.round(40 * Math.max(1.0, S.DS.fontScale))
                height: implicitHeight

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 12

                    S.TGlyph {
                        text: pRow.leavesComputer ? "public"
                            : pRow.isRedacted ? "visibility_off"
                            : "lock"
                        size: 17
                        ink: pRow.leavesComputer ? "attention" : "meta"
                    }

                    S.TText {
                        Layout.preferredWidth: Math.min(186, Math.max(110, pRow.width * 0.32))
                        text: pRow.fieldName
                        role: "row"
                        size: 14
                        wght: 500
                        ink: "main"
                        elide: Text.ElideRight
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: pRow.fieldSource
                        role: "row"
                        size: 14
                        wght: 420
                        ink: "sec"
                        elide: Text.ElideRight
                    }

                    S.TText {
                        text: pRow.fieldStatus
                        role: "meta"
                        size: 13
                        wght: pRow.leavesComputer ? 520 : 450
                        ink: pRow.leavesComputer ? "attention" : (pRow.isRedacted ? "meta" : "success")
                    }
                }
            }
        }
    }
}
