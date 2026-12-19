import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Precision slider calculator board with safe declarative formula & SafeExprAst evaluation (zero eval/Function)
// and live tabular totals (kit-v0 A2UI primitive: SliderCalc).
// Supports both Rust compiler schema (controls + outputs + SetLocalState "sliders.<id>" + computed_outputs)
// and legacy QML-native schema (sliders + formula + "slider_<id>").
Item {
    id: root

    property string nodeId: ""
    property string artifactId: ""
    property string title: ""
    property string subtitle: ""
    property var sliders: []
    property var controls: null
    property var outputs: null
    property var formula: null
    property string totalLabel: "Estimated total"
    property string unit: "SEK"
    property bool installed: false
    property bool showActions: true
    property var a2uiModel: null
    property var store: null

    readonly property string resolvedArtifactId: {
        if (root.artifactId.length > 0) return root.artifactId;
        if (root.a2uiModel && root.a2uiModel.artifactId) return String(root.a2uiModel.artifactId);
        return root.nodeId;
    }
    readonly property bool isInstalled: {
        if (root.installed) return true;
        if (!root.store) return false;
        const byId = root.store.installedAppsByArtifactId;
        const byArt = root.store.installedAppsByArtifact;
        const aid = root.resolvedArtifactId;
        if (aid.length > 0 && ((byId && byId[aid]) || (byArt && byArt[aid]))) return true;
        if (root.nodeId.length > 0 && ((byId && byId[root.nodeId]) || (byArt && byArt[root.nodeId]))) return true;
        return false;
    }

    signal valueChanged(string sliderKey, real newValue)
    signal installRequested(string nodeId)
    signal removeRequested(string nodeId)
    signal exportRequested(string nodeId, var values)

    property var _localValues: ({})
    property bool _localDirtySinceComputed: false
    property bool _inLocalWrite: false
    property int _calcRev: 0
    readonly property bool wideLayout: root.width >= 580
    readonly property real paneW: Math.max(120, col.width > 0 ? col.width : Math.max(120, root.width - 24))
    readonly property real leftPaneW: root.wideLayout ? Math.max(120, Math.round((root.paneW - 28) * 0.48)) : root.paneW
    readonly property real rightPaneW: root.wideLayout ? Math.max(120, root.paneW - 28 - root.leftPaneW) : root.paneW
    readonly property real summaryInnerW: Math.max(120, root.rightPaneW - (root.wideLayout ? 36 : 0))

    implicitWidth: parent ? parent.width : 350
    implicitHeight: col.implicitHeight

    ListModel { id: sliderModel }
    ListModel { id: breakdownModel }

    // Fire totalPulse once when continuous slider dragging settles (never per drag pixel)
    Timer {
        id: commitPulseTimer
        interval: 160
        repeat: false
        onTriggered: {
            if (!S.DS.reduceMotion)
                totalPulse.restart();
        }
    }

    function parseObj(raw, fallback) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return fallback; }
        }
        return (raw !== null && raw !== undefined) ? raw : fallback;
    }

    function toArray(raw) {
        var parsed = parseObj(raw, []);
        var out = [];
        if (parsed && typeof parsed.count === "number" && typeof parsed.get === "function") {
            for (var i = 0; i < parsed.count; i++) out.push(parsed.get(i));
        } else if (Array.isArray(parsed)) {
            out = parsed;
        }
        return out;
    }

    function normalizeSliders() {
        var ctrlArr = toArray(root.controls);
        if (ctrlArr.length > 0) return ctrlArr;
        return toArray(root.sliders);
    }

    function normalizeOutputs() {
        return toArray(root.outputs);
    }

    function resolvedFormula() {
        return parseObj(root.formula, {});
    }

    function readComputedOutputs() {
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var co = root.a2uiModel.getLocal(root.nodeId, "computed_outputs", null);
            if (co && typeof co === "object") return co;
            var st = root.a2uiModel.getLocal(root.nodeId, "state", null);
            if (st && typeof st === "object" && st.outputs && typeof st.outputs === "object") {
                return st.outputs;
            }
        }
        return null;
    }

    function valueFor(key, fallback) {
        if (root._localValues[key] !== undefined && !isNaN(Number(root._localValues[key]))) {
            return Number(root._localValues[key]);
        }
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var dotStored = root.a2uiModel.getLocal(root.nodeId, "sliders." + key, undefined);
            if (dotStored !== undefined && dotStored !== null && !isNaN(Number(dotStored))) {
                return Number(dotStored);
            }
            var legacyStored = root.a2uiModel.getLocal(root.nodeId, "slider_" + key, undefined);
            if (legacyStored !== undefined && legacyStored !== null && !isNaN(Number(legacyStored))) {
                return Number(legacyStored);
            }
            var st = root.a2uiModel.getLocal(root.nodeId, "state", null);
            if (st && st.sliders && st.sliders[key] !== undefined && !isNaN(Number(st.sliders[key]))) {
                return Number(st.sliders[key]);
            }
        }
        return Number(fallback ?? 0);
    }

    function currentValues() {
        var map = {};
        for (var i = 0; i < sliderModel.count; i++) {
            var it = sliderModel.get(i);
            map[it.sliderKey] = Number(it.val);
        }
        return map;
    }

    function formatNumber(n, decimals) {
        var d = decimals > 0 ? decimals : 0;
        var num = Number(n || 0);
        if (!isFinite(num)) num = 0;
        var fixed = num.toFixed(d);
        var parts = fixed.split(".");
        parts[0] = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ",");
        return parts.length > 1 ? (parts[0] + "." + parts[1]) : parts[0];
    }

    function formatSliderReadout(val, unitStr, prefixStr) {
        var num = formatNumber(val, Math.abs(val - Math.round(val)) > 0.001 ? 1 : 0);
        var out = (prefixStr && prefixStr.length > 0) ? (prefixStr + num) : num;
        if (unitStr && unitStr.length > 0) out += (unitStr === "%" ? "%" : " " + unitStr);
        return out;
    }

    function formatOutputValue(val, fmt, currencyStr) {
        var n = Number(val);
        if (!isFinite(n)) n = 0;
        var f = String(fmt ?? "number").trim().toLowerCase();
        if (f === "percent") {
            var dPct = Math.abs(n - Math.round(n)) > 0.005 ? 1 : 0;
            return formatNumber(n, dPct) + "%";
        }
        if (f === "currency") {
            var cur = String(currencyStr ?? "").trim();
            var dCur = (Math.abs(n - Math.round(n)) > 0.005 && Math.abs(n) < 1000) ? 2 : 0;
            var numCur = formatNumber(dCur > 0 ? n : Math.round(n), dCur);
            return cur.length > 0 ? (numCur + " " + cur) : numCur;
        }
        var dNum = Math.abs(n - Math.round(n)) > 0.005 ? 2 : 0;
        return formatNumber(n, dNum);
    }

    // Pure arithmetic evaluator for closed Rust SafeExprAst (zero eval/Function).
    function evalSafeExprAst(node, vars, depth) {
        if (!node || typeof node !== "object" || depth > 16) return null;
        var op = String(node.op ?? "").trim().toLowerCase();
        var args = Array.isArray(node.args) ? node.args : null;
        var i, v, acc;
        if (op === "const") {
            v = Number(node.value);
            return isFinite(v) ? v : null;
        }
        if (op === "var") {
            var nm = String(node.name ?? "").trim();
            v = Number(vars[nm] ?? 0);
            return isFinite(v) ? v : 0;
        }
        if (op === "add") {
            var addList = args || [node.left, node.right];
            acc = 0;
            for (i = 0; i < addList.length; i++) {
                v = evalSafeExprAst(addList[i], vars, depth + 1);
                if (v === null) return null;
                acc += v;
            }
            return isFinite(acc) ? acc : null;
        }
        if (op === "sub") {
            var sa = evalSafeExprAst(args ? args[0] : node.left, vars, depth + 1);
            var sb = evalSafeExprAst(args ? args[1] : node.right, vars, depth + 1);
            if (sa === null || sb === null) return null;
            return isFinite(sa - sb) ? (sa - sb) : null;
        }
        if (op === "mul") {
            var mulList = args || [node.left, node.right];
            acc = 1;
            for (i = 0; i < mulList.length; i++) {
                v = evalSafeExprAst(mulList[i], vars, depth + 1);
                if (v === null) return null;
                acc *= v;
            }
            return isFinite(acc) ? acc : null;
        }
        if (op === "div") {
            var da = evalSafeExprAst(args ? args[0] : node.left, vars, depth + 1);
            var db = evalSafeExprAst(args ? args[1] : node.right, vars, depth + 1);
            if (da === null || db === null) return null;
            if (Math.abs(db) < 1e-12) return 0;
            return isFinite(da / db) ? (da / db) : null;
        }
        if (op === "min" && args && args.length > 0) {
            acc = Infinity;
            for (i = 0; i < args.length; i++) {
                v = evalSafeExprAst(args[i], vars, depth + 1);
                if (v === null) return null;
                if (v < acc) acc = v;
            }
            return isFinite(acc) ? acc : null;
        }
        if (op === "max" && args && args.length > 0) {
            acc = -Infinity;
            for (i = 0; i < args.length; i++) {
                v = evalSafeExprAst(args[i], vars, depth + 1);
                if (v === null) return null;
                if (v > acc) acc = v;
            }
            return isFinite(acc) ? acc : null;
        }
        if (op === "round") {
            var ra = evalSafeExprAst(node.arg !== undefined ? node.arg : (args ? args[0] : null), vars, depth + 1);
            if (ra === null) return null;
            var digs = Math.max(0, Math.min(6, Math.floor(Number(node.digits ?? 0))));
            var factor = Math.pow(10, digs);
            return Math.round(ra * factor) / factor;
        }
        if (op === "clamp") {
            var cx = evalSafeExprAst(args ? args[0] : node.arg, vars, depth + 1);
            var clo = evalSafeExprAst(args ? args[1] : node.min, vars, depth + 1);
            var chi = evalSafeExprAst(args ? args[2] : node.max, vars, depth + 1);
            if (cx === null || clo === null || chi === null) return null;
            return Math.max(clo, Math.min(chi, cx));
        }
        return null;
    }

    function resolveCompilerOutputValue(outObj, vals, computedMap) {
        var oid = String(outObj.id ?? "");
        var hasServerVal = computedMap !== null
            && oid.length > 0
            && computedMap[oid] !== undefined
            && computedMap[oid] !== null
            && isFinite(Number(computedMap[oid]));
        if (!root._localDirtySinceComputed && hasServerVal) {
            return Number(computedMap[oid]);
        }
        if (root._localDirtySinceComputed && outObj.expr) {
            var liveVal = evalSafeExprAst(outObj.expr, vals, 0);
            if (liveVal !== null && isFinite(liveVal)) return liveVal;
        }
        if (hasServerVal) {
            return Number(computedMap[oid]);
        }
        if (outObj.computed_value !== undefined && outObj.computed_value !== null && isFinite(Number(outObj.computed_value))) {
            return Number(outObj.computed_value);
        }
        if (outObj.expr) {
            var fallbackVal = evalSafeExprAst(outObj.expr, vals, 0);
            if (fallbackVal !== null && isFinite(fallbackVal)) return fallbackVal;
        }
        return 0;
    }

    function resolveToneInk(toneStr) {
        var t = String(toneStr ?? "main").trim().toLowerCase();
        if (t === "risk") return "risk";
        if (t === "attention") return "attention";
        if (t === "success") return "success";
        if (t === "accent") return "accent";
        if (t === "meta") return "meta";
        if (t === "sec") return "sec";
        return "main";
    }

    function evaluateFormula(vals) {
        var f = resolvedFormula();
        var kind = String(f.kind ?? f.type ?? "");
        if (kind === "weighted_sum" || kind === "trip_budget" || kind === "linear") {
            var total = Number(f.offset ?? 0);
            var terms = Array.isArray(f.terms) ? f.terms : [];
            for (var i = 0; i < terms.length; i++) {
                var t = terms[i] || {};
                var base = Number(vals[t.key] ?? 0);
                var mul = t.multiplyKey ? Number(vals[t.multiplyKey] ?? 1) : 1;
                var w = (t.weight !== undefined) ? Number(t.weight) : 1;
                total += base * mul * w;
            }
            var mult = (f.multiplier !== undefined) ? Number(f.multiplier) : 1;
            return total * mult;
        }
        if (kind === "percentage" || kind === "vat") {
            var b = Number(vals[f.baseKey] ?? 0);
            if (f.multiplierKey) b *= Number(vals[f.multiplierKey] ?? 1);
            var pct = Number(vals[f.rateKey] ?? 0) / 100.0;
            var includeBase = (f.includeBase !== undefined) ? Boolean(f.includeBase) : true;
            return includeBase ? b * (1.0 + pct) : b * pct;
        }
        if (kind === "ratio") {
            var num = Number(vals[f.numeratorKey] ?? 0);
            var den = Number(vals[f.denominatorKey] ?? 0);
            var sc = (f.scale !== undefined) ? Number(f.scale) : 1;
            return Math.abs(den) > 1e-9 ? (num / den) * sc : 0;
        }
        var sum = 0;
        for (var k in vals) sum += Number(vals[k] ?? 0);
        return sum;
    }

    function syncSliders() {
        var src = normalizeSliders();
        for (var i = 0; i < src.length; i++) {
            var s = src[i] || {};
            var key = String(s.key ?? s.id ?? ("s_" + i));
            var v = valueFor(key, s.value ?? s.min ?? s.from ?? 0);
            var entry = {
                sliderKey: key,
                label: String(s.label ?? s.title ?? key),
                fromVal: Number(s.from ?? s.min ?? 0),
                toVal: Number(s.to ?? s.max ?? 100),
                stepVal: Number(s.stepSize ?? s.step ?? 1),
                val: v,
                unitStr: String(s.unit ?? ""),
                prefixStr: String(s.prefix ?? "")
            };
            if (i < sliderModel.count) {
                var cur = sliderModel.get(i);
                if (cur.sliderKey !== entry.sliderKey) sliderModel.setProperty(i, "sliderKey", entry.sliderKey);
                if (cur.label !== entry.label) sliderModel.setProperty(i, "label", entry.label);
                if (cur.fromVal !== entry.fromVal) sliderModel.setProperty(i, "fromVal", entry.fromVal);
                if (cur.toVal !== entry.toVal) sliderModel.setProperty(i, "toVal", entry.toVal);
                if (cur.stepVal !== entry.stepVal) sliderModel.setProperty(i, "stepVal", entry.stepVal);
                if (cur.val !== entry.val) sliderModel.setProperty(i, "val", entry.val);
                if (cur.unitStr !== entry.unitStr) sliderModel.setProperty(i, "unitStr", entry.unitStr);
                if (cur.prefixStr !== entry.prefixStr) sliderModel.setProperty(i, "prefixStr", entry.prefixStr);
            } else {
                sliderModel.append(entry);
            }
        }
        while (sliderModel.count > src.length) {
            sliderModel.remove(sliderModel.count - 1, 1);
        }
        syncBreakdown();
        root._calcRev++;
    }

    function syncBreakdown() {
        var outs = normalizeOutputs();
        var vals = currentValues();
        var computed = [];
        var sumAmt = 0;
        var showBars = true;

        if (outs.length > 0) {
            // Compiler outputs mode: output[0] is the headline total, outputs[1..N] appear below cleanly.
            showBars = false;
            var coMap = readComputedOutputs();
            for (var oi = 1; oi < outs.length; oi++) {
                var o = outs[oi] || {};
                var ov = resolveCompilerOutputValue(o, vals, coMap);
                computed.push({
                    label: String(o.label ?? o.id ?? ""),
                    amount: 0,
                    valueText: formatOutputValue(ov, o.format, o.currency),
                    valueInk: resolveToneInk(o.tone)
                });
            }
        } else {
            var f = resolvedFormula();
            var bd = Array.isArray(f.breakdown) ? f.breakdown : [];
            if (bd.length > 0) {
                for (var i = 0; i < bd.length; i++) {
                    var row = bd[i] || {};
                    var amt = Number(vals[row.key] ?? 0)
                        * (row.multiplyKey ? Number(vals[row.multiplyKey] ?? 1) : 1)
                        * ((row.weight !== undefined) ? Number(row.weight) : 1);
                    var u = String(row.unit ?? f.currency ?? root.unit);
                    computed.push({
                        label: String(row.label ?? ""),
                        amount: Math.max(0, amt),
                        valueText: formatNumber(Math.round(amt), 0) + (u.length > 0 ? " " + u : ""),
                        valueInk: "main"
                    });
                    sumAmt += Math.max(0, amt);
                }
            } else if (Array.isArray(f.terms) && f.terms.length > 0) {
                var labelByKey = {};
                for (var s = 0; s < sliderModel.count; s++) {
                    var sm = sliderModel.get(s);
                    labelByKey[sm.sliderKey] = sm.label;
                }
                for (var j = 0; j < f.terms.length; j++) {
                    var t = f.terms[j] || {};
                    var amtT = Number(vals[t.key] ?? 0)
                        * (t.multiplyKey ? Number(vals[t.multiplyKey] ?? 1) : 1)
                        * ((t.weight !== undefined) ? Number(t.weight) : 1);
                    var uT = String(f.currency ?? root.unit);
                    computed.push({
                        label: String(t.label ?? labelByKey[t.key] ?? t.key ?? ""),
                        amount: Math.max(0, amtT),
                        valueText: formatNumber(Math.round(amtT), 0) + (uT.length > 0 ? " " + uT : ""),
                        valueInk: "main"
                    });
                    sumAmt += Math.max(0, amtT);
                }
            }
        }

        for (var k = 0; k < computed.length; k++) {
            var item = computed[k];
            var share = (showBars && sumAmt > 0) ? Math.max(0.0, Math.min(1.0, item.amount / sumAmt)) : 0.0;
            var pctText = (showBars && sumAmt > 0) ? (Math.round(share * 100) + "%") : "";
            var rowInk = String(item.valueInk ?? "main");
            if (k < breakdownModel.count) {
                var cur = breakdownModel.get(k);
                if (cur.label !== item.label) breakdownModel.setProperty(k, "label", item.label);
                if (cur.valueText !== item.valueText) breakdownModel.setProperty(k, "valueText", item.valueText);
                if (Math.abs((cur.share ?? 0) - share) > 0.001) breakdownModel.setProperty(k, "share", share);
                if (cur.pctText !== pctText) breakdownModel.setProperty(k, "pctText", pctText);
                if (cur.showBar !== showBars) breakdownModel.setProperty(k, "showBar", showBars);
                if (cur.valueInk !== rowInk) breakdownModel.setProperty(k, "valueInk", rowInk);
            } else {
                breakdownModel.append({
                    label: item.label,
                    valueText: item.valueText,
                    share: share,
                    pctText: pctText,
                    showBar: showBars,
                    valueInk: rowInk
                });
            }
        }
        while (breakdownModel.count > computed.length) {
            breakdownModel.remove(breakdownModel.count - 1, 1);
        }
    }

    function setSliderValue(sliderKey, newValue) {
        var v = Number(newValue);
        var nextLocal = {};
        for (var k in root._localValues) nextLocal[k] = root._localValues[k];
        nextLocal[sliderKey] = v;
        root._localValues = nextLocal;
        root._localDirtySinceComputed = true;

        if (root.a2uiModel && typeof root.a2uiModel.setLocal === "function" && root.nodeId.length > 0) {
            root._inLocalWrite = true;
            root.a2uiModel.setLocal(root.nodeId, "sliders." + sliderKey, v);
            root.a2uiModel.setLocal(root.nodeId, "slider_" + sliderKey, v);
            root._inLocalWrite = false;
        }
        for (var i = 0; i < sliderModel.count; i++) {
            if (sliderModel.get(i).sliderKey === sliderKey) {
                sliderModel.setProperty(i, "val", v);
                break;
            }
        }
        syncBreakdown();
        root._calcRev++;
        root.valueChanged(sliderKey, v);
        if (!S.DS.reduceMotion) commitPulseTimer.restart();
    }

    readonly property bool hasCompilerOutputs: {
        var _r = root._calcRev;
        return normalizeOutputs().length > 0;
    }

    readonly property string resolvedTotalLabel: {
        var _r = root._calcRev;
        var outs = normalizeOutputs();
        if (outs.length > 0 && outs[0] && outs[0].label) {
            return String(outs[0].label);
        }
        return root.totalLabel;
    }

    readonly property string resolvedTotalInk: {
        var _r = root._calcRev;
        var outs = normalizeOutputs();
        if (outs.length > 0 && outs[0] && outs[0].tone) {
            return resolveToneInk(outs[0].tone);
        }
        return "main";
    }

    readonly property real computedTotal: {
        var _r = root._calcRev;
        var outs = normalizeOutputs();
        var vals = currentValues();
        if (outs.length > 0 && outs[0]) {
            return resolveCompilerOutputValue(outs[0], vals, readComputedOutputs());
        }
        return evaluateFormula(vals);
    }

    readonly property string formattedTotal: {
        var _r = root._calcRev;
        var outs = normalizeOutputs();
        if (outs.length > 0 && outs[0]) {
            var vals = currentValues();
            var ov = resolveCompilerOutputValue(outs[0], vals, readComputedOutputs());
            return formatOutputValue(ov, outs[0].format, outs[0].currency);
        }
        var f = resolvedFormula();
        var decimals = Number(f.decimals ?? 0);
        var u = String(f.currency ?? f.suffix ?? root.unit);
        var num = formatNumber(decimals > 0 ? root.computedTotal : Math.round(root.computedTotal), decimals);
        return u.length > 0 ? (num + (u === "%" ? "%" : " " + u)) : num;
    }

    readonly property string secondaryTotalLine: {
        var _r = root._calcRev;
        if (normalizeOutputs().length > 0) return "";
        var f = resolvedFormula();
        var rate = Number(f.secondaryRate ?? 0);
        if (rate <= 0) return "";
        var sym = String(f.secondarySymbol ?? "");
        var code = String(f.secondaryCode ?? "");
        var baseUnit = String(f.currency ?? root.unit);
        var converted = Math.round(root.computedTotal * rate);
        return "≈ " + sym + formatNumber(converted, 0) + (code.length > 0 ? " " + code : "")
            + " · 1 " + baseUnit + " = " + sym + rate.toFixed(2);
    }

    Connections {
        target: root.a2uiModel
        ignoreUnknownSignals: true
        function onLocalStateUpdated(nid, k) {
            if (root._inLocalWrite) return;
            if (nid && nid !== root.nodeId) return;
            var keyStr = String(k ?? "");
            if (keyStr === "computed_outputs") {
                root._localDirtySinceComputed = false;
                root.syncBreakdown();
                root._calcRev++;
                if (!S.DS.reduceMotion) totalPulse.restart();
                return;
            }
            if (keyStr === "state") {
                var st = root.a2uiModel.getLocal(root.nodeId, "state", null);
                var nextLoc = {};
                if (st && typeof st === "object") {
                    if (st.sliders && typeof st.sliders === "object") {
                        for (var sk in st.sliders) {
                            if (Object.prototype.hasOwnProperty.call(st.sliders, sk) && !isNaN(Number(st.sliders[sk])))
                                nextLoc[sk] = Number(st.sliders[sk]);
                        }
                    }
                    root._localValues = nextLoc;
                    root._localDirtySinceComputed = false;
                } else {
                    root._localValues = ({});
                    root._localDirtySinceComputed = false;
                }
                root.syncSliders();
                return;
            }
            if (keyStr.indexOf("sliders.") === 0) {
                var cid = keyStr.slice(8);
                var dv = root.a2uiModel.getLocal(root.nodeId, keyStr, undefined);
                if (dv !== undefined && dv !== null && !isNaN(Number(dv))) {
                    var nLoc1 = {};
                    for (var k1 in root._localValues) nLoc1[k1] = root._localValues[k1];
                    nLoc1[cid] = Number(dv);
                    root._localValues = nLoc1;
                    if (!root.readComputedOutputs()) root._localDirtySinceComputed = true;
                }
            } else if (keyStr.indexOf("slider_") === 0) {
                var lid = keyStr.slice(7);
                var lv = root.a2uiModel.getLocal(root.nodeId, keyStr, undefined);
                if (lv !== undefined && lv !== null && !isNaN(Number(lv))) {
                    var nLoc2 = {};
                    for (var k2 in root._localValues) nLoc2[k2] = root._localValues[k2];
                    nLoc2[lid] = Number(lv);
                    root._localValues = nLoc2;
                    if (!root.readComputedOutputs()) root._localDirtySinceComputed = true;
                }
            }
            root.syncSliders();
        }
    }

    Component.onCompleted: syncSliders()
    onSlidersChanged: syncSliders()
    onControlsChanged: syncSliders()
    onOutputsChanged: { syncBreakdown(); root._calcRev++; }
    onFormulaChanged: { syncBreakdown(); root._calcRev++; }

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 14

        ColumnLayout {
            visible: root.title.length > 0 || root.subtitle.length > 0
            Layout.fillWidth: true
            spacing: 2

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
                visible: root.subtitle.length > 0
                Layout.fillWidth: true
                text: root.subtitle
                role: "meta"
                size: 13
                wght: 440
                ink: "meta"
                elide: Text.ElideRight
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: root.wideLayout ? 2 : 1
            columnSpacing: 28
            rowSpacing: 16

            // Left workspace pane: interactive controls
            ColumnLayout {
                id: leftPane
                Layout.fillWidth: true
                Layout.preferredWidth: root.leftPaneW
                Layout.minimumWidth: Math.min(180, root.leftPaneW)
                Layout.alignment: Qt.AlignTop
                spacing: 14

                S.TText {
                    visible: root.wideLayout && sliderModel.count > 0
                    text: "Adjustments"
                    role: "meta"
                    size: 13
                    wght: 540
                    ink: "meta"
                }

                ListView {
                    id: sliderList
                    Layout.fillWidth: true
                    Layout.preferredWidth: root.leftPaneW
                    Layout.minimumWidth: Math.min(160, root.leftPaneW)
                    implicitWidth: root.leftPaneW
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 320
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: root.wideLayout ? 18 : 14
                    model: sliderModel

                    delegate: Item {
                        id: sDel
                        required property string sliderKey
                        required property string label
                        required property real fromVal
                        required property real toVal
                        required property real stepVal
                        required property real val
                        required property string unitStr
                        required property string prefixStr

                        width: Math.max(120, sliderList.width > 0 ? sliderList.width : root.leftPaneW)
                        implicitHeight: sDelCol.implicitHeight
                        height: implicitHeight

                        ColumnLayout {
                            id: sDelCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                S.TText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 64
                                    text: sDel.label
                                    role: "row"
                                    size: 14
                                    wght: 450
                                    ink: "sec"
                                    elide: Text.ElideRight
                                }

                                S.TText {
                                    text: root.formatSliderReadout(sDel.val, sDel.unitStr, sDel.prefixStr)
                                    role: "row"
                                    size: 14
                                    wght: 560
                                    ink: "main"
                                    tabular: true
                                }
                            }

                            S.TSlider {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 80
                                from: sDel.fromVal
                                to: sDel.toVal
                                stepSize: sDel.stepVal
                                value: sDel.val
                                accessibleLabel: sDel.label
                                onMoved: newValue => root.setSliderValue(sDel.sliderKey, newValue)
                            }
                        }
                    }
                }
            }

            // Right workspace pane: live computed total & proportional breakdown / secondary outputs
            Item {
                id: rightPane
                Layout.fillWidth: true
                Layout.preferredWidth: root.rightPaneW
                Layout.minimumWidth: Math.min(180, root.rightPaneW)
                Layout.alignment: Qt.AlignTop
                implicitHeight: summaryCol.implicitHeight + (root.wideLayout ? 36 : 8)

                // Borderless tonal wash on wide workspace layouts (zero boxed card border)
                Rectangle {
                    visible: root.wideLayout
                    anchors.fill: parent
                    radius: S.DS.rPanel
                    color: S.DS.washTray
                }

                ColumnLayout {
                    id: summaryCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: root.wideLayout ? 18 : 0
                    spacing: 14

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: totalCol.implicitHeight + 8

                        Rectangle {
                            id: totalImpact
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: Qt.alpha(S.DS.accent, 0.22)
                            opacity: 0.0

                            SequentialAnimation {
                                id: totalPulse
                                PauseAnimation { duration: S.DS.dur(36) }
                                PropertyAction { target: totalImpact; property: "opacity"; value: 1.0 }
                                NumberAnimation {
                                    target: totalImpact
                                    property: "opacity"
                                    from: 1.0
                                    to: 0.0
                                    duration: S.DS.dur(110)
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: S.DS.easeArrive
                                }
                            }
                        }

                        ColumnLayout {
                            id: totalCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            S.TText {
                                text: root.resolvedTotalLabel
                                role: "meta"
                                size: 13
                                wght: 480
                                ink: "meta"
                            }

                            S.TText {
                                text: root.formattedTotal
                                role: "display"
                                size: root.wideLayout ? 32 : 26
                                wght: 600
                                ink: root.resolvedTotalInk
                                tabular: true
                            }

                            S.TText {
                                visible: root.secondaryTotalLine.length > 0
                                text: root.secondaryTotalLine
                                role: "meta"
                                size: 13
                                wght: 440
                                ink: "sec"
                                tabular: true
                            }
                        }
                    }

                    ListView {
                        id: breakdownList
                        visible: breakdownModel.count > 0
                        Layout.fillWidth: true
                        Layout.preferredWidth: root.summaryInnerW
                        Layout.minimumWidth: Math.min(160, root.summaryInnerW)
                        implicitWidth: root.summaryInnerW
                        Layout.preferredHeight: visible ? contentHeight : 0
                        implicitHeight: visible ? contentHeight : 0
                        interactive: false
                        reuseItems: true
                        cacheBuffer: 320
                        boundsBehavior: Flickable.StopAtBounds
                        spacing: root.wideLayout ? 12 : 6
                        model: breakdownModel.count > 0 ? breakdownModel : null

                        delegate: Item {
                            id: bdDel
                            required property string label
                            required property string valueText
                            required property real share
                            required property string pctText
                            required property bool showBar
                            required property string valueInk

                            width: Math.max(120, breakdownList.width > 0 ? breakdownList.width : root.summaryInnerW)
                            implicitHeight: bdDelCol.implicitHeight
                            height: implicitHeight

                            ColumnLayout {
                                id: bdDelCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: 5

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    S.TText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 64
                                        text: bdDel.label
                                        role: "row"
                                        size: 13
                                        wght: 450
                                        ink: "sec"
                                        elide: Text.ElideRight
                                    }

                                    S.TText {
                                        visible: root.wideLayout && bdDel.showBar && bdDel.pctText.length > 0
                                        text: bdDel.pctText
                                        role: "meta"
                                        size: 13
                                        wght: 440
                                        ink: "meta"
                                        tabular: true
                                    }

                                    S.TText {
                                        text: bdDel.valueText
                                        role: "row"
                                        size: 13
                                        wght: 520
                                        ink: bdDel.valueInk
                                        tabular: true
                                    }
                                }

                                Rectangle {
                                    visible: root.wideLayout && bdDel.showBar
                                    Layout.fillWidth: true
                                    implicitHeight: 4
                                    radius: 2
                                    color: S.DS.washWell

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: Math.max(4, Math.round(parent.width * Math.max(0.0, Math.min(1.0, bdDel.share))))
                                        radius: 2
                                        color: S.DS.agent
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            visible: root.showActions
            Layout.fillWidth: true
            spacing: 8

            S.TButton {
                visible: !root.isInstalled
                variant: "primary"
                text: "Install as app"
                onClicked: root.installRequested(root.nodeId)
            }

            // INV-6: destructive app removal requires hold-to-confirm S.THoldAction (never 1-click).
            S.THoldAction {
                visible: root.isInstalled
                text: "Remove"
                riskHint: "Removes offline app"
                onConfirmed: root.removeRequested(root.nodeId)
            }

            S.TButton {
                variant: "elevated"
                text: "Export sheet"
                onClicked: {
                    if (!S.DS.reduceMotion) totalPulse.restart();
                    root.exportRequested(root.nodeId, root.currentValues());
                }
            }

            Item { Layout.fillWidth: true }
        }
    }
}
