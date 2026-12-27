import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Widgets as DCommon
import qs.Widgets

DFloatingWindow {
    id: root

    title: "Wallpaper Downloader"
    minimumSize: Qt.size(760, 520)
    implicitWidth: 1200
    implicitHeight: heightWithin(820, 80)
    visible: false

    property string pluginId: "dmsSkwdTransitions"
    property var pluginData: ({})
    property string targetScreenName: ""
    property bool externalApplyHandler: false
    property bool _stateRestored: false
    property int _emptyAppendStreak: 0

    signal weScenePropertiesUpdated(string workshopId)
    signal applyWallpaperRequested(string path, string screenName)
    signal openSettingsRequested()

    readonly property string downloaderScript: {
        const raw = String(Qt.resolvedUrl("./scripts/wallpaper_downloader.py")).replace(/^file:\/\//, "");
        try {
            return decodeURIComponent(raw);
        } catch (e) {
            return raw;
        }
    }

    readonly property var sources: [
        { id: "wallhaven", label: "Wallhaven", media: "image", needsKey: false, keyUrl: "wallhaven.cc/settings/account", searchable: true, weOnly: false },
        { id: "bing", label: "Bing Daily", media: "image", needsKey: false, keyUrl: "", searchable: false, weOnly: false },
        { id: "unsplash", label: "Unsplash", media: "image", needsKey: true, keyUrl: "unsplash.com/developers", searchable: true, weOnly: false },
        { id: "pexels", label: "Pexels", media: "image", needsKey: true, keyUrl: "pexels.com/api", searchable: true, weOnly: false },
        { id: "pexels-video", label: "Pexels Videos", media: "video", needsKey: true, keyUrl: "pexels.com/api", searchable: true, weOnly: false },
        { id: "pixabay-video", label: "Pixabay Videos", media: "video", needsKey: true, keyUrl: "pixabay.com/api/docs", searchable: true, weOnly: false },
        { id: "steam", label: "Steam Workshop", media: "mixed", needsKey: false, keyUrl: "steamcommunity.com/dev/apikey", searchable: true, weOnly: true }
    ]

    readonly property bool weEnabled: !!(pluginData && pluginData.weEnabled)
    readonly property bool videoOptimizeEnabled: !!(pluginData && pluginData.videoOptimizeEnabled)
    readonly property string videoMaxResolution: String(pluginData?.videoMaxResolution || "1080p").trim().toLowerCase() || "1080p"
    readonly property int videoMaxFps: {
        const parsed = parseInt(String(pluginData?.videoMaxFps ?? "30").trim(), 10);
        return isNaN(parsed) ? 30 : parsed;
    }
    readonly property string videoEncoderMode: String(pluginData?.videoEncoderMode || "auto").trim().toLowerCase() || "auto"
    readonly property bool videoStripAudio: (pluginData && pluginData.videoStripAudio !== undefined) ? !!pluginData.videoStripAudio : true
    readonly property string videoOptimizeBadgeText: {
        const resLabel = videoMaxResolution === "original" ? "Original" : videoMaxResolution;
        const fpsLabel = videoMaxFps === 0 ? "Original FPS" : (videoMaxFps + " FPS");
        return "Video Opt: " + resLabel + " · " + fpsLabel;
    }

    function videoOptimizePayload() {
        return {
            enabled: videoOptimizeEnabled,
            max_resolution: videoMaxResolution,
            max_fps: videoMaxFps,
            encoder: videoEncoderMode,
            strip_audio: videoStripAudio
        };
    }

    readonly property string steamDownloadMode: String(pluginData?.steamDownloadMode || "auto")
    readonly property string steamUsername: String(pluginData?.steamUsername || "").trim()
    readonly property string steamWorkshopDir: String(pluginData?.steamWorkshopDir || "").trim()
    readonly property string effectiveSteamMode: {
        if (steamDownloadMode === "steam-client")
            return "steam-client";
        if (steamDownloadMode === "steamcmd")
            return "steamcmd";
        if (steamStatus.steam_client_running)
            return "steam-client";
        if (steamStatus.steamcmd_ready && steamUsername !== "")
            return "steamcmd";
        return "steam-client";
    }

    readonly property var visibleSources: {
        const list = [];
        for (let i = 0; i < sources.length; i++) {
            if (!sources[i].weOnly || weEnabled)
                list.push(sources[i]);
        }
        return list;
    }

    readonly property var steamSorts: [
        { value: "3", label: "Trending" },
        { value: "0", label: "Top Rated" },
        { value: "9", label: "Subscribed" },
        { value: "1", label: "Newest" },
        { value: "21", label: "Updated" }
    ]
    readonly property var steamTrendDayOpts: [
        { value: "1", label: "1d" },
        { value: "3", label: "3d" },
        { value: "7", label: "7d" }
    ]
    readonly property var steamTypeOpts: [
        { value: "", label: "All Types" },
        { value: "Video", label: "Video" },
        { value: "Scene", label: "Scene" }
    ]
    readonly property var steamResolutionOpts: [
        { value: "", label: "Any Res" },
        { value: "1920 x 1080", label: "1080p" },
        { value: "2560 x 1440", label: "1440p" },
        { value: "3840 x 2160", label: "4K" },
        { value: "2560 x 1080", label: "2560x1080" },
        { value: "3440 x 1440", label: "3440x1440" },
        { value: "3840 x 1080", label: "3840x1080" }
    ]
    readonly property var steamCategoryOpts: [
        "", "Anime", "Game", "Cyberpunk", "Sci-Fi", "Fantasy", "Landscape",
        "Nature", "Abstract", "CGI", "Music", "Pixel art", "Relaxing",
        "Retro", "Technology", "Vehicle", "Animal", "Medieval"
    ]

    readonly property var wallhavenSortings: [
        { value: "toplist", label: "Toplist" },
        { value: "hot", label: "Hot" },
        { value: "date_added", label: "Latest" },
        { value: "views", label: "Views" },
        { value: "favorites", label: "Favorites" },
        { value: "random", label: "Random" }
    ]
    readonly property var wallhavenRanges: ["1d", "3d", "1w", "1M", "3M", "6M", "1y"]
    readonly property var wallhavenResolutions: [
        { value: "", label: "Any" },
        { value: "1920x1080", label: "1080p+" },
        { value: "2560x1440", label: "1440p+" },
        { value: "3840x2160", label: "4K+" }
    ]
    readonly property var wallhavenRatios: [
        { value: "", label: "Any" },
        { value: "16x9", label: "16:9" },
        { value: "16x10", label: "16:10" },
        { value: "21x9", label: "21:9" },
        { value: "9x16", label: "9:16" }
    ]
    readonly property var wallhavenColors: [
        "", "660000", "cc0000", "cc6633", "ffcc33", "77cc33",
        "66cccc", "0066cc", "663399", "cc33cc", "000000", "999999", "ffffff"
    ]
    readonly property var bingMarkets: ["en-US", "es-ES", "es-MX", "ja-JP", "de-DE", "fr-FR", "en-GB", "zh-CN"]
    readonly property var unsplashOrientations: [
        { value: "", label: "Any" },
        { value: "landscape", label: "Landscape" },
        { value: "portrait", label: "Portrait" },
        { value: "squarish", label: "Square" }
    ]
    readonly property var unsplashColors: [
        { value: "", label: "Any", hex: "" },
        { value: "black_and_white", label: "B&W", hex: "#888888" },
        { value: "black", label: "Black", hex: "#111111" },
        { value: "white", label: "White", hex: "#f4f4f4" },
        { value: "red", label: "Red", hex: "#d64545" },
        { value: "orange", label: "Orange", hex: "#e67e22" },
        { value: "yellow", label: "Yellow", hex: "#f1c40f" },
        { value: "green", label: "Green", hex: "#2ecc71" },
        { value: "teal", label: "Teal", hex: "#1abc9c" },
        { value: "blue", label: "Blue", hex: "#3498db" },
        { value: "purple", label: "Purple", hex: "#9b59b6" }
    ]
    readonly property var pexelsOrientations: [
        { value: "", label: "Any" },
        { value: "landscape", label: "Landscape" },
        { value: "portrait", label: "Portrait" },
        { value: "square", label: "Square" }
    ]
    readonly property var pexelsSizes: [
        { value: "", label: "Any" },
        { value: "large", label: "Large" },
        { value: "medium", label: "Medium" },
        { value: "small", label: "Small" }
    ]
    readonly property var pexelsColors: [
        { value: "", label: "Any", hex: "" },
        { value: "red", label: "Red", hex: "#d64545" },
        { value: "orange", label: "Orange", hex: "#e67e22" },
        { value: "yellow", label: "Yellow", hex: "#f1c40f" },
        { value: "green", label: "Green", hex: "#2ecc71" },
        { value: "turquoise", label: "Teal", hex: "#1abc9c" },
        { value: "blue", label: "Blue", hex: "#3498db" },
        { value: "violet", label: "Violet", hex: "#8e44ad" },
        { value: "pink", label: "Pink", hex: "#e84393" },
        { value: "black", label: "Black", hex: "#111111" },
        { value: "gray", label: "Gray", hex: "#7f8c8d" },
        { value: "white", label: "White", hex: "#f4f4f4" }
    ]
    readonly property var pixabayCategories: [
        "", "backgrounds", "nature", "places", "science", "animals", "travel", "computer", "music"
    ]

    // Active source & search state
    property string activeSource: "wallhaven"
    property string searchQuery: ""
    property int currentPage: 1
    property int lastPage: 1
    property int totalResults: 0
    property bool loading: false
    property bool appending: false
    property string errorMessage: ""
    property string statusBanner: ""
    property bool hasSearchedActiveSource: false

    // Wallhaven filters
    property bool whCatGeneral: true
    property bool whCatAnime: true
    property bool whCatPeople: true
    property bool whPurSfw: true
    property bool whPurSketchy: false
    property bool whPurNsfw: false
    property string whSorting: "toplist"
    property string whTopRange: "1M"
    property string whAtleast: ""
    property string whRatios: ""
    property string whColor: ""
    property string whCollectionId: ""
    property var whCollections: []
    property bool whCollectionsLoading: false
    property string _whCollectionsLoadedKey: ""
    property string _whCollectionsRequestKey: ""
    property string _whLastUsername: ""
    property int _whCollectionsSeq: 0
    property int _whCollectionsActiveSeq: 0
    property bool _whCollectionsRestartPending: false

    // Bing filter
    property string bingMarketOverride: ""

    // Unsplash filters
    property string usOrderBy: "relevant"
    property string usOrientation: ""
    property string usColor: ""

    // Pexels photo filters
    property string pxOrientation: ""
    property string pxSize: ""
    property string pxColor: ""

    // Pexels video filters
    property string pxvOrientation: ""
    property string pxvSize: ""

    // Pixabay video filters
    property string pbxOrder: "popular"
    property string pbxVideoType: "all"
    property string pbxCategory: ""

    // Steam Workshop filters & status
    property string steamView: "online"
    property string steamType: ""
    property string steamSort: "3"
    property string steamTrendDays: "7"
    property string steamResolution: ""
    property string steamCategory: ""
    property bool steamAllowNsfw: false
    property var steamStatus: ({
        steamcmd_ready: false,
        steam_client_running: false,
        skwd_paper_ready: false,
        local_total: 0,
        local_videos: 0,
        local_scenes: 0
    })

    // Download state
    property bool downloadBusy: false
    property string downloadingItemId: ""
    property string downloadingSource: ""
    property real downloadProgress: 0.0
    property bool _pendingApply: false
    property string _pendingApplyScreen: ""
    property bool _downloadDoneReceived: false
    property bool _downloadCancelled: false
    property string _downloadError: ""

    // Internal request coordination
    property int _searchSeq: 0
    property int _searchProcSeq: 0
    property var _searchPayload: null
    property var _downloadPayload: null
    property var _collectionsPayload: null
    property var _scanPayload: null
    property var _steamStatusPayload: null
    property var _steamDeletePayload: null
    property var _steamPropsPayload: null
    property var _steamOptPayload: null

    // Steam delete & scene properties state
    property string confirmDeleteId: ""
    property bool steamDeleteBusy: false
    property string steamUnsubscribePromptId: ""
    property bool steamPropsOpen: false
    property bool steamPropsLoading: false
    property bool steamPropsSaving: false
    property var steamPropsList: []
    property var steamPropsDraft: ({})
    property bool steamPropsHasOverrides: false
    property string steamPropsError: ""

    property bool steamOptOpen: false
    property bool steamOptLoading: false
    property bool steamOptSaving: false
    property var steamOptDraft: ({})
    property bool steamOptHasOverrides: false
    property string steamOptError: ""
    readonly property bool hasActiveBackgroundOps: downloadBusy || steamDeleteBusy || steamPropsSaving || steamOptSaving || steamPropsProc.running || steamOptProc.running

    readonly property var steamQuickColors: [
        "#ffffff", "#000000", "#ef4444", "#f97316",
        "#eab308", "#22c55e", "#3b82f6", "#a855f7"
    ]

    // Detail preview state
    property var detailItem: null
    property bool detailVideoPlaying: true
    property bool detailVideoEnabled: true

    readonly property var activeSourceSpec: {
        for (let i = 0; i < sources.length; i++) {
            if (sources[i].id === activeSource)
                return sources[i];
        }
        return sources[0];
    }

    readonly property string effectiveBingMarket: bingMarketOverride || String(pluginData?.bingMarket || "en-US")
    readonly property string wallhavenUsername: String(pluginData?.wallhavenUsername || "").trim()
    readonly property string wallhavenApiKey: apiKeyFor("wallhaven")

    function _wallhavenCollectionsKey() {
        return wallhavenUsername + "\u0000" + wallhavenApiKey;
    }

    function _resetWallhavenCollections(clearSelection) {
        _whCollectionsSeq += 1;
        _whCollectionsRestartPending = false;
        whCollections = [];
        _whCollectionsLoadedKey = "";
        _whCollectionsRequestKey = "";
        whCollectionsLoading = false;
        if (collectionsProc.running) {
            collectionsProc.running = false;
        }
        if (clearSelection && whCollectionId !== "") {
            whCollectionId = "";
            saveDownloaderState();
        }
    }

    onWallhavenUsernameChanged: {
        const hadUsername = _whLastUsername !== "";
        const changedRealUsername = hadUsername && wallhavenUsername !== _whLastUsername;
        _whLastUsername = wallhavenUsername;
        _resetWallhavenCollections(wallhavenUsername === "" || changedRealUsername);
        if (visible && activeSource === "wallhaven" && wallhavenUsername !== "") {
            fetchWallhavenCollections();
        }
    }

    onWallhavenApiKeyChanged: {
        _resetWallhavenCollections(false);
        if (visible && activeSource === "wallhaven" && wallhavenUsername !== "") {
            fetchWallhavenCollections();
        }
    }

    function apiKeyFor(sourceId) {
        if (!pluginData)
            return "";
        if (sourceId === "wallhaven")
            return String(pluginData.wallhavenApiKey || "").trim();
        if (sourceId === "unsplash")
            return String(pluginData.unsplashApiKey || "").trim();
        if (sourceId === "pexels" || sourceId === "pexels-video")
            return String(pluginData.pexelsApiKey || "").trim();
        if (sourceId === "pixabay-video")
            return String(pluginData.pixabayApiKey || "").trim();
        if (sourceId === "steam")
            return String(pluginData.steamApiKey || "").trim();
        return "";
    }

    onWeEnabledChanged: {
        if (!weEnabled && activeSource === "steam") {
            selectSource("wallhaven");
        }
    }

    function sourceHasKey(sourceObj) {
        if (!sourceObj || !sourceObj.needsKey)
            return true;
        return apiKeyFor(sourceObj.id) !== "";
    }

    function fullKeyUrl(sourceObj) {
        if (!sourceObj || !sourceObj.keyUrl)
            return "";
        const raw = String(sourceObj.keyUrl).trim();
        if (!raw)
            return "";
        return raw.startsWith("https://") ? raw : ("https://" + raw);
    }

    function copyToClipboard(text, label) {
        const value = String(text || "");
        if (!value)
            return;
        Quickshell.execDetached(["dms", "cl", "copy", "--", value]);
        if (typeof ToastService !== "undefined" && typeof ToastService.showInfo === "function") {
            ToastService.showInfo("Copied to clipboard", label || value);
        }
    }

    function openExternalUrl(url) {
        const value = String(url || "").trim();
        if (!value.startsWith("https://"))
            return;
        Qt.openUrlExternally(value);
    }

    function stripFileScheme(path) {
        const raw = String(path || "").trim();
        if (!raw)
            return "";
        return raw.startsWith("file://") ? raw.substring(7) : raw;
    }

    function isInternalCachePath(path) {
        return stripFileScheme(path).indexOf("/.cache/dms/") >= 0;
    }

    function resolvedDownloadDir() {
        const dl = stripFileScheme(pluginData?.downloadFolder || "");
        if (dl !== "")
            return dl;
        const wf = stripFileScheme(pluginData?.wallpapersFolder || "");
        if (wf !== "")
            return wf;
        if (typeof SessionData !== "undefined") {
            const cycling = stripFileScheme(SessionData.wallpaperCyclingFolderPath || "");
            if (cycling !== "" && !isInternalCachePath(cycling))
                return cycling;
            const wp = stripFileScheme(SessionData.wallpaperPath || "");
            if (wp !== "" && !wp.startsWith("#") && !isInternalCachePath(wp)) {
                const idx = wp.lastIndexOf("/");
                if (idx > 0)
                    return wp.substring(0, idx);
            }
        }
        return "~/Pictures/Wallpapers";
    }

    function fileUrl(path) {
        if (!path)
            return "";
        const clean = String(path).replace(/^file:\/\//, "");
        return "file://" + clean.split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    function formatBytes(bytes) {
        const n = Number(bytes) || 0;
        if (n <= 0)
            return "";
        if (n < 1024 * 1024)
            return Math.max(1, Math.round(n / 1024)) + " KB";
        return (n / (1024 * 1024)).toFixed(1) + " MB";
    }

    function formatDuration(seconds) {
        const s = Math.max(0, Math.round(Number(seconds) || 0));
        if (s <= 0)
            return "";
        const mins = Math.floor(s / 60);
        const secs = s % 60;
        return mins + ":" + (secs < 10 ? "0" : "") + secs;
    }

    function buildFilters(sourceId) {
        if (sourceId === "wallhaven") {
            const cats = (whCatGeneral ? "1" : "0") + (whCatAnime ? "1" : "0") + (whCatPeople ? "1" : "0");
            const allowNsfw = apiKeyFor("wallhaven") !== "";
            const pur = (whPurSfw ? "1" : "0") + (whPurSketchy ? "1" : "0") + (allowNsfw && whPurNsfw ? "1" : "0");
            const f = {
                categories: cats === "000" ? "111" : cats,
                purity: pur === "000" ? "100" : pur,
                sorting: whSorting,
                order: "desc",
                top_range: whTopRange,
                atleast: whAtleast,
                ratios: whRatios,
                colors: whColor
            };
            if (whCollectionId !== "" && wallhavenUsername !== "") {
                f.collection_user = wallhavenUsername;
                f.collection_id = whCollectionId;
            }
            return f;
        }
        if (sourceId === "bing") {
            return { market: effectiveBingMarket };
        }
        if (sourceId === "unsplash") {
            return { order_by: usOrderBy, orientation: usOrientation, color: usColor, content_filter: "high" };
        }
        if (sourceId === "pexels") {
            return { orientation: pxOrientation, size: pxSize, color: pxColor };
        }
        if (sourceId === "pexels-video") {
            return { orientation: pxvOrientation, size: pxvSize };
        }
        if (sourceId === "pixabay-video") {
            return { order: pbxOrder, video_type: pbxVideoType, category: pbxCategory, safesearch: true };
        }
        if (sourceId === "steam") {
            const parsedSort = parseInt(String(steamSort), 10);
            return {
                view: steamView,
                we_type: steamType,
                query_type: Number.isFinite(parsedSort) ? parsedSort : 3,
                trend_days: Number(steamTrendDays) || 7,
                resolution: steamResolution,
                category: steamCategory,
                allow_nsfw: steamAllowNsfw,
                workshop_dir: steamWorkshopDir
            };
        }
        return {};
    }

    function findScreenObject(screenName) {
        if (!screenName || typeof Quickshell === "undefined" || !Quickshell.screens)
            return null;
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const s = Quickshell.screens[i];
            if (s && s.name === screenName)
                return s;
        }
        return null;
    }

    function restoreDownloaderState() {
        if (_stateRestored)
            return;
        let saved = null;
        try {
            if (typeof PluginService !== "undefined" && typeof PluginService.loadPluginState === "function") {
                saved = PluginService.loadPluginState(pluginId, "downloaderState", null);
            }
        } catch (e) {
            saved = null;
        }
        if (saved && typeof saved === "object") {
            if (typeof saved.activeSource === "string") {
                for (let i = 0; i < visibleSources.length; i++) {
                    if (visibleSources[i].id === saved.activeSource) {
                        activeSource = saved.activeSource;
                        break;
                    }
                }
            }
            if (typeof saved.searchQuery === "string") searchQuery = saved.searchQuery;
            if (typeof saved.whCatGeneral === "boolean") whCatGeneral = saved.whCatGeneral;
            if (typeof saved.whCatAnime === "boolean") whCatAnime = saved.whCatAnime;
            if (typeof saved.whCatPeople === "boolean") whCatPeople = saved.whCatPeople;
            if (typeof saved.whPurSfw === "boolean") whPurSfw = saved.whPurSfw;
            if (typeof saved.whPurSketchy === "boolean") whPurSketchy = saved.whPurSketchy;
            if (typeof saved.whPurNsfw === "boolean") whPurNsfw = saved.whPurNsfw;
            if (typeof saved.whSorting === "string") whSorting = saved.whSorting;
            if (typeof saved.whTopRange === "string") whTopRange = saved.whTopRange;
            if (typeof saved.whAtleast === "string") whAtleast = saved.whAtleast;
            if (typeof saved.whRatios === "string") whRatios = saved.whRatios;
            if (typeof saved.whColor === "string") whColor = saved.whColor;
            if (typeof saved.whCollectionId === "string") whCollectionId = saved.whCollectionId;
            if (typeof saved.bingMarketOverride === "string") bingMarketOverride = saved.bingMarketOverride;
            if (typeof saved.usOrderBy === "string") usOrderBy = saved.usOrderBy;
            if (typeof saved.usOrientation === "string") usOrientation = saved.usOrientation;
            if (typeof saved.usColor === "string") usColor = saved.usColor;
            if (typeof saved.pxOrientation === "string") pxOrientation = saved.pxOrientation;
            if (typeof saved.pxSize === "string") pxSize = saved.pxSize;
            if (typeof saved.pxColor === "string") pxColor = saved.pxColor;
            if (typeof saved.pxvOrientation === "string") pxvOrientation = saved.pxvOrientation;
            if (typeof saved.pxvSize === "string") pxvSize = saved.pxvSize;
            if (typeof saved.pbxOrder === "string") pbxOrder = saved.pbxOrder;
            if (typeof saved.pbxVideoType === "string") pbxVideoType = saved.pbxVideoType;
            if (typeof saved.pbxCategory === "string") pbxCategory = saved.pbxCategory;
            if (typeof saved.steamView === "string") steamView = saved.steamView;
            if (typeof saved.steamType === "string") steamType = saved.steamType;
            if (typeof saved.steamSort === "string") steamSort = saved.steamSort;
            if (typeof saved.steamTrendDays === "string") steamTrendDays = saved.steamTrendDays;
            if (typeof saved.steamResolution === "string") steamResolution = saved.steamResolution;
            if (typeof saved.steamCategory === "string") steamCategory = saved.steamCategory;
            if (typeof saved.steamAllowNsfw === "boolean") steamAllowNsfw = saved.steamAllowNsfw;
        }
        _stateRestored = true;
    }

    function saveDownloaderState() {
        if (!_stateRestored)
            return;
        try {
            if (typeof PluginService !== "undefined" && typeof PluginService.savePluginState === "function") {
                PluginService.savePluginState(pluginId, "downloaderState", {
                    activeSource: activeSource,
                    searchQuery: searchQuery,
                    whCatGeneral: whCatGeneral,
                    whCatAnime: whCatAnime,
                    whCatPeople: whCatPeople,
                    whPurSfw: whPurSfw,
                    whPurSketchy: whPurSketchy,
                    whPurNsfw: whPurNsfw,
                    whSorting: whSorting,
                    whTopRange: whTopRange,
                    whAtleast: whAtleast,
                    whRatios: whRatios,
                    whColor: whColor,
                    whCollectionId: whCollectionId,
                    bingMarketOverride: bingMarketOverride,
                    usOrderBy: usOrderBy,
                    usOrientation: usOrientation,
                    usColor: usColor,
                    pxOrientation: pxOrientation,
                    pxSize: pxSize,
                    pxColor: pxColor,
                    pxvOrientation: pxvOrientation,
                    pxvSize: pxvSize,
                    pbxOrder: pbxOrder,
                    pbxVideoType: pbxVideoType,
                    pbxCategory: pbxCategory,
                    steamView: steamView,
                    steamType: steamType,
                    steamSort: steamSort,
                    steamTrendDays: steamTrendDays,
                    steamResolution: steamResolution,
                    steamCategory: steamCategory,
                    steamAllowNsfw: steamAllowNsfw
                });
            }
        } catch (e) {
        }
    }

    function hide() {
        visible = false;
    }

    function openForScreen(screenName) {
        if (!_stateRestored)
            restoreDownloaderState();
        targetScreenName = screenName || "";
        const scr = findScreenObject(targetScreenName);
        if (scr) {
            root.screen = scr;
        }
        detailItem = null;
        statusBanner = "";
        if (typeof CompositorService !== "undefined" && typeof CompositorService.closeNiriOverviewOnWindowFocus === "function") {
            CompositorService.closeNiriOverviewOnWindowFocus();
        }
        visible = true;
        Qt.callLater(() => {
            if (!root.visible)
                return;
            if (mainFocus.Window && mainFocus.Window.window && typeof mainFocus.Window.window.requestActivate === "function")
                mainFocus.Window.window.requestActivate();
            mainFocus.forceActiveFocus();
        });
        if (!hasSearchedActiveSource && resultsModel.count === 0) {
            runSearch(false);
        } else if (resultsModel.count > 0) {
            runScan();
        }
        if (activeSource === "wallhaven") {
            if (wallhavenUsername === "") {
                _resetWallhavenCollections(true);
            } else if (!whCollectionsLoading && _whCollectionsLoadedKey !== _wallhavenCollectionsKey()) {
                fetchWallhavenCollections();
            }
        }
        if (weEnabled) {
            refreshSteamStatus();
        }
    }

    function refreshSteamStatus() {
        _steamStatusPayload = {
            action: "steam_status",
            workshop_dir: steamWorkshopDir
        };
        steamStatusProc.running = false;
        steamStatusProc.running = true;
    }

    function requestSteamOpenInClient(itemId) {
        const cleanId = String(itemId || "").trim();
        if (!/^[0-9]{1,20}$/.test(cleanId) || /^0+$/.test(cleanId)) {
            errorMessage = "Invalid Steam Workshop ID";
            return;
        }
        Quickshell.execDetached(["xdg-open", "steam://url/CommunityFilePage/" + cleanId]);
        errorMessage = "";
        statusBanner = "Opened in Steam — click Subscribe, then click Rescan Local";
    }

    function selectSource(sourceId) {
        if (activeSource === sourceId && hasSearchedActiveSource)
            return;
        activeSource = sourceId;
        saveDownloaderState();
        detailItem = null;
        errorMessage = "";
        statusBanner = "";
        resultsModel.clear();
        currentPage = 1;
        lastPage = 1;
        totalResults = 0;
        _emptyAppendStreak = 0;
        hasSearchedActiveSource = false;
        if (sourceId === "wallhaven") {
            if (wallhavenUsername === "") {
                _resetWallhavenCollections(true);
            } else if (!whCollectionsLoading && _whCollectionsLoadedKey !== _wallhavenCollectionsKey()) {
                fetchWallhavenCollections();
            }
        }
        if (sourceId === "steam") {
            refreshSteamStatus();
        }
        runSearch(false);
    }

    function runSearch(append) {
        const spec = activeSourceSpec;
        if (!sourceHasKey(spec)) {
            _searchSeq += 1;
            if (searchProc.running)
                searchProc.running = false;
            loading = false;
            appending = false;
            errorMessage = "";
            hasSearchedActiveSource = false;
            if (!append)
                resultsModel.clear();
            return;
        }
        const nextPage = append ? (currentPage + 1) : 1;
        if (append && nextPage > lastPage)
            return;
        _searchSeq += 1;
        const payload = {
            action: "search",
            source: activeSource,
            api_key: apiKeyFor(activeSource),
            query: spec.searchable ? searchQuery.trim() : "",
            page: nextPage,
            per_page: 24,
            filters: buildFilters(activeSource),
            dest_dir: resolvedDownloadDir()
        };
        loading = true;
        appending = !!append;
        errorMessage = "";
        if (!append) {
            _emptyAppendStreak = 0;
            resultsModel.clear();
            currentPage = 1;
            lastPage = 1;
            totalResults = 0;
        }
        _searchPayload = payload;
        searchProc.running = false;
        searchProc.running = true;
    }

    function runScan() {
        _scanPayload = {
            action: "scan",
            dest_dir: resolvedDownloadDir()
        };
        scanProc.running = false;
        scanProc.running = true;
    }

    function submitSearch() {
        if (activeSource === "wallhaven" && whCollectionId !== "") {
            whCollectionId = "";
            saveDownloaderState();
        }
        runSearch(false);
    }

    function _launchCollectionsProc() {
        if (!_whCollectionsRestartPending || collectionsProc.running)
            return;
        if (wallhavenUsername === "") {
            _whCollectionsRestartPending = false;
            whCollectionsLoading = false;
            return;
        }
        const reqKey = _wallhavenCollectionsKey();
        _whCollectionsRestartPending = false;
        _whCollectionsActiveSeq = _whCollectionsSeq;
        _whCollectionsRequestKey = reqKey;
        whCollectionsLoading = true;
        _collectionsPayload = {
            action: "collections",
            username: wallhavenUsername,
            api_key: wallhavenApiKey
        };
        collectionsProc.running = true;
    }

    function fetchWallhavenCollections() {
        if (wallhavenUsername === "")
            return;
        _whCollectionsSeq += 1;
        _whCollectionsRestartPending = true;
        whCollectionsLoading = true;
        if (collectionsProc.running) {
            collectionsProc.running = false;
            return;
        }
        _launchCollectionsProc();
    }

    function updateModelDownloaded(sourceId, itemId, localPath) {
        for (let i = 0; i < resultsModel.count; i++) {
            const row = resultsModel.get(i);
            if (row.sourceId === sourceId && row.itemId === itemId) {
                resultsModel.setProperty(i, "downloaded", !!localPath);
                resultsModel.setProperty(i, "local_path", localPath || "");
                if (sourceId === "steam" && localPath) {
                    resultsModel.setProperty(i, "local_workshop", true);
                }
            }
        }
        if (detailItem && detailItem.source === sourceId && detailItem.id === itemId) {
            const copy = Object.assign({}, detailItem);
            copy.downloaded = !!localPath;
            copy.local_path = localPath || "";
            if (sourceId === "steam" && localPath) {
                copy.local_workshop = true;
            }
            detailItem = copy;
        }
    }

    function applyWallpaper(path, screenName) {
        if (!path)
            return;
        if (typeof SessionData === "undefined")
            return;
        const targetScreen = screenName || "";
        const perMonitor = targetScreen !== "" && SessionData.perMonitorWallpaper && typeof SessionData.setMonitorWallpaper === "function";
        if (root.externalApplyHandler) {
            root.applyWallpaperRequested(path, targetScreen);
            statusBanner = perMonitor ? ("Applied to " + targetScreen) : "Wallpaper applied";
        } else if (perMonitor) {
            SessionData.setMonitorWallpaper(targetScreen, path);
            if (typeof SessionData.setMonitorCyclingFolderPath === "function") {
                SessionData.setMonitorCyclingFolderPath(targetScreen, "");
            }
            statusBanner = "Applied to " + targetScreen;
        } else {
            SessionData.setWallpaper(path);
            SessionData.wallpaperCyclingFolderPath = "";
            if (typeof SessionData.saveSettings === "function") {
                SessionData.saveSettings();
            }
            statusBanner = "Wallpaper applied";
        }
        if (typeof ToastService !== "undefined" && typeof ToastService.showInfo === "function") {
            ToastService.showInfo("Wallpaper applied", path);
        }
    }

    function requestDownload(item, applyAfter, screenName) {
        if (!item)
            return;
        if (item.source === "steam") {
            requestSteamAction(item, applyAfter, screenName);
            return;
        }
        if (item.downloaded && item.local_path) {
            if (applyAfter) {
                applyWallpaper(item.local_path, screenName || "");
            } else {
                statusBanner = "Already saved: " + item.local_path;
            }
            return;
        }
        if (downloadBusy) {
            statusBanner = "Wait for current download to finish or cancel it first";
            return;
        }
        _pendingApply = !!applyAfter;
        _pendingApplyScreen = screenName || "";
        _downloadDoneReceived = false;
        _downloadCancelled = false;
        _downloadError = "";
        downloadingItemId = item.id;
        downloadingSource = item.source;
        downloadProgress = 0.0;
        downloadBusy = true;
        errorMessage = "";
        statusBanner = "Downloading " + item.source + "-" + item.id + "...";
        _downloadPayload = {
            action: "download",
            source: item.source,
            id: item.id,
            url: item.full_url,
            media_type: item.media_type || "image",
            dest_dir: resolvedDownloadDir(),
            track_url: item.track_url || "",
            api_key: apiKeyFor(item.source)
        };
        if ((item.media_type || "image") === "video") {
            _downloadPayload.video_optimize = root.videoOptimizePayload();
        }
        downloadProc.running = false;
        downloadProc.running = true;
    }

    function requestSteamAction(item, applyAfter, screenName) {
        if (!item)
            return;
        if (!item.downloaded && !item.local_workshop) {
            if (effectiveSteamMode === "steam-client") {
                requestSteamOpenInClient(item.id);
                return;
            }
            if (downloadBusy) {
                statusBanner = "Wait for current download to finish or cancel it first";
                return;
            }
            _pendingApply = !!applyAfter;
            _pendingApplyScreen = screenName || "";
            _downloadDoneReceived = false;
            _downloadCancelled = false;
            _downloadError = "";
            downloadingItemId = item.id;
            downloadingSource = "steam";
            downloadProgress = 0.0;
            downloadBusy = true;
            errorMessage = "";
            statusBanner = "Starting official SteamCMD for item " + item.id + "...";
            _downloadPayload = {
                action: "steam_download",
                id: item.id,
                mode: steamDownloadMode,
                username: steamUsername,
                workshop_dir: steamWorkshopDir,
                dest_dir: resolvedDownloadDir(),
                force: false,
                video_optimize: root.videoOptimizePayload()
            };
            downloadProc.running = false;
            downloadProc.running = true;
            return;
        }
        if (!item.local_workshop && item.downloaded && item.local_path) {
            if (applyAfter) {
                applyWallpaper(item.local_path, screenName || "");
            } else {
                statusBanner = "Already prepared: " + item.local_path;
            }
            return;
        }
        if (downloadBusy) {
            statusBanner = "Wait for current task to finish or cancel it first";
            return;
        }
        _pendingApply = !!applyAfter;
        _pendingApplyScreen = screenName || "";
        _downloadDoneReceived = false;
        _downloadCancelled = false;
        _downloadError = "";
        downloadingItemId = item.id;
        downloadingSource = "steam";
        downloadProgress = 0.0;
        downloadBusy = true;
        errorMessage = "";
        statusBanner = "Preparing Workshop item " + item.id + "...";
        _downloadPayload = {
            action: "steam_prepare",
            id: item.id,
            workshop_dir: steamWorkshopDir,
            dest_dir: resolvedDownloadDir(),
            video_optimize: root.videoOptimizePayload()
        };
        downloadProc.running = false;
        downloadProc.running = true;
    }

    function cancelDownload() {
        if (!downloadBusy)
            return;
        _downloadCancelled = true;
        downloadProc.running = false;
        downloadBusy = false;
        downloadingItemId = "";
        downloadingSource = "";
        downloadProgress = 0.0;
        _pendingApply = false;
        _pendingApplyScreen = "";
        statusBanner = "Download cancelled";
    }

    function handleDownloadLine(rawLine) {
        if (_downloadCancelled)
            return;
        const line = String(rawLine || "").trim();
        if (!line)
            return;
        try {
            const evt = JSON.parse(line);
            if (evt.type === "progress") {
                if (evt.stage) {
                    downloadProgress = Math.max(0.0, Math.min(1.0, Number(evt.percent) || 0));
                    statusBanner = String(evt.stage) + " (" + Math.round(downloadProgress * 100) + "%)";
                } else {
                    downloadProgress = Math.max(0.0, Math.min(1.0, (Number(evt.percent) || 0) / 100.0));
                    if (Number(evt.total) > 0) {
                        statusBanner = "Downloading " + evt.id + " (" + Math.round(Number(evt.percent) || 0) + "%)";
                    }
                }
            } else if (evt.type === "open_in_steam") {
                _downloadDoneReceived = true;
                refreshSteamStatus();
                requestSteamOpenInClient(evt.id);
                statusBanner = "Desktop Steam is open — opened in Steam. Click Subscribe, then Rescan Local.";
            } else if (evt.type === "done") {
                _downloadDoneReceived = true;
                updateModelDownloaded(evt.source, evt.id, evt.path);
                if (evt.source === "steam") {
                    refreshSteamStatus();
                }
                const missingPaper = evt.source === "steam" && evt.we_type === "scene" && !root.steamStatus.skwd_paper_ready;
                const optWarning = String(evt.optimization_warning || "").trim();
                const optSummary = String(evt.optimization_summary || "").trim();
                const wasOptimized = !!evt.optimized;
                if (_pendingApply) {
                    applyWallpaper(evt.path, _pendingApplyScreen);
                }
                if (missingPaper) {
                    statusBanner = "Scene bridge prepared — install optional skwd-paper to animate Scene wallpapers";
                } else if (optWarning !== "") {
                    statusBanner = (_pendingApply ? "Applied (unoptimized: " : "Saved (unoptimized: ") + optWarning + ")";
                } else if (wasOptimized) {
                    const label = optSummary !== "" ? (" (" + optSummary + ")") : "";
                    statusBanner = (_pendingApply ? "Applied & optimized" : "Saved & optimized") + label;
                } else if (!_pendingApply) {
                    statusBanner = "Saved to " + evt.path;
                }
            } else if (evt.type === "error") {
                _downloadError = evt.message || "Download failed";
                errorMessage = _downloadError;
                statusBanner = "";
            }
        } catch (e) {
        }
    }

    function openDetailFromModel(idx) {
        if (idx < 0 || idx >= resultsModel.count)
            return;
        resetDetailExtras();
        const r = resultsModel.get(idx);
        detailVideoPlaying = true;
        detailVideoEnabled = true;
        detailItem = {
            id: r.itemId,
            source: r.sourceId,
            media_type: r.media_type,
            full_url: r.full_url,
            preview_url: r.preview_url,
            thumb_url: r.thumb_url,
            resolution: r.resolution,
            file_size: r.file_size,
            duration: r.duration,
            purity: r.purity,
            category: r.category,
            title: r.title,
            attribution: r.attribution,
            attribution_url: r.attribution_url,
            track_url: r.track_url,
            downloaded: r.downloaded,
            local_path: r.local_path,
            we_type: r.we_type,
            local_workshop: r.local_workshop
        };
    }

    function copyItemSnapshot(item) {
        return {
            id: item.id,
            source: item.source,
            media_type: item.media_type,
            full_url: item.full_url,
            preview_url: item.preview_url,
            thumb_url: item.thumb_url,
            resolution: item.resolution,
            file_size: item.file_size,
            duration: item.duration,
            purity: item.purity,
            category: item.category,
            title: item.title,
            attribution: item.attribution,
            attribution_url: item.attribution_url,
            track_url: item.track_url,
            downloaded: item.downloaded,
            local_path: item.local_path,
            we_type: item.we_type || "",
            local_workshop: !!item.local_workshop
        };
    }

    function resetDetailExtras() {
        confirmDeleteId = "";
        steamUnsubscribePromptId = "";
        steamPropsOpen = false;
        steamPropsLoading = false;
        steamPropsSaving = steamPropsProc.running;
        steamPropsList = [];
        steamPropsDraft = ({});
        steamPropsHasOverrides = false;
        steamPropsError = "";
        steamOptOpen = false;
        steamOptLoading = false;
        steamOptSaving = steamOptProc.running;
        steamOptDraft = ({});
        steamOptHasOverrides = false;
        steamOptError = "";
    }

    function requestSteamDelete(itemId) {
        const cleanId = String(itemId || "").trim();
        if (!cleanId || steamDeleteBusy)
            return;
        if (confirmDeleteId !== cleanId) {
            confirmDeleteId = cleanId;
            return;
        }
        confirmDeleteId = "";
        steamDeleteBusy = true;
        errorMessage = "";
        statusBanner = "Removing Wallpaper Engine item " + cleanId + "...";
        _steamDeletePayload = {
            action: "steam_delete",
            id: cleanId,
            dest_dir: resolvedDownloadDir(),
            workshop_dir: steamWorkshopDir
        };
        steamDeleteProc.running = false;
        steamDeleteProc.running = true;
    }

    function toggleSteamProperties(itemId) {
        const cleanId = String(itemId || "").trim();
        if (!cleanId)
            return;
        if (steamPropsOpen) {
            steamPropsOpen = false;
            return;
        }
        if (steamPropsSaving)
            return;
        steamOptOpen = false;
        steamPropsOpen = true;
        steamPropsLoading = true;
        steamPropsError = "";
        steamPropsList = [];
        steamPropsDraft = ({});
        _steamPropsPayload = {
            action: "steam_properties_get",
            id: cleanId,
            workshop_dir: steamWorkshopDir
        };
        steamPropsProc.running = false;
        steamPropsProc.running = true;
    }

    function updateSteamPropDraft(name, val) {
        const next = Object.assign({}, steamPropsDraft);
        next[name] = val;
        steamPropsDraft = next;
    }

    function toggleSteamOpt(itemId) {
        const cleanId = String(itemId || "").trim();
        if (!cleanId)
            return;
        if (steamOptOpen) {
            steamOptOpen = false;
            return;
        }
        if (steamOptSaving)
            return;
        steamPropsOpen = false;
        steamOptOpen = true;
        steamOptLoading = true;
        steamOptError = "";
        steamOptDraft = {
            max_dimension: "inherit",
            fps: "inherit",
            effect_preset: "inherit",
            disable_particles: "inherit",
            idle_seconds: "inherit"
        };
        _steamOptPayload = {
            action: "we_scene_opt_list",
            workshop_dir: steamWorkshopDir
        };
        steamOptProc.running = false;
        steamOptProc.running = true;
    }

    function updateSteamOptDraft(key, val) {
        const next = Object.assign({}, steamOptDraft);
        next[key] = val;
        steamOptDraft = next;
    }

    function saveSteamOpt(resetAll) {
        if (!detailItem || !detailItem.id || steamOptSaving)
            return;
        steamOptSaving = true;
        steamOptError = "";
        if (resetAll) {
            _steamOptPayload = {
                action: "we_scene_opt_set",
                id: String(detailItem.id),
                reset: true
            };
        } else {
            const ov = {};
            if (steamOptDraft.max_dimension && steamOptDraft.max_dimension !== "inherit")
                ov.max_dimension = parseInt(String(steamOptDraft.max_dimension), 10);
            if (steamOptDraft.fps && steamOptDraft.fps !== "inherit")
                ov.fps = parseInt(String(steamOptDraft.fps), 10);
            if (steamOptDraft.effect_preset && steamOptDraft.effect_preset !== "inherit")
                ov.effect_preset = String(steamOptDraft.effect_preset);
            if (steamOptDraft.disable_particles && steamOptDraft.disable_particles !== "inherit")
                ov.disable_particles = steamOptDraft.disable_particles === "true";
            if (steamOptDraft.idle_seconds && steamOptDraft.idle_seconds !== "inherit")
                ov.idle_seconds = parseInt(String(steamOptDraft.idle_seconds), 10);
            _steamOptPayload = {
                action: "we_scene_opt_set",
                id: String(detailItem.id),
                reset: false,
                overrides: ov
            };
        }
        steamOptProc.running = false;
        steamOptProc.running = true;
    }

    function propSliderScale(prop) {
        const prec = Math.max(0, Math.min(4, Number(prop && prop.precision) || 0));
        return Math.pow(10, prec);
    }

    function saveSteamProperties(resetAll) {
        if (!detailItem || !detailItem.id || steamPropsSaving)
            return;
        steamPropsSaving = true;
        steamPropsError = "";
        if (resetAll) {
            _steamPropsPayload = {
                action: "steam_properties_set",
                id: detailItem.id,
                reset: true,
                workshop_dir: steamWorkshopDir
            };
        } else {
            _steamPropsPayload = {
                action: "steam_properties_set",
                id: detailItem.id,
                properties: steamPropsDraft,
                workshop_dir: steamWorkshopDir
            };
        }
        steamPropsProc.running = false;
        steamPropsProc.running = true;
    }

    onDetailItemChanged: {
        if (detailItem === null) {
            resetDetailExtras();
        }
    }

    onClosed: hide()

    onVisibleChanged: {
        if (!visible) {
            detailItem = null;
            resetDetailExtras();
            _searchSeq += 1;
            if (searchProc.running)
                searchProc.running = false;
            loading = false;
            appending = false;
            if (downloadBusy)
                cancelDownload();
        }
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: root.visible
        onActivated: {
            if (root.detailItem !== null) {
                root.detailItem = null;
            } else {
                root.hide();
            }
        }
    }

    Shortcut {
        sequence: "Ctrl+D"
        context: Qt.WindowShortcut
        enabled: root.visible
        onActivated: root.hide()
    }

    ListModel {
        id: resultsModel
    }

    Item {
        visible: false
        width: 0
        height: 0

        Process {
            id: searchProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                root._searchProcSeq = root._searchSeq;
                if (root._searchPayload) {
                    write(JSON.stringify(root._searchPayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    if (root._searchProcSeq !== root._searchSeq)
                        return;
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0)
                        return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "error") {
                            root.errorMessage = data.message || "Search failed";
                            return;
                        }
                        if (data.type === "result") {
                            root.hasSearchedActiveSource = true;
                            root.currentPage = Number(data.page) || 1;
                            root.lastPage = Number(data.last_page) || 1;
                            root.totalResults = Number(data.total) || 0;
                            if (!root.appending)
                                resultsModel.clear();
                            const items = data.items || [];
                            if (root.appending) {
                                if (items.length === 0)
                                    root._emptyAppendStreak += 1;
                                else
                                    root._emptyAppendStreak = 0;
                            } else {
                                root._emptyAppendStreak = 0;
                            }
                            for (let i = 0; i < items.length; i++) {
                                const it = items[i];
                                resultsModel.append({
                                    itemId: String(it.id || ""),
                                    sourceId: String(it.source || root.activeSource),
                                    media_type: String(it.media_type || "image"),
                                    full_url: String(it.full_url || ""),
                                    preview_url: String(it.preview_url || it.full_url || ""),
                                    thumb_url: String(it.thumb_url || it.full_url || ""),
                                    resolution: String(it.resolution || ""),
                                    file_size: Number(it.file_size) || 0,
                                    duration: Number(it.duration) || 0,
                                    purity: String(it.purity || ""),
                                    category: String(it.category || ""),
                                    title: String(it.title || ""),
                                    attribution: String(it.attribution || ""),
                                    attribution_url: String(it.attribution_url || ""),
                                    track_url: String(it.track_url || ""),
                                    downloaded: !!it.downloaded,
                                    local_path: String(it.local_path || ""),
                                    we_type: String(it.we_type || ""),
                                    local_workshop: !!it.local_workshop
                                });
                            }
                        }
                    } catch (e) {
                        root.errorMessage = "Invalid downloader response";
                    }
                }
            }

            stderr: StdioCollector {
                id: searchStderr
            }

            onExited: exitCode => {
                if (root._searchProcSeq !== root._searchSeq)
                    return;
                root.loading = false;
                root.appending = false;
                if (exitCode !== 0 && root.errorMessage === "") {
                    const err = (searchStderr.text || "").trim();
                    root.errorMessage = err !== "" ? err : ("Search failed (exit " + exitCode + ")");
                } else {
                    Qt.callLater(() => gridView.maybeLoadMore());
                }
            }
        }

        Process {
            id: downloadProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._downloadPayload) {
                    write(JSON.stringify(root._downloadPayload) + "\n");
                }
            }

            stdout: SplitParser {
                splitMarker: "\n"
                onRead: data => root.handleDownloadLine(data)
            }

            stderr: StdioCollector {
                id: downloadStderr
            }

            onExited: exitCode => {
                const wasCancelled = root._downloadCancelled;
                const doneOk = root._downloadDoneReceived;
                const errText = root._downloadError;
                root.downloadBusy = false;
                root.downloadingItemId = "";
                root.downloadingSource = "";
                root.downloadProgress = 0.0;
                root._pendingApply = false;
                root._pendingApplyScreen = "";
                if (!wasCancelled && !doneOk && errText === "" && exitCode !== 0) {
                    const stderrText = (downloadStderr.text || "").trim();
                    root.errorMessage = stderrText !== "" ? stderrText : ("Download failed (exit " + exitCode + ")");
                    root.statusBanner = "";
                }
            }
        }

        Process {
            id: collectionsProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._collectionsPayload) {
                    write(JSON.stringify(root._collectionsPayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const reqSeq = root._whCollectionsActiveSeq;
                    const reqKey = root._whCollectionsRequestKey;
                    if (reqSeq === 0 || reqSeq !== root._whCollectionsSeq
                        || reqKey === "" || reqKey !== root._wallhavenCollectionsKey())
                        return;
                    try {
                        const data = JSON.parse(text.trim());
                        if (data.type === "collections" && Array.isArray(data.items)) {
                            root.whCollections = data.items;
                            root._whCollectionsLoadedKey = reqKey;
                            if (root.whCollectionId !== "") {
                                let found = false;
                                for (let i = 0; i < data.items.length; i++) {
                                    if (String(data.items[i].id) === root.whCollectionId) {
                                        found = true;
                                        break;
                                    }
                                }
                                if (!found) {
                                    root.whCollectionId = "";
                                    root.saveDownloaderState();
                                }
                            }
                        }
                    } catch (e) {
                    }
                }
            }

            onExited: {
                if (root._whCollectionsRestartPending) {
                    Qt.callLater(root._launchCollectionsProc);
                    return;
                }
                if (!collectionsProc.running)
                    root.whCollectionsLoading = false;
            }
        }

        Process {
            id: scanProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._scanPayload) {
                    write(JSON.stringify(root._scanPayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const data = JSON.parse(text.trim());
                        if (data.type === "scan" && data.files) {
                            const files = data.files;
                            for (let i = 0; i < resultsModel.count; i++) {
                                const row = resultsModel.get(i);
                                if (row.sourceId === "steam" && row.local_workshop)
                                    continue;
                                const key = row.sourceId + ":" + row.itemId;
                                const localPath = files[key] || "";
                                resultsModel.setProperty(i, "downloaded", localPath !== "");
                                resultsModel.setProperty(i, "local_path", localPath);
                            }
                            if (root.detailItem && !(root.detailItem.source === "steam" && root.detailItem.local_workshop)) {
                                const key = root.detailItem.source + ":" + root.detailItem.id;
                                const lp = files[key] || "";
                                const copy = Object.assign({}, root.detailItem);
                                copy.downloaded = lp !== "";
                                copy.local_path = lp;
                                root.detailItem = copy;
                            }
                        }
                    } catch (e) {
                    }
                }
            }
        }

        Process {
            id: steamStatusProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._steamStatusPayload) {
                    write(JSON.stringify(root._steamStatusPayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0)
                        return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "steam_status") {
                            root.steamStatus = data;
                        }
                    } catch (e) {
                    }
                }
            }
        }

        Process {
            id: steamDeleteProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._steamDeletePayload) {
                    write(JSON.stringify(root._steamDeletePayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0)
                        return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "error") {
                            root.errorMessage = String(data.message || "Delete failed");
                            root.statusBanner = "";
                            return;
                        }
                        if (data.type === "done" && data.action === "steam_delete") {
                            const idStr = String(data.id || "");
                            const stillSteam = !!data.steam_subscribed;
                            root.refreshSteamStatus();
                            for (let i = resultsModel.count - 1; i >= 0; i--) {
                                const row = resultsModel.get(i);
                                if (row.sourceId === "steam" && row.itemId === idStr) {
                                    if (!stillSteam && root.steamView === "local") {
                                        resultsModel.remove(i);
                                    } else {
                                        resultsModel.setProperty(i, "downloaded", stillSteam);
                                        resultsModel.setProperty(i, "local_workshop", stillSteam);
                                        resultsModel.setProperty(i, "local_path", "");
                                    }
                                }
                            }
                            if (root.detailItem && root.detailItem.source === "steam" && root.detailItem.id === idStr) {
                                root.steamPropsOpen = false;
                                root.steamPropsList = [];
                                root.steamPropsDraft = ({});
                                root.steamPropsHasOverrides = false;
                                root.steamPropsError = "";
                                if (!stillSteam && root.steamView === "local") {
                                    root.detailItem = null;
                                } else {
                                    const copy = Object.assign({}, root.detailItem);
                                    copy.downloaded = stillSteam;
                                    copy.local_workshop = stillSteam;
                                    copy.local_path = "";
                                    root.detailItem = copy;
                                }
                            }
                            if (stillSteam) {
                                root.steamUnsubscribePromptId = idStr;
                                root.statusBanner = "Removed plugin copies. Unsubscribe in Steam to delete the Steam library folder.";
                            } else {
                                root.steamUnsubscribePromptId = "";
                                root.statusBanner = "Deleted Wallpaper Engine item " + idStr;
                            }
                        }
                    } catch (e) {
                        root.errorMessage = "Invalid delete response";
                    }
                }
            }

            stderr: StdioCollector {
                id: steamDeleteStderr
            }

            onExited: exitCode => {
                root.steamDeleteBusy = false;
                root._steamDeletePayload = null;
                if (exitCode !== 0 && root.errorMessage === "") {
                    const err = (steamDeleteStderr.text || "").trim();
                    root.errorMessage = err !== "" ? err : ("Delete failed (exit " + exitCode + ")");
                    root.statusBanner = "";
                }
            }
        }

        Process {
            id: steamPropsProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._steamPropsPayload) {
                    write(JSON.stringify(root._steamPropsPayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0)
                        return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "error") {
                            root.steamPropsError = String(data.message || "Failed to update scene properties");
                            return;
                        }
                        if (data.type === "steam_properties") {
                            if (!root.steamPropsOpen || !root.detailItem || String(data.id || "") !== String(root.detailItem.id || ""))
                                return;
                            const props = data.properties || [];
                            const draft = {};
                            for (let i = 0; i < props.length; i++) {
                                draft[props[i].name] = props[i].value;
                            }
                            root.steamPropsList = props;
                            root.steamPropsDraft = draft;
                            root.steamPropsHasOverrides = !!data.has_overrides;
                            root.steamPropsError = "";
                        } else if (data.type === "done" && data.action === "steam_properties_set") {
                            const targetId = String(data.id || "");
                            if (root.detailItem && String(root.detailItem.id || "") === targetId) {
                                root.steamPropsHasOverrides = !data.reset && Object.keys(data.properties || {}).length > 0;
                            }
                            root.statusBanner = data.reset ? "Scene properties reset to defaults" : "Scene properties saved";
                            root.weScenePropertiesUpdated(targetId);
                            if (data.reset) {
                                Qt.callLater(() => {
                                    if (!root.steamPropsOpen || !root.detailItem || String(root.detailItem.id || "") !== targetId)
                                        return;
                                    root.steamPropsLoading = true;
                                    root._steamPropsPayload = {
                                        action: "steam_properties_get",
                                        id: targetId,
                                        workshop_dir: root.steamWorkshopDir
                                    };
                                    steamPropsProc.running = false;
                                    steamPropsProc.running = true;
                                });
                            }
                        }
                    } catch (e) {
                        root.steamPropsError = "Invalid scene properties response";
                    }
                }
            }

            stderr: StdioCollector {
                id: steamPropsStderr
            }

            onExited: exitCode => {
                root.steamPropsLoading = false;
                root.steamPropsSaving = false;
                if (exitCode !== 0 && root.steamPropsError === "") {
                    const err = (steamPropsStderr.text || "").trim();
                    root.steamPropsError = err !== "" ? err : ("Scene properties request failed (exit " + exitCode + ")");
                }
            }
        }

        Process {
            id: steamOptProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._steamOptPayload)
                    write(JSON.stringify(root._steamOptPayload) + "\n");
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0)
                        return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "error") {
                            root.steamOptError = String(data.message || "Failed to update scene optimization");
                            return;
                        }
                        if (data.type === "we_scene_opt_list") {
                            if (!root.steamOptOpen || !root.detailItem)
                                return;
                            const targetId = String(root.detailItem.id || "");
                            const scenes = data.scenes || [];
                            let ov = {};
                            for (let i = 0; i < scenes.length; i++) {
                                if (String(scenes[i].id || "") === targetId) {
                                    ov = scenes[i].overrides || {};
                                    break;
                                }
                            }
                            root.steamOptHasOverrides = Object.keys(ov).length > 0;
                            root.steamOptDraft = {
                                max_dimension: ov.max_dimension !== undefined ? String(ov.max_dimension) : "inherit",
                                fps: ov.fps !== undefined ? String(ov.fps) : "inherit",
                                effect_preset: ov.effect_preset !== undefined ? String(ov.effect_preset) : "inherit",
                                disable_particles: ov.disable_particles !== undefined ? (ov.disable_particles ? "true" : "false") : "inherit",
                                idle_seconds: ov.idle_seconds !== undefined ? String(ov.idle_seconds) : "inherit"
                            };
                            root.steamOptError = "";
                        } else if (data.type === "done" && data.action === "we_scene_opt_set") {
                            const targetId = String(data.id || "");
                            const isCurrentScene = !!root.detailItem && String(root.detailItem.id || "") === targetId;
                            root.statusBanner = data.reset ? "Scene optimization reset to global defaults" : "Scene optimization saved";
                            if (isCurrentScene) {
                                root.steamOptHasOverrides = !data.reset && Object.keys(data.overrides || {}).length > 0;
                                if (data.reset) {
                                    root.steamOptDraft = {
                                        max_dimension: "inherit",
                                        fps: "inherit",
                                        effect_preset: "inherit",
                                        disable_particles: "inherit",
                                        idle_seconds: "inherit"
                                    };
                                }
                            }
                            root.weScenePropertiesUpdated(targetId);
                        }
                    } catch (e) {
                        root.steamOptError = "Invalid scene optimization response";
                    }
                }
            }

            stderr: StdioCollector {
                id: steamOptStderr
            }

            onExited: exitCode => {
                root.steamOptLoading = false;
                root.steamOptSaving = false;
                if (exitCode !== 0 && root.steamOptError === "") {
                    const err = (steamOptStderr.text || "").trim();
                    root.steamOptError = err !== "" ? err : ("Scene optimization request failed (exit " + exitCode + ")");
                }
            }
        }
    }

    FocusScope {
        id: mainFocus
        anchors.fill: parent
        focus: true

        Column {
            id: mainCol
            anchors.fill: parent
            anchors.margins: Theme.spacingL
            spacing: Theme.spacingM

            // Draggable Floating Window Header
            DCommon.DWindowHeader {
                id: headerRow
                width: parent.width
                controls: windowControls
                title: "Wallpaper Downloader"
                subtitle: "Saves to: " + root.resolvedDownloadDir()
                          + (root.targetScreenName !== "" && SessionData.perMonitorWallpaper ? ("  ·  Target: " + root.targetScreenName) : "")
                titleAlignment: Text.AlignLeft
                horizontalPadding: 0
                verticalPadding: Theme.spacingXS
                closeTooltipText: "Close (Esc)"
                onCloseRequested: root.hide()

                Rectangle {
                    visible: root.videoOptimizeEnabled
                    anchors.verticalCenter: parent.verticalCenter
                    height: 22
                    width: videoOptBadgeRow.implicitWidth + 14
                    radius: 11
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.14)
                    border.width: 1
                    border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)

                    Row {
                        id: videoOptBadgeRow
                        anchors.centerIn: parent
                        spacing: 4

                        DCommon.DIcon {
                            name: "tune"
                            size: 13
                            color: Theme.primary
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: root.videoOptimizeBadgeText
                            font.pixelSize: Theme.fontSizeSmall - 1
                            font.weight: Font.Medium
                            color: Theme.primary
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }

                // Source Tabs
                Flow {
                    id: sourceTabs
                    width: parent.width
                    spacing: Theme.spacingXS

                    Repeater {
                        model: root.visibleSources

                        delegate: DCommon.DButton {
                            required property var modelData
                            readonly property bool hasKey: root.sourceHasKey(modelData)
                            text: modelData.label + (modelData.media === "video" ? " · MP4" : "") + (hasKey ? "" : " (Key)")
                            iconName: modelData.id === "steam" ? "sports_esports" : (modelData.media === "video" ? "movie" : "image")
                            variant: root.activeSource === modelData.id ? "filled" : "tonal"
                            buttonHeight: 34
                            horizontalPadding: Theme.spacingM
                            onClicked: root.selectSource(modelData.id)
                        }
                    }
                }

                // Search Bar
                Row {
                    id: searchBar
                    width: parent.width
                    spacing: Theme.spacingS
                    visible: root.activeSourceSpec.searchable

                    DCommon.DSearchField {
                        id: searchInput
                        width: parent.width - searchBtn.width - refreshBtn.width - Theme.spacingS * 2
                        placeholderText: root.activeSource === "steam"
                                         ? "Search Steam Workshop or paste Workshop URL / ID..."
                                         : ("Search " + root.activeSourceSpec.label + "...")
                        text: root.searchQuery
                        onTextChanged: root.searchQuery = text
                        onAccepted: root.submitSearch()
                    }

                    DCommon.DButton {
                        id: searchBtn
                        text: "Search"
                        iconName: "search"
                        anchors.verticalCenter: parent.verticalCenter
                        enabled: !root.loading && root.sourceHasKey(root.activeSourceSpec)
                        onClicked: root.submitSearch()
                    }

                    DCommon.DActionButton {
                        id: refreshBtn
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "refresh"
                        tooltipText: "Refresh"
                        enabled: !root.loading && root.sourceHasKey(root.activeSourceSpec)
                        onClicked: root.runSearch(false)
                    }
                }

                // Contextual Filters
                Flow {
                    id: filterBar
                    width: parent.width
                    spacing: Theme.spacingXS
                    visible: root.sourceHasKey(root.activeSourceSpec)

                    // Wallhaven filters
                    Repeater {
                        model: root.activeSource === "wallhaven" ? [
                            { key: "gen", label: "General", active: root.whCatGeneral },
                            { key: "anime", label: "Anime", active: root.whCatAnime },
                            { key: "people", label: "People", active: root.whCatPeople }
                        ] : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: modelData.active ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                if (modelData.key === "gen") root.whCatGeneral = !root.whCatGeneral;
                                else if (modelData.key === "anime") root.whCatAnime = !root.whCatAnime;
                                else if (modelData.key === "people") root.whCatPeople = !root.whCatPeople;
                                root.whCollectionId = "";
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "wallhaven" ? [
                            { key: "sfw", label: "SFW", active: root.whPurSfw, enabled: true },
                            { key: "sketchy", label: "Sketchy", active: root.whPurSketchy, enabled: true },
                            { key: "nsfw", label: "NSFW", active: root.whPurNsfw, enabled: root.apiKeyFor("wallhaven") !== "" }
                        ] : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: modelData.active ? "filled" : "outlined"
                            enabled: modelData.enabled
                            tooltipText: modelData.enabled ? null : "Add a Wallhaven API key in Settings"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                if (modelData.key === "sfw") root.whPurSfw = !root.whPurSfw;
                                else if (modelData.key === "sketchy") root.whPurSketchy = !root.whPurSketchy;
                                else if (modelData.key === "nsfw") root.whPurNsfw = !root.whPurNsfw;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "wallhaven" ? root.wallhavenSortings : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.whSorting === modelData.value && root.whCollectionId === "" ? "tonal" : "text"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.whCollectionId = "";
                                root.whSorting = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "wallhaven" && root.whSorting === "toplist" && root.whCollectionId === "" ? root.wallhavenRanges : []

                        delegate: DCommon.DButton {
                            required property string modelData
                            text: modelData
                            variant: root.whTopRange === modelData ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.whTopRange = modelData;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "wallhaven" ? root.wallhavenResolutions : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.whAtleast === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.whCollectionId = "";
                                root.whAtleast = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "wallhaven" ? root.wallhavenRatios : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.whRatios === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.whCollectionId = "";
                                root.whRatios = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "wallhaven" ? root.wallhavenColors : []

                        delegate: Rectangle {
                            required property string modelData
                            width: 24
                            height: 24
                            radius: 12
                            color: modelData === "" ? Theme.cardSurface : ("#" + modelData)
                            border.width: root.whColor === modelData ? 2 : 1
                            border.color: root.whColor === modelData ? Theme.primary : Theme.outlineMedium

                            DCommon.DIcon {
                                anchors.centerIn: parent
                                visible: modelData === ""
                                name: "block"
                                size: 14
                                color: Theme.surfaceVariantText
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.whCollectionId = "";
                                    root.whColor = modelData;
                                    root.saveDownloaderState();
                                    root.runSearch(false);
                                }
                            }
                        }
                    }

                    // Wallhaven user collections when username is configured
                    Repeater {
                        model: root.activeSource === "wallhaven" && root.whCollections.length > 0 ? root.whCollections : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label + " (" + modelData.count + ")"
                            iconName: "collections_bookmark"
                            variant: root.whCollectionId === String(modelData.id) ? "filled" : "tonal"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                const cid = String(modelData.id);
                                root.whCollectionId = root.whCollectionId === cid ? "" : cid;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    // Bing filters
                    Repeater {
                        model: root.activeSource === "bing" ? root.bingMarkets : []

                        delegate: DCommon.DButton {
                            required property string modelData
                            text: modelData
                            variant: root.effectiveBingMarket === modelData ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.bingMarketOverride = modelData;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    // Unsplash filters
                    Repeater {
                        model: root.activeSource === "unsplash" ? [
                            { value: "relevant", label: "Relevant" },
                            { value: "latest", label: "Latest" }
                        ] : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.usOrderBy === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.usOrderBy = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "unsplash" ? root.unsplashOrientations : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.usOrientation === modelData.value ? "tonal" : "text"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.usOrientation = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "unsplash" ? root.unsplashColors : []

                        delegate: Rectangle {
                            required property var modelData
                            width: 24
                            height: 24
                            radius: 12
                            color: modelData.hex === "" ? Theme.cardSurface : modelData.hex
                            border.width: root.usColor === modelData.value ? 2 : 1
                            border.color: root.usColor === modelData.value ? Theme.primary : Theme.outlineMedium

                            DCommon.DIcon {
                                anchors.centerIn: parent
                                visible: modelData.hex === ""
                                name: "block"
                                size: 14
                                color: Theme.surfaceVariantText
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.usColor = modelData.value;
                                    root.saveDownloaderState();
                                    root.runSearch(false);
                                }
                            }
                        }
                    }

                    // Pexels photo filters
                    Repeater {
                        model: root.activeSource === "pexels" ? root.pexelsOrientations : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.pxOrientation === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.pxOrientation = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "pexels" ? root.pexelsSizes : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.pxSize === modelData.value ? "tonal" : "text"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.pxSize = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "pexels" ? root.pexelsColors : []

                        delegate: Rectangle {
                            required property var modelData
                            width: 24
                            height: 24
                            radius: 12
                            color: modelData.hex === "" ? Theme.cardSurface : modelData.hex
                            border.width: root.pxColor === modelData.value ? 2 : 1
                            border.color: root.pxColor === modelData.value ? Theme.primary : Theme.outlineMedium

                            DCommon.DIcon {
                                anchors.centerIn: parent
                                visible: modelData.hex === ""
                                name: "block"
                                size: 14
                                color: Theme.surfaceVariantText
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.pxColor = modelData.value;
                                    root.saveDownloaderState();
                                    root.runSearch(false);
                                }
                            }
                        }
                    }

                    // Pexels video filters
                    Repeater {
                        model: root.activeSource === "pexels-video" ? root.pexelsOrientations : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.pxvOrientation === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.pxvOrientation = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "pexels-video" ? root.pexelsSizes : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.pxvSize === modelData.value ? "tonal" : "text"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.pxvSize = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    // Pixabay video filters
                    Repeater {
                        model: root.activeSource === "pixabay-video" ? [
                            { value: "popular", label: "Popular" },
                            { value: "latest", label: "Latest" }
                        ] : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.pbxOrder === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.pbxOrder = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "pixabay-video" ? [
                            { value: "all", label: "All Types" },
                            { value: "film", label: "Film" },
                            { value: "animation", label: "Animation" }
                        ] : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.pbxVideoType === modelData.value ? "tonal" : "text"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.pbxVideoType = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "pixabay-video" ? root.pixabayCategories : []

                        delegate: DCommon.DButton {
                            required property string modelData
                            text: modelData === "" ? "All" : (modelData.charAt(0).toUpperCase() + modelData.slice(1))
                            variant: root.pbxCategory === modelData ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.pbxCategory = modelData;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    // Steam Workshop filters
                    Repeater {
                        model: root.activeSource === "steam" ? [
                            { value: "online", label: "Online" },
                            { value: "local", label: "Installed (" + (Number(root.steamStatus.local_total) || 0) + ")" }
                        ] : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.steamView === modelData.value ? "filled" : "tonal"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.steamView = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "steam" ? root.steamTypeOpts : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.steamType === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.steamType = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "steam" && root.steamView === "online" ? root.steamSorts : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.steamSort === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.steamSort = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "steam" && root.steamView === "online" && root.steamSort === "3" ? root.steamTrendDayOpts : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.steamTrendDays === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.steamTrendDays = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    DCommon.DButton {
                        visible: root.activeSource === "steam" && root.steamView === "online"
                        text: root.steamAllowNsfw ? "NSFW: On" : "SFW"
                        variant: root.steamAllowNsfw ? "filled" : "outlined"
                        buttonHeight: 28
                        horizontalPadding: Theme.spacingS
                        minimumWidth: 0
                        onClicked: {
                            root.steamAllowNsfw = !root.steamAllowNsfw;
                            root.saveDownloaderState();
                            root.runSearch(false);
                        }
                    }

                    Repeater {
                        model: root.activeSource === "steam" ? root.steamResolutionOpts : []

                        delegate: DCommon.DButton {
                            required property var modelData
                            text: modelData.label
                            variant: root.steamResolution === modelData.value ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.steamResolution = modelData.value;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    Repeater {
                        model: root.activeSource === "steam" ? root.steamCategoryOpts : []

                        delegate: DCommon.DButton {
                            required property string modelData
                            text: modelData === "" ? "All Tags" : modelData
                            variant: root.steamCategory === modelData ? "filled" : "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            minimumWidth: 0
                            onClicked: {
                                root.steamCategory = modelData;
                                root.saveDownloaderState();
                                root.runSearch(false);
                            }
                        }
                    }

                    DCommon.DButton {
                        visible: root.activeSource === "steam"
                        text: "Rescan Local"
                        iconName: "folder_open"
                        variant: "tonal"
                        buttonHeight: 28
                        horizontalPadding: Theme.spacingS
                        minimumWidth: 0
                        onClicked: {
                            root.refreshSteamStatus();
                            root.runSearch(false);
                        }
                    }

                    DCommon.DButton {
                        visible: root.activeSource === "steam" && root.steamDownloadMode === "auto"
                        text: root.steamStatus.steam_client_running
                              ? "Auto: Steam Open"
                              : (root.effectiveSteamMode === "steamcmd" ? "Auto: SteamCMD" : "Auto: Open in Steam")
                        iconName: root.steamStatus.steam_client_running ? "open_in_new" : (root.effectiveSteamMode === "steamcmd" ? "bolt" : "open_in_new")
                        variant: "outlined"
                        buttonHeight: 28
                        horizontalPadding: Theme.spacingS
                        minimumWidth: 0
                        onClicked: root.refreshSteamStatus()
                    }
                }

                // Steam Workshop inline hint banner (no API key or missing skwd-paper)
                Rectangle {
                    id: steamBanner
                    width: parent.width
                    visible: root.activeSource === "steam"
                             && ((root.steamView === "online" && root.apiKeyFor("steam") === "")
                                 || !root.steamStatus.skwd_paper_ready)
                    height: steamBannerCol.implicitHeight + Theme.spacingS * 2
                    radius: Theme.cornerRadius
                    color: Theme.surfaceContainerHigh
                    border.width: 1
                    border.color: Theme.outlineMedium

                    Column {
                        id: steamBannerCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.spacingS
                        spacing: Theme.spacingXS

                        Row {
                            width: parent.width
                            spacing: Theme.spacingS

                            DCommon.DIcon {
                                name: "info"
                                size: 16
                                color: Theme.primary
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            StyledText {
                                width: parent.width - 28
                                anchors.verticalCenter: parent.verticalCenter
                                wrapMode: Text.WordWrap
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                text: {
                                    const parts = [];
                                    if (root.steamView === "online" && root.apiKeyFor("steam") === "") {
                                        parts.push("Add a free Steam Web API key in Settings > Wallpaper Engine for full online search (enter \"localhost\" as the domain name). You can already paste a Workshop URL/ID or open Installed (Local).");
                                    }
                                    if (!root.steamStatus.skwd_paper_ready) {
                                        parts.push("Video items play natively in DMS. Scene items need optional skwd-paper installed.");
                                    }
                                    return parts.join(" ");
                                }
                            }
                        }

                        Flow {
                            width: parent.width
                            spacing: Theme.spacingXS
                            visible: root.steamView === "online" && root.apiKeyFor("steam") === ""

                            DCommon.DButton {
                                text: "Open Steam API Key Page"
                                iconName: "open_in_new"
                                variant: "tonal"
                                buttonHeight: 28
                                horizontalPadding: Theme.spacingS
                                onClicked: root.openExternalUrl("https://steamcommunity.com/dev/apikey")
                            }

                            DCommon.DButton {
                                text: "Copy Link"
                                iconName: "content_copy"
                                variant: "outlined"
                                buttonHeight: 28
                                horizontalPadding: Theme.spacingS
                                onClicked: root.copyToClipboard("https://steamcommunity.com/dev/apikey", "Steam Web API Key URL")
                            }
                        }
                    }
                }

                // Grid / States container
                Item {
                    id: gridArea
                    width: parent.width
                    clip: true
                    height: Math.max(120, mainCol.height - headerRow.height - sourceTabs.height
                                    - (searchBar.visible ? searchBar.height + Theme.spacingM : 0)
                                    - (filterBar.visible ? filterBar.height + Theme.spacingM : 0)
                                    - (steamBanner.visible ? steamBanner.height + Theme.spacingM : 0)
                                    - footerBar.height - Theme.spacingM * 3)

                    readonly property int cols: Math.max(2, Math.floor((width + Theme.spacingM) / (280 + Theme.spacingM)))
                    readonly property int cellW: Math.floor((width + Theme.spacingM) / cols)
                    readonly property int tileWidth: Math.max(160, cellW - Theme.spacingM)
                    readonly property int tileHeight: Math.round(tileWidth * 9 / 16) + 54
                    readonly property int gridTotalWidth: cols * cellW

                    GridView {
                        id: gridView
                        x: Math.floor((gridArea.width - (gridArea.gridTotalWidth - Theme.spacingM)) / 2)
                        y: 0
                        width: gridArea.gridTotalWidth
                        height: gridArea.height
                        clip: true
                        visible: root.sourceHasKey(root.activeSourceSpec) && resultsModel.count > 0
                        cellWidth: gridArea.cellW
                        cellHeight: gridArea.tileHeight + Theme.spacingM
                        model: resultsModel
                        cacheBuffer: 600

                        function maybeLoadMore() {
                            if (!root.visible || root.loading || root.appending)
                                return;
                            if (!root.sourceHasKey(root.activeSourceSpec))
                                return;
                            if (root.currentPage >= root.lastPage || resultsModel.count === 0)
                                return;
                            if (root._emptyAppendStreak >= 2)
                                return;
                            if (contentHeight <= 0)
                                return;
                            const threshold = Math.max(gridArea.tileHeight * 1.8, 360);
                            if (contentHeight - (contentY + height) <= threshold) {
                                root.runSearch(true);
                            }
                        }

                        onContentYChanged: maybeLoadMore()
                        onContentHeightChanged: Qt.callLater(maybeLoadMore)
                        onHeightChanged: Qt.callLater(maybeLoadMore)

                        delegate: Item {
                            required property int index
                            required property string itemId
                            required property string sourceId
                            required property string media_type
                            required property string full_url
                            required property string preview_url
                            required property string thumb_url
                            required property string resolution
                            required property real file_size
                            required property real duration
                            required property string purity
                            required property string category
                            required property string title
                            required property string attribution
                            required property string attribution_url
                            required property string track_url
                            required property bool downloaded
                            required property string local_path
                            required property string we_type
                            required property bool local_workshop

                            readonly property bool isDownloadingThis: root.downloadBusy && root.downloadingSource === sourceId && root.downloadingItemId === itemId
                            readonly property bool isSteam: sourceId === "steam"
                            readonly property bool steamReadyLocal: isSteam && (downloaded || local_workshop)

                            width: gridArea.tileWidth
                            height: gridArea.tileHeight

                            Rectangle {
                                id: card
                                anchors.fill: parent
                                radius: Theme.cornerRadius
                                color: Theme.cardSurface
                                border.width: 1
                                border.color: cardHover.containsMouse ? Theme.primary : Theme.outlineMedium
                                clip: true

                                Item {
                                    id: thumbBox
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: parent.height - 54
                                    clip: true

                                    Rectangle {
                                        anchors.fill: parent
                                        color: Theme.surfaceContainerHigh
                                    }

                                    Image {
                                        id: thumbImg
                                        anchors.fill: parent
                                        source: thumb_url
                                        asynchronous: true
                                        cache: true
                                        fillMode: Image.PreserveAspectCrop
                                        sourceSize.width: 480
                                    }

                                    DCommon.DIcon {
                                        anchors.centerIn: parent
                                        visible: thumbImg.status === Image.Error
                                        name: media_type === "video" ? "movie" : "broken_image"
                                        size: 28
                                        color: Theme.surfaceVariantText
                                    }

                                    // Top-left resolution / video duration badge
                                    Row {
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.margins: Theme.spacingXS
                                        spacing: Theme.spacingXS

                                        Rectangle {
                                            visible: resolution !== ""
                                            height: 22
                                            width: resText.implicitWidth + 12
                                            radius: 11
                                            color: Qt.rgba(0, 0, 0, 0.65)

                                            StyledText {
                                                id: resText
                                                anchors.centerIn: parent
                                                text: resolution
                                                font.pixelSize: Theme.fontSizeSmall - 1
                                                color: "#ffffff"
                                            }
                                        }

                                        Rectangle {
                                            visible: media_type === "video" || we_type !== ""
                                            height: 22
                                            width: vidText.implicitWidth + 12
                                            radius: 11
                                            color: we_type === "scene"
                                                   ? Qt.rgba(0.55, 0.25, 0.85, 0.88)
                                                   : Qt.rgba(0.1, 0.45, 0.9, 0.85)

                                            StyledText {
                                                id: vidText
                                                anchors.centerIn: parent
                                                text: {
                                                    if (we_type === "scene")
                                                        return "Scene · skwd-paper";
                                                    if (we_type === "video")
                                                        return "Video · DMS";
                                                    return "VIDEO" + (duration > 0 ? (" · " + root.formatDuration(duration)) : "");
                                                }
                                                font.pixelSize: Theme.fontSizeSmall - 1
                                                color: "#ffffff"
                                            }
                                        }
                                    }

                                    // Top-right Saved / Local badge
                                    Rectangle {
                                        visible: downloaded || local_workshop
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: Theme.spacingXS
                                        height: 22
                                        width: savedRow.implicitWidth + 12
                                        radius: 11
                                        color: Theme.primary

                                        Row {
                                            id: savedRow
                                            anchors.centerIn: parent
                                            spacing: 4

                                            DCommon.DIcon {
                                                name: "check"
                                                size: 13
                                                color: Theme.primaryText
                                                anchors.verticalCenter: parent.verticalCenter
                                            }

                                            StyledText {
                                                text: local_workshop ? "Local" : "Saved"
                                                font.pixelSize: Theme.fontSizeSmall - 1
                                                color: Theme.primaryText
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: cardHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.openDetailFromModel(index)
                                    }
                                }

                                // Card Footer
                                Item {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 54

                                    DCommon.M3WaveProgress {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        height: 6
                                        visible: isDownloadingThis
                                        value: root.downloadProgress
                                        isPlaying: isDownloadingThis
                                    }

                                    Row {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.margins: Theme.spacingS
                                        spacing: Theme.spacingXS

                                        DCommon.DButton {
                                            visible: !isSteam || steamReadyLocal || root.effectiveSteamMode === "steamcmd"
                                            width: (!isSteam || steamReadyLocal || root.effectiveSteamMode === "steamcmd")
                                                   ? Math.floor((parent.width - Theme.spacingXS) / 2)
                                                   : 0
                                            buttonHeight: 32
                                            horizontalPadding: Theme.spacingS
                                            minimumWidth: 0
                                            text: isDownloadingThis
                                                  ? (Math.round(root.downloadProgress * 100) + "%")
                                                  : (steamReadyLocal ? "Prepare" : (downloaded ? "Saved" : "Save"))
                                            iconName: (downloaded && !local_workshop) ? "check_circle" : "download"
                                            variant: downloaded ? "outlined" : "tonal"
                                            enabled: !isDownloadingThis && (!root.downloadBusy || (downloaded && !local_workshop))
                                            onClicked: {
                                                root.requestDownload({
                                                    id: itemId,
                                                    source: sourceId,
                                                    media_type: media_type,
                                                    full_url: full_url,
                                                    track_url: track_url,
                                                    downloaded: downloaded,
                                                    local_path: local_path,
                                                    we_type: we_type,
                                                    local_workshop: local_workshop
                                                }, false, "");
                                            }
                                        }

                                        DCommon.DButton {
                                            width: (!isSteam || steamReadyLocal || root.effectiveSteamMode === "steamcmd")
                                                   ? Math.floor((parent.width - Theme.spacingXS) / 2)
                                                   : parent.width
                                            buttonHeight: 32
                                            horizontalPadding: Theme.spacingS
                                            minimumWidth: 0
                                            text: (isSteam && !steamReadyLocal && root.effectiveSteamMode === "steam-client")
                                                  ? "Subscribe in Steam"
                                                  : "Apply"
                                            iconName: (isSteam && !steamReadyLocal && root.effectiveSteamMode === "steam-client")
                                                      ? "open_in_new"
                                                      : "wallpaper"
                                            variant: "filled"
                                            enabled: (isSteam && !steamReadyLocal && root.effectiveSteamMode === "steam-client")
                                                     || !root.downloadBusy
                                                     || (downloaded && !local_workshop)
                                            onClicked: {
                                                root.requestDownload({
                                                    id: itemId,
                                                    source: sourceId,
                                                    media_type: media_type,
                                                    full_url: full_url,
                                                    track_url: track_url,
                                                    downloaded: downloaded,
                                                    local_path: local_path,
                                                    we_type: we_type,
                                                    local_workshop: local_workshop
                                                }, true, root.targetScreenName);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Loading spinner overlay
                    DCommon.DSpinner {
                        anchors.centerIn: parent
                        size: 36
                        visible: root.loading && resultsModel.count === 0
                    }

                    // Missing API key state
                    Column {
                        anchors.centerIn: parent
                        width: Math.min(parent.width - Theme.spacingL * 2, 460)
                        spacing: Theme.spacingM
                        visible: !root.sourceHasKey(root.activeSourceSpec)

                        DCommon.DIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: "vpn_key"
                            size: 40
                            color: Theme.primary
                        }

                        StyledText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: root.activeSourceSpec.label + " requires a free API key"
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.Bold
                            color: Theme.surfaceText
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: "Create a free key at " + root.activeSourceSpec.keyUrl
                                  + " and add it under Settings -> Plugins -> Skwd Transitions -> Wallpaper Downloader."
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                        }

                        Flow {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: Theme.spacingS

                            DCommon.DButton {
                                visible: root.fullKeyUrl(root.activeSourceSpec) !== ""
                                text: "Open Key Page"
                                iconName: "open_in_new"
                                variant: "filled"
                                onClicked: root.openExternalUrl(root.fullKeyUrl(root.activeSourceSpec))
                            }

                            DCommon.DButton {
                                visible: root.fullKeyUrl(root.activeSourceSpec) !== ""
                                text: "Copy Link"
                                iconName: "content_copy"
                                variant: "tonal"
                                onClicked: root.copyToClipboard(
                                    root.fullKeyUrl(root.activeSourceSpec),
                                    root.activeSourceSpec.label + " API Key URL"
                                )
                            }

                            DCommon.DButton {
                                text: "Open Settings"
                                iconName: "settings"
                                variant: "outlined"
                                onClicked: {
                                    root.hide();
                                    Qt.callLater(() => root.openSettingsRequested());
                                }
                            }
                        }
                    }

                    // Empty / error state
                    Column {
                        anchors.centerIn: parent
                        width: Math.min(parent.width - Theme.spacingL * 2, 460)
                        spacing: Theme.spacingS
                        visible: root.sourceHasKey(root.activeSourceSpec) && !root.loading && resultsModel.count === 0

                        DCommon.DIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: root.errorMessage !== "" ? "error_outline" : "search_off"
                            size: 36
                            color: root.errorMessage !== "" ? Theme.error : Theme.surfaceVariantText
                        }

                        StyledText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: root.errorMessage !== "" ? root.errorMessage : "No wallpapers found"
                            font.pixelSize: Theme.fontSizeSmall
                            color: root.errorMessage !== "" ? Theme.error : Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                        }

                        DCommon.DButton {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "Retry"
                            iconName: "refresh"
                            variant: "tonal"
                            onClicked: root.runSearch(false)
                        }
                    }
                }

                // Footer Bar
                Row {
                    id: footerBar
                    width: parent.width
                    height: 38
                    spacing: Theme.spacingM

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                               - (loadingMoreIndicator.visible ? loadingMoreIndicator.width + Theme.spacingM : 0)
                               - (cancelDlBtn.visible ? cancelDlBtn.width + Theme.spacingM : 0)
                        text: {
                            if (root.errorMessage !== "")
                                return root.errorMessage;
                            if (root.statusBanner !== "")
                                return root.statusBanner;
                            if (!root.sourceHasKey(root.activeSourceSpec))
                                return "";
                            return resultsModel.count + " shown · Page " + root.currentPage + " / " + root.lastPage
                                   + (root.totalResults > 0 ? (" · " + root.totalResults + " total") : "");
                        }
                        font.pixelSize: Theme.fontSizeSmall
                        color: root.errorMessage !== "" ? Theme.error : Theme.surfaceVariantText
                        elide: Text.ElideRight
                    }

                    DCommon.DButton {
                        id: cancelDlBtn
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.downloadBusy
                        text: "Cancel Download"
                        iconName: "stop"
                        variant: "tonal"
                        danger: true
                        buttonHeight: 34
                        onClicked: root.cancelDownload()
                    }

                    Row {
                        id: loadingMoreIndicator
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.appending
                        spacing: Theme.spacingXS

                        DCommon.DSpinner {
                            size: 16
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: "Loading more..."
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }

            // In-window Large Detail Preview Overlay
            Rectangle {
                id: detailOverlay
                anchors.fill: parent
                z: 20
                visible: root.detailItem !== null
                color: Theme.floatingWindowSurface
                radius: 0

                readonly property bool isVideo: root.detailItem !== null
                                                && root.detailItem.media_type === "video"
                                                && (root.detailItem.source !== "steam"
                                                    || (root.detailItem.local_path !== ""
                                                        && /\.(mp4|webm|mkv|mov)$/i.test(root.detailItem.local_path)))
                readonly property bool isSteamDetail: root.detailItem !== null && root.detailItem.source === "steam"
                readonly property bool steamDetailReady: isSteamDetail && (root.detailItem.downloaded || root.detailItem.local_workshop)
                readonly property bool isDownloadingDetail: root.downloadBusy && root.detailItem !== null
                                                            && root.downloadingSource === root.detailItem.source
                                                            && root.downloadingItemId === root.detailItem.id

                Column {
                    anchors.fill: parent
                    anchors.margins: Theme.spacingL
                    spacing: Theme.spacingM

                    // Detail Top Bar
                    Row {
                        id: detailTopBar
                        width: parent.width
                        spacing: Theme.spacingM

                        DCommon.DButton {
                            text: "Back"
                            iconName: "arrow_back"
                            variant: "tonal"
                            buttonHeight: 34
                            onClicked: root.detailItem = null
                        }

                        Column {
                            width: parent.width - 200
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            StyledText {
                                width: parent.width
                                text: root.detailItem ? (root.detailItem.title !== "" ? root.detailItem.title : (root.detailItem.source + " · " + root.detailItem.id)) : ""
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.Bold
                                color: Theme.surfaceText
                                elide: Text.ElideRight
                            }

                            StyledText {
                                width: parent.width
                                text: {
                                    if (!root.detailItem)
                                        return "";
                                    const parts = [];
                                    if (root.detailItem.resolution) parts.push(root.detailItem.resolution);
                                    if (root.detailItem.file_size > 0) parts.push(root.formatBytes(root.detailItem.file_size));
                                    if (root.detailItem.duration > 0) parts.push(root.formatDuration(root.detailItem.duration));
                                    if (root.detailItem.category) parts.push(root.detailItem.category);
                                    if (root.detailItem.purity) parts.push(root.detailItem.purity.toUpperCase());
                                    if (root.detailItem.attribution) parts.push(root.detailItem.attribution);
                                    return parts.join(" · ");
                                }
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                elide: Text.ElideRight
                            }
                        }

                        DCommon.DActionButton {
                            visible: detailOverlay.isVideo && detailVideoLoader.status === Loader.Ready
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: root.detailVideoPlaying ? "pause" : "play_arrow"
                            tooltipText: root.detailVideoPlaying ? "Pause preview" : "Play preview"
                            onClicked: root.detailVideoPlaying = !root.detailVideoPlaying
                        }
                    }

                    // Large Media Preview Area + Optional Scene Properties Side Panel
                    Row {
                        id: detailBodyRow
                        width: parent.width
                        height: Math.max(200, parent.height - detailTopBar.height - detailActions.height - Theme.spacingM * 2)
                        spacing: Theme.spacingM

                        Rectangle {
                            id: detailMediaBox
                            width: root.steamPropsOpen
                                ? Math.max(180, parent.width - propsPanel.width - Theme.spacingM)
                                : (root.steamOptOpen ? Math.max(180, parent.width - sceneOptPanel.width - Theme.spacingM) : parent.width)
                            height: parent.height
                            radius: Theme.cornerRadius
                            color: "#0b0d10"
                            clip: true

                            Image {
                                anchors.fill: parent
                                source: root.detailItem
                                        ? (detailOverlay.isVideo || detailOverlay.isSteamDetail
                                           ? root.detailItem.thumb_url
                                           : (root.detailItem.downloaded && root.detailItem.local_path ? root.fileUrl(root.detailItem.local_path) : root.detailItem.preview_url))
                                        : ""
                                asynchronous: true
                                cache: true
                                fillMode: Image.PreserveAspectFit
                            }

                            Loader {
                                id: detailVideoLoader
                                anchors.fill: parent
                                active: detailOverlay.isVideo && root.detailVideoEnabled
                                source: Qt.resolvedUrl("./WallpaperVideoPreview.qml")

                                onLoaded: {
                                    if (!item || !root.detailItem)
                                        return;
                                    item.source = root.detailItem.downloaded && root.detailItem.local_path
                                                  ? root.fileUrl(root.detailItem.local_path)
                                                  : root.detailItem.preview_url;
                                    item.playing = root.detailVideoPlaying;
                                }

                                Binding {
                                    target: detailVideoLoader.item
                                    property: "playing"
                                    value: root.detailVideoPlaying
                                    when: detailVideoLoader.item !== null
                                }

                                Binding {
                                    target: detailVideoLoader.item
                                    property: "source"
                                    value: root.detailItem && detailOverlay.isVideo
                                           ? (root.detailItem.downloaded && root.detailItem.local_path ? root.fileUrl(root.detailItem.local_path) : root.detailItem.preview_url)
                                           : ""
                                    when: detailVideoLoader.item !== null
                                }
                            }

                            StyledText {
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottomMargin: Theme.spacingS
                                visible: detailOverlay.isVideo && detailVideoLoader.status === Loader.Error
                                text: "QtMultimedia unavailable — showing static thumbnail preview"
                                font.pixelSize: Theme.fontSizeSmall
                                color: "#e0e0e0"
                            }
                        }

                        Rectangle {
                            id: propsPanel
                            visible: root.steamPropsOpen
                            width: Math.min(340, Math.floor(parent.width * 0.42))
                            height: parent.height
                            radius: Theme.cornerRadius
                            color: Theme.cardSurface
                            border.width: 1
                            border.color: Theme.outlineMedium
                            clip: true

                            Column {
                                anchors.fill: parent
                                anchors.margins: Theme.spacingM
                                spacing: Theme.spacingS

                                Row {
                                    id: propsHeaderRow
                                    width: parent.width
                                    spacing: Theme.spacingS

                                    StyledText {
                                        width: parent.width - propsCloseBtn.width - Theme.spacingS
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Scene Properties"
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Font.Bold
                                        color: Theme.surfaceText
                                    }

                                    DCommon.DActionButton {
                                        id: propsCloseBtn
                                        iconName: "close"
                                        tooltipText: "Close"
                                        onClicked: root.steamPropsOpen = false
                                    }
                                }

                                StyledText {
                                    id: propsErrText
                                    width: parent.width
                                    visible: root.steamPropsError !== ""
                                    text: root.steamPropsError
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.error
                                    wrapMode: Text.WordWrap
                                }

                                DCommon.DSpinner {
                                    id: propsSpinner
                                    visible: root.steamPropsLoading
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    size: 28
                                }

                                Flickable {
                                    id: propsFlick
                                    width: parent.width
                                    height: Math.max(60, parent.height - propsHeaderRow.height - propsFooterRow.height
                                                     - (propsErrText.visible ? propsErrText.height + Theme.spacingS : 0)
                                                     - (propsSpinner.visible ? propsSpinner.height + Theme.spacingS : 0)
                                                     - Theme.spacingS * 2)
                                    contentWidth: width
                                    contentHeight: propsCol.implicitHeight
                                    clip: true

                                    Column {
                                        id: propsCol
                                        width: propsFlick.width
                                        spacing: Theme.spacingM

                                        StyledText {
                                            width: parent.width
                                            visible: !root.steamPropsLoading && root.steamPropsList.length === 0 && root.steamPropsError === ""
                                            text: "No editable properties declared by this scene."
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceVariantText
                                            wrapMode: Text.WordWrap
                                        }

                                        Repeater {
                                            model: root.steamPropsList

                                            delegate: Column {
                                                required property var modelData
                                                readonly property string propName: String(modelData.name || "")
                                                readonly property string propType: String(modelData.type || "")
                                                readonly property var currentVal: root.steamPropsDraft[propName] !== undefined
                                                                                  ? root.steamPropsDraft[propName]
                                                                                  : modelData.value
                                                readonly property real sliderFactor: root.propSliderScale(modelData)
                                                readonly property int sliderMin: Math.round((modelData.min !== undefined && modelData.min !== null ? Number(modelData.min) : 0) * sliderFactor)
                                                readonly property int sliderMax: Math.round((modelData.max !== undefined && modelData.max !== null ? Number(modelData.max) : 100) * sliderFactor)

                                                width: propsCol.width
                                                spacing: Theme.spacingXS

                                                // bool
                                                DCommon.DToggle {
                                                    visible: propType === "bool"
                                                    width: parent.width
                                                    text: String(modelData.label || propName)
                                                    checked: !!currentVal
                                                    onToggled: checked => root.updateSteamPropDraft(propName, checked)
                                                }

                                                // slider
                                                Row {
                                                    visible: propType === "slider"
                                                    width: parent.width

                                                    StyledText {
                                                        width: parent.width - sliderValText.implicitWidth - Theme.spacingS
                                                        text: String(modelData.label || propName)
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        font.weight: Font.Medium
                                                        color: Theme.surfaceText
                                                        elide: Text.ElideRight
                                                    }

                                                    StyledText {
                                                        id: sliderValText
                                                        text: String(currentVal)
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        color: Theme.primary
                                                    }
                                                }

                                                DCommon.DSlider {
                                                    visible: propType === "slider"
                                                    width: parent.width
                                                    showValue: false
                                                    enabled: sliderMax > sliderMin
                                                    minimum: sliderMin
                                                    maximum: Math.max(sliderMin + 1, sliderMax)
                                                    step: Math.max(1, Math.round((modelData.step !== undefined && modelData.step !== null ? Number(modelData.step) : 1) * sliderFactor))
                                                    value: Math.max(sliderMin, Math.min(Math.max(sliderMin + 1, sliderMax), Math.round((currentVal !== undefined && currentVal !== null ? Number(currentVal) : sliderMin / sliderFactor) * sliderFactor)))
                                                    onSliderValueChanged: newVal => {
                                                        const realVal = newVal / sliderFactor;
                                                        const prec = Math.max(0, Math.min(4, Number(modelData.precision) || 0));
                                                        root.updateSteamPropDraft(propName, prec > 0 ? Number(realVal.toFixed(prec)) : Math.round(realVal));
                                                    }
                                                }

                                                // combo
                                                StyledText {
                                                    visible: propType === "combo" || propType === "color" || propType === "textinput"
                                                    width: parent.width
                                                    text: String(modelData.label || propName)
                                                    font.pixelSize: Theme.fontSizeSmall
                                                    font.weight: Font.Medium
                                                    color: Theme.surfaceText
                                                    elide: Text.ElideRight
                                                }

                                                Flow {
                                                    visible: propType === "combo"
                                                    width: parent.width
                                                    spacing: Theme.spacingXS

                                                    Repeater {
                                                        model: propType === "combo" && modelData.options ? modelData.options : []

                                                        delegate: DCommon.DButton {
                                                            required property var modelData
                                                            text: String(modelData.label || modelData.value || "")
                                                            variant: String(currentVal) === String(modelData.value) ? "filled" : "outlined"
                                                            buttonHeight: 28
                                                            horizontalPadding: Theme.spacingS
                                                            minimumWidth: 0
                                                            onClicked: root.updateSteamPropDraft(propName, String(modelData.value))
                                                        }
                                                    }
                                                }

                                                // color
                                                Row {
                                                    visible: propType === "color"
                                                    width: parent.width
                                                    spacing: Theme.spacingS

                                                    Rectangle {
                                                        width: 28
                                                        height: 28
                                                        radius: 6
                                                        color: /^#[0-9a-fA-F]{6}$/.test(String(currentVal || "")) ? String(currentVal) : "#000000"
                                                        border.width: 1
                                                        border.color: Theme.outlineMedium
                                                        anchors.verticalCenter: parent.verticalCenter
                                                    }

                                                    DCommon.DTextField {
                                                        width: parent.width - 36
                                                        text: String(currentVal || "#000000")
                                                        placeholderText: "#RRGGBB"
                                                        onTextChanged: {
                                                            if (text !== String(currentVal || "#000000"))
                                                                root.updateSteamPropDraft(propName, text);
                                                        }
                                                        onEditingFinished: root.updateSteamPropDraft(propName, text.trim())
                                                    }
                                                }

                                                Flow {
                                                    visible: propType === "color"
                                                    width: parent.width
                                                    spacing: Theme.spacingXS

                                                    Repeater {
                                                        model: propType === "color" ? root.steamQuickColors : []

                                                        delegate: Rectangle {
                                                            required property string modelData
                                                            width: 20
                                                            height: 20
                                                            radius: 10
                                                            color: modelData
                                                            border.width: String(currentVal).toLowerCase() === modelData ? 2 : 1
                                                            border.color: String(currentVal).toLowerCase() === modelData ? Theme.primary : Theme.outlineMedium

                                                            MouseArea {
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: root.updateSteamPropDraft(propName, modelData)
                                                            }
                                                        }
                                                    }
                                                }

                                                // textinput
                                                DCommon.DTextField {
                                                    visible: propType === "textinput"
                                                    width: parent.width
                                                    text: String(currentVal || "")
                                                    onTextChanged: {
                                                        if (text !== String(currentVal || ""))
                                                            root.updateSteamPropDraft(propName, text);
                                                    }
                                                    onEditingFinished: root.updateSteamPropDraft(propName, text)
                                                }
                                            }
                                        }
                                    }
                                }

                                Row {
                                    id: propsFooterRow
                                    width: parent.width
                                    spacing: Theme.spacingS

                                    DCommon.DButton {
                                        width: Math.floor((parent.width - Theme.spacingS) * 0.6)
                                        text: root.steamPropsSaving ? "Saving..." : "Apply & Save"
                                        iconName: "check"
                                        variant: "filled"
                                        buttonHeight: 32
                                        enabled: !root.steamPropsLoading && !root.steamPropsSaving && root.steamPropsList.length > 0
                                        onClicked: root.saveSteamProperties(false)
                                    }

                                    DCommon.DButton {
                                        width: Math.floor((parent.width - Theme.spacingS) * 0.4)
                                        text: "Reset"
                                        iconName: "restart_alt"
                                        variant: "outlined"
                                        buttonHeight: 32
                                        enabled: !root.steamPropsLoading && !root.steamPropsSaving && root.steamPropsHasOverrides
                                        onClicked: root.saveSteamProperties(true)
                                    }
                                }
                            }
                        }

                        Rectangle {
                            id: sceneOptPanel
                            visible: root.steamOptOpen
                            width: Math.min(340, Math.floor(parent.width * 0.42))
                            height: parent.height
                            radius: Theme.cornerRadius
                            color: Theme.cardSurface
                            border.width: 1
                            border.color: Theme.outlineMedium
                            clip: true

                            Column {
                                anchors.fill: parent
                                anchors.margins: Theme.spacingM
                                spacing: Theme.spacingS

                                Row {
                                    id: optHeaderRow
                                    width: parent.width
                                    spacing: Theme.spacingS

                                    StyledText {
                                        width: parent.width - optCloseBtn.width - Theme.spacingS
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Optimize Scene"
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Font.Bold
                                        color: Theme.surfaceText
                                    }

                                    DCommon.DActionButton {
                                        id: optCloseBtn
                                        iconName: "close"
                                        tooltipText: "Close"
                                        onClicked: root.steamOptOpen = false
                                    }
                                }

                                StyledText {
                                    id: optErrText
                                    width: parent.width
                                    visible: root.steamOptError !== ""
                                    text: root.steamOptError
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.error
                                    wrapMode: Text.WordWrap
                                }

                                DCommon.DSpinner {
                                    id: optSpinner
                                    visible: root.steamOptLoading
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    size: 28
                                }

                                Flickable {
                                    width: parent.width
                                    height: Math.max(60, parent.height - optHeaderRow.height - optFooterRow.height
                                                     - (optErrText.visible ? optErrText.height + Theme.spacingS : 0)
                                                     - (optSpinner.visible ? optSpinner.height + Theme.spacingS : 0)
                                                     - Theme.spacingS * 2)
                                    contentWidth: width
                                    contentHeight: optCol.implicitHeight
                                    clip: true

                                    Column {
                                        id: optCol
                                        width: parent.width
                                        spacing: Theme.spacingS

                                        StyledText {
                                            width: parent.width
                                            text: "Override global Scene Optimization defaults for this scene only. Active Power Profiles may still cap these on battery."
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceVariantText
                                            wrapMode: Text.WordWrap
                                        }

                                        StyledText {
                                            width: parent.width
                                            text: "Max Resolution"
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.Medium
                                            color: Theme.surfaceText
                                        }
                                        Flow {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            Repeater {
                                                model: [
                                                    { label: "Inherit", value: "inherit" },
                                                    { label: "720p", value: "1280" },
                                                    { label: "1080p", value: "1920" },
                                                    { label: "1440p", value: "2560" },
                                                    { label: "4096", value: "4096" }
                                                ]
                                                delegate: DCommon.DButton {
                                                    required property var modelData
                                                    text: modelData.label
                                                    variant: String(root.steamOptDraft.max_dimension || "inherit") === modelData.value ? "filled" : "outlined"
                                                    buttonHeight: 26
                                                    horizontalPadding: Theme.spacingS
                                                    minimumWidth: 0
                                                    onClicked: root.updateSteamOptDraft("max_dimension", modelData.value)
                                                }
                                            }
                                        }

                                        StyledText {
                                            width: parent.width
                                            text: "Max FPS"
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.Medium
                                            color: Theme.surfaceText
                                        }
                                        Flow {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            Repeater {
                                                model: [
                                                    { label: "Inherit", value: "inherit" },
                                                    { label: "15", value: "15" },
                                                    { label: "24", value: "24" },
                                                    { label: "30", value: "30" },
                                                    { label: "60", value: "60" }
                                                ]
                                                delegate: DCommon.DButton {
                                                    required property var modelData
                                                    text: modelData.label
                                                    variant: String(root.steamOptDraft.fps || "inherit") === modelData.value ? "filled" : "outlined"
                                                    buttonHeight: 26
                                                    horizontalPadding: Theme.spacingS
                                                    minimumWidth: 0
                                                    onClicked: root.updateSteamOptDraft("fps", modelData.value)
                                                }
                                            }
                                        }

                                        StyledText {
                                            width: parent.width
                                            text: "Effect Limits"
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.Medium
                                            color: Theme.surfaceText
                                        }
                                        Flow {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            Repeater {
                                                model: [
                                                    { label: "Inherit", value: "inherit" },
                                                    { label: "Low (4/12)", value: "low" },
                                                    { label: "Balanced (8/24)", value: "balanced" },
                                                    { label: "Unlimited", value: "unlimited" }
                                                ]
                                                delegate: DCommon.DButton {
                                                    required property var modelData
                                                    text: modelData.label
                                                    variant: String(root.steamOptDraft.effect_preset || "inherit") === modelData.value ? "filled" : "outlined"
                                                    buttonHeight: 26
                                                    horizontalPadding: Theme.spacingS
                                                    minimumWidth: 0
                                                    onClicked: root.updateSteamOptDraft("effect_preset", modelData.value)
                                                }
                                            }
                                        }

                                        StyledText {
                                            width: parent.width
                                            text: "Particles"
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.Medium
                                            color: Theme.surfaceText
                                        }
                                        Flow {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            Repeater {
                                                model: [
                                                    { label: "Inherit", value: "inherit" },
                                                    { label: "Allow", value: "false" },
                                                    { label: "Disable", value: "true" }
                                                ]
                                                delegate: DCommon.DButton {
                                                    required property var modelData
                                                    text: modelData.label
                                                    variant: String(root.steamOptDraft.disable_particles || "inherit") === modelData.value ? "filled" : "outlined"
                                                    buttonHeight: 26
                                                    horizontalPadding: Theme.spacingS
                                                    minimumWidth: 0
                                                    onClicked: root.updateSteamOptDraft("disable_particles", modelData.value)
                                                }
                                            }
                                        }

                                        StyledText {
                                            width: parent.width
                                            text: "Idle Pause"
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.Medium
                                            color: Theme.surfaceText
                                        }
                                        Flow {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            Repeater {
                                                model: [
                                                    { label: "Inherit", value: "inherit" },
                                                    { label: "Off", value: "0" },
                                                    { label: "30s", value: "30" },
                                                    { label: "60s", value: "60" },
                                                    { label: "120s", value: "120" },
                                                    { label: "300s", value: "300" }
                                                ]
                                                delegate: DCommon.DButton {
                                                    required property var modelData
                                                    text: modelData.label
                                                    variant: String(root.steamOptDraft.idle_seconds || "inherit") === modelData.value ? "filled" : "outlined"
                                                    buttonHeight: 26
                                                    horizontalPadding: Theme.spacingS
                                                    minimumWidth: 0
                                                    onClicked: root.updateSteamOptDraft("idle_seconds", modelData.value)
                                                }
                                            }
                                        }
                                    }
                                }

                                Row {
                                    id: optFooterRow
                                    width: parent.width
                                    spacing: Theme.spacingS

                                    DCommon.DButton {
                                        width: Math.floor((parent.width - Theme.spacingS) * 0.6)
                                        text: root.steamOptSaving ? "Saving..." : "Apply & Save"
                                        iconName: "check"
                                        variant: "filled"
                                        buttonHeight: 32
                                        enabled: !root.steamOptLoading && !root.steamOptSaving
                                        onClicked: root.saveSteamOpt(false)
                                    }

                                    DCommon.DButton {
                                        width: Math.floor((parent.width - Theme.spacingS) * 0.4)
                                        text: "Reset"
                                        iconName: "restart_alt"
                                        variant: "outlined"
                                        buttonHeight: 32
                                        enabled: !root.steamOptLoading && !root.steamOptSaving && root.steamOptHasOverrides
                                        onClicked: root.saveSteamOpt(true)
                                    }
                                }
                            }
                        }
                    }

                    // Detail Actions
                    Column {
                        id: detailActions
                        width: parent.width
                        spacing: Theme.spacingS

                        DCommon.M3WaveProgress {
                            width: parent.width
                            height: Theme.spacingS
                            visible: detailOverlay.isDownloadingDetail
                            value: root.downloadProgress
                            isPlaying: detailOverlay.isDownloadingDetail
                        }

                        StyledText {
                            width: parent.width
                            visible: detailOverlay.isSteamDetail
                                     && root.detailItem.we_type === "scene"
                                     && !root.steamStatus.skwd_paper_ready
                            text: "Note: Video Workshop items play natively in DMS. Scene items require optional skwd-paper installed (see Settings > Wallpaper Engine)."
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.error
                            wrapMode: Text.WordWrap
                        }

                        Flow {
                            width: parent.width
                            spacing: Theme.spacingS

                            DCommon.DButton {
                                visible: !detailOverlay.isSteamDetail || detailOverlay.steamDetailReady || root.effectiveSteamMode === "steamcmd"
                                text: detailOverlay.isDownloadingDetail
                                      ? ("Working " + Math.round(root.downloadProgress * 100) + "%")
                                      : (detailOverlay.steamDetailReady ? "Prepare" : (root.detailItem && root.detailItem.downloaded ? "Saved" : "Save"))
                                iconName: root.detailItem && root.detailItem.downloaded && !root.detailItem.local_workshop ? "check_circle" : "download"
                                variant: root.detailItem && root.detailItem.downloaded ? "outlined" : "tonal"
                                enabled: root.detailItem !== null && (!root.downloadBusy || (root.detailItem.downloaded && !root.detailItem.local_workshop))
                                onClicked: root.requestDownload(root.copyItemSnapshot(root.detailItem), false, "")
                            }

                            DCommon.DButton {
                                visible: detailOverlay.isSteamDetail && !detailOverlay.steamDetailReady && root.effectiveSteamMode === "steam-client"
                                text: "Subscribe in Steam"
                                iconName: "open_in_new"
                                variant: "filled"
                                enabled: root.detailItem !== null
                                onClicked: root.requestSteamOpenInClient(root.detailItem.id)
                            }

                            DCommon.DButton {
                                visible: !detailOverlay.isSteamDetail || detailOverlay.steamDetailReady || root.effectiveSteamMode === "steamcmd"
                                text: SessionData.perMonitorWallpaper ? "Apply (All Monitors)" : "Apply"
                                iconName: "wallpaper"
                                variant: "filled"
                                enabled: root.detailItem !== null && (!root.downloadBusy || (root.detailItem.downloaded && !root.detailItem.local_workshop))
                                onClicked: root.requestDownload(root.copyItemSnapshot(root.detailItem), true, "")
                            }

                            Repeater {
                                model: SessionData.perMonitorWallpaper
                                       && (!detailOverlay.isSteamDetail || detailOverlay.steamDetailReady || root.effectiveSteamMode === "steamcmd")
                                       && typeof Quickshell !== "undefined"
                                       ? Quickshell.screens
                                       : []

                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: "Apply: " + modelData.name
                                    iconName: "monitor"
                                    variant: "tonal"
                                    enabled: root.detailItem !== null && (!root.downloadBusy || (root.detailItem.downloaded && !root.detailItem.local_workshop))
                                    onClicked: root.requestDownload(root.copyItemSnapshot(root.detailItem), true, modelData.name)
                                }
                            }

                            DCommon.DButton {
                                visible: detailOverlay.isSteamDetail
                                         && detailOverlay.steamDetailReady
                                         && root.detailItem.we_type === "scene"
                                text: "Customize"
                                iconName: "tune"
                                variant: root.steamPropsOpen ? "filled" : "tonal"
                                enabled: root.detailItem !== null && !root.steamDeleteBusy && (!root.steamPropsSaving || root.steamPropsOpen)
                                onClicked: root.toggleSteamProperties(root.detailItem.id)
                            }

                            DCommon.DButton {
                                visible: detailOverlay.isSteamDetail
                                         && detailOverlay.steamDetailReady
                                         && root.detailItem.we_type === "scene"
                                text: "Optimize"
                                iconName: "memory"
                                variant: root.steamOptOpen ? "filled" : "tonal"
                                enabled: root.detailItem !== null && !root.steamDeleteBusy && (!root.steamOptSaving || root.steamOptOpen)
                                onClicked: root.toggleSteamOpt(root.detailItem.id)
                            }

                            DCommon.DButton {
                                visible: detailOverlay.isSteamDetail && detailOverlay.steamDetailReady
                                text: root.detailItem && root.confirmDeleteId === root.detailItem.id
                                      ? "Confirm Delete"
                                      : "Delete"
                                iconName: "delete"
                                variant: "tonal"
                                danger: true
                                enabled: root.detailItem !== null && !root.steamDeleteBusy
                                onClicked: root.requestSteamDelete(root.detailItem.id)
                            }

                            DCommon.DButton {
                                visible: root.detailItem !== null && root.steamUnsubscribePromptId === root.detailItem.id
                                text: "Unsubscribe in Steam"
                                iconName: "open_in_new"
                                variant: "outlined"
                                onClicked: root.requestSteamOpenInClient(root.detailItem.id)
                            }

                            DCommon.DButton {
                                visible: detailOverlay.isDownloadingDetail
                                text: "Cancel"
                                iconName: "stop"
                                variant: "tonal"
                                danger: true
                                onClicked: root.cancelDownload()
                            }
                        }
                    }
                }
            }
        }

    DCommon.FloatingWindowControls {
        id: windowControls
        targetWindow: root
        z: 50
    }
}
