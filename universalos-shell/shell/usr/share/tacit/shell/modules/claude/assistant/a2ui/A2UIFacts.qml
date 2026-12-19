import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Borderless aligned key/value facts table (kit-v0 A2UI primitive: Facts).
Item {
    id: root

    property string nodeId: ""
    property string title: ""
    property string meta: ""
    property var facts: []
    property var items: null
    property int labelWidth: 168
    property bool compact: false
    property bool alignValueRight: false
    property var a2uiModel: null

    implicitWidth: parent ? parent.width : 560
    implicitHeight: col.implicitHeight

    ListModel {
        id: factModel
    }

    function normalizeSource() {
        var raw = (root.facts && (Array.isArray(root.facts) ? root.facts.length > 0 : true))
            ? root.facts
            : root.items;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        var out = [];
        if (raw && typeof raw.count === "number" && typeof raw.get === "function") {
            for (var i = 0; i < raw.count; i++) out.push(raw.get(i));
        } else if (Array.isArray(raw)) {
            for (var j = 0; j < raw.length; j++) out.push(raw[j]);
        }
        return out;
    }

    function syncFacts() {
        var src = normalizeSource();
        for (var i = 0; i < src.length; i++) {
            var it = src[i] || {};
            var entry = {
                factKey: String(it.label ?? it.key ?? ""),
                factVal: String(it.value ?? it.val ?? ""),
                factInk: String(it.ink ?? it.tone ?? "main"),
                rightAligned: Boolean(it.alignRight ?? root.alignValueRight)
            };
            if (i < factModel.count) {
                var cur = factModel.get(i);
                if (cur.factKey !== entry.factKey) factModel.setProperty(i, "factKey", entry.factKey);
                if (cur.factVal !== entry.factVal) factModel.setProperty(i, "factVal", entry.factVal);
                if (cur.factInk !== entry.factInk) factModel.setProperty(i, "factInk", entry.factInk);
                if (cur.rightAligned !== entry.rightAligned) factModel.setProperty(i, "rightAligned", entry.rightAligned);
            } else {
                factModel.append(entry);
            }
        }
        while (factModel.count > src.length) {
            factModel.remove(factModel.count - 1, 1);
        }
    }

    Component.onCompleted: syncFacts()
    onFactsChanged: syncFacts()
    onItemsChanged: syncFacts()
    onAlignValueRightChanged: syncFacts()

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: root.compact ? 4 : 6

        RowLayout {
            visible: root.title.length > 0 || root.meta.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: root.compact ? 0 : 12
            Layout.rightMargin: root.compact ? 0 : 12
            spacing: 12

            S.TText {
                visible: root.title.length > 0
                Layout.fillWidth: true
                text: root.title
                role: "section"
                size: 16
                wght: 600
                ink: "main"
                elide: Text.ElideRight
            }

            S.TText {
                visible: root.meta.length > 0
                text: root.meta
                role: "meta"
                size: 13
                wght: 450
                ink: "meta"
                tabular: true
            }
        }

        ListView {
            id: factList
            Layout.fillWidth: true
            Layout.preferredHeight: contentHeight
            implicitHeight: contentHeight
            interactive: false
            reuseItems: true
            cacheBuffer: 320
            boundsBehavior: Flickable.StopAtBounds
            spacing: 2
            model: factModel

            delegate: Item {
                id: fRow
                required property string factKey
                required property string factVal
                required property string factInk
                required property bool rightAligned

                width: ListView.view ? ListView.view.width : root.width
                implicitHeight: Math.max(
                    root.compact ? 28 : 34,
                    Math.max(keyText.implicitHeight, valText.implicitHeight) + (root.compact ? 6 : 10)
                )
                height: implicitHeight

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: root.compact ? 0 : 12
                    anchors.rightMargin: root.compact ? 0 : 12
                    spacing: 16

                    S.TText {
                        id: keyText
                        Layout.preferredWidth: root.compact
                            ? Math.min(root.labelWidth, Math.max(96, fRow.width * 0.46))
                            : Math.min(root.labelWidth, Math.max(110, fRow.width * 0.40))
                        Layout.alignment: Qt.AlignVCenter
                        text: fRow.factKey
                        role: "row"
                        size: 14
                        wght: 440
                        ink: "meta"
                        elide: Text.ElideRight
                    }

                    S.TText {
                        id: valText
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: fRow.factVal
                        role: "row"
                        size: 14
                        wght: 460
                        ink: fRow.factInk === "risk" ? "risk"
                           : fRow.factInk === "attention" ? "attention"
                           : fRow.factInk === "success" ? "success"
                           : fRow.factInk === "meta" ? "meta"
                           : fRow.factInk === "sec" ? "sec"
                           : "main"
                        tabular: true
                        wrapMode: Text.WordWrap
                        horizontalAlignment: fRow.rightAligned ? Text.AlignRight : Text.AlignLeft
                    }
                }
            }
        }
    }
}
