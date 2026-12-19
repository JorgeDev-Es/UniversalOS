import QtQuick

// Keyed O(1) parallel worker list + per-worker chronological findings feed.
QtObject {
    id: workerModel

    property ListModel workers: ListModel {}
    property string selectedWorkerId: ""
    property var feedsByWorker: ({})
    property int rev: 0

    property var _indexById: ({})
    property int maxFeedPerWorker: 200

    signal workerFeedUpdated(string workerId)
    signal workersUpdated()

    function _rebuildIndex() {
        const map = {};
        for (let i = 0; i < workers.count; i++) {
            const row = workers.get(i);
            if (row && row.workerId)
                map[row.workerId] = i;
        }
        _indexById = map;
    }

    function _formatProgress(done, total, state) {
        if (total > 0)
            return "Step " + done + " / " + total;
        if (state === "done")
            return "Done";
        if (state === "stopped")
            return "Stopped";
        if (state === "failed")
            return "Needs attention";
        if (state === "waiting")
            return "Waiting";
        return "";
    }

    function _normalizeWorker(w) {
        const wid = String(w.worker_id ?? w.workerId ?? w.id ?? "");
        const st = String(w.state ?? "running");
        const prog = w.progress || null;
        const done = prog && prog.done !== undefined ? Number(prog.done) : Number(w.progressDone ?? 0);
        const total = prog && prog.total !== undefined ? Number(prog.total) : Number(w.progressTotal ?? 0);
        const progressLabel = w.progressLabel !== undefined
            ? String(w.progressLabel)
            : _formatProgress(done, total, st);
        return {
            workerId: wid,
            kind: String(w.kind ?? "async_http"),
            title: String(w.title ?? wid),
            state: st,
            stepText: String(w.step_text ?? w.stepText ?? ""),
            progressDone: done,
            progressTotal: total,
            progressLabel: progressLabel,
            taint: String(w.taint ?? "clean"),
            connectorId: String(w.connector_id ?? w.connectorId ?? ""),
            modelName: String(w.model ?? w.modelName ?? ""),
            slot: String(w.slot ?? "none"),
            feedSeq: Number(w.feed_seq ?? w.feedSeq ?? 0),
            updatedMs: Number(w.updated_ms ?? w.updatedMs ?? 0)
        };
    }

    function indexOf(workerId) {
        const wid = String(workerId ?? "");
        const idx = _indexById[wid];
        return (idx !== undefined && idx >= 0 && idx < workers.count) ? idx : -1;
    }

    function applyWorkerDiff(diff) {
        if (!diff || typeof diff !== "object")
            return;

        const nextFeeds = Object.assign({}, feedsByWorker || {});
        let feedsChanged = false;

        const removals = Array.isArray(diff.remove) ? diff.remove : [];
        if (removals.length > 0) {
            for (let i = 0; i < removals.length; i++) {
                const rid = String(removals[i] ?? "");
                const idx = indexOf(rid);
                if (idx >= 0) {
                    workers.remove(idx, 1);
                    _rebuildIndex();
                }
                if (Object.prototype.hasOwnProperty.call(nextFeeds, rid)) {
                    delete nextFeeds[rid];
                    feedsChanged = true;
                }
                if (selectedWorkerId === rid)
                    selectedWorkerId = "";
            }
        }

        const upserts = Array.isArray(diff.upsert) ? diff.upsert : [];
        for (let i = 0; i < upserts.length; i++) {
            const raw = upserts[i];
            if (!raw)
                continue;
            const norm = _normalizeWorker(raw);
            const wid = norm.workerId;
            if (wid.length === 0)
                continue;

            const delta = Array.isArray(raw.feed_delta) ? raw.feed_delta
                        : (Array.isArray(raw.feedDelta) ? raw.feedDelta : null);
            if (delta && delta.length > 0) {
                const existingFeed = Array.isArray(nextFeeds[wid]) ? nextFeeds[wid].slice() : [];
                const seenSeq = {};
                for (let j = 0; j < existingFeed.length; j++)
                    seenSeq[existingFeed[j].seq] = true;
                for (let j = 0; j < delta.length; j++) {
                    const entry = delta[j];
                    if (!entry)
                        continue;
                    const seqVal = Number(entry.seq ?? (existingFeed.length + 1));
                    if (seenSeq[seqVal])
                        continue;
                    seenSeq[seqVal] = true;
                    existingFeed.push({
                        seq: seqVal,
                        ts_ms: Number(entry.ts_ms ?? entry.tsMs ?? 0),
                        text: String(entry.text ?? "")
                    });
                }
                if (existingFeed.length > maxFeedPerWorker)
                    nextFeeds[wid] = existingFeed.slice(existingFeed.length - maxFeedPerWorker);
                else
                    nextFeeds[wid] = existingFeed;
                feedsChanged = true;
            }

            const existingIdx = _indexById[wid];
            if (existingIdx !== undefined && existingIdx >= 0 && existingIdx < workers.count) {
                const cur = workers.get(existingIdx);
                for (const k in norm) {
                    if (k === "workerId")
                        continue;
                    if (cur[k] !== norm[k])
                        workers.setProperty(existingIdx, k, norm[k]);
                }
            } else {
                const newIdx = workers.count;
                workers.append(norm);
                const map = _indexById;
                map[wid] = newIdx;
                _indexById = map;
            }

            if (delta && delta.length > 0)
                workerFeedUpdated(wid);
        }

        if (feedsChanged)
            feedsByWorker = nextFeeds;
        rev = diff.rev !== undefined ? Number(diff.rev) : (rev + 1);
        workersUpdated();
    }

    function setWorkerState(workerId, newState, stepText) {
        const idx = indexOf(workerId);
        if (idx < 0)
            return;
        const st = String(newState ?? "stopped");
        workers.setProperty(idx, "state", st);
        if (stepText !== undefined)
            workers.setProperty(idx, "stepText", String(stepText));
        const cur = workers.get(idx);
        workers.setProperty(idx, "progressLabel", _formatProgress(cur.progressDone, cur.progressTotal, st));
        rev = rev + 1;
        workersUpdated();
    }

    function feedFor(workerId) {
        const wid = String(workerId ?? "");
        const arr = feedsByWorker ? feedsByWorker[wid] : null;
        return Array.isArray(arr) ? arr : [];
    }

    function workerById(workerId) {
        const idx = indexOf(workerId);
        if (idx < 0)
            return null;
        const row = workers.get(idx);
        return {
            workerId: row.workerId,
            kind: row.kind,
            title: row.title,
            state: row.state,
            stepText: row.stepText,
            progressDone: row.progressDone,
            progressTotal: row.progressTotal,
            progressLabel: row.progressLabel,
            taint: row.taint,
            connectorId: row.connectorId,
            modelName: row.modelName,
            slot: row.slot,
            feedSeq: row.feedSeq,
            updatedMs: row.updatedMs
        };
    }

    function clear() {
        workers.clear();
        _indexById = {};
        feedsByWorker = ({});
        selectedWorkerId = "";
        rev = 0;
        workersUpdated();
    }
}
