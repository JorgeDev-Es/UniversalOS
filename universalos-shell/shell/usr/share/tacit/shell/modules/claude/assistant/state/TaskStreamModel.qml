import QtQuick

// Keyed O(1) ListModel patcher for TaskStreamView with <= 4 Hz (250ms) burst coalescing.
QtObject {
    id: streamModel

    property ListModel blocks: ListModel {}
    property int frameRev: 0
    property int delegateRecreations: 0
    property int coalesceMs: 80

    property var _indexById: ({})
    property var _payloadById: ({})
    property var _pendingQueue: []
    property int _seq: 0

    signal blockUpdated(string blockId)
    signal blocksReset()

    property Timer _coalesceTimer: Timer {
        interval: Math.max(16, streamModel.coalesceMs)
        repeat: false
        onTriggered: streamModel.flushPending()
    }

    function _rebuildIndex() {
        const map = {};
        for (let i = 0; i < blocks.count; i++) {
            const row = blocks.get(i);
            if (row && row.blockId)
                map[row.blockId] = i;
        }
        _indexById = map;
    }

    function _normalizeBlock(obj) {
        const src = obj || {};
        const bid = String(src.blockId ?? src.block_id ?? src.id ?? ("blk_" + (++_seq)));
        const kind = String(src.blockKind ?? src.block_kind ?? src.kind ?? src.type ?? "turn");
        const payloadObj = src.payload !== undefined ? src.payload
                         : (src.data !== undefined ? src.data : src);
        let pJson = "{}";
        try {
            pJson = JSON.stringify(payloadObj ?? {});
        } catch (e) {
            pJson = "{}";
        }
        return {
            blockId: bid,
            blockKind: kind,
            title: String(src.title ?? ""),
            subtitle: String(src.subtitle ?? ""),
            body: String(src.body ?? src.text ?? ""),
            role: String(src.role ?? "assistant"),
            turnId: String(src.turnId ?? src.turn_id ?? ""),
            undoable: Boolean(src.undoable ?? false),
            status: String(src.status ?? ""),
            meta: String(src.meta ?? ""),
            payloadJson: pJson,
            rev: Number(src.rev ?? 1),
            _rawPayload: payloadObj
        };
    }

    function _applyUpsertNow(obj) {
        const norm = _normalizeBlock(obj);
        const bid = norm.blockId;
        const rawPayload = norm._rawPayload;
        delete norm._rawPayload;

        const existingIdx = _indexById[bid];
        if (existingIdx !== undefined && existingIdx >= 0 && existingIdx < blocks.count) {
            const cur = blocks.get(existingIdx);
            const nextRev = Number(cur.rev || 0) + 1;
            norm.rev = nextRev;
            for (const k in norm) {
                if (k === "blockId")
                    continue;
                if (cur[k] !== norm[k])
                    blocks.setProperty(existingIdx, k, norm[k]);
            }
            _payloadById[bid] = rawPayload;
            blockUpdated(bid);
            return existingIdx;
        }

        const idx = blocks.count;
        blocks.append(norm);
        const nextMap = _indexById;
        nextMap[bid] = idx;
        _indexById = nextMap;
        _payloadById[bid] = rawPayload;
        blockUpdated(bid);
        return idx;
    }

    function _applyFieldsNow(blockId, fields) {
        const bid = String(blockId ?? "");
        const idx = _indexById[bid];
        if (idx === undefined || idx < 0 || idx >= blocks.count || !fields)
            return false;

        const cur = blocks.get(idx);
        const raw = Object.assign({}, _payloadById[bid] || {});
        const allowed = {
            blockKind: true,
            title: true,
            subtitle: true,
            body: true,
            role: true,
            turnId: true,
            undoable: true,
            status: true,
            meta: true
        };

        let touched = false;
        for (const k in fields) {
            if (!Object.prototype.hasOwnProperty.call(fields, k))
                continue;
            const v = fields[k];
            raw[k] = v;
            if (k === "payload" || k === "data") {
                _payloadById[bid] = v;
                let nextJson = "{}";
                try { nextJson = JSON.stringify(v ?? {}); } catch (e) { nextJson = "{}"; }
                if (cur.payloadJson !== nextJson) {
                    blocks.setProperty(idx, "payloadJson", nextJson);
                    touched = true;
                }
                continue;
            }
            const targetKey = (k === "text") ? "body"
                            : (k === "kind" || k === "block_kind") ? "blockKind"
                            : (k === "turn_id") ? "turnId"
                            : k;
            if (allowed[targetKey]) {
                const castVal = (targetKey === "undoable") ? Boolean(v) : String(v ?? "");
                if (cur[targetKey] !== castVal) {
                    blocks.setProperty(idx, targetKey, castVal);
                    touched = true;
                }
            }
        }

        if (!Object.prototype.hasOwnProperty.call(fields, "payload") && !Object.prototype.hasOwnProperty.call(fields, "data")) {
            _payloadById[bid] = raw;
            let rawJson = "{}";
            try { rawJson = JSON.stringify(raw); } catch (e) { rawJson = "{}"; }
            if (cur.payloadJson !== rawJson) {
                blocks.setProperty(idx, "payloadJson", rawJson);
                touched = true;
            }
        }

        if (touched) {
            blocks.setProperty(idx, "rev", Number(cur.rev || 0) + 1);
            blockUpdated(bid);
        }
        return touched;
    }

    function indexOf(blockId) {
        const bid = String(blockId ?? "");
        const idx = _indexById[bid];
        return (idx !== undefined && idx >= 0 && idx < blocks.count) ? idx : -1;
    }

    function payloadFor(blockId) {
        const bid = String(blockId ?? "");
        return _payloadById[bid] !== undefined ? _payloadById[bid] : null;
    }

    function resetBlocks(arr) {
        _coalesceTimer.stop();
        _pendingQueue = [];
        blocks.clear();
        _indexById = {};
        _payloadById = {};
        const list = Array.isArray(arr) ? arr : [];
        for (let i = 0; i < list.length; i++)
            _applyUpsertNow(list[i]);
        frameRev = frameRev + 1;
        blocksReset();
    }

    function upsertBlock(obj, immediate) {
        if (!obj)
            return;
        if (immediate === true || !_coalesceTimer.running) {
            _applyUpsertNow(obj);
            frameRev = frameRev + 1;
            if (immediate !== true)
                _coalesceTimer.start();
            return;
        }
        _pendingQueue.push({ op: "upsert", obj: obj });
    }

    function updateBlockFields(blockId, fields, immediate) {
        if (!blockId || !fields)
            return;
        if (immediate === true || !_coalesceTimer.running) {
            if (_applyFieldsNow(blockId, fields))
                frameRev = frameRev + 1;
            if (immediate !== true)
                _coalesceTimer.start();
            return;
        }
        _pendingQueue.push({ op: "update", blockId: String(blockId), fields: fields });
    }

    function moveBlock(blockId, toIndex) {
        flushPending();
        const fromIdx = indexOf(blockId);
        if (fromIdx < 0 || blocks.count <= 1)
            return;
        const clamped = Math.max(0, Math.min(blocks.count - 1, Number(toIndex)));
        if (fromIdx === clamped)
            return;
        blocks.move(fromIdx, clamped, 1);
        _rebuildIndex();
        frameRev = frameRev + 1;
    }

    function removeBlock(blockId) {
        flushPending();
        const bid = String(blockId ?? "");
        const idx = indexOf(bid);
        if (idx < 0)
            return;
        blocks.remove(idx, 1);
        delete _payloadById[bid];
        _rebuildIndex();
        frameRev = frameRev + 1;
    }

    function flushPending() {
        _coalesceTimer.stop();
        if (!_pendingQueue || _pendingQueue.length === 0)
            return;
        const queue = _pendingQueue;
        _pendingQueue = [];

        // Coalesce repeated field updates / upserts per blockId within the 250ms frame
        const coalesced = [];
        const lastPosById = {};
        for (let i = 0; i < queue.length; i++) {
            const item = queue[i];
            if (item.op === "upsert") {
                const bid = String(item.obj.blockId ?? item.obj.block_id ?? item.obj.id ?? "");
                if (bid.length > 0 && lastPosById[bid] !== undefined && coalesced[lastPosById[bid]].op === "upsert") {
                    coalesced[lastPosById[bid]] = item;
                } else {
                    if (bid.length > 0)
                        lastPosById[bid] = coalesced.length;
                    coalesced.push(item);
                }
            } else if (item.op === "update") {
                const bid = item.blockId;
                if (lastPosById[bid] !== undefined && coalesced[lastPosById[bid]].op === "update") {
                    coalesced[lastPosById[bid]].fields = Object.assign({}, coalesced[lastPosById[bid]].fields, item.fields);
                } else {
                    lastPosById[bid] = coalesced.length;
                    coalesced.push({ op: "update", blockId: bid, fields: Object.assign({}, item.fields) });
                }
            }
        }

        let mutated = false;
        for (let i = 0; i < coalesced.length; i++) {
            const item = coalesced[i];
            if (item.op === "upsert") {
                _applyUpsertNow(item.obj);
                mutated = true;
            } else if (item.op === "update") {
                if (_applyFieldsNow(item.blockId, item.fields))
                    mutated = true;
            }
        }
        if (mutated)
            frameRev = frameRev + 1;
    }
}
