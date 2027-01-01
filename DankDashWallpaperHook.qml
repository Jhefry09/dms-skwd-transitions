import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets as DCommon

Item {
    id: hookRoot
    visible: false
    width: 0
    height: 0

    property bool hookEnabled: true
    property bool buttonsEnabled: true
    property var videoBridgeSourceById: ({})
    signal openDownloaderRequested(string screenName)
    signal openSettingsRequested
    signal wallpaperManagerOpened
    signal resolveVideoBridgeRequested(string videoId, string screenName)

    property var _injectedObjects: []
    property int _retryCount: 0
    readonly property int maxRetries: 25
    property bool _wasWallpaperManagerOpen: false
    property real _lastTriggerMs: 0

    readonly property var dashPopout: (typeof PopoutService !== "undefined") ? PopoutService.dankDashPopout : null
    readonly property var islandRouter: (typeof PopoutService !== "undefined") ? PopoutService.dankIslandRouter : null
    readonly property var islandHosts: {
        const router = hookRoot.islandRouter;
        if (!router)
            return [];
        // Touch hostSlots and freeIslandKeys so monitor/layout changes re-evaluate the host list.
        const _slots = router.hostSlots;
        try {
            if (typeof ShellLayout !== "undefined") {
                const _free = ShellLayout.freeIslandKeys;
            }
        } catch (e) {
        }
        try {
            if (typeof router.hosts === "function")
                return router.hosts() || [];
        } catch (e) {
        }
        return [];
    }

    onHookEnabledChanged: {
        if (!hookEnabled) {
            retryTimer.stop();
            cleanup();
        } else {
            scheduleInspect();
        }
    }

    onButtonsEnabledChanged: {
        if (!hookEnabled)
            return;
        cleanup();
        scheduleInspect();
    }

    function stripFileScheme(path) {
        if (!path)
            return "";
        const s = String(path);
        return s.startsWith("file://") ? s.substring(7) : s;
    }

    function extractVideoBridgeId(path) {
        let clean = stripFileScheme(path);
        if (!clean)
            return "";
        try {
            clean = decodeURIComponent(clean);
        } catch (e) {
        }
        const match = clean.match(/(?:^|\/)(?:vid-([0-9a-f]{8,16})|.+ \[vid-([0-9a-f]{8,16})\])\.(?:jpg|jpeg|png|webp)$/i);
        const id = match ? (match[1] || match[2] || "") : "";
        return id ? id.toLowerCase() : "";
    }

    onDashPopoutChanged: {
        syncWallpaperManagerState();
        scheduleInspect();
    }
    onIslandRouterChanged: {
        syncWallpaperManagerState();
        scheduleInspect();
    }
    onIslandHostsChanged: {
        syncWallpaperManagerState();
        scheduleInspect();
    }

    Component.onCompleted: {
        _wasWallpaperManagerOpen = isWallpaperManagerOpen();
        scheduleInspect();
    }
    Component.onDestruction: cleanup()

    function isWallpaperManagerOpen() {
        const popout = hookRoot.dashPopout;
        if (popout) {
            try {
                if (popout.dashVisible && popout.activeTabId === "wallpaper")
                    return true;
            } catch (e) {
            }
        }
        const hosts = hookRoot.islandHosts;
        for (let i = 0; i < hosts.length; i++) {
            const host = hosts[i];
            if (!host)
                continue;
            try {
                const ctrl = host.islandController;
                if (ctrl && ctrl.expanded && ctrl.activeActivity === "wallpaper")
                    return true;
            } catch (e) {
            }
        }
        return false;
    }

    function syncWallpaperManagerState() {
        const nowOpen = isWallpaperManagerOpen();
        if (nowOpen && !_wasWallpaperManagerOpen && (Date.now() - _lastTriggerMs > 400)) {
            hookRoot.wallpaperManagerOpened();
        }
        _wasWallpaperManagerOpen = nowOpen;
    }

    function trackInjected(obj) {
        if (!obj)
            return;
        const next = _injectedObjects.filter(o => !!o);
        next.push(obj);
        _injectedObjects = next;
        try {
            obj.Component.destruction.connect(() => {
                if (!hookRoot)
                    return;
                hookRoot._injectedObjects = hookRoot._injectedObjects.filter(o => !!o && o !== obj);
            });
        } catch (e) {
        }
    }

    function collapseDash(sourceKind, islandHost) {
        if (sourceKind === "island") {
            try {
                if (islandHost && islandHost.islandController && typeof islandHost.islandController.requestCollapse === "function") {
                    islandHost.islandController.requestCollapse();
                } else if (hookRoot.islandRouter && typeof hookRoot.islandRouter.closeDash === "function") {
                    hookRoot.islandRouter.closeDash();
                }
            } catch (e) {
            }
        } else if (sourceKind === "popout") {
            const popout = hookRoot.dashPopout;
            if (popout) {
                try {
                    popout.dashVisible = false;
                    if (typeof popout.instantClose === "function")
                        popout.instantClose();
                } catch (e) {
                }
            }
        }
    }

    function triggerOpen(tabRoot, sourceKind, islandHost) {
        _lastTriggerMs = Date.now();
        let screenName = "";
        try {
            if (tabRoot && tabRoot.targetScreenName)
                screenName = String(tabRoot.targetScreenName);
            else if (islandHost && islandHost.screen && islandHost.screen.name)
                screenName = String(islandHost.screen.name);
            else if (hookRoot.dashPopout && hookRoot.dashPopout.screen && hookRoot.dashPopout.screen.name)
                screenName = String(hookRoot.dashPopout.screen.name);
        } catch (e) {
        }

        collapseDash(sourceKind, islandHost);

        Qt.callLater(() => hookRoot.openDownloaderRequested(screenName));
    }

    function triggerOpenSettings(tabRoot, sourceKind, islandHost) {
        _lastTriggerMs = Date.now();
        collapseDash(sourceKind, islandHost);
        Qt.callLater(() => hookRoot.openSettingsRequested());
    }

    function cleanup() {
        const list = _injectedObjects;
        _injectedObjects = [];
        for (let i = 0; i < list.length; i++) {
            const obj = list[i];
            if (!obj)
                continue;
            try {
                obj.destroy();
            } catch (e) {
            }
        }
    }

    function scheduleInspect() {
        if (!hookEnabled)
            return;
        _retryCount = 0;
        retryTimer.restart();
    }

    function findRowChildByIcon(row, targetIcon) {
        if (!row || !row.children)
            return null;
        for (let i = 0; i < row.children.length; i++) {
            const ch = row.children[i];
            if (!ch)
                continue;
            try {
                if (ch.iconName === targetIcon)
                    return ch;
            } catch (e) {
            }
        }
        return null;
    }

    function findTabRoot(node) {
        let cur = node;
        let guard = 0;
        while (cur && guard < 30) {
            try {
                if (typeof cur.openFolderBrowser === "function" || cur.entryId === "wallpaper")
                    return cur;
            } catch (e) {
            }
            cur = cur.parent;
            guard++;
        }
        return null;
    }

    function findWallpaperToolbar(node, depth, visited) {
        if (!node || depth > 30)
            return null;
        if (visited.has(node))
            return null;
        visited.add(node);

        let kids = null;
        try {
            kids = node.children;
        } catch (e) {
        }

        if (kids && kids.length > 0) {
            const folderBtn = findRowChildByIcon(node, "folder_open");
            const filterBtn = findRowChildByIcon(node, "filter_list");
            if (folderBtn && filterBtn) {
                return {
                    row: node,
                    folderButton: folderBtn,
                    tabRoot: findTabRoot(node)
                };
            }
        }

        const nextCandidates = [];
        const nestedKeys = ["contentItem", "item", "body", "surface"];
        for (let k = 0; k < nestedKeys.length; k++) {
            try {
                const sub = node[nestedKeys[k]];
                if (sub)
                    nextCandidates.push(sub);
            } catch (e) {
            }
        }
        if (kids) {
            for (let i = kids.length - 1; i >= 0; i--) {
                if (kids[i])
                    nextCandidates.push(kids[i]);
            }
        }

        for (let i = 0; i < nextCandidates.length; i++) {
            const found = findWallpaperToolbar(nextCandidates[i], depth + 1, visited);
            if (found)
                return found;
        }
        return null;
    }

    function rowHasInjectedChild(row, flagName) {
        if (!row || !row.children)
            return null;
        for (let i = 0; i < row.children.length; i++) {
            const ch = row.children[i];
            try {
                if (ch && ch[flagName] === true)
                    return ch;
            } catch (e) {
            }
        }
        return null;
    }

    function attachToHost(roots, sourceKind, islandHost) {
        const visited = new Set();
        let match = null;
        for (let i = 0; i < roots.length && !match; i++) {
            match = findWallpaperToolbar(roots[i], 0, visited);
        }
        if (!match || !match.row)
            return false;

        const wantButtons = hookRoot.buttonsEnabled;
        let hasDownload = !wantButtons || !!rowHasInjectedChild(match.row, "_skwdDownloadInjected");
        let hasSettings = !wantButtons || !!rowHasInjectedChild(match.row, "_skwdSettingsInjected");
        let hasVideoSync = !match.tabRoot || !!rowHasInjectedChild(match.tabRoot, "_skwdVideoSyncInjected");
        if (hasDownload && hasSettings && hasVideoSync)
            return true;

        let iconSize = 18;
        let buttonSize = 36;
        try {
            if (match.folderButton && match.folderButton.iconSize)
                iconSize = match.folderButton.iconSize;
            if (match.folderButton && match.folderButton.buttonSize)
                buttonSize = match.folderButton.buttonSize;
        } catch (e) {
        }

        const shortcutHost = match.tabRoot || match.row;
        let newlyAttached = false;

        if (wantButtons && !hasDownload) {
            const btn = buttonComp.createObject(match.row, {
                iconSize: iconSize,
                buttonSize: buttonSize,
                tabRoot: match.tabRoot,
                sourceKind: sourceKind,
                islandHost: islandHost
            });
            if (btn) {
                const shortcut = shortcutComp.createObject(shortcutHost, {
                    tabRoot: match.tabRoot,
                    sourceKind: sourceKind,
                    islandHost: islandHost
                });
                if (shortcut) {
                    trackInjected(btn);
                    trackInjected(shortcut);
                    hasDownload = true;
                    newlyAttached = true;
                } else {
                    try {
                        btn.destroy();
                    } catch (e) {
                    }
                }
            }
        }

        if (wantButtons && !hasSettings) {
            const settingsBtn = settingsButtonComp.createObject(match.row, {
                iconSize: iconSize,
                buttonSize: buttonSize,
                tabRoot: match.tabRoot,
                sourceKind: sourceKind,
                islandHost: islandHost
            });
            if (settingsBtn) {
                const settingsShortcut = settingsShortcutComp.createObject(shortcutHost, {
                    tabRoot: match.tabRoot,
                    sourceKind: sourceKind,
                    islandHost: islandHost
                });
                if (settingsShortcut) {
                    trackInjected(settingsBtn);
                    trackInjected(settingsShortcut);
                    hasSettings = true;
                    newlyAttached = true;
                } else {
                    try {
                        settingsBtn.destroy();
                    } catch (e) {
                    }
                }
            }
        }

        if (!hasVideoSync && match.tabRoot) {
            const syncObj = videoSyncComp.createObject(match.tabRoot, {
                tabRoot: match.tabRoot
            });
            if (syncObj) {
                trackInjected(syncObj);
                hasVideoSync = true;
                newlyAttached = true;
            }
        }

        if (newlyAttached)
            console.info("[SkwdTransitions] DankDash wallpaper hook attached (" + sourceKind + ")");
        return hasDownload && hasSettings && hasVideoSync;
    }

    function tryInject() {
        if (!hookEnabled)
            return true;

        let wanted = false;
        let allAttached = true;

        // 1. Classic DDashPopout host
        const popout = hookRoot.dashPopout;
        if (popout) {
            try {
                if (popout.dashVisible && popout.activeTabId === "wallpaper") {
                    wanted = true;
                    const popoutRoots = [];
                    if (popout.contentLoader && popout.contentLoader.item)
                        popoutRoots.push(popout.contentLoader.item);
                    if (popout.contentWindow && popout.contentWindow.contentItem)
                        popoutRoots.push(popout.contentWindow.contentItem);
                    popoutRoots.push(popout);
                    if (!attachToHost(popoutRoots, "popout", null))
                        allAttached = false;
                }
            } catch (e) {
            }
        }

        // 2. Dank Island (DIsland) hosts
        const hosts = hookRoot.islandHosts;
        for (let i = 0; i < hosts.length; i++) {
            const host = hosts[i];
            if (!host)
                continue;
            try {
                const ctrl = host.islandController;
                if (!ctrl || !ctrl.expanded || ctrl.activeActivity !== "wallpaper")
                    continue;
                wanted = true;
                const islandRoots = [];
                if (host.body && host.body.surface)
                    islandRoots.push(host.body.surface);
                if (host.body)
                    islandRoots.push(host.body);
                if (host.contentItem)
                    islandRoots.push(host.contentItem);
                islandRoots.push(host);
                if (!attachToHost(islandRoots, "island", host))
                    allAttached = false;
            } catch (e) {
            }
        }

        return !wanted || allAttached;
    }

    Timer {
        id: retryTimer
        interval: 100
        repeat: true
        onTriggered: {
            if (hookRoot.tryInject()) {
                stop();
                return;
            }
            hookRoot._retryCount += 1;
            if (hookRoot._retryCount >= hookRoot.maxRetries) {
                stop();
            }
        }
    }

    Connections {
        target: hookRoot.dashPopout
        ignoreUnknownSignals: true

        function onDashVisibleChanged() {
            hookRoot.syncWallpaperManagerState();
            hookRoot.scheduleInspect();
        }

        function onActiveTabIdChanged() {
            hookRoot.syncWallpaperManagerState();
            hookRoot.scheduleInspect();
        }

        function onShouldBeVisibleChanged() {
            hookRoot.syncWallpaperManagerState();
            hookRoot.scheduleInspect();
        }
    }

    Repeater {
        model: hookRoot.islandHosts

        delegate: Item {
            required property var modelData
            visible: false

            Connections {
                target: (modelData && modelData.islandController) ? modelData.islandController : null
                ignoreUnknownSignals: true

                function onActiveActivityChanged() {
                    hookRoot.syncWallpaperManagerState();
                    hookRoot.scheduleInspect();
                }

                function onExpandedChanged() {
                    hookRoot.syncWallpaperManagerState();
                    hookRoot.scheduleInspect();
                }
            }
        }
    }

    Component {
        id: buttonComp

        DCommon.DActionButton {
            property bool _skwdDownloadInjected: true
            property var tabRoot: null
            property string sourceKind: ""
            property var islandHost: null
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            iconName: "download"
            tooltipText: "Download wallpapers (Ctrl+D)"
            tooltipSide: "top"
            onClicked: hookRoot.triggerOpen(tabRoot, sourceKind, islandHost)
        }
    }

    Component {
        id: shortcutComp

        Shortcut {
            property var tabRoot: null
            property string sourceKind: ""
            property var islandHost: null
            sequence: "Ctrl+D"
            context: Qt.WindowShortcut
            enabled: hookRoot.hookEnabled
                     && hookRoot.buttonsEnabled
                     && !!tabRoot
                     && tabRoot.visible
                     && !!tabRoot.active
                     && tabRoot.enabled
                     && !tabRoot.blocksTabNavigation
                     && !tabRoot.searchExpanded
                     && (sourceKind === "popout"
                         ? !(hookRoot.dashPopout && hookRoot.dashPopout.editMode)
                         : !(islandHost && islandHost.islandController && islandHost.islandController.editingActivity !== ""))
            onActivated: hookRoot.triggerOpen(tabRoot, sourceKind, islandHost)
        }
    }

    Component {
        id: settingsButtonComp

        DCommon.DActionButton {
            property bool _skwdSettingsInjected: true
            property var tabRoot: null
            property string sourceKind: ""
            property var islandHost: null
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            iconName: "auto_awesome_motion"
            tooltipText: "Skwd Transitions settings (Ctrl+S)"
            tooltipSide: "top"
            onClicked: hookRoot.triggerOpenSettings(tabRoot, sourceKind, islandHost)
        }
    }

    Component {
        id: settingsShortcutComp

        Shortcut {
            property var tabRoot: null
            property string sourceKind: ""
            property var islandHost: null
            sequence: "Ctrl+S"
            context: Qt.WindowShortcut
            enabled: hookRoot.hookEnabled
                     && hookRoot.buttonsEnabled
                     && !!tabRoot
                     && tabRoot.visible
                     && !!tabRoot.active
                     && tabRoot.enabled
                     && !tabRoot.blocksTabNavigation
                     && !tabRoot.searchExpanded
                     && (sourceKind === "popout"
                         ? !(hookRoot.dashPopout && hookRoot.dashPopout.editMode)
                         : !(islandHost && islandHost.islandController && islandHost.islandController.editingActivity !== ""))
            onActivated: hookRoot.triggerOpenSettings(tabRoot, sourceKind, islandHost)
        }
    }

    Component {
        id: videoSyncComp

        Item {
            id: syncAgent
            property bool _skwdVideoSyncInjected: true
            property var tabRoot: null
            property bool syncPending: false
            property string lastSyncedBridgeKey: ""
            property var _requestedResolveIds: ({})
            visible: false
            width: 0
            height: 0

            function activeBridgeId() {
                if (!tabRoot || typeof SessionData === "undefined")
                    return "";
                let raw = "";
                try {
                    const scr = tabRoot.targetScreenName ? String(tabRoot.targetScreenName) : "";
                    raw = (SessionData.perMonitorWallpaper && scr)
                        ? (SessionData.getMonitorWallpaper(scr) || "")
                        : (SessionData.wallpaperPath || "");
                } catch (e) {
                }
                return hookRoot.extractVideoBridgeId(raw);
            }

            function requestSync(force) {
                if (!syncAgent.activeBridgeId()) {
                    syncPending = false;
                    lastSyncedBridgeKey = "";
                    _requestedResolveIds = ({});
                    return;
                }
                syncPending = true;
                if (force) {
                    lastSyncedBridgeKey = "";
                    _requestedResolveIds = ({});
                }
                Qt.callLater(() => {
                    if (syncAgent)
                        syncAgent.applySync();
                });
            }

            function applySync() {
                if (!syncAgent || !tabRoot || !syncPending || !tabRoot.visible || !tabRoot.active)
                    return;
                if (tabRoot.searchQuery && String(tabRoot.searchQuery).trim() !== "") {
                    return;
                }
                const vidId = activeBridgeId();
                if (!vidId) {
                    syncPending = false;
                    return;
                }
                const origPath = (hookRoot.videoBridgeSourceById && hookRoot.videoBridgeSourceById[vidId])
                    ? String(hookRoot.videoBridgeSourceById[vidId])
                    : "";
                if (!origPath) {
                    if (!_requestedResolveIds[vidId]) {
                        const copy = Object.assign({}, _requestedResolveIds);
                        copy[vidId] = true;
                        _requestedResolveIds = copy;
                        const scr = tabRoot.targetScreenName ? String(tabRoot.targetScreenName) : "";
                        hookRoot.resolveVideoBridgeRequested(vidId, scr);
                    }
                    return;
                }
                if (!tabRoot.useLibrary && tabRoot.wallpaperDir) {
                    const normDir = hookRoot.stripFileScheme(tabRoot.wallpaperDir).replace(/\/+$/, "");
                    const slashIdx = origPath.lastIndexOf("/");
                    const normOrigDir = slashIdx > 0 ? hookRoot.stripFileScheme(origPath.substring(0, slashIdx)).replace(/\/+$/, "") : "";
                    const isBridgeDir = normDir.endsWith("/dms-skwd-transitions/video-bridges") || normDir.endsWith("/video-bridges");
                    if (isBridgeDir && normOrigDir && normDir !== normOrigDir) {
                        tabRoot.wallpaperDir = origPath.substring(0, slashIdx);
                        return;
                    }
                }
                const paths = tabRoot.filteredWallpaperPaths;
                if (!paths || paths.length === 0)
                    return;
                let listedPath = origPath;
                if (tabRoot.useLibrary && typeof WallpaperLibraryService !== "undefined" && typeof WallpaperLibraryService.listedPath === "function") {
                    listedPath = WallpaperLibraryService.listedPath(origPath) || origPath;
                }
                let idx = paths.indexOf(listedPath);
                if (idx < 0 && listedPath !== origPath)
                    idx = paths.indexOf(origPath);
                if (idx < 0) {
                    const normTarget = hookRoot.stripFileScheme(origPath);
                    for (let i = 0; i < paths.length; i++) {
                        if (hookRoot.stripFileScheme(paths[i]) === normTarget) {
                            idx = i;
                            break;
                        }
                    }
                }
                if (idx < 0) {
                    syncPending = false;
                    return;
                }
                const syncKey = String(tabRoot.targetScreenName || "") + "|" + vidId + "|" + String(tabRoot.gridRevision || 0);
                if (syncKey === lastSyncedBridgeKey) {
                    syncPending = false;
                    return;
                }
                lastSyncedBridgeKey = syncKey;
                syncPending = false;
                if (tabRoot.flatIndex !== idx) {
                    const prevAnim = tabRoot.enableAnimation;
                    tabRoot.enableAnimation = false;
                    if (typeof tabRoot.selectFlat === "function") {
                        tabRoot.selectFlat(idx);
                    } else {
                        const perPage = Math.max(1, Number(tabRoot.itemsPerPage) || 1);
                        tabRoot.currentPage = Math.floor(idx / perPage);
                        tabRoot.gridIndex = idx % perPage;
                    }
                    Qt.callLater(() => {
                        if (!tabRoot)
                            return;
                        if (typeof tabRoot.revealSelection === "function")
                            tabRoot.revealSelection();
                        tabRoot.enableAnimation = prevAnim;
                    });
                } else if (typeof tabRoot.revealSelection === "function") {
                    Qt.callLater(() => {
                        if (tabRoot)
                            tabRoot.revealSelection();
                    });
                }
            }

            Component.onCompleted: requestSync(true)

            Connections {
                target: syncAgent.tabRoot
                ignoreUnknownSignals: true

                function onVisibleChanged() {
                    if (syncAgent.tabRoot && syncAgent.tabRoot.visible && syncAgent.tabRoot.active)
                        syncAgent.requestSync(true);
                }

                function onActiveChanged() {
                    if (syncAgent.tabRoot && syncAgent.tabRoot.visible && syncAgent.tabRoot.active)
                        syncAgent.requestSync(true);
                }

                function onGridRevisionChanged() {
                    if (syncAgent.syncPending) {
                        syncAgent.requestSync(false);
                    }
                }

                function onSearchQueryChanged() {
                    if (syncAgent.syncPending && syncAgent.tabRoot && syncAgent.tabRoot.visible && syncAgent.tabRoot.active
                            && (!syncAgent.tabRoot.searchQuery || String(syncAgent.tabRoot.searchQuery).trim() === "")) {
                        syncAgent.requestSync(false);
                    }
                }

                function onSessionWallpaperPathChanged() {
                    if (syncAgent.tabRoot && syncAgent.tabRoot.visible && syncAgent.tabRoot.active)
                        syncAgent.requestSync(true);
                }

                function onSessionMonitorWallpapersChanged() {
                    if (syncAgent.tabRoot && syncAgent.tabRoot.visible && syncAgent.tabRoot.active)
                        syncAgent.requestSync(true);
                }

                function onTargetScreenNameChanged() {
                    if (syncAgent.tabRoot && syncAgent.tabRoot.visible && syncAgent.tabRoot.active)
                        syncAgent.requestSync(true);
                }
            }

            Connections {
                target: hookRoot
                function onVideoBridgeSourceByIdChanged() {
                    if (syncAgent.syncPending)
                        syncAgent.requestSync(false);
                }
            }
        }
    }
}
