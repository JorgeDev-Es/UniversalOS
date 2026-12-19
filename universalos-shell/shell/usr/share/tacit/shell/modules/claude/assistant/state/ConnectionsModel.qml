import QtQuick

// Keyed Connections model partitioned across Native apps, Connected accounts, and Installed custom apps.
QtObject {
    id: connectionsModel

    property ListModel nativeApps: ListModel {}
    property ListModel accounts: ListModel {}
    property ListModel installedApps: ListModel {}

    signal connectionsUpdated()
    signal appRemoved(string connectorId)
    signal scopeChanged(string connectorId, string scopeLabel)

    function _defaultIcon(layer) {
        if (layer === "native")
            return "apps";
        if (layer === "installed_app")
            return "widgets";
        if (layer === "mcp")
            return "extension";
        return "link";
    }

    function _isPendingScopeLabel(label) {
        const low = String(label ?? "").trim().toLowerCase();
        return low === "waiting for sign-in…" || low === "waiting for sign-in..." || low === "connecting…" || low === "connecting...";
    }

    function _isReauthScopeLabel(label) {
        const low = String(label ?? "").trim().toLowerCase();
        return low === "reauth_required" || low === "sign in again" || low === "sign in to grant access" || low === "expired";
    }

    function _isDisconnectedScopeLabel(label) {
        const low = String(label ?? "").trim().toLowerCase();
        return low.length === 0
            || low === "disconnected"
            || low === "not connected"
            || low === "not running"
            || low === "unavailable"
            || _isPendingScopeLabel(low)
            || _isReauthScopeLabel(low);
    }

    function _normalizeItem(c) {
        const layer = String(c.layer ?? "oauth");
        const statusLow = String(c.status ?? "").trim().toLowerCase();
        const rawScope = String(c.scope_label ?? c.scopeLabel ?? "");
        const authPending = Boolean(c.auth_pending ?? c.authPending ?? (statusLow === "auth_pending" || statusLow === "pending" || _isPendingScopeLabel(rawScope)));
        const reauthRequired = Boolean(c.reauth_required ?? c.reauthRequired ?? (statusLow === "reauth_required" || statusLow === "expired" || _isReauthScopeLabel(rawScope)));
        const rawConnected = Boolean(c.connected ?? false);
        const connected = Boolean(rawConnected && !authPending && !reauthRequired && (rawScope.length === 0 || !_isDisconnectedScopeLabel(rawScope)));
        const scopeLabel = rawScope.length > 0
            ? rawScope
            : (reauthRequired ? "Sign in to grant access" : (authPending ? "Waiting for sign-in…" : (connected ? "Active" : "Not connected")));
        return {
            connectorId: String(c.connector_id ?? c.connectorId ?? c.id ?? ""),
            layer: layer,
            icon: String(c.icon ?? _defaultIcon(layer)),
            name: String(c.name ?? c.title ?? ""),
            subtitle: String(c.subtitle ?? c.beside ?? ""),
            scopeLabel: scopeLabel,
            connected: connected,
            authPending: authPending,
            reauthRequired: reauthRequired,
            vaultBacked: Boolean(c.vault_backed ?? c.vaultBacked ?? false)
        };
    }

    function _syncListModel(targetModel, items) {
        const existingIdxById = {};
        for (let i = 0; i < targetModel.count; i++)
            existingIdxById[targetModel.get(i).connectorId] = i;

        const keepIds = {};
        for (let i = 0; i < items.length; i++) {
            const norm = items[i];
            if (!norm.connectorId)
                continue;
            keepIds[norm.connectorId] = true;
            const idx = existingIdxById[norm.connectorId];
            if (idx !== undefined && idx >= 0 && idx < targetModel.count) {
                const cur = targetModel.get(idx);
                for (const k in norm) {
                    if (k === "connectorId")
                        continue;
                    if (cur[k] !== norm[k])
                        targetModel.setProperty(idx, k, norm[k]);
                }
            } else {
                existingIdxById[norm.connectorId] = targetModel.count;
                targetModel.append(norm);
            }
        }

        for (let i = targetModel.count - 1; i >= 0; i--) {
            const cid = targetModel.get(i).connectorId;
            if (!keepIds[cid])
                targetModel.remove(i, 1);
        }
    }

    function applyConnections(list) {
        const src = Array.isArray(list) ? list : [];
        const nativeList = [];
        const accountList = [];
        const installedList = [];

        for (let i = 0; i < src.length; i++) {
            const item = src[i];
            if (!item)
                continue;
            const norm = _normalizeItem(item);
            if (norm.connectorId.length === 0)
                continue;
            if (norm.layer === "native")
                nativeList.push(norm);
            else if (norm.layer === "installed_app")
                installedList.push(norm);
            else
                accountList.push(norm);
        }

        _syncListModel(nativeApps, nativeList);
        _syncListModel(accounts, accountList);
        _syncListModel(installedApps, installedList);
        connectionsUpdated();
    }

    function _findInModel(targetModel, connectorId) {
        const cid = String(connectorId ?? "");
        for (let i = 0; i < targetModel.count; i++) {
            if (targetModel.get(i).connectorId === cid)
                return i;
        }
        return -1;
    }

    function removeInstalledApp(connectorId) {
        const cid = String(connectorId ?? "");
        const idx = _findInModel(installedApps, cid);
        if (idx >= 0) {
            installedApps.remove(idx, 1);
            appRemoved(cid);
            connectionsUpdated();
            return true;
        }
        const accIdx = _findInModel(accounts, cid);
        if (accIdx >= 0) {
            accounts.setProperty(accIdx, "connected", false);
            accounts.setProperty(accIdx, "authPending", false);
            accounts.setProperty(accIdx, "reauthRequired", false);
            accounts.setProperty(accIdx, "scopeLabel", "Not connected");
            scopeChanged(cid, "Not connected");
            connectionsUpdated();
            return true;
        }
        return false;
    }

    function setScope(connectorId, scopeLabel) {
        const cid = String(connectorId ?? "");
        const label = String(scopeLabel ?? "");
        const isPending = _isPendingScopeLabel(label);
        const isReauth = _isReauthScopeLabel(label);
        const isDisconnected = _isDisconnectedScopeLabel(label);
        const lists = [accounts, nativeApps, installedApps];
        for (let l = 0; l < lists.length; l++) {
            const m = lists[l];
            const idx = _findInModel(m, cid);
            if (idx >= 0) {
                m.setProperty(idx, "scopeLabel", label);
                m.setProperty(idx, "connected", !isDisconnected);
                m.setProperty(idx, "authPending", isPending);
                m.setProperty(idx, "reauthRequired", isReauth);
                scopeChanged(cid, label);
                connectionsUpdated();
                return true;
            }
        }
        return false;
    }

    function connectorById(connectorId) {
        const cid = String(connectorId ?? "");
        const lists = [accounts, nativeApps, installedApps];
        for (let l = 0; l < lists.length; l++) {
            const m = lists[l];
            const idx = _findInModel(m, cid);
            if (idx >= 0) {
                const row = m.get(idx);
                return {
                    connectorId: row.connectorId,
                    layer: row.layer,
                    icon: row.icon,
                    name: row.name,
                    subtitle: row.subtitle,
                    scopeLabel: row.scopeLabel,
                    connected: row.connected,
                    authPending: Boolean(row.authPending),
                    reauthRequired: Boolean(row.reauthRequired),
                    vaultBacked: row.vaultBacked
                };
            }
        }
        return null;
    }

    function clear() {
        nativeApps.clear();
        accounts.clear();
        installedApps.clear();
        connectionsUpdated();
    }
}
