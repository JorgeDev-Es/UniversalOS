import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import qs.modules.stratum as S

// Full-bleed live browser viewport stage hosting a single sleek 42px Antigravity-style
// S.TOriginLeaseBar, out-of-process 60fps Tacit.Web PageItem surface (mouse/wheel/keyboard/nav),
// CDP interactive fallback with wheel scroll, and graceful crash recovery.
// Zero QtWebEngine, zero KeyringStorage, zero secret bytes in QML.
Item {
    id: root

    property var store: null
    property string leaseId: ""
    property string tabId: ""
    property string allowedOrigin: ""
    property string pagePath: ""
    state: "active"                          // "active" | "your_turn" | "crashed" | "revoked"
    property bool vaultMatchAvailable: false
    property string vaultEntryId: ""
    property bool vaultFilled: false
    property string vaultError: ""
    property bool crossChannelLocked: true
    property bool yourTurnEdge: false
    property string pageHeading: ""
    property string pageSummary: ""
    property string crashCode: ""
    property bool enableLiveSurface: true
    property string screenshotPath: ""
    property int frameRev: 0
    property int viewportWidth: 1280
    property int viewportHeight: 800
    property string actionLabel: ""
    property string actionKind: ""
    property var cursorPoint: null
    property var targetRect: null
    property var actionLog: []
    property bool showStageControls: false
    property bool stageExpandable: false
    property bool stageExpanded: false
    property bool stageCanGoBack: false

    property var _livePageItem: null
    property bool _liveSurfaceFailed: false
    property bool _liveHasFrame: false
    property string _attachedTabId: ""
    property string _lastStoreUrl: ""
    property string _liveUrl: ""
    property bool _liveLoading: false
    property bool _liveCanGoBack: false
    property bool _liveCanGoForward: false
    property bool _findOpen: false
    property string _findQuery: ""
    property int _findMatchCount: 0
    property int _findActiveIndex: 0
    property bool _ctxMenuOpen: false
    property real _ctxMenuX: 0
    property real _ctxMenuY: 0
    property string _ctxLinkUrl: ""
    property string _ctxSelectionText: ""
    property bool _ctxHasEditable: false
    property bool _revokingSurface: false
    property string _liveYourTurnReason: ""
    property string _pendingFileDialogReqId: ""
    property string _pendingFileDialogMode: "open"
    property bool _jsDialogOpen: false
    property string _jsDialogReqId: ""
    property string _jsDialogType: "alert"
    property string _jsDialogOrigin: ""
    property string _jsDialogMessage: ""
    property string _jsDialogPromptText: ""
    property bool _jsDialogIsReload: false

    readonly property bool hasBrowserFocus: {
        if (root.activeFocus)
            return true;
        const w = root.Window.window;
        let p = w ? w.activeFocusItem : null;
        while (p) {
            if (p === root)
                return true;
            p = p.parent;
        }
        return false;
    }

    readonly property var lease: (root.store && root.store.activeBrowserLease && typeof root.store.activeBrowserLease === "object")
        ? root.store.activeBrowserLease
        : null
    readonly property string resolvedLeaseId: (lease && lease.leaseId) ? String(lease.leaseId) : root.leaseId
    readonly property string resolvedTabId: (lease && lease.tabId) ? String(lease.tabId) : root.tabId
    readonly property string resolvedAllowedOrigin: (lease && lease.allowedOrigin) ? String(lease.allowedOrigin) : root.allowedOrigin
    readonly property string resolvedPagePath: (lease && lease.pagePath) ? String(lease.pagePath) : root.pagePath
    readonly property string resolvedState: (lease && lease.state) ? String(lease.state) : root.state
    readonly property bool resolvedVaultMatchAvailable: lease ? Boolean(lease.vaultMatchAvailable) : root.vaultMatchAvailable
    readonly property string resolvedVaultEntryId: (lease && lease.vaultEntryId) ? String(lease.vaultEntryId) : root.vaultEntryId
    readonly property bool resolvedVaultFilled: lease ? Boolean(lease.vaultFilled) : root.vaultFilled
    readonly property string resolvedVaultError: (lease && lease.vaultError) ? String(lease.vaultError) : root.vaultError
    readonly property bool resolvedCrossChannelLocked: lease ? Boolean(lease.crossChannelLocked) : root.crossChannelLocked
    readonly property string resolvedReason: {
        if (lease) {
            const r = lease.yourTurnReason ?? lease.your_turn_reason ?? lease.reason ?? "";
            if (String(r).trim().length > 0)
                return String(r).trim();
        }
        return root._liveYourTurnReason;
    }
    readonly property string resolvedCrashCode: (lease && lease.crashCode) ? String(lease.crashCode) : root.crashCode
    readonly property bool resolvedYourTurnEdge: root.yourTurnEdge || root.resolvedState === "your_turn"
    readonly property bool liveSurfaceLoaded: root._livePageItem !== null
    readonly property string resolvedScreenshotPath: (lease && lease.screenshotPath) ? String(lease.screenshotPath) : root.screenshotPath
    readonly property int resolvedFrameRev: (lease && lease.frameRev !== undefined) ? Number(lease.frameRev) : root.frameRev
    readonly property int resolvedViewportWidth: (lease && Number(lease.viewportWidth) > 0) ? Number(lease.viewportWidth) : Math.max(1, root.viewportWidth)
    readonly property int resolvedViewportHeight: (lease && Number(lease.viewportHeight) > 0) ? Number(lease.viewportHeight) : Math.max(1, root.viewportHeight)
    readonly property string resolvedActionLabel: (lease && lease.actionLabel) ? String(lease.actionLabel) : root.actionLabel
    readonly property string resolvedActionKind: (lease && lease.actionKind) ? String(lease.actionKind) : root.actionKind
    readonly property var resolvedCursorPoint: (lease && lease.cursorPoint) ? lease.cursorPoint : root.cursorPoint
    readonly property var resolvedTargetRect: (lease && lease.targetRect) ? lease.targetRect : root.targetRect
    readonly property var resolvedActionLog: (lease && Array.isArray(lease.actionLog) && lease.actionLog.length > 0) ? lease.actionLog : (Array.isArray(root.actionLog) ? root.actionLog : [])
    // Use CDP screenshot fallback only when live 60fps CEF surface is unavailable/unpainted;
    // when CEF is live, Your turn and Take over stay on the shared 60fps CEF surface (zero JPEG downgrade).
    readonly property bool useCdpForYourTurn: root.resolvedState === "your_turn"
        && !(root.liveSurfaceLoaded && root._liveHasFrame)
        && root.resolvedScreenshotPath.length > 0
    readonly property bool showLiveCefSurface: root.liveSurfaceLoaded
        && root._liveHasFrame
        && !root.useCdpForYourTurn
        && root.resolvedState !== "crashed"
        && root.resolvedState !== "revoked"
    readonly property bool hasVisualFrame: root.resolvedScreenshotPath.length > 0
        && !root.showLiveCefSurface
        && root.resolvedState !== "crashed"
        && root.resolvedState !== "revoked"
        && viewportSlot.children.length === 2
    readonly property bool yourTurnInputEnabled: root.resolvedState === "your_turn"
        && !root.showLiveCefSurface
        && root.hasVisualFrame
    readonly property Item yourTurnInputItem: yourTurnInputScope
    readonly property string displayedUrl: (root.showLiveCefSurface && root._liveUrl.length > 0)
        ? root._liveUrl
        : root.resolvedPagePath

    default property alias viewportContent: viewportSlot.data

    signal fillVaultRequested()
    signal handBackRequested()
    signal takeOverRequested()
    signal reloadRequested()
    signal revokeLeaseConfirmed()
    signal openInBrowserRequested()
    signal toggleExpandedRequested()
    signal closeStageRequested()
    signal stageBackRequested()
    signal focusComposerRequested()

    property real _pendingWheelDx: 0
    property real _pendingWheelDy: 0
    property real _pendingWheelX: 0
    property real _pendingWheelY: 0
    property bool _agentOverlayAwake: false
    property bool _agentOverlayGlideReady: false

    function _hideAgentOverlayNow() {
        agentOverlayFadeTimer.stop();
        clickRippleAnim.stop();
        root._agentOverlayAwake = false;
        root._agentOverlayGlideReady = false;
    }

    function _pulseAgentOverlay() {
        if (root.resolvedState !== "active" || !(root.showLiveCefSurface || root.hasVisualFrame)) {
            root._hideAgentOverlayNow();
            return;
        }
        const hasRect = root.resolvedTargetRect !== null
            && root.resolvedTargetRect !== undefined
            && Number(root.resolvedTargetRect.w || 0) > 4
            && Number(root.resolvedTargetRect.h || 0) > 4;
        const hasCur = root.resolvedCursorPoint !== null
            && root.resolvedCursorPoint !== undefined
            && root.resolvedCursorPoint.x !== undefined
            && root.resolvedCursorPoint.y !== undefined;
        if (!hasRect && !hasCur)
            return;
        const wasAwake = root._agentOverlayAwake;
        root._agentOverlayAwake = true;
        agentOverlayFadeTimer.restart();
        if (!wasAwake) {
            root._agentOverlayGlideReady = false;
            Qt.callLater(() => {
                if (root._agentOverlayAwake && root.resolvedState === "active")
                    root._agentOverlayGlideReady = true;
            });
        } else {
            root._agentOverlayGlideReady = true;
        }
        if (!S.DS.reduceMotion && hasCur
                && (root.resolvedActionKind === "click" || root.resolvedActionKind === "type")) {
            clickRippleAnim.restart();
        }
    }

    function _focusLiveSurface() {
        const item = root._livePageItem;
        if (item && root.showLiveCefSurface && typeof item.forceActiveFocus === "function") {
            item.forceActiveFocus();
        }
    }

    implicitWidth: parent ? parent.width : 360
    implicitHeight: parent ? parent.height : 520

    function _initialLiveUrl() {
        const p = String(root.resolvedPagePath ?? "").trim();
        if (p.indexOf("http://") === 0 || p.indexOf("https://") === 0 || p.indexOf("tacit-app://") === 0)
            return p;
        const orig = String(root.resolvedAllowedOrigin ?? "").trim();
        if (orig.indexOf("http://") === 0 || orig.indexOf("https://") === 0)
            return orig;
        if (orig.length > 0 && orig.indexOf(" ") < 0)
            return "https://" + orig;
        return "";
    }

    function _normalizeComparableUrl(rawUrl) {
        let s = String(rawUrl ?? "").trim();
        if (s.length === 0)
            return "";
        const hashIdx = s.indexOf("#");
        if (hashIdx >= 0)
            s = s.slice(0, hashIdx);
        const m = /^([a-zA-Z][a-zA-Z0-9+.-]*):\/\/([^\/?#]+)([^?#]*)(\?.*)?$/.exec(s);
        if (!m)
            return s;
        const scheme = m[1].toLowerCase();
        let hostPort = m[2].toLowerCase();
        if (scheme === "https" && hostPort.endsWith(":443"))
            hostPort = hostPort.slice(0, -4);
        else if (scheme === "http" && hostPort.endsWith(":80"))
            hostPort = hostPort.slice(0, -3);
        let path = m[3] || "/";
        if (path.length > 1 && path.endsWith("/"))
            path = path.slice(0, -1);
        const query = m[4] || "";
        return scheme + "://" + hostPort + path + query;
    }

    function _destroyLiveSurface(skipDetach) {
        liveReconnectTimer.stop();
        root._cancelPendingDialogs();
        root._ctxMenuOpen = false;
        root._findOpen = false;
        root._liveYourTurnReason = "";
        const item = root._livePageItem;
        if (!item)
            return;
        if (!skipDetach) {
            try {
                if (typeof item["hideTab"] === "function")
                    item["hideTab"]();
                if (typeof item["detachTab"] === "function")
                    item["detachTab"]();
            } catch (e) {}
        }
        root._livePageItem = null;
        root._liveHasFrame = false;
        root._attachedTabId = "";
        root._lastStoreUrl = "";
        root._liveUrl = "";
        root._liveLoading = false;
        root._liveCanGoBack = false;
        root._liveCanGoForward = false;
        if (typeof item.destroy === "function")
            item.destroy();
    }

    function _handleLiveFrame(generation) {
        root._liveHasFrame = true;
        root._consumePendingVaultGrant();
    }

    function _handleLiveConnectedChanged() {
        const item = root._livePageItem;
        if (!item)
            return;
        const isConn = ("connected" in item) ? Boolean(item["connected"]) : false;
        if (isConn) {
            liveReconnectTimer.stop();
            root._attachedTabId = "";
            root._liveHasFrame = ("hasActiveTexture" in item) ? Boolean(item["hasActiveTexture"]) : false;
            root._syncLiveSurface();
            root._consumePendingVaultGrant();
        } else {
            root._liveHasFrame = false;
            root._attachedTabId = "";
            if (root.visible && root.enableLiveSurface && root.resolvedTabId.length > 0
                    && root.resolvedState !== "crashed" && root.resolvedState !== "revoked") {
                liveReconnectTimer.restart();
            }
        }
    }

    function _handleUserDetached(url) {
        const nextUrl = String(url ?? "").trim();
        if (nextUrl.length > 0)
            root._liveUrl = nextUrl;
        // Always notify store.takeOverWeb() even if yourTurnChanged flipped resolvedState milliseconds earlier
        if (root.store && typeof root.store.takeOverWeb === "function")
            root.store.takeOverWeb(root.resolvedLeaseId, root.resolvedTabId);
        else
            root.state = "your_turn";
        if (nextUrl.length > 0 && root.store && root.store.activeBrowserLease && typeof root.store.activeBrowserLease === "object") {
            root.store.activeBrowserLease = Object.assign({}, root.store.activeBrowserLease, {
                state: "your_turn",
                pagePath: nextUrl
            });
        }
    }

    function _handleLiveYourTurnChanged(isYourTurn) {
        const yt = Boolean(isYourTurn);
        if (root.resolvedState === "crashed" || root.resolvedState === "revoked")
            return;
        const targetState = yt ? "your_turn" : "active";
        if (root.resolvedState === targetState)
            return;
        if (root.store && root.store.activeBrowserLease && typeof root.store.activeBrowserLease === "object") {
            root.store.activeBrowserLease = Object.assign({}, root.store.activeBrowserLease, {
                state: targetState,
                yourTurnEdge: yt
            });
        } else {
            root.state = targetState;
        }
    }

    function _syncLiveContextMenuOpen() {
        const item = root._livePageItem;
        if (item && ("contextMenuOpen" in item)) {
            try { item["contextMenuOpen"] = root._ctxMenuOpen; } catch (e) {}
        }
    }

    function _syncLiveYourTurnReason() {
        const item = root._livePageItem;
        if (item && ("yourTurnReason" in item)) {
            try { root._liveYourTurnReason = String(item["yourTurnReason"] ?? "").trim(); } catch (e) {}
        }
    }

    function _urlToLocalPath(u) {
        let s = String(u ?? "").trim();
        if (s.indexOf("file://") === 0) {
            try {
                s = decodeURIComponent(s.slice(7));
            } catch (e) {
                s = s.slice(7);
            }
        }
        return s;
    }

    function _buildQtNameFilters(rawFilters) {
        const list = Array.isArray(rawFilters) ? rawFilters : [];
        const exts = [];
        const seen = {};
        function pushPattern(pat) {
            const clean = String(pat ?? "").trim();
            if (clean.length === 0 || seen[clean]) return;
            seen[clean] = true;
            exts.push(clean);
        }
        for (let i = 0; i < list.length; ++i) {
            const tok = String(list[i] ?? "").trim().toLowerCase();
            if (tok.length === 0) continue;
            if (tok.indexOf(".") === 0) {
                pushPattern("*" + tok);
            } else if (tok === "image/*") {
                pushPattern("*.png"); pushPattern("*.jpg"); pushPattern("*.jpeg"); pushPattern("*.webp"); pushPattern("*.gif");
            } else if (tok === "application/pdf") {
                pushPattern("*.pdf");
            } else if (tok === "text/plain" || tok === "text/*") {
                pushPattern("*.txt"); pushPattern("*.md"); pushPattern("*.csv");
            } else if (tok === "application/msword" || tok.indexOf("wordprocessingml") >= 0) {
                pushPattern("*.doc"); pushPattern("*.docx");
            } else if (tok.indexOf("*") >= 0) {
                pushPattern(tok);
            }
        }
        const out = [];
        if (exts.length > 0)
            out.push("Accepted files (" + exts.join(" ") + ")");
        out.push("All files (*)");
        return out;
    }

    function _replyFileDialog(reqId, paths) {
        const rid = String(reqId ?? "").trim();
        if (rid.length === 0)
            return;
        if (root._pendingFileDialogReqId === rid)
            root._pendingFileDialogReqId = "";
        const item = root._livePageItem;
        if (item && typeof item["replyFileDialog"] === "function") {
            try { item["replyFileDialog"](rid, Array.isArray(paths) ? paths : []); } catch (e) {}
        }
    }

    function _replyJsDialog(accepted) {
        if (!root._jsDialogOpen && root._jsDialogReqId.length === 0)
            return;
        const rid = root._jsDialogReqId;
        const txt = root._jsDialogType === "prompt" ? String(jsDialogPromptInput.text ?? "") : "";
        root._jsDialogOpen = false;
        root._jsDialogReqId = "";
        root._jsDialogMessage = "";
        root._jsDialogPromptText = "";
        const item = root._livePageItem;
        if (rid.length > 0 && item && typeof item["replyJsDialog"] === "function") {
            try { item["replyJsDialog"](rid, Boolean(accepted), txt); } catch (e) {}
        }
        root._focusLiveSurface();
    }

    function _cancelPendingDialogs() {
        if (root._pendingFileDialogReqId.length > 0) {
            const fid = root._pendingFileDialogReqId;
            root._pendingFileDialogReqId = "";
            try { nativeFileDialog.close(); } catch (e) {}
            try { nativeFolderDialog.close(); } catch (e) {}
            root._replyFileDialog(fid, []);
        }
        if (root._jsDialogOpen || root._jsDialogReqId.length > 0) {
            root._replyJsDialog(false);
        }
    }

    function _handleFileDialogRequested(dialogInfo) {
        if (!dialogInfo || typeof dialogInfo !== "object")
            return;
        const rid = String(dialogInfo.request_id ?? dialogInfo.requestId ?? "").trim();
        if (rid.length === 0)
            return;
        if (root._pendingFileDialogReqId.length > 0 && root._pendingFileDialogReqId !== rid)
            root._replyFileDialog(root._pendingFileDialogReqId, []);
        root._ctxMenuOpen = false;
        const mode = String(dialogInfo.mode ?? "open").toLowerCase();
        const title = String(dialogInfo.title ?? "").trim();
        const filters = dialogInfo.accept_filters ?? dialogInfo.acceptFilters ?? [];
        root._pendingFileDialogReqId = rid;
        root._pendingFileDialogMode = mode;
        if (mode === "open_folder") {
            nativeFolderDialog.title = title.length > 0 ? title : "Choose folder";
            nativeFolderDialog.open();
            return;
        }
        nativeFileDialog.title = title.length > 0
            ? title
            : (mode === "save" ? "Save file" : (mode === "open_multiple" ? "Choose files" : "Choose file"));
        nativeFileDialog.fileMode = mode === "save"
            ? FileDialog.SaveFile
            : (mode === "open_multiple" ? FileDialog.OpenFiles : FileDialog.OpenFile);
        nativeFileDialog.nameFilters = root._buildQtNameFilters(filters);
        nativeFileDialog.open();
    }

    function _handleJsDialogRequested(dialogInfo) {
        if (!dialogInfo || typeof dialogInfo !== "object")
            return;
        const rid = String(dialogInfo.request_id ?? dialogInfo.requestId ?? "").trim();
        if (rid.length === 0)
            return;
        if (root._jsDialogReqId.length > 0 && root._jsDialogReqId !== rid)
            root._replyJsDialog(false);
        root._ctxMenuOpen = false;
        root._jsDialogReqId = rid;
        root._jsDialogType = String(dialogInfo.dialog_type ?? dialogInfo.dialogType ?? "alert").toLowerCase();
        const rawOrigin = String(dialogInfo.origin_url ?? dialogInfo.originUrl ?? "").trim();
        const hostMatch = rawOrigin.match(/^(?:[a-zA-Z][a-zA-Z0-9+.-]*:\/\/)?([^\/?#]+)/);
        root._jsDialogOrigin = hostMatch ? hostMatch[1] : (root.resolvedAllowedOrigin || "This page");
        const msg = String(dialogInfo.message_text ?? dialogInfo.messageText ?? "");
        root._jsDialogIsReload = Boolean(dialogInfo.is_reload ?? dialogInfo.isReload ?? false);
        root._jsDialogMessage = msg.length > 0
            ? msg
            : (root._jsDialogType === "beforeunload"
                ? (root._jsDialogIsReload ? "Reload this page? Changes you made may not be saved." : "Leave this page? Changes you made may not be saved.")
                : "");
        root._jsDialogPromptText = String(dialogInfo.default_prompt_text ?? dialogInfo.defaultPromptText ?? "");
        jsDialogPromptInput.text = root._jsDialogPromptText;
        root._jsDialogOpen = true;
        Qt.callLater(() => {
            if (!root._jsDialogOpen) return;
            if (root._jsDialogType === "prompt") {
                jsDialogPromptInput.forceActiveFocus();
                jsDialogPromptInput.selectAll();
            } else {
                jsDialogModal.forceActiveFocus();
            }
        });
    }

    function _handleContextMenuRequested(menuInfo) {
        if (!root.showLiveCefSurface || !menuInfo || typeof menuInfo !== "object")
            return;
        root._ctxLinkUrl = String(menuInfo.link_url ?? menuInfo.linkUrl ?? "").trim();
        root._ctxSelectionText = String(menuInfo.selection_text ?? menuInfo.selectionText ?? "");
        root._ctxHasEditable = Boolean(menuInfo.is_editable ?? menuInfo.isEditable ?? false);
        root._ctxMenuX = Math.max(8, Math.min(Number(menuInfo.x || 0), Math.max(8, viewportFrame.width - 208)));
        root._ctxMenuY = Math.max(8, Math.min(Number(menuInfo.y || 0), Math.max(8, viewportFrame.height - (browserCtxMenu.implicitHeight + 8))));
        root._ctxMenuOpen = true;
        Qt.callLater(() => {
            if (root._ctxMenuOpen)
                browserCtxMenu.forceActiveFocus();
        });
    }

    function _handlePopupRequested(url, isOAuth, userGesture) {
        const u = String(url ?? "").trim();
        if (u.length === 0)
            return;
        if (Boolean(isOAuth) || Boolean(userGesture)) {
            if (root.store && typeof root.store.promoteWebToBrowser === "function")
                root.store.promoteWebToBrowser(root.resolvedTabId, u);
        }
    }

    function _closeContextMenu() {
        const wasFocused = browserCtxMenu.activeFocus;
        root._ctxMenuOpen = false;
        if (wasFocused)
            root._focusLiveSurface();
    }

    function _openFindBar() {
        if (!root.showLiveCefSurface)
            return;
        root._ctxMenuOpen = false;
        root._findOpen = true;
        Qt.callLater(() => {
            findInput.forceActiveFocus();
            findInput.selectAll();
        });
    }

    function _closeFindBar() {
        if (!root._findOpen)
            return;
        root._findOpen = false;
        root._findMatchCount = 0;
        root._findActiveIndex = 0;
        const item = root._livePageItem;
        if (item && typeof item["stopFind"] === "function") {
            try { item["stopFind"](true); } catch (e) {}
        }
        root._focusLiveSurface();
    }

    function _runFind(forward, findNext) {
        const q = String(root._findQuery ?? "");
        const item = root._livePageItem;
        if (!item)
            return;
        if (q.length === 0) {
            root._findMatchCount = 0;
            root._findActiveIndex = 0;
            if (typeof item["stopFind"] === "function") {
                try { item["stopFind"](true); } catch (e) {}
            }
            return;
        }
        if (typeof item["findInPage"] === "function") {
            try { item["findInPage"](q, Boolean(forward), false, Boolean(findNext)); } catch (e) {}
        }
    }

    function _handleFindResultUpdated(activeMatch, count) {
        root._findActiveIndex = Math.max(0, Number(activeMatch || 0));
        root._findMatchCount = Math.max(0, Number(count || 0));
    }

    function handleEscape() {
        if (root._jsDialogOpen) {
            root._replyJsDialog(false);
            return true;
        }
        if (root._ctxMenuOpen) {
            root._closeContextMenu();
            return true;
        }
        if (root._findOpen) {
            root._closeFindBar();
            return true;
        }
        return false;
    }

    function _ctxCopy() {
        root._closeContextMenu();
        if (root._ctxSelectionText.length > 0)
            Quickshell.clipboardText = root._ctxSelectionText;
        const item = root._livePageItem;
        if (item && typeof item["sendInput"] === "function") {
            try { item["sendInput"]({ type: "edit_cmd", cmd: "copy" }); } catch (e) {}
        }
        root._focusLiveSurface();
    }

    function _ctxPaste() {
        root._closeContextMenu();
        const txt = String(Quickshell.clipboardText ?? "");
        const item = root._livePageItem;
        if (item && typeof item["sendInput"] === "function") {
            try { item["sendInput"]({ type: "edit_cmd", cmd: "paste", text: txt }); } catch (e) {}
        }
        root._focusLiveSurface();
    }

    function _ctxCopyLink() {
        const url = root._ctxLinkUrl;
        root._closeContextMenu();
        if (url.length > 0)
            Quickshell.clipboardText = url;
        root._focusLiveSurface();
    }

    function _handleVaultFillCompleted(ok, filled, err) {
        const success = Boolean(ok);
        const didFill = Boolean(filled);
        const errMsg = String(err ?? "");
        if (root.store && typeof root.store.reportVaultFillResult === "function") {
            root.store.reportVaultFillResult(success, didFill, errMsg);
        } else {
            root.vaultFilled = success && didFill;
            root.vaultError = success ? "" : errMsg;
        }
    }

    function _clearStorePendingVaultGrant(grantId) {
        if (!root.store)
            return;
        if (typeof root.store.clearPendingVaultGrant === "function") {
            root.store.clearPendingVaultGrant(grantId);
        } else if ("pendingVaultGrant" in root.store && root.store.pendingVaultGrant) {
            const curGid = String(root.store.pendingVaultGrant.grantId ?? "");
            if (!grantId || curGid === String(grantId))
                root.store.pendingVaultGrant = null;
        }
    }

    function _consumePendingVaultGrant() {
        if (!root.store || !("pendingVaultGrant" in root.store) || !root.store.pendingVaultGrant)
            return false;
        const g = root.store.pendingVaultGrant;
        const ts = Number(g.ts ?? 0);
        if (ts > 0 && (Date.now() - ts) >= 60000) {
            root._clearStorePendingVaultGrant(String(g.grantId ?? ""));
            return false;
        }
        return root._consumeVaultFillGrant(g.grantId, g.origin, g.leaseId, g.tabId, true);
    }

    function _consumeVaultFillGrant(grantId, origin, leaseId, tabId, fromPending) {
        const gid = String(grantId ?? "").trim();
        const orig = String(origin ?? root.resolvedAllowedOrigin ?? "").trim();
        const tid = String(tabId ?? "").trim();
        const lid = String(leaseId ?? "").trim();
        if (gid.length === 0)
            return false;
        if (tid.length > 0 && root.resolvedTabId.length > 0 && tid !== root.resolvedTabId)
            return false;
        if (lid.length > 0 && root.resolvedLeaseId.length > 0 && lid !== root.resolvedLeaseId)
            return false;
        const item = root._livePageItem;
        if (item && root._attachedTabId.length > 0 && typeof item["consumeVaultFill"] === "function") {
            root._clearStorePendingVaultGrant(gid);
            try {
                item["consumeVaultFill"](gid, orig);
                return true;
            } catch (e) {}
            root._handleVaultFillCompleted(false, false, "Live page surface is not ready for sign-in autofill.");
            return false;
        }
        // Surface is still mounting/attaching: keep store.pendingVaultGrant alive so _syncLiveSurface consumes it on ready.
        if (root.enableLiveSurface && root.visible && !root._liveSurfaceFailed
                && root.resolvedState !== "crashed" && root.resolvedState !== "revoked") {
            if (root.store && "pendingVaultGrant" in root.store && !root.store.pendingVaultGrant) {
                root.store.pendingVaultGrant = {
                    grantId: gid,
                    origin: orig,
                    leaseId: lid,
                    tabId: tid,
                    ts: Date.now()
                };
            }
            if (!fromPending)
                root._syncLiveSurface();
            return false;
        }
        root._clearStorePendingVaultGrant(gid);
        root._handleVaultFillCompleted(false, false, "Live page surface is not ready for sign-in autofill.");
        return false;
    }

    function _syncLiveNavMeta() {
        const item = root._livePageItem;
        if (!item)
            return;
        try {
            if ("currentUrl" in item)
                root._liveUrl = String(item["currentUrl"] ?? "");
            if ("loading" in item)
                root._liveLoading = Boolean(item["loading"]);
            if ("canGoBack" in item)
                root._liveCanGoBack = Boolean(item["canGoBack"]);
            if ("canGoForward" in item)
                root._liveCanGoForward = Boolean(item["canGoForward"]);
        } catch (e) {}
    }

    function _handleLiveCrash(crashedTabId, status, code) {
        const tid = String(crashedTabId ?? root.resolvedTabId);
        const crashVal = String(code ?? status ?? "crashed");
        if (root.store && typeof root.store.dispatchEvent === "function") {
            root.store.dispatchEvent({
                ev: "renderer_crashed",
                tab_id: tid,
                status: status,
                code: crashVal
            });
        } else {
            root.crashCode = crashVal;
            root.state = "crashed";
        }
        root._destroyLiveSurface();
    }

    function _syncLiveSurface() {
        const wantLive = root.enableLiveSurface
            && root.visible
            && root.resolvedTabId.length > 0
            && root.resolvedState !== "crashed"
            && root.resolvedState !== "revoked"
            && viewportSlot.children.length === 2;

        if (!wantLive) {
            if (root._livePageItem && !root._revokingSurface) {
                if (!root.visible || root.resolvedState === "crashed" || root.resolvedState === "revoked")
                    root._destroyLiveSurface();
            }
            return;
        }

        if (!root._livePageItem && !root._liveSurfaceFailed) {
            let created = null;
            try {
                created = Qt.createQmlObject(
                    "import QtQuick; import Tacit.Web 1.0; PageItem { anchors.fill: parent }",
                    liveSurfaceHost,
                    "TacitWebPageItem"
                );
            } catch (e) {
                root._liveSurfaceFailed = true;
                created = null;
            }
            if (created) {
                const surfaceObj = created;
                root._livePageItem = surfaceObj;
                root._liveHasFrame = Boolean(surfaceObj["hasActiveTexture"]);
                const crashSig = surfaceObj["rendererCrashed"];
                if (crashSig && typeof crashSig.connect === "function")
                    crashSig.connect(root._handleLiveCrash);
                const frameSig = surfaceObj["frameReceived"];
                if (frameSig && typeof frameSig.connect === "function")
                    frameSig.connect(root._handleLiveFrame);
                const urlSig = surfaceObj["currentUrlChanged"];
                if (urlSig && typeof urlSig.connect === "function")
                    urlSig.connect(root._syncLiveNavMeta);
                const loadSig = surfaceObj["loadingChanged"];
                if (loadSig && typeof loadSig.connect === "function")
                    loadSig.connect(root._syncLiveNavMeta);
                const backSig = surfaceObj["canGoBackChanged"];
                if (backSig && typeof backSig.connect === "function")
                    backSig.connect(root._syncLiveNavMeta);
                const fwdSig = surfaceObj["canGoForwardChanged"];
                if (fwdSig && typeof fwdSig.connect === "function")
                    fwdSig.connect(root._syncLiveNavMeta);
                const connSig = surfaceObj["connectedChanged"];
                if (connSig && typeof connSig.connect === "function")
                    connSig.connect(root._handleLiveConnectedChanged);
                const vaultSig = surfaceObj["vaultFillCompleted"];
                if (vaultSig && typeof vaultSig.connect === "function")
                    vaultSig.connect(root._handleVaultFillCompleted);
                const detachSig = surfaceObj["userDetached"];
                if (detachSig && typeof detachSig.connect === "function")
                    detachSig.connect(root._handleUserDetached);
                const ytSig = surfaceObj["yourTurnChanged"];
                if (ytSig && typeof ytSig.connect === "function")
                    ytSig.connect(root._handleLiveYourTurnChanged);
                const ytReasonSig = surfaceObj["yourTurnReasonChanged"];
                if (ytReasonSig && typeof ytReasonSig.connect === "function")
                    ytReasonSig.connect(root._syncLiveYourTurnReason);
                const ctxSig = surfaceObj["contextMenuRequested"];
                if (ctxSig && typeof ctxSig.connect === "function")
                    ctxSig.connect(root._handleContextMenuRequested);
                const fdSig = surfaceObj["fileDialogRequested"];
                if (fdSig && typeof fdSig.connect === "function")
                    fdSig.connect(root._handleFileDialogRequested);
                const jsdSig = surfaceObj["jsDialogRequested"];
                if (jsdSig && typeof jsdSig.connect === "function")
                    jsdSig.connect(root._handleJsDialogRequested);
                const findSig = surfaceObj["findResultUpdated"];
                if (findSig && typeof findSig.connect === "function")
                    findSig.connect(root._handleFindResultUpdated);
                const popupSig = surfaceObj["popupRequested"];
                if (popupSig && typeof popupSig.connect === "function")
                    popupSig.connect(root._handlePopupRequested);
                const escSig = surfaceObj["escapeRequested"];
                if (escSig && typeof escSig.connect === "function")
                    escSig.connect(root.handleEscape);
                root._syncLiveContextMenuOpen();
            }
        }

        const item = root._livePageItem;
        const initUrl = root._initialLiveUrl();
        if (item && root._attachedTabId !== root.resolvedTabId) {
            if (initUrl.length > 0 || root.resolvedPagePath.length === 0) {
                root._attachedTabId = root.resolvedTabId;
                root._lastStoreUrl = initUrl;
                try {
                    if ("tabId" in item)
                        item["tabId"] = root.resolvedTabId;
                    if (typeof item["attachTab"] === "function")
                        item["attachTab"](root.resolvedTabId, initUrl);
                } catch (e) {}
            }
        } else if (item && initUrl.length > 0 && initUrl !== root._lastStoreUrl) {
            const liveCur = String(root._liveUrl ?? "").trim();
            const alreadyAtLiveUrl = root.showLiveCefSurface && liveCur.length > 0
                && (initUrl === liveCur
                    || root._normalizeComparableUrl(initUrl) === root._normalizeComparableUrl(liveCur));
            root._lastStoreUrl = initUrl;
            if (!alreadyAtLiveUrl) {
                try {
                    if (!root._liveHasFrame && typeof item["attachTab"] === "function")
                        item["attachTab"](root.resolvedTabId, initUrl);
                    else if (typeof item["syncUrl"] === "function")
                        item["syncUrl"](initUrl);
                } catch (e) {}
            }
        }
        if (item && root._attachedTabId.length > 0)
            root._consumePendingVaultGrant();
    }

    function _handleFillVault() {
        if (root.store && typeof root.store.authorizeVaultFill === "function") {
            root.store.authorizeVaultFill(
                root.resolvedVaultEntryId,
                root.resolvedTabId,
                root.resolvedLeaseId,
                root.resolvedAllowedOrigin
            );
        } else {
            root.vaultFilled = true;
        }
        root.fillVaultRequested();
    }

    function _handleHandBack() {
        if (root.store && typeof root.store.handBackWeb === "function")
            root.store.handBackWeb(root.resolvedLeaseId, root.resolvedTabId);
        else
            root.state = "active";
        root.handBackRequested();
    }

    function _handleTakeOver() {
        if (root.store && typeof root.store.takeOverWeb === "function")
            root.store.takeOverWeb(root.resolvedLeaseId, root.resolvedTabId);
        else
            root.state = "your_turn";
        root.takeOverRequested();
    }

    function _handleReload() {
        root._liveSurfaceFailed = false;
        const item = root._livePageItem;
        const liveActive = root.showLiveCefSurface
            && root.resolvedState !== "crashed"
            && root.resolvedState !== "revoked"
            && item !== null
            && typeof item["reload"] === "function";
        if (liveActive) {
            // Single unified path: broker reload_tab for an active live CEF tab (never race with CDP reload).
            try { item["reload"](); } catch (e) {}
        } else {
            if (root.store && typeof root.store.reloadWebTab === "function")
                root.store.reloadWebTab(root.resolvedTabId);
            else
                root.state = "active";
            root._syncLiveSurface();
        }
        root.reloadRequested();
    }

    function _handleBack() {
        const item = root._livePageItem;
        if (item && root.showLiveCefSurface && typeof item["goBack"] === "function") {
            try { item["goBack"](); } catch (e) {}
        } else if (root.store && typeof root.store.sendWebUserInput === "function") {
            root.store.sendWebUserInput("back", {
                state: root.resolvedState,
                lease_id: root.resolvedLeaseId,
                tab_id: root.resolvedTabId
            });
        }
    }

    function _handleForward() {
        const item = root._livePageItem;
        if (item && root.showLiveCefSurface && typeof item["goForward"] === "function") {
            try { item["goForward"](); } catch (e) {}
        } else if (root.store && typeof root.store.sendWebUserInput === "function") {
            root.store.sendWebUserInput("forward", {
                state: root.resolvedState,
                lease_id: root.resolvedLeaseId,
                tab_id: root.resolvedTabId
            });
        }
    }

    function _handleNavigate(url) {
        const target = String(url ?? "").trim();
        if (target.length === 0)
            return;
        const item = root._livePageItem;
        if (item && root.showLiveCefSurface && typeof item["navigate"] === "function") {
            try { item["navigate"](target); } catch (e) {}
        } else if (root.store && typeof root.store.sendWebUserInput === "function") {
            root.store.sendWebUserInput("navigate", {
                state: root.resolvedState,
                lease_id: root.resolvedLeaseId,
                tab_id: root.resolvedTabId,
                url: target
            });
        }
    }

    function _handleRevoke() {
        const item = root._livePageItem;
        root._revokingSurface = true;
        try {
            // Revoke the origin lease barrier BEFORE closing/tearing down the live tab.
            if (root.store && typeof root.store.revokeOriginLease === "function")
                root.store.revokeOriginLease(root.resolvedLeaseId);
            else
                root.state = "revoked";
            if (item && typeof item["closeTab"] === "function") {
                try { item["closeTab"](); } catch (e) {}
            }
        } finally {
            root._revokingSurface = false;
        }
        root._destroyLiveSurface(true);
        root.revokeLeaseConfirmed();
    }

    function _handleOpenInBrowser() {
        if (root.store && typeof root.store.promoteWebToBrowser === "function")
            root.store.promoteWebToBrowser(root.resolvedTabId, root.displayedUrl);
        root.openInBrowserRequested();
    }

    function _syncFrameImage() {
        const p = root.resolvedScreenshotPath;
        if (!p || p.length === 0) {
            liveFrameImg.source = "";
            return;
        }
        const uri = p.indexOf("file://") === 0 ? p : ("file://" + p);
        liveFrameImg.source = "";
        liveFrameImg.source = uri;
    }

    function mapCanvasPointToViewport(mx, my) {
        const vw = Math.max(1, root.resolvedViewportWidth);
        const vh = Math.max(1, root.resolvedViewportHeight);
        let vx = 0;
        let vy = 0;
        if (liveFrameImg.paintedWidth > 0 && liveFrameImg.paintedHeight > 0 && frameCanvas.scaleX > 0 && frameCanvas.scaleY > 0) {
            vx = Math.round((mx - frameCanvas.imgOffX) / frameCanvas.scaleX);
            vy = Math.round((my - frameCanvas.imgOffY) / frameCanvas.scaleY);
        } else {
            vx = Math.round((mx / Math.max(1, frameCanvas.width)) * vw);
            vy = Math.round((my / Math.max(1, frameCanvas.height)) * vh);
        }
        return {
            x: Math.max(0, Math.min(vw, vx)),
            y: Math.max(0, Math.min(vh, vy))
        };
    }

    function _mapQtKeyToCdpKey(qtKey) {
        switch (qtKey) {
        case Qt.Key_Return:
        case Qt.Key_Enter:      return "Enter";
        case Qt.Key_Backspace:  return "Backspace";
        case Qt.Key_Tab:
        case Qt.Key_Backtab:    return "Tab";
        case Qt.Key_Delete:     return "Delete";
        case Qt.Key_Left:       return "ArrowLeft";
        case Qt.Key_Right:      return "ArrowRight";
        case Qt.Key_Up:         return "ArrowUp";
        case Qt.Key_Down:       return "ArrowDown";
        case Qt.Key_Home:       return "Home";
        case Qt.Key_End:        return "End";
        case Qt.Key_PageUp:     return "PageUp";
        case Qt.Key_PageDown:   return "PageDown";
        default:                return "";
        }
    }

    function _dispatchWebUserInput(kind, extra) {
        if (!root.yourTurnInputEnabled && kind !== "scroll")
            return false;
        if (!root.store || typeof root.store.sendWebUserInput !== "function")
            return false;
        const payload = Object.assign({
            state: root.resolvedState,
            lease_id: root.resolvedLeaseId,
            tab_id: root.resolvedTabId
        }, (extra && typeof extra === "object") ? extra : ({}));
        // STRICT PRIVACY: never log typed text anywhere in QML or console.
        return root.store.sendWebUserInput(kind, payload);
    }

    Connections {
        target: root.store
        ignoreUnknownSignals: true

        function onVaultFillGrantReceived(grantId, origin, leaseId, tabId) {
            root._consumeVaultFillGrant(grantId, origin, leaseId, tabId);
        }
    }

    Component.onCompleted: {
        root._syncLiveSurface();
        root._syncFrameImage();
        root._pulseAgentOverlay();
    }
    Component.onDestruction: root._destroyLiveSurface()
    onVisibleChanged: root._syncLiveSurface()
    onResolvedTabIdChanged: {
        root._cancelPendingDialogs();
        root._hideAgentOverlayNow();
        root._syncLiveSurface();
    }
    onResolvedPagePathChanged: root._syncLiveSurface()
    onResolvedStateChanged: {
        root._syncLiveSurface();
        if (root.resolvedState !== "active")
            root._hideAgentOverlayNow();
        else
            root._pulseAgentOverlay();
    }
    onEnableLiveSurfaceChanged: root._syncLiveSurface()
    onShowLiveCefSurfaceChanged: {
        if (root.showLiveCefSurface && root.resolvedState === "active")
            root._pulseAgentOverlay();
    }
    onHasVisualFrameChanged: {
        if (root.hasVisualFrame && root.resolvedState === "active")
            root._pulseAgentOverlay();
    }
    onResolvedScreenshotPathChanged: root._syncFrameImage()
    onResolvedFrameRevChanged: {
        root._syncFrameImage();
        root._pulseAgentOverlay();
    }
    onResolvedActionLabelChanged: root._pulseAgentOverlay()
    onResolvedTargetRectChanged: root._pulseAgentOverlay()
    onResolvedCursorPointChanged: root._pulseAgentOverlay()

    Keys.onEscapePressed: event => {
        if (root.handleEscape())
            event.accepted = true;
    }

    Binding {
        target: root._livePageItem
        property: "contextMenuOpen"
        value: root._ctxMenuOpen
        when: root._livePageItem !== null && ("contextMenuOpen" in root._livePageItem)
        restoreMode: Binding.RestoreNone
    }

    Shortcut {
        sequence: "Ctrl+L"
        enabled: root.visible && root.resolvedState !== "revoked"
        onActivated: leaseBar.focusAddressBar()
    }

    Shortcut {
        sequence: "Ctrl+F"
        enabled: root.visible && root.showLiveCefSurface && root.hasBrowserFocus
        onActivated: root._openFindBar()
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.visible && (root._ctxMenuOpen || root._findOpen || root._jsDialogOpen)
        onActivated: root.handleEscape()
    }

    FileDialog {
        id: nativeFileDialog
        onAccepted: {
            const rid = root._pendingFileDialogReqId;
            const out = [];
            if (root._pendingFileDialogMode === "open_multiple" && selectedFiles && selectedFiles.length > 0) {
                for (let i = 0; i < selectedFiles.length; ++i) {
                    const p = root._urlToLocalPath(selectedFiles[i]);
                    if (p.length > 0) out.push(p);
                }
            } else {
                const p = root._urlToLocalPath(selectedFile);
                if (p.length > 0) out.push(p);
            }
            root._replyFileDialog(rid, out);
        }
        onRejected: root._replyFileDialog(root._pendingFileDialogReqId, [])
    }

    FolderDialog {
        id: nativeFolderDialog
        onAccepted: {
            const rid = root._pendingFileDialogReqId;
            const p = root._urlToLocalPath(selectedFolder);
            root._replyFileDialog(rid, p.length > 0 ? [p] : []);
        }
        onRejected: root._replyFileDialog(root._pendingFileDialogReqId, [])
    }

    Shortcut {
        sequence: "F6"
        enabled: root.visible
        onActivated: root.focusComposerRequested()
    }

    Timer {
        id: liveReconnectTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (!root.visible || !root.enableLiveSurface || root.resolvedTabId.length === 0
                    || root.resolvedState === "crashed" || root.resolvedState === "revoked")
                return;
            const item = root._livePageItem;
            if (!item) {
                root._syncLiveSurface();
                return;
            }
            const isConn = ("connected" in item) ? Boolean(item["connected"]) : false;
            if (isConn) {
                root._syncLiveSurface();
            } else {
                const initUrl = root._initialLiveUrl();
                if (typeof item["attachTab"] === "function") {
                    try { item["attachTab"](root.resolvedTabId, initUrl); } catch (e) {}
                }
                liveReconnectTimer.restart();
            }
        }
    }

    Timer {
        id: agentOverlayFadeTimer
        interval: 2600
        repeat: false
        onTriggered: {
            root._agentOverlayAwake = false;
            root._agentOverlayGlideReady = false;
        }
    }

    Timer {
        id: cdpWheelFlushTimer
        interval: 60
        repeat: false
        onTriggered: {
            const dx = Math.round(root._pendingWheelDx);
            const dy = Math.round(root._pendingWheelDy);
            const wx = root._pendingWheelX;
            const wy = root._pendingWheelY;
            root._pendingWheelDx = 0;
            root._pendingWheelDy = 0;
            if (dx !== 0 || dy !== 0) {
                const pt = root.mapCanvasPointToViewport(wx, wy);
                root._dispatchWebUserInput("scroll", { x: pt.x, y: pt.y, dx: dx, dy: dy });
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        S.TOriginLeaseBar {
            id: leaseBar
            Layout.fillWidth: true
            allowedOrigin: root.resolvedAllowedOrigin
            pagePath: root.displayedUrl
            state: root.resolvedState
            vaultMatchAvailable: root.resolvedVaultMatchAvailable
            vaultFilled: root.resolvedVaultFilled
            crossChannelLocked: root.resolvedCrossChannelLocked
            yourTurnReason: root.resolvedReason
            showInlineReload: false
            showNavControls: true
            showStageControls: root.showStageControls
            stageExpandable: root.stageExpandable
            stageExpanded: root.stageExpanded
            stageCanGoBack: root.stageCanGoBack
            canGoBack: root.showLiveCefSurface ? root._liveCanGoBack : root.hasVisualFrame
            canGoForward: root.showLiveCefSurface ? root._liveCanGoForward : root.hasVisualFrame
            loading: root._liveLoading
            openInBrowserTooltip: "Open in Browser"
            onFillVaultRequested: root._handleFillVault()
            onHandBackRequested: root._handleHandBack()
            onTakeOverRequested: root._handleTakeOver()
            onReloadRequested: root._handleReload()
            onBackRequested: root._handleBack()
            onForwardRequested: root._handleForward()
            onNavigateRequested: url => root._handleNavigate(url)
            onRevokeLeaseConfirmed: root._handleRevoke()
            onOpenInBrowserRequested: root._handleOpenInBrowser()
            onToggleExpandedRequested: root.toggleExpandedRequested()
            onCloseStageRequested: root.closeStageRequested()
            onStageBackRequested: root.stageBackRequested()
            onAddressBarReleased: root._focusLiveSurface()
        }

        S.TText {
            visible: root.resolvedVaultError.length > 0 && root.resolvedState === "your_turn"
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 4
            Layout.bottomMargin: 4
            text: root.resolvedVaultError
            textFormat: Text.PlainText
            role: "meta"
            size: 13
            wght: 480
            ink: "risk"
            wrapMode: Text.WordWrap
        }

        Item {
            id: viewportFrame
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Rectangle {
                anchors.fill: parent
                color: S.DS.washWell
            }

            // Real 60fps windowless CEF live surface (mouse hover/click, trackpad wheel scroll, keyboard).
            // Keep visible while attached so PageItem never sends hideTab() before its first OnPaint frame.
            Item {
                id: liveSurfaceHost
                anchors.fill: parent
                visible: root.liveSurfaceLoaded
                    && !root.useCdpForYourTurn
                    && root.resolvedState !== "crashed"
                    && root.resolvedState !== "revoked"
                opacity: root._liveHasFrame ? 1.0 : 0.0
            }

            // CDP visual canvas fallback (used before first CEF frame or during agent CDP Your turn)
            Item {
                id: visualBrowserViewport
                anchors.fill: parent
                visible: root.hasVisualFrame
                clip: true

                Item {
                    id: frameCanvas
                    anchors.fill: parent
                    clip: true

                    Image {
                        id: liveFrameImg
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        cache: false
                        asynchronous: true
                    }

                    readonly property real imgOffX: liveFrameImg.x + (liveFrameImg.width - liveFrameImg.paintedWidth) * 0.5
                    readonly property real imgOffY: liveFrameImg.y + (liveFrameImg.height - liveFrameImg.paintedHeight) * 0.5
                    readonly property real scaleX: liveFrameImg.paintedWidth > 0 ? (liveFrameImg.paintedWidth / Math.max(1, root.resolvedViewportWidth)) : 0
                    readonly property real scaleY: liveFrameImg.paintedHeight > 0 ? (liveFrameImg.paintedHeight / Math.max(1, root.resolvedViewportHeight)) : 0

                    // Coalesced wheel scroll handler for headless CDP fallback viewport
                    WheelHandler {
                        id: cdpWheelHandler
                        enabled: root.hasVisualFrame && root.yourTurnInputEnabled
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: wheel => {
                            const dy = -(wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : wheel.angleDelta.y * 2);
                            const dx = -(wheel.pixelDelta.x !== 0 ? wheel.pixelDelta.x : wheel.angleDelta.x * 2);
                            if (dy !== 0 || dx !== 0) {
                                root._pendingWheelDx += dx;
                                root._pendingWheelDy += dy;
                                root._pendingWheelX = point.position.x;
                                root._pendingWheelY = point.position.y;
                                if (!cdpWheelFlushTimer.running)
                                    cdpWheelFlushTimer.start();
                            }
                        }
                    }

                    FocusScope {
                        id: yourTurnInputScope
                        anchors.fill: parent
                        enabled: root.yourTurnInputEnabled
                        visible: root.yourTurnInputEnabled
                        activeFocusOnTab: enabled || activeFocus
                        z: 10

                        S.TFocusRing {
                            shown: yourTurnInputScope.activeFocus
                            corner: 0
                            outset: 0
                        }

                        onVisibleChanged: {
                            if (!visible && activeFocus && root.parent)
                                root.parent.forceActiveFocus();
                        }

                        MouseArea {
                            id: yourTurnClickArea
                            anchors.fill: parent
                            enabled: yourTurnInputScope.enabled
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onPressed: mouse => {
                                S.DS.markPointer();
                                yourTurnInputScope.forceActiveFocus();
                                const pt = root.mapCanvasPointToViewport(mouse.x, mouse.y);
                                root._dispatchWebUserInput("click", { x: pt.x, y: pt.y });
                            }
                        }

                        Keys.onPressed: event => {
                            if (!root.yourTurnInputEnabled)
                                return;
                            if (event.key === Qt.Key_Escape) {
                                event.accepted = false;
                                return;
                            }
                            const specialKey = root._mapQtKeyToCdpKey(event.key);
                            if (specialKey.length > 0) {
                                root._dispatchWebUserInput("key", { key: specialKey });
                                event.accepted = true;
                                return;
                            }
                            const blockedMods = Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier;
                            if ((event.modifiers & blockedMods) === 0 && event.text && event.text.length > 0) {
                                const ch = event.text;
                                const code = ch.charCodeAt(0);
                                if (code >= 0x20 && code !== 0x7f) {
                                    root._dispatchWebUserInput("type", { text: ch });
                                    event.accepted = true;
                                }
                            }
                        }
                    }
                }
            }

            // Unified non-interactive live agent cursor & target highlight overlay directly over
            // BOTH 60fps CEF (liveSurfaceHost) and CDP fallback (visualBrowserViewport).
            // Kept as a sibling of viewportSlot so viewportSlot.children.length === 2 holds.
            Item {
                id: agentVisualOverlay
                anchors.fill: parent
                enabled: false
                clip: true
                z: 18
                visible: root.resolvedState === "active"
                    && (root.showLiveCefSurface || root.hasVisualFrame)
                    && (root._agentOverlayAwake || opacity > 0.01)
                opacity: (root.resolvedState === "active" && root._agentOverlayAwake) ? 1.0 : 0.0

                Behavior on opacity {
                    enabled: !S.DS.reduceMotion && root.resolvedState === "active"
                    NumberAnimation {
                        duration: S.DS.dur(260)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: S.DS.easeArrive
                    }
                }

                readonly property color accentInk: S.DS.accent
                readonly property bool useLiveMap: root.showLiveCefSurface
                readonly property real offX: useLiveMap ? 0 : frameCanvas.imgOffX
                readonly property real offY: useLiveMap ? 0 : frameCanvas.imgOffY
                readonly property real mapScaleX: useLiveMap
                    ? (liveSurfaceHost.width / Math.max(1, root.resolvedViewportWidth))
                    : frameCanvas.scaleX
                readonly property real mapScaleY: useLiveMap
                    ? (liveSurfaceHost.height / Math.max(1, root.resolvedViewportHeight))
                    : frameCanvas.scaleY
                readonly property bool surfaceReady: useLiveMap
                    ? (liveSurfaceHost.width > 0 && liveSurfaceHost.height > 0)
                    : (liveFrameImg.paintedWidth > 0 && liveFrameImg.paintedHeight > 0)
                readonly property bool hasValidRect: surfaceReady
                    && mapScaleX > 0 && mapScaleY > 0
                    && root.resolvedTargetRect !== null
                    && root.resolvedTargetRect !== undefined
                    && Number(root.resolvedTargetRect.w || 0) > 4
                    && Number(root.resolvedTargetRect.h || 0) > 4
                readonly property bool hasValidCursor: surfaceReady
                    && mapScaleX > 0 && mapScaleY > 0
                    && root.resolvedCursorPoint !== null
                    && root.resolvedCursorPoint !== undefined
                    && root.resolvedCursorPoint.x !== undefined
                    && root.resolvedCursorPoint.y !== undefined
                readonly property real mappedCursorX: hasValidCursor
                    ? (offX + Number(root.resolvedCursorPoint.x) * mapScaleX)
                    : 0
                readonly property real mappedCursorY: hasValidCursor
                    ? (offY + Number(root.resolvedCursorPoint.y) * mapScaleY)
                    : 0

                Rectangle {
                    id: targetBox
                    visible: agentVisualOverlay.hasValidRect
                    x: agentVisualOverlay.hasValidRect
                        ? Math.round(agentVisualOverlay.offX + Number(root.resolvedTargetRect.x) * agentVisualOverlay.mapScaleX) - 3
                        : 0
                    y: agentVisualOverlay.hasValidRect
                        ? Math.round(agentVisualOverlay.offY + Number(root.resolvedTargetRect.y) * agentVisualOverlay.mapScaleY) - 3
                        : 0
                    width: agentVisualOverlay.hasValidRect
                        ? Math.max(16, Math.round(Number(root.resolvedTargetRect.w) * agentVisualOverlay.mapScaleX) + 6)
                        : 0
                    height: agentVisualOverlay.hasValidRect
                        ? Math.max(16, Math.round(Number(root.resolvedTargetRect.h) * agentVisualOverlay.mapScaleY) + 6)
                        : 0
                    radius: 6
                    color: Qt.alpha(agentVisualOverlay.accentInk, 0.18)

                    Behavior on x {
                        enabled: !S.DS.reduceMotion && root._agentOverlayGlideReady
                        NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                    Behavior on y {
                        enabled: !S.DS.reduceMotion && root._agentOverlayGlideReady
                        NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                    Behavior on width {
                        enabled: !S.DS.reduceMotion && root._agentOverlayGlideReady
                        NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                    Behavior on height {
                        enabled: !S.DS.reduceMotion && root._agentOverlayGlideReady
                        NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                }

                Item {
                    id: cursorIndicator
                    visible: agentVisualOverlay.hasValidCursor
                    width: 0
                    height: 0
                    x: Math.round(agentVisualOverlay.mappedCursorX)
                    y: Math.round(agentVisualOverlay.mappedCursorY)

                    Behavior on x {
                        enabled: !S.DS.reduceMotion && root._agentOverlayGlideReady
                        NumberAnimation { duration: S.DS.dur(220); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                    Behavior on y {
                        enabled: !S.DS.reduceMotion && root._agentOverlayGlideReady
                        NumberAnimation { duration: S.DS.dur(220); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }

                    Rectangle {
                        id: clickRippleRing
                        anchors.centerIn: parent
                        width: 24
                        height: 24
                        radius: 12
                        color: Qt.alpha(agentVisualOverlay.accentInk, 0.34)
                        scale: 0.55
                        opacity: 0.0
                    }

                    Rectangle {
                        id: cursorHalo
                        anchors.centerIn: parent
                        width: 22
                        height: 22
                        radius: 11
                        color: Qt.alpha(agentVisualOverlay.accentInk, 0.28)
                    }

                    Rectangle {
                        id: cursorDotBackdrop
                        anchors.centerIn: parent
                        width: 14
                        height: 14
                        radius: 7
                        color: Qt.rgba(0.08, 0.07, 0.07, 0.88)

                        Rectangle {
                            id: cursorDot
                            anchors.centerIn: parent
                            width: 10
                            height: 10
                            radius: 5
                            color: agentVisualOverlay.accentInk
                        }
                    }

                    ParallelAnimation {
                        id: clickRippleAnim
                        running: false

                        NumberAnimation {
                            target: clickRippleRing
                            property: "scale"
                            from: 0.55
                            to: 1.95
                            duration: S.DS.dur(380)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                        NumberAnimation {
                            target: clickRippleRing
                            property: "opacity"
                            from: 0.78
                            to: 0.0
                            duration: S.DS.dur(380)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                    }
                }
            }

            // Quiet floating bottom-left action status pill (hidden during your_turn where leaseBar shows the single privacy strip)
            Item {
                id: floatingActionPill
                visible: root.resolvedActionLabel.length > 0
                    && (root.showLiveCefSurface || root.hasVisualFrame)
                    && root.resolvedState !== "revoked"
                    && root.resolvedState !== "your_turn"
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.leftMargin: 10
                anchors.bottomMargin: 10
                z: 20
                height: 28
                width: Math.min(
                    Math.max(48, parent.width - 20),
                    Math.ceil(Math.max(
                        actionPillRow.implicitWidth,
                        actionPillGlyph.implicitWidth + actionPillRow.spacing + Math.max(actionPillMetrics.advanceWidth, actionPillMetrics.width)
                    )) + 24
                )

                TextMetrics {
                    id: actionPillMetrics
                    font: actionPillText.font
                    text: root.resolvedActionLabel
                }

                S.MaterialSurface {
                    anchors.fill: parent
                    role: 3
                    radius: 14
                    fillColor: Qt.alpha(S.DS.baseWarm, 0.94)
                    edgeColor: "transparent"
                    shadowStrength: 0.28
                }

                RowLayout {
                    id: actionPillRow
                    anchors.fill: parent
                    anchors.leftMargin: 9
                    anchors.rightMargin: 10
                    spacing: 6

                    S.TGlyph {
                        id: actionPillGlyph
                        text: root.resolvedState === "your_turn"
                            ? "pan_tool"
                            : (root.resolvedActionKind === "click" ? "touch_app"
                                : (root.resolvedActionKind === "type" ? "keyboard"
                                    : (root.resolvedActionKind === "scroll" ? "swap_vert"
                                        : (root.resolvedActionKind === "reload" ? "refresh" : "language"))))
                        size: 13
                        ink: root.resolvedState === "your_turn" ? "attention" : "accent"
                    }

                    S.TText {
                        id: actionPillText
                        Layout.fillWidth: true
                        text: root.resolvedActionLabel
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 500
                        ink: "main"
                        elide: Text.ElideRight
                    }
                }
            }

            Item {
                id: viewportSlot
                anchors.fill: parent
                clip: true

                Flickable {
                    id: readerFlick
                    visible: viewportSlot.children.length === 2
                        && !root.showLiveCefSurface
                        && !root.hasVisualFrame
                        && root.resolvedState === "active"
                        && root.pageSummary.length > 0
                    anchors.fill: parent
                    anchors.margins: 18
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    contentWidth: width
                    contentHeight: readerCol.implicitHeight + 16

                    ColumnLayout {
                        id: readerCol
                        width: readerFlick.width
                        spacing: 10

                        S.TText {
                            Layout.fillWidth: true
                            text: root.pageHeading.length > 0 ? root.pageHeading : (root.resolvedAllowedOrigin || "Web page")
                            textFormat: Text.PlainText
                            role: "section"
                            size: 16
                            wght: 600
                            ink: "main"
                            wrapMode: Text.WordWrap
                        }

                        S.TText {
                            visible: root.resolvedPagePath.length > 0
                            Layout.fillWidth: true
                            text: root.resolvedPagePath
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 440
                            ink: "meta"
                            elide: Text.ElideMiddle
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: root.pageSummary
                            textFormat: Text.PlainText
                            role: "row"
                            size: 13
                            wght: 430
                            ink: "sec"
                            wrapMode: Text.WordWrap
                            lineHeight: 1.5
                        }
                    }
                }

                ColumnLayout {
                    visible: viewportSlot.children.length === 2
                        && !readerFlick.visible
                        && !root.hasVisualFrame
                        && (!root.showLiveCefSurface
                            || root.resolvedState === "crashed"
                            || root.resolvedState === "revoked")
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 36, 300)
                    spacing: 12

                    S.TGlyph {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.resolvedState === "crashed" ? "error_outline"
                            : root.resolvedState === "revoked" ? "block"
                            : root.resolvedState === "your_turn" ? "shield"
                            : "language"
                        size: 28
                        ink: root.resolvedState === "crashed" ? "risk"
                           : root.resolvedState === "your_turn" ? "attention"
                           : "meta"
                    }

                    S.TText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: root.resolvedState === "crashed"
                            ? "This page stopped responding"
                            : root.resolvedState === "revoked"
                                ? "Site access ended"
                                : root.pageHeading.length > 0
                                    ? root.pageHeading
                                    : root.resolvedState === "your_turn"
                                        ? "Finish sign-in directly on this page"
                                        : ("Connected to " + (root.resolvedAllowedOrigin || "site"))
                        textFormat: Text.PlainText
                        role: "section"
                        size: 15
                        wght: 560
                        ink: "main"
                        wrapMode: Text.WordWrap
                    }

                    S.TText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: root.resolvedState === "crashed"
                            ? "Reload to reopen this page. Your other work is unaffected."
                            : root.resolvedState === "revoked"
                                ? "The page closed cleanly and access has been removed."
                                : root.pageSummary.length > 0
                                    ? root.pageSummary
                                    : root.resolvedState === "your_turn"
                                        ? (root.resolvedVaultFilled
                                            ? "Saved sign-in filled. Complete any check and hand back when ready."
                                            : (root.resolvedReason.length > 0
                                                ? root.resolvedReason
                                                : "Your sign-in details and sign-in codes stay hidden from the assistant."))
                                        : "Site access is limited to this website while active."
                        textFormat: Text.PlainText
                        role: "row"
                        size: 13
                        wght: 430
                        ink: "sec"
                        wrapMode: Text.WordWrap
                        lineHeight: 1.45
                    }

                    S.TButton {
                        visible: root.resolvedState === "crashed"
                        Layout.alignment: Qt.AlignHCenter
                        variant: "primary"
                        icon: "refresh"
                        text: "Reload"
                        onClicked: root._handleReload()
                    }
                }
            }

            // Sleek Stratum Ctrl+F Find-in-Page overlay pill (sibling of viewportSlot to preserve children count)
            Item {
                id: findBarOverlay
                visible: root._findOpen && root.showLiveCefSurface
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 10
                anchors.rightMargin: 12
                z: 35
                width: Math.min(340, parent.width - 24)
                height: 36

                Keys.onEscapePressed: event => {
                    root._closeFindBar();
                    event.accepted = true;
                }

                S.MaterialSurface {
                    anchors.fill: parent
                    role: 3
                    radius: S.DS.rControl
                    fillColor: S.DS.bgElevated
                    edgeColor: "transparent"
                    shadowStrength: 0.7
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 4

                    S.TGlyph {
                        text: "search"
                        size: 15
                        ink: "meta"
                    }

                    TextInput {
                        id: findInput
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        renderType: Text.NativeRendering
                        text: root._findQuery
                        color: S.DS.inkMain
                        selectionColor: Qt.alpha(S.DS.accent, 0.35)
                        selectedTextColor: S.DS.inkMain
                        font.family: S.DS.fontMain
                        font.pixelSize: 13
                        clip: true
                        selectByMouse: true
                        onTextChanged: {
                            root._findQuery = text;
                            root._runFind(true, false);
                        }
                        Keys.onReturnPressed: event => {
                            const backward = (event.modifiers & Qt.ShiftModifier) !== 0;
                            root._runFind(!backward, true);
                            event.accepted = true;
                        }
                        Keys.onEnterPressed: event => {
                            const backward = (event.modifiers & Qt.ShiftModifier) !== 0;
                            root._runFind(!backward, true);
                            event.accepted = true;
                        }
                        Keys.onEscapePressed: event => {
                            root._closeFindBar();
                            event.accepted = true;
                        }

                        S.TText {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: findInput.text.length === 0
                            text: "Find in page…"
                            role: "meta"
                            size: 13
                            wght: 430
                            ink: "faint"
                        }
                    }

                    S.TText {
                        visible: root._findQuery.length > 0
                        text: root._findMatchCount > 0
                            ? (root._findActiveIndex + " / " + root._findMatchCount)
                            : "0 / 0"
                        role: "meta"
                        size: 13
                        wght: 500
                        ink: root._findMatchCount > 0 ? "sec" : "meta"
                    }

                    S.TButton {
                        icon: "keyboard_arrow_up"
                        variant: "word"
                        compact: true
                        enabled: root._findQuery.length > 0
                        tooltip: "Previous match"
                        onClicked: root._runFind(false, true)
                    }

                    S.TButton {
                        icon: "keyboard_arrow_down"
                        variant: "word"
                        compact: true
                        enabled: root._findQuery.length > 0
                        tooltip: "Next match"
                        onClicked: root._runFind(true, true)
                    }

                    S.TButton {
                        icon: "close"
                        variant: "word"
                        compact: true
                        tooltip: "Close find"
                        onClicked: root._closeFindBar()
                    }
                }
            }

            // Click-outside dismiss scrim for right-click browser context menu
            MouseArea {
                visible: root._ctxMenuOpen
                anchors.fill: parent
                z: 39
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: {
                    S.DS.markPointer();
                    root._closeContextMenu();
                }
            }

            // Sleek Stratum right-click context menu overlay (sibling of viewportSlot)
            Item {
                id: browserCtxMenu
                visible: root._ctxMenuOpen && root.showLiveCefSurface
                x: root._ctxMenuX
                y: Math.max(8, Math.min(root._ctxMenuY, Math.max(8, viewportFrame.height - (implicitHeight + 8))))
                z: 40
                width: 200
                implicitHeight: ctxCol.implicitHeight + 12
                height: implicitHeight

                Keys.onEscapePressed: event => {
                    if (root._ctxMenuOpen) {
                        root._closeContextMenu();
                        event.accepted = true;
                    }
                }

                S.MaterialSurface {
                    anchors.fill: parent
                    role: 4
                    radius: S.DS.rCard
                    fillColor: S.DS.bgElevated
                    edgeColor: "transparent"
                    shadowStrength: 0.9
                }

                ColumnLayout {
                    id: ctxCol
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 6; rightMargin: 6 }
                    spacing: 2

                    Repeater {
                        model: {
                            const items = [];
                            if (root._ctxSelectionText.length > 0)
                                items.push({ id: "copy", icon: "content_copy", label: "Copy", enabled: true });
                            if (root._ctxHasEditable)
                                items.push({ id: "paste", icon: "content_paste", label: "Paste", enabled: true });
                            if (root._ctxLinkUrl.length > 0)
                                items.push({ id: "copy_link", icon: "link", label: "Copy link", enabled: true });
                            items.push({ id: "back", icon: "arrow_back", label: "Back", enabled: root._liveCanGoBack });
                            items.push({ id: "forward", icon: "arrow_forward", label: "Forward", enabled: root._liveCanGoForward });
                            items.push({ id: "reload", icon: "refresh", label: "Reload", enabled: true });
                            items.push({ id: "find", icon: "search", label: "Find in page", enabled: true });
                            items.push({ id: "open_ext", icon: "open_in_new", label: "Open in Browser", enabled: true });
                            return items;
                        }
                        delegate: S.TButton {
                            required property var modelData
                            Layout.fillWidth: true
                            compact: true
                            variant: "subtle"
                            icon: modelData.icon
                            text: modelData.label
                            enabled: modelData.enabled
                            onClicked: {
                                const act = modelData.id;
                                if (act === "copy") root._ctxCopy();
                                else if (act === "paste") root._ctxPaste();
                                else if (act === "copy_link") root._ctxCopyLink();
                                else if (act === "back") { root._closeContextMenu(); root._handleBack(); }
                                else if (act === "forward") { root._closeContextMenu(); root._handleForward(); }
                                else if (act === "reload") { root._closeContextMenu(); root._handleReload(); }
                                else if (act === "find") { root._closeContextMenu(); root._openFindBar(); }
                                else if (act === "open_ext") { root._closeContextMenu(); root._handleOpenInBrowser(); }
                            }
                        }
                    }
                }
            }

            // Inline Matte Stratum JS Dialog modal (alert / confirm / prompt / beforeunload)
            Item {
                id: jsDialogOverlay
                visible: root._jsDialogOpen
                anchors.fill: parent
                z: 45

                Rectangle {
                    anchors.fill: parent
                    color: Qt.rgba(0, 0, 0, 0.48)
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                FocusScope {
                    id: jsDialogModal
                    anchors.centerIn: parent
                    width: Math.min(380, Math.max(240, parent.width - 36))
                    height: jsDialogCol.implicitHeight + 28

                    Keys.onEscapePressed: event => {
                        root._replyJsDialog(false);
                        event.accepted = true;
                    }
                    Keys.onReturnPressed: event => {
                        root._replyJsDialog(true);
                        event.accepted = true;
                    }
                    Keys.onEnterPressed: event => {
                        root._replyJsDialog(true);
                        event.accepted = true;
                    }

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 4
                        radius: S.DS.rCard
                        fillColor: S.DS.bgElevated
                        edgeColor: "transparent"
                        shadowStrength: 0.9
                    }

                    ColumnLayout {
                        id: jsDialogCol
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            leftMargin: 16
                            rightMargin: 16
                        }
                        spacing: 12

                        S.TText {
                            Layout.fillWidth: true
                            text: root._jsDialogType === "beforeunload"
                                ? (root._jsDialogIsReload ? "Reload page?" : "Leave page?")
                                : (root._jsDialogOrigin.length > 0 ? (root._jsDialogOrigin + " says") : "Page message")
                            textFormat: Text.PlainText
                            role: "section"
                            size: 14
                            wght: 600
                            ink: "main"
                            elide: Text.ElideRight
                        }

                        Flickable {
                            visible: root._jsDialogMessage.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(180, jsDialogMsgText.implicitHeight)
                            contentWidth: width
                            contentHeight: jsDialogMsgText.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            S.TText {
                                id: jsDialogMsgText
                                width: parent.width
                                text: root._jsDialogMessage
                                textFormat: Text.PlainText
                                role: "row"
                                size: 13
                                wght: 430
                                ink: "sec"
                                wrapMode: Text.WordWrap
                                lineHeight: 1.45
                            }
                        }

                        Item {
                            visible: root._jsDialogType === "prompt"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34

                            Rectangle {
                                anchors.fill: parent
                                radius: S.DS.rControl
                                color: jsDialogPromptInput.activeFocus ? S.DS.washSubtle : S.DS.washTray
                                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }

                            S.TFocusRing {
                                shown: jsDialogPromptInput.activeFocus
                                corner: S.DS.rControl
                            }

                            TextInput {
                                id: jsDialogPromptInput
                                anchors {
                                    fill: parent
                                    leftMargin: 10
                                    rightMargin: 10
                                }
                                verticalAlignment: TextInput.AlignVCenter
                                renderType: Text.NativeRendering
                                color: S.DS.inkMain
                                selectionColor: Qt.alpha(S.DS.accent, 0.35)
                                selectedTextColor: S.DS.inkMain
                                font.family: S.DS.fontMain
                                font.pixelSize: 13
                                clip: true
                                selectByMouse: true
                                Keys.onReturnPressed: event => {
                                    root._replyJsDialog(true);
                                    event.accepted = true;
                                }
                                Keys.onEnterPressed: event => {
                                    root._replyJsDialog(true);
                                    event.accepted = true;
                                }
                                Keys.onEscapePressed: event => {
                                    root._replyJsDialog(false);
                                    event.accepted = true;
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Item { Layout.fillWidth: true }

                            S.TButton {
                                visible: root._jsDialogType !== "alert"
                                variant: "subtle"
                                compact: true
                                text: root._jsDialogType === "beforeunload" ? "Stay" : "Cancel"
                                onClicked: root._replyJsDialog(false)
                            }

                            S.TButton {
                                variant: "primary"
                                compact: true
                                text: root._jsDialogType === "beforeunload"
                                    ? (root._jsDialogIsReload ? "Reload" : "Leave")
                                    : "OK"
                                onClicked: root._replyJsDialog(true)
                            }
                        }
                    }
                }
            }
        }
    }
}
