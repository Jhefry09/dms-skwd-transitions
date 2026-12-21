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
    signal openDownloaderRequested(string screenName)
    signal openSettingsRequested
    signal wallpaperManagerOpened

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

        let hasDownload = !!rowHasInjectedChild(match.row, "_skwdDownloadInjected");
        let hasSettings = !!rowHasInjectedChild(match.row, "_skwdSettingsInjected");
        if (hasDownload && hasSettings)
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

        if (!hasDownload) {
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

        if (!hasSettings) {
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

        if (newlyAttached)
            console.info("[SkwdTransitions] DankDash wallpaper hook attached (" + sourceKind + ")");
        return hasDownload && hasSettings;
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
}
