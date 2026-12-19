import QtQuick
import qs.modules.common

// Authentic Tacit iconography using live qs.services.Fonts (TacitSymbols / Material Symbols Rounded).
// factory-allow: raw-text-bypass — Stratum symbol primitive
Text {
    id: g

    property int size: 16
    property bool filled: false
    property string ink: "sec"

    readonly property bool isTacit: Fonts?.isTacitSymbol(g.text) ?? false

    renderType: Text.NativeRendering
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: Text.AlignHCenter
    topPadding: 1
    bottomPadding: 1

    font.family: Fonts?.symbolFamily(g.text, g.filled) ?? DS.fontSymbol
    font.pixelSize: size
    font.hintingPreference: Font.PreferNoHinting
    font.variableAxes: isTacit
        ? ({})
        : ({ "FILL": filled ? 1 : 0, "wght": 350, "GRAD": 0, "opsz": Math.max(20, size) })

    color: ink === "main" ? DS.inkMain
         : ink === "meta" ? DS.inkMeta
         : ink === "faint" ? DS.inkFaint
         : ink === "accent" ? DS.accent
         : ink === "onAccent" ? DS.accentInk
         : ink === "agent" ? DS.agent
         : ink === "risk" ? DS.risk
         : ink === "success" ? DS.success
         : ink === "attention" ? DS.attention
         : DS.inkSec
}
