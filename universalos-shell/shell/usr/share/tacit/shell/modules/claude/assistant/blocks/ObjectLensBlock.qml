import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S
import "../a2ui"

// Universal inline block for any living file, email, tab, or bundle:
// header + provenance "why" line + optional step track + offline facts + peekable attachments + actions.
Item {
    id: root

    property var store: null
    property var blockData: ({})
    property bool compactColumns: false

    property string title: ""
    property string meta: ""
    property string why: ""
    property var steps: null
    property var facts: null
    property var attachments: null
    property var actions: null
    property var objectHandle: null

    signal actionTriggered(string actionId, var spec)
    signal peekRequested(var handle)

    function parseVal(raw, fallback) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return fallback; }
        }
        return (raw !== null && raw !== undefined) ? raw : fallback;
    }

    readonly property var d: (root.blockData && typeof root.blockData === "object") ? root.blockData : ({})
    readonly property string resolvedTitle: root.title.length > 0 ? root.title : String(d.title ?? d.display_name ?? "")
    readonly property string resolvedMeta: root.meta.length > 0 ? root.meta : String(d.meta ?? d.trailingText ?? "")
    readonly property string resolvedWhy: root.why.length > 0 ? root.why : String(d.why ?? d.provenance ?? "")
    readonly property var resolvedSteps: root.parseVal(root.steps !== null ? root.steps : (d.steps ?? []), [])
    readonly property var resolvedFacts: root.parseVal(root.facts !== null ? root.facts : (d.facts ?? d.facets ?? []), [])
    readonly property var resolvedActions: {
        var raw = root.parseVal(root.actions !== null ? root.actions : (d.actions ?? d.next_moves ?? []), []);
        return Array.isArray(raw) ? raw.slice(0, 4) : [];
    }

    implicitWidth: parent ? parent.width : 640
    implicitHeight: col.implicitHeight

    ListModel { id: attachmentModel }

    function syncAttachments() {
        var data = (root.blockData && typeof root.blockData === "object") ? root.blockData : ({});
        var raw = root.parseVal(root.attachments !== null ? root.attachments : (data.attachments ?? data.children ?? []), []);
        var src = Array.isArray(raw) ? raw : [];
        for (var i = 0; i < src.length; i++) {
            var it = src[i] || {};
            var entry = {
                attId: String(it.entityId ?? it.id ?? ("att_" + i)),
                attIcon: String(it.icon ?? "description"),
                attTitle: String(it.title ?? it.display_name ?? ""),
                attBeside: String(it.beside ?? it.factsLine ?? it.subtitle ?? ""),
                attTrailing: String(it.trailingText ?? it.trailing ?? "Space to preview"),
                attSelected: Boolean(it.selected ?? false),
                attHandleJson: JSON.stringify(it.objectHandle ?? it)
            };
            if (i < attachmentModel.count) {
                var cur = attachmentModel.get(i);
                for (var k in entry) {
                    if (cur[k] !== entry[k]) attachmentModel.setProperty(i, k, entry[k]);
                }
            } else {
                attachmentModel.append(entry);
            }
        }
        while (attachmentModel.count > src.length) attachmentModel.remove(attachmentModel.count - 1, 1);
    }

    function triggerPeek(handle) {
        root.peekRequested(handle);
        if (root.store && typeof root.store.peekObject === "function" && handle) {
            root.store.peekObject(handle);
        }
    }

    Component.onCompleted: syncAttachments()
    onBlockDataChanged: syncAttachments()
    onAttachmentsChanged: syncAttachments()

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 12

        ColumnLayout {
            visible: root.resolvedTitle.length > 0 || root.resolvedWhy.length > 0
            Layout.fillWidth: true
            spacing: 4

            RowLayout {
                visible: root.resolvedTitle.length > 0 || root.resolvedMeta.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 12

                S.TText {
                    visible: root.resolvedTitle.length > 0
                    Layout.fillWidth: true
                    text: root.resolvedTitle
                    role: "section"
                    size: 16
                    wght: 600
                    ink: "main"
                    elide: Text.ElideRight
                }

                S.TText {
                    visible: root.resolvedMeta.length > 0
                    text: root.resolvedMeta
                    role: "meta"
                    size: 13
                    wght: 450
                    ink: "meta"
                    tabular: true
                }
            }

            S.TText {
                visible: root.resolvedWhy.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                text: root.resolvedWhy
                role: "meta"
                size: 13
                wght: 440
                ink: "meta"
                wrapMode: Text.WordWrap
            }
        }

        A2UIStepTrack {
            visible: Array.isArray(root.resolvedSteps) && root.resolvedSteps.length > 0
            Layout.fillWidth: true
            steps: root.resolvedSteps
        }

        A2UIFacts {
            visible: Array.isArray(root.resolvedFacts) && root.resolvedFacts.length > 0
            Layout.fillWidth: true
            facts: root.resolvedFacts
        }

        ColumnLayout {
            visible: attachmentModel.count > 0
            Layout.fillWidth: true
            spacing: 4

            S.TText {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                text: attachmentModel.count === 1 ? "Attachment" : "Attachments"
                role: "section"
                size: 15
                wght: 600
                ink: "main"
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
                model: attachmentModel

                delegate: Item {
                    id: attDel
                    required property string attId
                    required property string attIcon
                    required property string attTitle
                    required property string attBeside
                    required property string attTrailing
                    required property bool attSelected
                    required property string attHandleJson

                    width: ListView.view ? ListView.view.width : root.width
                    implicitHeight: attRow.implicitHeight
                    height: implicitHeight

                    S.TEntityRow {
                        id: attRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        entityId: attDel.attId
                        icon: attDel.attIcon
                        title: attDel.attTitle
                        beside: attDel.attBeside
                        trailingText: attDel.attTrailing
                        selected: attDel.attSelected
                        peekable: true
                        objectHandle: root.parseVal(attDel.attHandleJson, null)
                        compactColumns: root.compactColumns
                        onActivated: root.triggerPeek(objectHandle)
                        onPeekRequested: obj => root.triggerPeek(obj)
                    }
                }
            }
        }

        Flow {
            visible: root.resolvedActions.length > 0
            Layout.fillWidth: true
            leftPadding: 12
            rightPadding: 12
            spacing: 8

            Repeater {
                model: root.resolvedActions

                S.TButton {
                    required property var modelData
                    text: String(modelData.label ?? modelData.text ?? "")
                    icon: String(modelData.icon ?? "")
                    variant: String(modelData.variant ?? (modelData.primary ? "primary" : "elevated"))
                    onClicked: root.actionTriggered(String(modelData.id ?? ""), modelData)
                }
            }
        }
    }
}
