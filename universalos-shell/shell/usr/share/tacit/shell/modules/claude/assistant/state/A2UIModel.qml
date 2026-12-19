import QtQuick

// Keyed declarative UI tree model (closed 10 kit-v0 primitives).
// Mutates nodes in place by stable nodeId and keeps reactive localState independent of ListModel rows.
QtObject {
    id: a2uiModel

    property ListModel nodes: ListModel {}
    property var localState: ({})
    property int patchSeq: 0
    property string artifactId: ""
    property int delegateRecreations: 0

    property var _indexById: ({})
    property var _nodeDataById: ({})

    signal localStateUpdated(string nodeId, string key)
    signal nodeUpdated(string nodeId)
    signal patchApplied(int seq)

    function _rebuildIndex() {
        const map = {};
        for (let i = 0; i < nodes.count; i++) {
            const row = nodes.get(i);
            if (row && row.nodeId)
                map[row.nodeId] = i;
        }
        _indexById = map;
    }

    function _normalizeNode(nodeId, nodeObj) {
        const n = Object.assign({}, nodeObj || {});
        const nid = String(nodeId || n.nodeId || n.node_id || n.id || "");
        n.nodeId = nid;
        const ntype = String(n.type ?? n.nodeType ?? "EntityRow");
        let jsonStr = "{}";
        try {
            jsonStr = JSON.stringify(n);
        } catch (e) {
            jsonStr = "{}";
        }
        return {
            row: {
                nodeId: nid,
                nodeType: ntype,
                title: String(n.title ?? ""),
                subtitle: String(n.subtitle ?? ""),
                meta: String(n.meta ?? ""),
                body: String(n.body ?? n.prompt ?? n.text ?? ""),
                done: Boolean(n.done ?? false),
                payloadJson: jsonStr,
                rev: 1
            },
            raw: n
        };
    }

    function indexOf(nodeId) {
        const nid = String(nodeId ?? "");
        const idx = _indexById[nid];
        return (idx !== undefined && idx >= 0 && idx < nodes.count) ? idx : -1;
    }

    function nodeData(nodeId) {
        const nid = String(nodeId ?? "");
        return _nodeDataById[nid] !== undefined ? _nodeDataById[nid] : null;
    }

    function setLocal(nodeId, key, val) {
        const nid = String(nodeId ?? "");
        const k = String(key ?? "");
        if (nid.length === 0 || k.length === 0)
            return;
        const nextRoot = Object.assign({}, localState || {});
        const nextNode = Object.assign({}, nextRoot[nid] || {});
        nextNode[k] = val;
        nextRoot[nid] = nextNode;
        localState = nextRoot;
        localStateUpdated(nid, k);
    }

    function getLocal(nodeId, key, fallback) {
        const nid = String(nodeId ?? "");
        const k = String(key ?? "");
        if (!localState || !localState[nid] || localState[nid][k] === undefined)
            return fallback;
        return localState[nid][k];
    }

    function applyComputedOutputs(outputs, explicitNodeId, ops) {
        if (!outputs || typeof outputs !== "object")
            return;
        let nid = String(explicitNodeId ?? "").trim();
        if (nid.length === 0 && Array.isArray(ops)) {
            for (let i = ops.length - 1; i >= 0; i--) {
                const it = ops[i];
                if (it && (it.node_id || it.nodeId)) {
                    nid = String(it.node_id ?? it.nodeId).trim();
                    if (nid.length > 0)
                        break;
                }
            }
        }
        if (nid.length === 0) {
            for (let i = 0; i < nodes.count; i++) {
                const row = nodes.get(i);
                if (row && String(row.nodeType) === "SliderCalc" && row.nodeId) {
                    nid = String(row.nodeId);
                    break;
                }
            }
        }
        if (nid.length === 0 && nodes.count > 0) {
            const first = nodes.get(0);
            if (first && first.nodeId)
                nid = String(first.nodeId);
        }
        if (nid.length > 0)
            setLocal(nid, "computed_outputs", outputs);
    }

    function _updateNodeInPlace(nid, fields) {
        const idx = indexOf(nid);
        if (idx < 0 || !fields)
            return;
        const cur = nodes.get(idx);
        const merged = Object.assign({}, _nodeDataById[nid] || {}, fields);
        merged.nodeId = nid;
        _nodeDataById[nid] = merged;

        if (fields.type !== undefined || fields.nodeType !== undefined)
            nodes.setProperty(idx, "nodeType", String(fields.type ?? fields.nodeType));
        if (fields.title !== undefined)
            nodes.setProperty(idx, "title", String(fields.title));
        if (fields.subtitle !== undefined)
            nodes.setProperty(idx, "subtitle", String(fields.subtitle));
        if (fields.meta !== undefined)
            nodes.setProperty(idx, "meta", String(fields.meta));
        if (fields.body !== undefined || fields.prompt !== undefined || fields.text !== undefined)
            nodes.setProperty(idx, "body", String(fields.body ?? fields.prompt ?? fields.text));
        if (fields.done !== undefined)
            nodes.setProperty(idx, "done", Boolean(fields.done));

        let nextJson = "{}";
        try {
            nextJson = JSON.stringify(merged);
        } catch (e) {
            nextJson = "{}";
        }
        if (cur.payloadJson !== nextJson)
            nodes.setProperty(idx, "payloadJson", nextJson);
        nodes.setProperty(idx, "rev", Number(cur.rev || 0) + 1);
        nodeUpdated(nid);
    }

    function _hydrateNodeState(nid, stObj, replaceNodeState) {
        const nodeKey = String(nid ?? "").trim();
        if (nodeKey.length === 0)
            return;
        const src = (stObj && typeof stObj === "object") ? stObj : ({});
        const prevRoot = localState || ({});
        const prevNode = prevRoot[nodeKey] || ({});
        const nextRoot = Object.assign({}, prevRoot);
        let nextNode = replaceNodeState ? ({}) : Object.assign({}, prevNode);

        // On authoritative replace (rev_conflict / SetLocalState "state"), preserve only client-only UI keys.
        if (replaceNodeState) {
            const clientOnly = ["expandedCompleted", "sort_col", "sort_asc"];
            for (let c = 0; c < clientOnly.length; c++) {
                const ck = clientOnly[c];
                if (prevNode[ck] !== undefined)
                    nextNode[ck] = prevNode[ck];
            }
        }

        const notified = [];
        const markKey = k => {
            if (notified.indexOf(k) < 0)
                notified.push(k);
        };

        nextNode["state"] = src;

        // Sliders & computed outputs
        if (src.sliders && typeof src.sliders === "object") {
            for (const sk in src.sliders) {
                if (Object.prototype.hasOwnProperty.call(src.sliders, sk)) {
                    nextNode["sliders." + sk] = src.sliders[sk];
                    markKey("sliders." + sk);
                }
            }
        }
        if (src.outputs && typeof src.outputs === "object") {
            nextNode["computed_outputs"] = src.outputs;
            markKey("computed_outputs");
        }

        // Checked state: EntityRow boolean (`checked: bool`) or Checklist map (`checked: { itemId: bool }`)
        let hadPrevChecked = (prevNode["checked"] !== undefined || prevNode["doneMap"] !== undefined);
        if (!hadPrevChecked) {
            for (const pk in prevNode) {
                if (Object.prototype.hasOwnProperty.call(prevNode, pk) && pk.indexOf("checked.") === 0) {
                    hadPrevChecked = true;
                    break;
                }
            }
        }
        if (typeof src.checked === "boolean") {
            nextNode["checked"] = src.checked;
            markKey("checked");
        } else if ((src.checked && typeof src.checked === "object") || (src.doneMap && typeof src.doneMap === "object")) {
            const checkedSrc = (src.checked && typeof src.checked === "object") ? src.checked : src.doneMap;
            const doneMap = {};
            for (const itemKey in checkedSrc) {
                if (!Object.prototype.hasOwnProperty.call(checkedSrc, itemKey))
                    continue;
                const b = Boolean(checkedSrc[itemKey]);
                nextNode["checked." + itemKey] = b;
                doneMap[itemKey] = b;
                markKey("checked." + itemKey);
            }
            nextNode["doneMap"] = doneMap;
            markKey("doneMap");
        } else if (replaceNodeState && hadPrevChecked) {
            // Authoritative snapshot has no checked overrides: revert optimistic local checks cleanly.
            nextNode["reverted"] = true;
            markKey("reverted");
        }

        // Selection state: `selected_ids` (ChoicePrompt / CompareTable) and legacy `selected`
        const hadPrevSelected = (prevNode["selected_ids"] !== undefined || prevNode["selected"] !== undefined);
        if (Array.isArray(src.selected_ids)) {
            const copyIds = src.selected_ids.slice();
            nextNode["selected_ids"] = copyIds;
            nextNode["selected"] = copyIds.length > 0 ? String(copyIds[0] ?? "") : "";
            markKey("selected_ids");
            markKey("selected");
        } else if (src.selected !== undefined && src.selected !== null) {
            const selStr = String(src.selected);
            nextNode["selected"] = selStr;
            nextNode["selected_ids"] = selStr.length > 0 ? [selStr] : [];
            markKey("selected_ids");
            markKey("selected");
        } else if (replaceNodeState && hadPrevSelected) {
            nextNode["selected_ids"] = [];
            nextNode["selected"] = "";
            markKey("selected_ids");
            markKey("selected");
        }

        if (src.dirty !== undefined) {
            nextNode["dirty"] = Boolean(src.dirty);
            markKey("dirty");
        }
        if (src.reverted !== undefined) {
            nextNode["reverted"] = Boolean(src.reverted);
            markKey("reverted");
        }

        nextRoot[nodeKey] = nextNode;
        localState = nextRoot;

        for (let i = 0; i < notified.length; i++)
            localStateUpdated(nodeKey, notified[i]);
        localStateUpdated(nodeKey, "state");
    }

    function applyPatch(patch) {
        if (!patch || typeof patch !== "object")
            return;

        if (patch.artifact_id !== undefined || patch.artifactId !== undefined)
            artifactId = String(patch.artifact_id ?? patch.artifactId ?? "");

        const isConflict = String(patch.code ?? "") === "rev_conflict"
            || (patch.snap_back !== undefined && patch.snap_back !== null && typeof patch.snap_back === "object");

        if (patch.full_reset === true) {
            nodes.clear();
            _indexById = {};
            _nodeDataById = {};
            if (patch.reset_local_state === true)
                localState = ({});
        }

        const rawOps = patch.ops;
        const ops = Array.isArray(rawOps)
            ? rawOps
            : ((rawOps && typeof rawOps.length === "number") ? Array.from(rawOps) : []);
        const hydratedFromOps = ({});
        for (let i = 0; i < ops.length; i++) {
            const item = ops[i];
            if (!item)
                continue;
            const op = String(item.op ?? "");
            const nid = String(item.node_id ?? item.nodeId ?? "");

            if (op === "Insert") {
                if (nid.length === 0)
                    continue;
                if (indexOf(nid) >= 0) {
                    _updateNodeInPlace(nid, item.node || {});
                    continue;
                }
                const norm = _normalizeNode(nid, item.node || {});
                const targetIdx = item.index !== undefined
                    ? Math.max(0, Math.min(nodes.count, Number(item.index)))
                    : nodes.count;
                nodes.insert(targetIdx, norm.row);
                _nodeDataById[nid] = norm.raw;
                _rebuildIndex();
                nodeUpdated(nid);
            } else if (op === "Update") {
                _updateNodeInPlace(nid, item.fields || item.node || {});
            } else if (op === "Move") {
                const fromIdx = indexOf(nid);
                if (fromIdx < 0 || nodes.count <= 1)
                    continue;
                const toIdx = Math.max(0, Math.min(nodes.count - 1, Number(item.to_index ?? item.toIndex ?? 0)));
                if (fromIdx !== toIdx) {
                    nodes.move(fromIdx, toIdx, 1);
                    _rebuildIndex();
                }
            } else if (op === "Remove") {
                const idx = indexOf(nid);
                if (idx >= 0) {
                    nodes.remove(idx, 1);
                    delete _nodeDataById[nid];
                    _rebuildIndex();
                }
            } else if (op === "SetLocalState") {
                const keyStr = String(item.key ?? "");
                if (keyStr === "state") {
                    _hydrateNodeState(nid, item.value, true);
                    if (nid.length > 0)
                        hydratedFromOps[nid] = true;
                } else {
                    setLocal(nid, keyStr, item.value);
                }
            }
        }

        if (patch.state && typeof patch.state === "object") {
            const seenInState = ({});
            for (const stNid in patch.state) {
                if (!Object.prototype.hasOwnProperty.call(patch.state, stNid))
                    continue;
                seenInState[stNid] = true;
                const stObj = patch.state[stNid];
                if (!stObj || typeof stObj !== "object")
                    continue;
                if (!hydratedFromOps[stNid] || isConflict)
                    _hydrateNodeState(stNid, stObj, isConflict);
            }
            // On rev_conflict, snap back any node holding optimistic local state not present in server snapshot.
            if (isConflict && localState && typeof localState === "object") {
                const existingKeys = Object.keys(localState);
                for (let k = 0; k < existingKeys.length; k++) {
                    const exNid = existingKeys[k];
                    if (!seenInState[exNid] && !hydratedFromOps[exNid])
                        _hydrateNodeState(exNid, ({}), true);
                }
            }
        }

        if (patch.computed_outputs && typeof patch.computed_outputs === "object") {
            applyComputedOutputs(patch.computed_outputs, String(patch.node_id ?? patch.nodeId ?? ""), ops);
        }

        patchSeq = (patch.patch_seq !== undefined || patch.patchSeq !== undefined)
            ? Number(patch.patch_seq ?? patch.patchSeq)
            : (patchSeq + 1);
        patchApplied(patchSeq);
    }

    function clear() {
        nodes.clear();
        _indexById = {};
        _nodeDataById = {};
        localState = ({});
        patchSeq = 0;
        artifactId = "";
    }
}
