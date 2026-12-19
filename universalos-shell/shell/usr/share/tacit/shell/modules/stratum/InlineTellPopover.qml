pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window

// Origin-aware inline steering popover (Ctrl+K / selection anchor) shared across all Canvas studios.
// Keyboard summons snap in 0ms; pointer summons scale 0.96 -> 1.0 over DS.dur(150) [0.23, 1, 0.32, 1].
Item {
    id: pop

    property bool open: false
    property bool openedByKeyboard: false
    property point anchorPt: Qt.point(0, 0)
    property real anchorH: 24
    property string locusLabel: ""
    property var quickChips: []       // [{ label, prompt }]
    property string placeholder: "Tell Assistant what to change here…"
    property Item returnFocusTo: null

    signal submitted(string instruction)
    signal cancelled()

    property Item _prevFocus: null
    property double _lastSummonMs: 0
    property string _lastSummonSig: ""
    readonly property int animMs: pop.openedByKeyboard ? 0 : DS.dur(150)

    function _isDescendantOfPop(item) {
        let cur = item;
        while (cur) {
            if (cur === pop)
                return true;
            cur = cur.parent;
        }
        return false;
    }

    function _normalizeChips(raw) {
        if (raw === undefined || raw === null)
            return [];
        let arr = [];
        if (Array.isArray(raw)) {
            arr = raw;
        } else if (typeof raw === "object" && typeof raw.length === "number") {
            for (let i = 0; i < raw.length; i++)
                arr.push(raw[i]);
        } else {
            return [];
        }
        const out = [];
        for (let i = 0; i < arr.length; i++) {
            const it = arr[i];
            if (it === null || it === undefined)
                continue;
            if (typeof it === "object") {
                const lbl = String(it.label ?? it.text ?? "").trim();
                const prm = String(it.prompt ?? it.instruction ?? lbl).trim();
                if (lbl.length > 0)
                    out.push({ label: lbl, prompt: prm.length > 0 ? prm : lbl });
            } else {
                const s = String(it).trim();
                if (s.length > 0)
                    out.push({ label: s, prompt: s });
            }
        }
        return out;
    }

    function _defaultChipsFor(label) {
        return [
            { label: "Explain", prompt: "Explain what stands out here" },
            { label: "Tighten", prompt: "Make this clearer and tighter" }
        ];
    }

    function summon(pt, h, byKeyboard, label, chips, sourceItem) {
        let mappedPt = Qt.point(16, 48);
        if (pt !== undefined && pt !== null) {
            const rx = Number(pt.x);
            const ry = Number(pt.y);
            if (isFinite(rx) && isFinite(ry)) {
                if (sourceItem && typeof sourceItem.mapToItem === "function")
                    mappedPt = sourceItem.mapToItem(pop, rx, ry);
                else
                    mappedPt = Qt.point(rx, ry);
            }
        }
        const effH = (typeof h === "number" && isFinite(h) && h > 0) ? h : 24;
        const effKb = !!byKeyboard;
        const effLabel = (label !== undefined && label !== null) ? String(label) : pop.locusLabel;
        const normChips = pop._normalizeChips(chips);
        const effChips = normChips.length > 0
            ? normChips
            : (chips === undefined || chips === null || normChips.length === 0 ? pop._defaultChipsFor(effLabel) : []);

        const now = Date.now();
        const sig = `${Math.round(mappedPt.x)},${Math.round(mappedPt.y)},${Math.round(effH)},${effKb ? 1 : 0},${effLabel},${effChips.map(c => c.label).join("|")}`;
        // Deduplicate synchronous double-summon (e.g. store inlineTellOpenChanged + inlineTellRequested in same tick).
        if (pop.open && sig === pop._lastSummonSig && (now - pop._lastSummonMs) < 120)
            return;
        pop._lastSummonMs = now;
        pop._lastSummonSig = sig;

        if (!pop.open) {
            const winFocus = pop.Window.window ? pop.Window.window.activeFocusItem : null;
            const safeWinFocus = (winFocus && !pop._isDescendantOfPop(winFocus)) ? winFocus : null;
            pop._prevFocus = pop.returnFocusTo || safeWinFocus;
        }
        pop.anchorPt = mappedPt;
        pop.anchorH = effH;
        pop.openedByKeyboard = effKb;
        if (label !== undefined && label !== null)
            pop.locusLabel = effLabel;
        pop.quickChips = effChips;
        inputField.text = "";
        pop.open = true;
        Qt.callLater(() => {
            if (pop.open)
                inputField.forceActiveFocus();
        });
    }

    function _restoreFocus() {
        const target = pop.returnFocusTo || pop._prevFocus;
        pop._prevFocus = null;
        if (target && target.visible && target.enabled) {
            Qt.callLater(() => {
                if (target && target.visible) target.forceActiveFocus();
            });
        }
    }

    function dismiss() {
        if (!pop.open) return;
        pop.open = false;
        inputField.text = "";
        pop.cancelled();
        pop._restoreFocus();
    }

    function _commit(rawText) {
        const clean = String(rawText ?? "").trim();
        if (!clean.length) return;
        pop.open = false;
        inputField.text = "";
        pop.submitted(clean);
        pop._restoreFocus();
    }

    anchors.fill: parent
    z: 60
    visible: pop.open || card.opacity > 0.01

    Keys.onEscapePressed: event => {
        if (pop.open) {
            pop.dismiss();
            event.accepted = true;
        }
    }

    // Click outside dismisses cleanly without stealing unrelated events when closed
    MouseArea {
        anchors.fill: parent
        enabled: pop.open
        onPressed: {
            DS.markPointer();
            pop.dismiss();
        }
    }

    readonly property real cardW: Math.max(180, Math.min(392, pop.width > 0 ? pop.width - 20 : 392))
    readonly property real cardH: Math.max(56, card.implicitHeight)
    readonly property real belowY: pop.anchorPt.y + pop.anchorH + 6
    readonly property bool placeAbove: pop.height > 0 && (belowY + cardH > pop.height - 10) && (pop.anchorPt.y - cardH - 6 >= 8)
    readonly property real clampedX: pop.width > 0
        ? Math.max(10, Math.min(Math.max(10, pop.width - cardW - 10), pop.anchorPt.x))
        : Math.max(10, pop.anchorPt.x)
    readonly property real clampedY: pop.height > 0
        ? (pop.placeAbove
            ? Math.max(8, Math.min(Math.max(8, pop.height - cardH - 10), pop.anchorPt.y - cardH - 6))
            : Math.max(8, Math.min(Math.max(8, pop.height - cardH - 10), belowY)))
        : Math.max(8, belowY)

    Item {
        id: card
        x: Math.round(pop.clampedX)
        y: Math.round(pop.clampedY)
        width: Math.round(pop.cardW)
        implicitHeight: bodyCol.implicitHeight + 20
        height: implicitHeight
        transformOrigin: pop.placeAbove ? Item.Bottom : Item.Top

        opacity: pop.open ? 1.0 : 0.0
        scale: pop.open ? 1.0 : 0.96

        Behavior on opacity {
            NumberAnimation {
                duration: pop.animMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: DS.easeArrive
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: pop.animMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: DS.easeArrive
            }
        }

        // Absorb pointer clicks inside the popover surface
        MouseArea {
            anchors.fill: parent
            enabled: pop.open
            hoverEnabled: true
            onPressed: DS.markPointer()
        }

        MaterialSurface {
            anchors.fill: parent
            radius: DS.rGroup
            role: 3
            fillColor: DS.bgElevated
            edgeColor: DS.hairlineSoft
            shadowStrength: 0.72
        }

        Column {
            id: bodyCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 8

            // Header row: Locus label + quiet Esc hint
            Item {
                visible: pop.locusLabel.length > 0
                width: parent.width
                height: 22

                Row {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    spacing: 6

                    TGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "target"
                        size: 14
                        ink: "accent"
                    }

                    TText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, Math.max(80, bodyCol.width - 78))
                        elide: Text.ElideRight
                        text: pop.locusLabel
                        role: "meta"
                        size: 13
                        wght: 520
                        ink: "accent"
                    }
                }

                TText {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: "Esc"
                    role: "mono"
                    size: 13
                    ink: "faint"
                }
            }

            // Borderless tonal input well
            Item {
                width: parent.width
                height: 36

                MaterialSurface {
                    anchors.fill: parent
                    radius: DS.rControl
                    role: 0
                    fillColor: DS.washWell
                    edgeColor: inputField.activeFocus ? DS.hairlineAccent : "transparent"
                }

                TextInput {
                    id: inputField
                    renderType: Text.NativeRendering
                    anchors {
                        left: parent.left; leftMargin: 10
                        right: sendBtn.left; rightMargin: 6
                        verticalCenter: parent.verticalCenter
                    }
                    color: DS.inkMain
                    selectionColor: Qt.rgba(Qt.color(DS.accent).r, Qt.color(DS.accent).g, Qt.color(DS.accent).b, 0.28)
                    selectedTextColor: DS.inkMain
                    font.family: DS.fontMain
                    font.pixelSize: Math.max(13, Math.round(13 * DS.fontScale))
                    font.hintingPreference: Font.PreferNoHinting
                    clip: true
                    activeFocusOnTab: (pop.open && visible) || activeFocus

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        hoverEnabled: true
                        cursorShape: Qt.IBeamCursor
                    }

                    Keys.onReturnPressed: event => {
                        pop._commit(inputField.text);
                        event.accepted = true;
                    }
                    Keys.onEnterPressed: event => {
                        pop._commit(inputField.text);
                        event.accepted = true;
                    }
                    Keys.onEscapePressed: event => {
                        pop.dismiss();
                        event.accepted = true;
                    }

                    TText {
                        visible: inputField.text.length === 0
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        anchors.verticalCenterOffset: opticalDy
                        opticalCenter: true
                        text: pop.placeholder
                        role: "row"
                        size: 13
                        wght: 420
                        ink: "faint"
                    }
                }

                TButton {
                    id: sendBtn
                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    icon: "arrow_upward"
                    variant: inputField.text.trim().length > 0 ? "primary" : "word"
                    compact: true
                    pill: true
                    enabled: pop.open && inputField.text.trim().length > 0
                    tooltip: "Send instruction"
                    onClicked: pop._commit(inputField.text)
                }
            }

            // Optional quick-action suggestion chips
            Flow {
                id: chipsFlow
                readonly property var resolvedChips: pop._normalizeChips(pop.quickChips)
                visible: resolvedChips.length > 0
                width: parent.width
                spacing: 6

                Repeater {
                    model: chipsFlow.resolvedChips
                    delegate: Item {
                        id: qChip
                        required property var modelData
                        readonly property string chipLabel: (modelData !== null && typeof modelData === "object") ? String(modelData.label ?? modelData.text ?? "") : String(modelData ?? "")
                        readonly property string chipPrompt: (modelData !== null && typeof modelData === "object") ? String(modelData.prompt || modelData.label || modelData.text || "") : String(modelData ?? "")
                        readonly property real availableWidth: Math.max(48, chipsFlow.width)

                        visible: chipLabel.length > 0
                        implicitWidth: Math.min(Math.ceil(qMetrics.advanceWidth) + 18, availableWidth)
                        width: implicitWidth
                        implicitHeight: 26

                        activeFocusOnTab: (pop.open && visible) || activeFocus
                        Accessible.role: Accessible.Button
                        Accessible.name: qChip.chipLabel

                        scale: qMa.pressed ? 0.97 : 1.0
                        Behavior on scale {
                            NumberAnimation {
                                duration: qMa.pressed ? 0 : DS.dur(DS.msPress)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: DS.easeArrive
                            }
                        }

                        Keys.onReturnPressed: event => {
                            pop._commit(qChip.chipPrompt);
                            event.accepted = true;
                        }
                        Keys.onEnterPressed: event => {
                            pop._commit(qChip.chipPrompt);
                            event.accepted = true;
                        }
                        Keys.onSpacePressed: event => {
                            pop._commit(qChip.chipPrompt);
                            event.accepted = true;
                        }

                        TextMetrics {
                            id: qMetrics
                            font: qTxt.font
                            text: qChip.chipLabel
                        }

                        MaterialSurface {
                            anchors.fill: parent
                            radius: DS.rChip
                            role: 1
                            fillColor: (qMa.containsMouse || qChip.activeFocus) ? DS.washHover : DS.washSubtle
                            edgeColor: "transparent"
                            hovered: qMa.containsMouse || qChip.activeFocus
                            pressed: qMa.pressed
                        }

                        TFocusRing {
                            shown: qChip.activeFocus
                            corner: DS.rChip
                        }

                        TText {
                            id: qTxt
                            anchors {
                                left: parent.left; leftMargin: 8
                                right: parent.right; rightMargin: 8
                                verticalCenter: parent.verticalCenter
                                verticalCenterOffset: opticalDy
                            }
                            opticalCenter: true
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: qChip.chipLabel
                            role: "meta"
                            size: 13
                            wght: 460
                            ink: (qMa.containsMouse || qChip.activeFocus) ? "main" : "sec"
                        }

                        MouseArea {
                            id: qMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: DS.markPointer()
                            onClicked: pop._commit(qChip.chipPrompt)
                        }
                    }
                }
            }
        }
    }
}
