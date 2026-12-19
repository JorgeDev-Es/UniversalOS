import QtQuick
import QtQuick.Window
import QtQml.Models

// Dark-mode psychophysically calibrated Stratum typography primitive:
// - Strict 13px minimum floor (Piepenbrock/Legge dark-mode reading ergonomics)
// - NativeRendering <24px, CurveRendering >=24px display titles
// factory-allow: raw-text-bypass — Stratum text primitive
Text {
    id: lbl
    textFormat: Text.PlainText

    property string role: "row"         // "display" | "section" | "row" | "meta" | "mono"
    property real size: role === "display" ? 32
                      : role === "section" ? 16
                      : role === "meta" ? 13
                      : role === "mono" ? 13
                      : 14
    property bool scalable: true
    property int wght: 450
    property string ink: "main"         // "main" | "sec" | "meta" | "faint" | "accent" | "onAccent" | "agent" | "risk" | "success" | "attention"
    property bool tabular: false
    property bool caseForms: allCaps
    property bool opticalCenter: false
    property bool allCaps: false

    readonly property real dpr: (Window.window && Window.window.devicePixelRatio > 0) ? Window.window.devicePixelRatio : 1.0
    readonly property int resolvedPx: Math.max(13, Math.round(size * (scalable ? DS.fontScale : 1.0)))

    font.family: role === "display" ? (resolvedPx >= 26 ? DS.fontDisplay : DS.fontMain)
               : role === "mono" ? DS.fontCode
               : DS.fontMain
    font.pixelSize: resolvedPx
    font.hintingPreference: Font.PreferNoHinting
    font.variableAxes: ({ "wght": lbl.role === "display" ? Math.max(380, lbl.wght) : lbl.wght })
    font.letterSpacing: lbl.allCaps
        ? resolvedPx * 0.08
        : lbl.role === "mono" ? resolvedPx * 0.004
        : DS.darkOpticalTracking(resolvedPx)
    font.features: {
        var f = {};
        if (lbl.tabular) f["tnum"] = 1;
        if (lbl.caseForms) f["case"] = 1;
        if (lbl.role === "mono") f["zero"] = 1;
        return f;
    }

    renderType: resolvedPx >= 24 ? Text.CurveRendering : Text.NativeRendering
    color: ink === "sec" ? DS.inkSec
         : ink === "meta" ? DS.inkMeta
         : ink === "faint" ? DS.inkFaint
         : ink === "accent" ? DS.accent
         : ink === "onAccent" ? DS.accentInk
         : ink === "agent" ? DS.agent
         : ink === "risk" ? DS.risk
         : ink === "success" ? DS.success
         : ink === "attention" ? DS.attention
         : DS.inkMain

    // Lazily allocate FontMetrics only for instances that actually request opticalCenter (~5% of TText nodes).
    Instantiator {
        id: fmInst
        active: lbl.opticalCenter
        delegate: FontMetrics { font: lbl.font }
    }

    readonly property real opticalDy: {
        if (!lbl.opticalCenter || !fmInst.object) return 0;
        const fm = fmInst.object as FontMetrics;
        if (!fm) return 0;
        const targetH = lbl.allCaps ? fm.capitalHeight : (0.5 * fm.xHeight + 0.5 * fm.capitalHeight);
        const boxMid = (lbl.implicitHeight > 0 ? lbl.implicitHeight : (fm.ascent + fm.descent)) * 0.5;
        const glyphMid = fm.ascent - targetH * 0.5;
        return DS.snap(boxMid - glyphMid, dpr);
    }
}
