import qs.modules.common
import QtQuick

Text {
    id: root
    property bool animateChange: false
    property real animationDistanceX: 0
    property real animationDistanceY: 6

    renderType: Text.NativeRendering
    verticalAlignment: Text.AlignVCenter
    property bool shouldUseNumberFont: /^\d+$/.test(root.text)
    property var defaultFont: shouldUseNumberFont ? Appearance.font.family.numbers : Appearance.font.family.main
    // Map QFont weight enum onto the variable wght axis without a QFont binding loop: Normal stays at
    // Tacit's optical dark-mode grade (450) while Medium/DemiBold/Bold step cleanly on Tacit Sans.
    property bool _syncingAxes: false
    property int _lastWght: -1
    property int _lastWdth: -1
    function syncVariableAxes() {
        if (root._syncingAxes) return;
        const w = root.font.weight;
        const wght = w === Font.Normal
            ? (root.shouldUseNumberFont
                ? (Appearance?.font.variableAxes.numbers?.wght ?? 450)
                : (Appearance?.font.variableAxes.main?.wght ?? 450))
            : w === Font.Medium ? 540
            : w === Font.DemiBold ? 630
            : w;
        const wdth = root.shouldUseNumberFont ? -1 : (Appearance?.font.variableAxes.main?.wdth ?? 100);
        if (wght === root._lastWght && wdth === root._lastWdth) return;
        root._syncingAxes = true;
        root._lastWght = wght;
        root._lastWdth = wdth;
        root.font.variableAxes = wdth >= 0 ? ({ "wght": wght, "wdth": wdth }) : ({ "wght": wght });
        root._syncingAxes = false;
    }
    Component.onCompleted: syncVariableAxes()
    onFontChanged: syncVariableAxes()
    onShouldUseNumberFontChanged: syncVariableAxes()

    font {
        // Letters exactly as designed, nothing snapped to pixels: grey edges and the patched
        // Qt Quick linear-light text blender (tacit-text)
        hintingPreference: Font.PreferNoHinting
        family: defaultFont
        pixelSize: Appearance?.font.pixelSize.small ?? 15
    }
    color: Appearance?.m3colors.m3onBackground ?? "black"
    linkColor: Appearance?.m3colors.m3primary

    // The slide moves a transform, not x/y: those belong to the layout or anchors (centerIn), which
    // may still be changing when the text does, so an animation of them ends at a stale spot.
    transform: Translate { id: slide }

    component Anim: NumberAnimation {
        duration: 300 / 2
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
    }

    Behavior on text {
        id: textAnimationBehavior
        enabled: root.animateChange
            && !(Config && Config.options && Config.options.appearance ? Config.options.appearance.reduceMotion : false)
            && !(Config && Config.options && Config.options.hyprland && Config.options.hyprland.animations ? !Config.options.hyprland.animations.enable : false)

        SequentialAnimation {
            alwaysRunToEnd: true
            ParallelAnimation {
                Anim {
                    target: slide
                    property: "x"
                    to: -root.animationDistanceX
                    easing.type: Easing.InSine
                }
                Anim {
                    target: slide
                    property: "y"
                    to: -root.animationDistanceY
                    easing.type: Easing.InSine
                }
                Anim {
                    target: root
                    property: "opacity"
                    to: 0
                    easing.type: Easing.InSine
                }
            }
            PropertyAction {} // Tie the text update to this point (we don't want it to happen during the first slide+fade)
            PropertyAction {
                target: slide
                property: "x"
                value: root.animationDistanceX
            }
            PropertyAction {
                target: slide
                property: "y"
                value: root.animationDistanceY
            }
            ParallelAnimation {
                Anim {
                    target: slide
                    property: "x"
                    to: 0
                    easing.type: Easing.OutSine
                }
                Anim {
                    target: slide
                    property: "y"
                    to: 0
                    easing.type: Easing.OutSine
                }
                Anim {
                    target: root
                    property: "opacity"
                    to: 1
                    easing.type: Easing.OutSine
                }
            }
        }
    }
}
