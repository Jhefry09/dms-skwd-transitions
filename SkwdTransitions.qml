import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Modules.Plugins

PluginComponent {
    id: root

    property bool enabled: pluginData.enabled !== undefined ? pluginData.enabled : true
    property string effect: pluginData.effect || "slat-turn"
    property int durationMs: pluginData.durationMs || 1500
    property real slatCount: pluginData.slatCount || 12.0
    property bool useStudioPresetDuration: pluginData.useStudioPresetDuration !== undefined ? pluginData.useStudioPresetDuration : true
    property string shaderQuality: pluginData.shaderQuality || "balanced"
    property real renderScale: pluginData.renderScale !== undefined ? (Number(pluginData.renderScale) || 1.0) : 1.0
    property string studioColorMode: pluginData.studioColorMode || "original"

    // Reactive power & performance profiles (zero polling)
    property bool powerProfilesEnabled: pluginData.powerProfilesEnabled !== undefined ? pluginData.powerProfilesEnabled : true
    property string powerProfileOverride: pluginData.powerProfileOverride || ""
    property bool powerRestoreWallpaperOnAC: pluginData.powerRestoreWallpaperOnAC !== undefined ? pluginData.powerRestoreWallpaperOnAC : true
    readonly property bool systemHasBattery: typeof BatteryService !== "undefined" && !!BatteryService.batteryAvailable
    readonly property bool systemOnBattery: systemHasBattery && !BatteryService.isPluggedIn
    readonly property int systemBatteryLevel: systemHasBattery ? Math.round(BatteryService.batteryLevel || 0) : 100
    readonly property string systemPowerProfileSlug: (typeof PowerProfileWatcher !== "undefined" && PowerProfileWatcher.available && typeof PowerProfileWatcher.profileSlug === "function")
        ? String(PowerProfileWatcher.profileSlug(PowerProfileWatcher.currentProfile) || "unknown")
        : "unknown"

    function defaultPowerProfiles() {
        return [
            {
                id: "battery-saver",
                name: "Power Saver (Battery)",
                enabled: true,
                matchPowerSource: "battery",
                matchSystemProfile: "power-saver",
                matchMaxBatteryPct: 0,
                videoPolicy: "skip",
                weScenePolicy: "skip",
                transitionMode: "drawing-fallback",
                qualityOverride: "performance",
                renderScaleOverride: 0.5,
                disableAutoPrepAI: true,
                idleOverlayOverride: "unmap-on-animated",
                sceneMaxDimension: 1280,
                sceneMaxFps: 24,
                sceneDisableParticles: true,
                sceneIdleSeconds: 30
            },
            {
                id: "battery-balanced",
                name: "On Battery",
                enabled: true,
                matchPowerSource: "battery",
                matchSystemProfile: "any",
                matchMaxBatteryPct: 0,
                videoPolicy: "static-poster",
                weScenePolicy: "optimize",
                transitionMode: "normal",
                qualityOverride: "performance",
                renderScaleOverride: 0.5,
                disableAutoPrepAI: true,
                idleOverlayOverride: "unmap-on-animated",
                sceneMaxDimension: 1280,
                sceneMaxFps: 24,
                sceneDisableParticles: true,
                sceneIdleSeconds: 30
            },
            {
                id: "ac-normal",
                name: "Plugged In (Normal)",
                enabled: true,
                matchPowerSource: "ac",
                matchSystemProfile: "any",
                matchMaxBatteryPct: 0,
                videoPolicy: "allow",
                weScenePolicy: "allow",
                transitionMode: "normal",
                qualityOverride: "inherit",
                renderScaleOverride: 0,
                disableAutoPrepAI: false,
                idleOverlayOverride: "inherit",
                sceneMaxDimension: 0,
                sceneMaxFps: 0,
                sceneDisableParticles: false,
                sceneIdleSeconds: 0
            }
        ];
    }

    function matchesPowerProfile(prof) {
        if (!prof || prof.enabled === false)
            return false;
        const src = String(prof.matchPowerSource || "any").toLowerCase();
        if (src === "battery" && !root.systemOnBattery)
            return false;
        if (src === "ac" && root.systemOnBattery)
            return false;
        const sysP = String(prof.matchSystemProfile || "any").toLowerCase();
        if (sysP !== "any" && root.systemPowerProfileSlug !== sysP)
            return false;
        const maxPct = parseInt(String(prof.matchMaxBatteryPct || 0), 10);
        if (!isNaN(maxPct) && maxPct > 0) {
            if (!root.systemHasBattery || root.systemBatteryLevel > maxPct)
                return false;
        }
        return true;
    }

    readonly property var configuredPowerProfiles: (Array.isArray(pluginData.powerProfiles) && pluginData.powerProfiles.length > 0)
        ? pluginData.powerProfiles
        : defaultPowerProfiles()

    readonly property var activePowerProfile: {
        if (!root.powerProfilesEnabled)
            return null;
        const list = root.configuredPowerProfiles;
        if (root.powerProfileOverride && root.powerProfileOverride !== "") {
            for (let i = 0; i < list.length; i++) {
                if (list[i] && String(list[i].id || "") === root.powerProfileOverride)
                    return list[i];
            }
        }
        for (let i = 0; i < list.length; i++) {
            if (matchesPowerProfile(list[i]))
                return list[i];
        }
        return null;
    }

    readonly property string effectiveShaderQuality: {
        const q = (activePowerProfile && activePowerProfile.qualityOverride) ? String(activePowerProfile.qualityOverride) : "inherit";
        if (q === "performance") return "fast";
        if (q === "balanced") return "balanced";
        return shaderQuality;
    }
    readonly property bool useFastIBL: effectiveShaderQuality !== "high"
    readonly property real effectiveRenderScale: {
        const ov = (activePowerProfile && activePowerProfile.renderScaleOverride !== undefined)
            ? Number(activePowerProfile.renderScaleOverride)
            : 0;
        if (!isNaN(ov) && ov > 0)
            return Math.min(renderScale, ov);
        return renderScale;
    }
    readonly property bool effectiveAutoProcessAI: autoProcessAI && !(activePowerProfile && activePowerProfile.disableAutoPrepAI)
    readonly property string effectiveTransitionMode: (activePowerProfile && activePowerProfile.transitionMode)
        ? String(activePowerProfile.transitionMode)
        : "normal"
    readonly property string effectiveVideoPolicy: (activePowerProfile && activePowerProfile.videoPolicy)
        ? String(activePowerProfile.videoPolicy)
        : "allow"
    readonly property string effectiveWeScenePolicy: (activePowerProfile && activePowerProfile.weScenePolicy)
        ? String(activePowerProfile.weScenePolicy)
        : "allow"
    readonly property var powerSceneCap: {
        if (effectiveWeScenePolicy !== "optimize" || !activePowerProfile)
            return null;
        const cap = {};
        const dim = parseInt(String(activePowerProfile.sceneMaxDimension || 0), 10);
        if (!isNaN(dim) && dim > 0) cap.max_dimension = dim;
        const fps = parseInt(String(activePowerProfile.sceneMaxFps || 0), 10);
        if (!isNaN(fps) && fps > 0) cap.fps = fps;
        if (activePowerProfile.sceneDisableParticles) cap.disable_particles = true;
        const idle = parseInt(String(activePowerProfile.sceneIdleSeconds || 0), 10);
        if (!isNaN(idle) && idle > 0) cap.idle_seconds = idle;
        return Object.keys(cap).length > 0 ? cap : null;
    }
    readonly property string activePowerProfileKey: activePowerProfile
        ? (String(activePowerProfile.id || "") + "|" + effectiveVideoPolicy + "|" + effectiveWeScenePolicy + "|" + effectiveTransitionMode + "|" + JSON.stringify(powerSceneCap || {}))
        : "none"
    property string _lastAppliedPowerProfileKey: ""
    property bool _powerProfileInitialized: false
    property var _savedAnimatedBeforePower: ({})
    property var _videoBridgeExpectedPaths: ({})
    property bool _pendingApplyPerMonitor: false
    property var _powerSkipGuard: ({})
    property int _powerSkipSeq: 0
    property var _pendingPowerSkip: ({})
    property var _staticSkipQueue: []
    property var _staticSkipCurrent: null
    property bool _staticSkipToastShown: false
    property var _folderEntriesCache: ({})
    property bool _pendingPreserveCycling: false
    property int _powerProfileGen: 0
    property var _deferredApplyQueue: []
    property var _activeDeferredApply: null
    property bool _drainingDeferredApply: false

    readonly property color themeAccentRich: Theme.isLightMode ? Theme.primary : (Theme.inversePrimary || Theme.primary)
    readonly property color themeAccentSoft: Theme.isLightMode ? Theme.primaryContainer : Theme.primary
    readonly property color themeSecondaryRich: Theme.secondaryContainer || Theme.secondary

    property real cutoutLobes: pluginData.cutoutLobes !== undefined ? pluginData.cutoutLobes : 12.0
    property bool cutoutMonochrome: pluginData.cutoutMonochrome !== undefined ? pluginData.cutoutMonochrome : true
    property color cutoutBgColor: pluginData.cutoutBgColor || "#f1ebd8"
    property color cutoutAccent1Color: pluginData.cutoutAccent1Color || "#b9c8ff"
    property color cutoutAccent2Color: pluginData.cutoutAccent2Color || "#ff542e"
    readonly property color effectiveCutoutBgColor: studioColorMode === "theme" ? Theme.surfaceContainer : (studioColorMode === "custom" ? cutoutBgColor : "#f1ebd8")
    readonly property color effectiveCutoutAccent1Color: studioColorMode === "theme" ? themeAccentRich : (studioColorMode === "custom" ? cutoutAccent1Color : "#b9c8ff")
    readonly property color effectiveCutoutAccent2Color: studioColorMode === "theme" ? themeSecondaryRich : (studioColorMode === "custom" ? cutoutAccent2Color : "#ff542e")

    property color slatBgColor: pluginData.slatBgColor || "#e9e5dd"
    property color slatEdgeColor: pluginData.slatEdgeColor || "#e9e4d8"
    readonly property color effectiveSlatBgColor: studioColorMode === "theme" ? Theme.surface : (studioColorMode === "custom" ? slatBgColor : "#e9e5dd")
    readonly property color effectiveSlatEdgeColor: studioColorMode === "theme" ? themeAccentRich : (studioColorMode === "custom" ? slatEdgeColor : "#e9e4d8")

    property real relayZoom: pluginData.relayZoom !== undefined ? pluginData.relayZoom : 122.0
    property color relaySeamColor: pluginData.relaySeamColor || "#f1ebd8"
    readonly property color effectiveRelaySeamColor: studioColorMode === "theme" ? themeAccentRich : (studioColorMode === "custom" ? relaySeamColor : "#f1ebd8")

    property color arcadeBgColor: pluginData.arcadeBgColor || "#0c1015"
    property color arcadeFloorColor: pluginData.arcadeFloorColor || "#1f252c"
    property color arcadeColumnColor: pluginData.arcadeColumnColor || "#b5bfcb"
    property color arcadeStoneColor: pluginData.arcadeStoneColor || "#46494e"
    readonly property color effectiveArcadeBgColor: studioColorMode === "theme" ? Theme.surface : (studioColorMode === "custom" ? arcadeBgColor : "#0c1015")
    readonly property color effectiveArcadeFloorColor: studioColorMode === "theme" ? Theme.surfaceContainerHigh : (studioColorMode === "custom" ? arcadeFloorColor : "#1f252c")
    readonly property color effectiveArcadeColumnColor: studioColorMode === "theme" ? themeAccentRich : (studioColorMode === "custom" ? arcadeColumnColor : "#b5bfcb")
    readonly property color effectiveArcadeStoneColor: studioColorMode === "theme" ? themeSecondaryRich : (studioColorMode === "custom" ? arcadeStoneColor : "#46494e")

    property color heartFillColor: pluginData.heartFillColor || "#e94b42"
    property color heartBorderColor: pluginData.heartBorderColor || "#ffbeb3"
    property color heartFrameColor: pluginData.heartFrameColor || "#f1ebd8"
    property color heartWashColor: pluginData.heartWashColor || "#1b1824"
    readonly property color effectiveHeartFillColor: studioColorMode === "theme" ? themeAccentRich : (studioColorMode === "custom" ? heartFillColor : "#e94b42")
    readonly property color effectiveHeartBorderColor: studioColorMode === "theme" ? themeAccentSoft : (studioColorMode === "custom" ? heartBorderColor : "#ffbeb3")
    readonly property color effectiveHeartFrameColor: studioColorMode === "theme" ? Theme.surfaceContainerHighest : (studioColorMode === "custom" ? heartFrameColor : "#f1ebd8")
    readonly property color effectiveHeartWashColor: studioColorMode === "theme" ? Theme.surface : (studioColorMode === "custom" ? heartWashColor : "#1b1824")

    property real vortexTwist: pluginData.vortexTwist !== undefined ? pluginData.vortexTwist : 8.0
    property real vortexChromatic: pluginData.vortexChromatic !== undefined ? pluginData.vortexChromatic : 100.0
    property string vortexColorMode: pluginData.vortexColorMode || "original"
    property color vortexGlowPrimary: pluginData.vortexGlowPrimary || "#8c33ff"
    property color vortexGlowSecondary: pluginData.vortexGlowSecondary || "#1ad9ff"
    readonly property color effectiveVortexGlowPrimary: vortexColorMode === "theme" ? themeAccentRich : (vortexColorMode === "custom" ? vortexGlowPrimary : "#8c33ff")
    readonly property color effectiveVortexGlowSecondary: vortexColorMode === "theme" ? themeAccentSoft : (vortexColorMode === "custom" ? vortexGlowSecondary : "#1ad9ff")

    property real glitchScale: pluginData.glitchScale !== undefined ? pluginData.glitchScale : 100.0
    property real glitchChromatic: pluginData.glitchChromatic !== undefined ? pluginData.glitchChromatic : 100.0
    property real glitchRows: pluginData.glitchRows !== undefined ? pluginData.glitchRows : 36.0

    property string standardColorMode: pluginData.standardColorMode || "original"
    property color standardTintColor: pluginData.standardTintColor || "#000000"

    property bool autoProcessAI: pluginData.autoProcessAI || false
    property string renderLayer: pluginData.renderLayer || "background"
    property bool blurOnOverview: pluginData.blurOnOverview !== undefined ? pluginData.blurOnOverview : true
    property string idleOverlayMode: pluginData.idleOverlayMode || "unmap-on-animated"
    readonly property string effectiveIdleOverlayMode: {
        const ov = (activePowerProfile && activePowerProfile.idleOverlayOverride) ? String(activePowerProfile.idleOverlayOverride) : "inherit";
        return (ov && ov !== "inherit") ? ov : idleOverlayMode;
    }
    property string sandDensity: pluginData.sandDensity || "medium"

    readonly property var validEffectIds: [
        "photo-cutout",
        "slat-turn",
        "crop-relay",
        "sunlit-arcade",
        "paper-heart",
        "sand-bloom",
        "sand-maelstrom",
        "sand-murmuration",
        "sand-donut",
        "sand-globe",
        "sand-helix",
        "sand-galaxy",
        "sand-mobius",
        "sand-tornado",
        "voronoi-shatter",
        "ink-splash",
        "inkwell-drop",
        "smoke",
        "chromatic-bloom",
        "plasma-flow",
        "mosaic-tumble",
        "pixelate",
        "glitch-displace",
        "parametric-glitch",
        "heat-melt",
        "zoom-blur-pull",
        "crosswarp",
        "morph",
        "iris",
        "circle-crop",
        "crosshatch",
        "directional",
        "directional-scaled",
        "directional-wipe",
        "polka-dots-curtain",
        "puzzle-right",
        "randomsquares",
        "pixelfade-wave",
        "soft-warp-fade",
        "colour-distance",
        "crossfade",
        "fadecolor",
        "perlin",
        "drawing",
        "cosmic-vortex",
        "glitch"
    ]
    readonly property var studioEffectIds: [
        "photo-cutout",
        "slat-turn",
        "crop-relay",
        "sunlit-arcade",
        "paper-heart"
    ]

    function effectiveStandardTintColor(effectId) {
        if (standardColorMode === "custom") {
            return standardTintColor;
        }
        if (standardColorMode === "theme") {
            if (effectId === "inkwell-drop") return themeAccentSoft;
            return Theme.surface;
        }
        if (effectId === "ink-splash") return "#08030f";
        if (effectId === "inkwell-drop") return "#99bff2";
        return "#000000";
    }
    readonly property var selectedEffects: {
        const raw = pluginData.selectedEffects;
        const valid = [];
        if (Array.isArray(raw)) {
            for (let i = 0; i < raw.length; i++) {
                const id = String(raw[i]);
                if (validEffectIds.indexOf(id) !== -1 && valid.indexOf(id) === -1) {
                    valid.push(id);
                }
            }
        }
        if (valid.length > 0) {
            return valid;
        }
        if (pluginData.effect === "random") {
            return studioEffectIds;
        }
        if (pluginData.effect && validEffectIds.indexOf(pluginData.effect) !== -1) {
            return [pluginData.effect];
        }
        return ["slat-turn"];
    }
    readonly property bool hasEnvStudioSelected: selectedEffects.indexOf("slat-turn") !== -1 || selectedEffects.indexOf("sunlit-arcade") !== -1

    function isStudioEffect(id) {
        return studioEffectIds.indexOf(id) !== -1;
    }

    function sandSubDiv() {
        if (sandDensity === "low") return 2;
        if (sandDensity === "high") return 4;
        return 3;
    }

    function sandStyleId(id) {
        switch (id) {
        case "sand-bloom": return 0;
        case "sand-maelstrom": return 4;
        case "sand-murmuration": return 7;
        case "sand-donut": return 8;
        case "sand-globe": return 10;
        case "sand-helix": return 11;
        case "sand-galaxy": return 12;
        case "sand-mobius": return 13;
        case "sand-tornado": return 14;
        default: return -1;
        }
    }

    function isSandEffect(id) {
        return sandStyleId(id) !== -1;
    }

    function needsStudioEnv(id) {
        return id === "slat-turn" || id === "sunlit-arcade";
    }

    function studioPresetSec(id) {
        switch (id) {
        case "photo-cutout":
            return 3.4;
        case "slat-turn":
            return 3.4;
        case "crop-relay":
            return 3.0;
        case "sunlit-arcade":
            return 3.1;
        case "paper-heart":
            return 3.9;
        default:
            return 3.4;
        }
    }

    function pickNextEffect(lastUsed) {
        const pool = selectedEffects;
        if (!pool || pool.length === 0) return "slat-turn";
        if (pool.length === 1) return pool[0];
        const candidates = [];
        for (let i = 0; i < pool.length; i++) {
            if (pool[i] !== lastUsed) {
                candidates.push(pool[i]);
            }
        }
        const pickFrom = candidates.length > 0 ? candidates : pool;
        return pickFrom[Math.floor(Math.random() * pickFrom.length)];
    }

    property int drawingDurationMs: pluginData.drawingDurationMs || 4500
    property string drawingInkStyle: pluginData.drawingInkStyle || "plain"
    property color drawingPaperColor: pluginData.drawingPaperColor || "#f2ece0"
    property color drawingInkColor: pluginData.drawingInkColor || "#1a1a1a"
    property string drawingFallback: pluginData.drawingFallback || "crossfade"
    property string drawingDevice: pluginData.drawingDevice || "auto"

    property real drawingSketchRatio: pluginData.drawingSketchRatio !== undefined ? pluginData.drawingSketchRatio : 64.0
    property string drawingPaperMode: pluginData.drawingPaperMode || "custom"
    property real drawingPaperGrain: pluginData.drawingPaperGrain !== undefined ? pluginData.drawingPaperGrain : 0.0
    property real drawingInkIntensity: pluginData.drawingInkIntensity !== undefined ? pluginData.drawingInkIntensity : 100.0
    property real drawingDryMs: pluginData.drawingDryMs !== undefined ? pluginData.drawingDryMs : 400.0
    property string drawingRevealStyle: pluginData.drawingRevealStyle || "liquid"
    property real drawingRefraction: pluginData.drawingRefraction !== undefined ? pluginData.drawingRefraction : 100.0
    property real drawingLobes: pluginData.drawingLobes !== undefined ? pluginData.drawingLobes : 3.0
    property real drawingRainbowSpeed: pluginData.drawingRainbowSpeed !== undefined ? pluginData.drawingRainbowSpeed : 100.0
    property string drawingFocusMode: pluginData.drawingFocusMode || "ai"

    property string drawingModelProfile: pluginData.drawingModelProfile || "full"
    property string drawingChoreography: pluginData.drawingChoreography || "subject-first"
    property int drawingPenCount: pluginData.drawingPenCount !== undefined ? pluginData.drawingPenCount : 5
    property string drawingDetailLevel: pluginData.drawingDetailLevel || "full"

    property real previewNonce: pluginData.previewNonce !== undefined ? pluginData.previewNonce : 0.0
    property real lastPreviewNonce: 0.0
    property bool _previewInitialized: false

    property bool downloaderDashHook: pluginData.downloaderDashHook !== undefined ? pluginData.downloaderDashHook : true
    property int downloaderIdleUnloadMin: {
        const raw = pluginData.downloaderIdleUnloadMin;
        if (raw === undefined || raw === null || raw === "")
            return 5;
        const parsed = parseInt(String(raw), 10);
        return isNaN(parsed) ? 5 : parsed;
    }
    property real downloaderOpenNonce: pluginData.downloaderOpenNonce !== undefined ? pluginData.downloaderOpenNonce : 0.0
    property real lastDownloaderOpenNonce: 0.0
    property bool _downloaderNonceInitialized: false
    property string _pendingDownloaderScreen: ""

    property bool weEnabled: pluginData.weEnabled !== undefined ? pluginData.weEnabled : false
    property string wePaperLayer: pluginData.wePaperLayer || "background"
    property bool weMute: pluginData.weMute !== undefined ? pluginData.weMute : true
    property string steamWorkshopDir: pluginData.steamWorkshopDir || ""
    property int weSceneMaxDimension: {
        const parsed = parseInt(String(pluginData.weSceneMaxDimension !== undefined ? pluginData.weSceneMaxDimension : "1920"), 10);
        return isNaN(parsed) ? 1920 : parsed;
    }
    property int weSceneMaxFps: {
        const parsed = parseInt(String(pluginData.weSceneMaxFps !== undefined ? pluginData.weSceneMaxFps : "30"), 10);
        return isNaN(parsed) ? 30 : parsed;
    }
    property string weSceneEffectLimit: pluginData.weSceneEffectLimit || "unlimited"
    property bool weSceneDisableParticles: pluginData.weSceneDisableParticles !== undefined ? pluginData.weSceneDisableParticles : false
    property int weIdlePauseSeconds: {
        const parsed = parseInt(String(pluginData.weIdlePauseSeconds !== undefined ? pluginData.weIdlePauseSeconds : "60"), 10);
        return isNaN(parsed) ? 60 : parsed;
    }
    property bool weLowVramMode: pluginData.weLowVramMode !== undefined ? pluginData.weLowVramMode : true
    property string weGpuPreference: pluginData.weGpuPreference || "auto-igpu"
    property real weSceneOptNonce: pluginData.weSceneOptNonce !== undefined ? pluginData.weSceneOptNonce : 0.0
    property real lastWeSceneOptNonce: 0.0
    property bool _weSceneOptNonceInitialized: false
    readonly property bool skwdPaperActiveMode: root.weEnabled || root.videoPlaybackBackend === "skwd-paper"
    readonly property bool canPreloadWeUnderTransition: root.enabled && root.skwdPaperActiveMode && (
        (CompositorService.isNiri && root.renderLayer === "background" && root.wePaperLayer === "background")
        || (root.renderLayer === "bottom" && root.wePaperLayer === "background")
        || (root.renderLayer === "overlay" && root.wePaperLayer !== "overlay")
    )
    property var activeWeMonitors: ({})
    property var activeVideoMonitors: ({})
    property var _weQueue: []
    property var _weCurrentPayload: null
    property var _weLastPayload: null
    property string videoPlaybackBackend: pluginData.videoPlaybackBackend || "dms"
    property bool videoOverviewLiveBlur: pluginData.videoOverviewLiveBlur !== undefined ? pluginData.videoOverviewLiveBlur : false
    property bool videoInterceptExternal: pluginData.videoInterceptExternal !== undefined ? pluginData.videoInterceptExternal : true
    property int videoMaxFps: {
        const parsed = parseInt(String(pluginData.videoMaxFps !== undefined ? pluginData.videoMaxFps : "30"), 10);
        return isNaN(parsed) ? 30 : parsed;
    }
    property var _videoBridgeQueue: []
    property var _videoBridgeCurrent: null
    property bool _videoBridgeAppliedFallback: false
    property var _videoBridgeFailedPaths: ({})
    property var _videoBridgeGenByScreen: ({})
    property int _videoBridgeGlobalGen: 0
    property int _videoBridgeBackendGeneration: 0
    property var _videoBridgeSourceById: ({})
    property var _videoResolveQueue: []
    property var _videoResolveCurrent: null
    property bool _videoBridgeCleanupPending: false
    property var _videoBridgeSessionChecked: ({})
    property var _videoBridgeSessionPaths: ({})
    property var _videoBridgeLegacyDirs: ({})
    property string _videoBridgeMasterDir: ""
    readonly property bool weOverviewBlurActive: CompositorService.isNiri
        && root.enabled
        && root.wePaperLayer === "background"
        && root.blurOnOverview
        && SettingsData.blurWallpaperOnOverview
        && NiriService.inOverview
        && (Object.keys(root.activeWeMonitors).length > 0 || root.videoOverviewLiveBlur)

    readonly property string downloaderScriptPath: {
        const raw = String(Qt.resolvedUrl("./scripts/wallpaper_downloader.py")).replace(/^file:\/\//, "");
        try {
            return decodeURIComponent(raw);
        } catch (e) {
            return raw;
        }
    }

    signal previewRequested

    readonly property color effectivePaperColor: {
        switch (drawingPaperMode) {
        case "theme":
            return Theme.surface;
        case "light":
            return "#f2ece0";
        case "dark":
            return "#16161a";
        default:
            return drawingPaperColor;
        }
    }

    readonly property color effectiveInkColor: {
        switch (drawingPaperMode) {
        case "theme":
            return Theme.surfaceText;
        case "light":
            return "#1a1a1a";
        case "dark":
            return "#e8e4dc";
        default:
            return drawingInkColor;
        }
    }

    readonly property real revealStyleIndex: {
        switch (drawingRevealStyle) {
        case "bloom":
            return 1.0;
        case "watercolor":
            return 2.0;
        default:
            return 0.0;
        }
    }

    readonly property string prepBin: String(Qt.resolvedUrl("./tools/dms-draw-prep/target/release/dms-draw-prep")).replace("file://", "")

    readonly property var effectiveLayer: {
        switch (renderLayer) {
        case "background":
            return WlrLayer.Background;
        case "bottom":
            return WlrLayer.Bottom;
        case "overlay":
            return WlrLayer.Overlay;
        default:
            return WlrLayer.Background;
        }
    }

    property string activePrepPath: ""
    property string pendingPrepPath: ""
    property var _preppedPaths: ({})

    onDrawingModelProfileChanged: _preppedPaths = ({})
    onDrawingChoreographyChanged: _preppedPaths = ({})
    onDrawingPenCountChanged: _preppedPaths = ({})
    onDrawingDetailLevelChanged: _preppedPaths = ({})

    Component.onCompleted: {
        lastPreviewNonce = previewNonce;
        _previewInitialized = true;
        lastDownloaderOpenNonce = downloaderOpenNonce;
        _downloaderNonceInitialized = true;
        lastWeSceneOptNonce = weSceneOptNonce;
        _weSceneOptNonceInitialized = true;
        _lastAppliedPowerProfileKey = activePowerProfileKey;
        _powerProfileInitialized = true;
        Qt.callLater(root.queueVideoBridgeCleanup);
    }

    onActivePowerProfileKeyChanged: {
        if (!_powerProfileInitialized) {
            _lastAppliedPowerProfileKey = activePowerProfileKey;
            return;
        }
        if (activePowerProfileKey === _lastAppliedPowerProfileKey)
            return;
        _lastAppliedPowerProfileKey = activePowerProfileKey;
        applyActivePowerProfileToAllScreens();
    }

    function applyActivePowerProfileToAllScreens() {
        if (!root.enabled)
            return;
        root._powerProfileGen += 1;
        root.bumpVideoBridgeGen("");
        root._staticSkipQueue = [];
        root._pendingPowerSkip = ({});
        root._powerSkipGuard = ({});
        root._deferredApplyQueue = root._deferredApplyQueue.filter(e => !e.powerRestoreKey);
        root._videoResolveQueue = root._videoResolveQueue.filter(e => !e.powerRestoreKey);
        if (root._activeDeferredApply && root._activeDeferredApply.powerRestoreKey) {
            const cancelledScr = root._activeDeferredApply.screenName;
            root._activeDeferredApply = null;
            if (root._pendingApplyScreen === cancelledScr && root._pendingApplyPath !== "") {
                root.cancelPendingApply();
            }
        }
        let prunedAny = false;
        const savedMap = Object.assign({}, root._savedAnimatedBeforePower);
        const restoredScreens = {};
        if (root.powerRestoreWallpaperOnAC) {
            const keys = Object.keys(savedMap);
            for (let i = 0; i < keys.length; i++) {
                const scrName = keys[i];
                const rec = savedMap[scrName];
                if (!rec || !rec.originalPath)
                    continue;
                const canRestoreWe = rec.kind === "we" && (root.effectiveWeScenePolicy === "allow" || root.effectiveWeScenePolicy === "optimize");
                const canRestoreVideo = rec.kind === "video" && root.effectiveVideoPolicy === "allow";
                if (!canRestoreWe && !canRestoreVideo)
                    continue;
                const rawCur = SessionData.getMonitorWallpaper(scrName) || SessionData.wallpaperPath || "";
                if (root.isSavedAnimatedStillActive(rawCur, rec)) {
                    restoredScreens[scrName] = true;
                    const origVidId = (rec.kind === "video" && root.videoPlaybackBackend !== "skwd-paper")
                        ? root.extractVideoBridgeId(rec.originalPath)
                        : "";
                    if (origVidId !== "") {
                        const cachedOrig = root._videoBridgeSourceById[origVidId] || "";
                        if (cachedOrig) {
                            root.enqueueDeferredApply({
                                path: cachedOrig,
                                screenName: scrName,
                                preserveCycling: true,
                                bypassBridge: true,
                                powerRestoreKey: scrName,
                                expectedOriginalPath: rec.originalPath,
                                requireNonSkwdBackend: true,
                                expectedWallpaperPath: root.stripFileScheme(rawCur),
                                expectedPerMonitor: !!SessionData.perMonitorWallpaper
                            });
                        } else {
                            const nextResolve = root._videoResolveQueue.filter(e => e.powerRestoreKey !== scrName);
                            nextResolve.push({
                                screenName: scrName,
                                videoId: origVidId,
                                preserveCycling: true,
                                markBridgeFailed: false,
                                applyAfterResolve: true,
                                powerRestoreKey: scrName,
                                expectedOriginalPath: rec.originalPath,
                                profileGen: root._powerProfileGen,
                                expectedPath: root.stripFileScheme(rawCur),
                                expectedPerMonitor: !!SessionData.perMonitorWallpaper
                            });
                            root._videoResolveQueue = nextResolve;
                            drainVideoResolveQueue();
                        }
                    } else {
                        root.enqueueDeferredApply({
                            path: rec.originalPath,
                            screenName: scrName,
                            preserveCycling: true,
                            bypassBridge: false,
                            powerRestoreKey: scrName,
                            expectedOriginalPath: rec.originalPath,
                            expectedWallpaperPath: root.stripFileScheme(rawCur),
                            expectedPerMonitor: !!SessionData.perMonitorWallpaper
                        });
                    }
                } else {
                    delete savedMap[scrName];
                    prunedAny = true;
                }
            }
            if (prunedAny) {
                root._savedAnimatedBeforePower = savedMap;
            }
        }
        const screens = Quickshell.screens || [];
        for (let i = 0; i < screens.length; i++) {
            const scr = screens[i];
            if (!scr || !scr.name || restoredScreens[scr.name])
                continue;
            const raw = SessionData.getMonitorWallpaper(scr.name) || SessionData.wallpaperPath || "";
            const img = resolveScreenWallpaper(scr.name);
            const fi = resolveCyclingFolderForScreen(scr.name, raw || img);
            if (fi.folder && (root.effectiveWeScenePolicy === "skip" || root.effectiveVideoPolicy === "skip")) {
                prefetchFolderEntries(fi.folder, fi.recursive, scr.name, null);
            }
            enforcePowerPolicyForScreen(scr.name, raw, img, root.isStaticWallpaperPath(img) ? img : "");
        }
        if ((root.effectiveWeScenePolicy === "allow" || root.effectiveWeScenePolicy === "optimize")
                && (Object.keys(root.activeWeMonitors).length > 0 || Object.keys(root.activeVideoMonitors).length > 0)) {
            reapplyActiveWeScenes();
        }
    }

    function isSavedAnimatedStillActive(rawCur, rec) {
        if (!rec || !rec.originalPath || !rawCur)
            return false;
        const expected = rec.substitutedPath || rec.originalPath;
        return rawCur === expected || root.stripFileScheme(rawCur) === root.stripFileScheme(expected);
    }

    function recordSavedAnimated(screenName, originalPath, substitutedPath, kind) {
        if (!screenName || !originalPath)
            return;
        const map = Object.assign({}, root._savedAnimatedBeforePower);
        const existing = map[screenName];
        map[screenName] = {
            originalPath: (existing && existing.originalPath && existing.substitutedPath === originalPath)
                ? existing.originalPath
                : originalPath,
            substitutedPath: substitutedPath || "",
            kind: kind
        };
        root._savedAnimatedBeforePower = map;
    }

    function isStaticWallpaperPath(path) {
        const clean = stripFileScheme(path);
        if (!clean || clean.startsWith("#"))
            return false;
        if (isVideoPath(clean))
            return false;
        if (extractWeBridgeId(clean) !== "")
            return false;
        if (extractVideoBridgeId(clean) !== "")
            return false;
        return true;
    }

    function shouldSkipWallpaperNow(rawPath, imagePath) {
        if (!root.enabled)
            return "";
        const candidate = imagePath || rawPath || "";
        const weId = extractWeBridgeId(candidate) || extractWeBridgeId(rawPath);
        if (weId !== "" && root.effectiveWeScenePolicy === "skip")
            return "we";
        const vidId = extractVideoBridgeId(candidate) || extractVideoBridgeId(rawPath);
        if ((isVideoPath(rawPath) || vidId !== "") && root.effectiveVideoPolicy === "skip")
            return "video";
        return "";
    }

    function isExpectedWallpaperPath(screenName, expectedPath) {
        const expected = stripFileScheme(expectedPath || "");
        if (!expected || typeof SessionData === "undefined")
            return false;
        const raw = screenName
            ? (SessionData.getMonitorWallpaper(screenName) || SessionData.wallpaperPath || "")
            : (SessionData.wallpaperPath || "");
        if (stripFileScheme(raw) === expected)
            return true;
        return screenName
            ? stripFileScheme(root.resolveScreenWallpaper(screenName)) === expected
            : false;
    }

    function setCyclingFolderForVideoSource(videoPath, screenName, expectedPath, expectedPerMonitor) {
        if (typeof SessionData === "undefined")
            return false;
        const clean = stripFileScheme(videoPath);
        if (!clean || !isVideoPath(clean))
            return false;
        const perMonitor = !!(screenName && SessionData.perMonitorWallpaper && typeof SessionData.getMonitorCyclingSettings === "function");
        if (expectedPerMonitor !== undefined && perMonitor !== !!expectedPerMonitor)
            return false;
        if (expectedPath !== undefined && stripFileScheme(expectedPath) !== "") {
            if (!root.isExpectedWallpaperPath(screenName, expectedPath))
                return false;
        }
        const slash = clean.lastIndexOf("/");
        if (slash <= 0)
            return false;
        const folder = clean.substring(0, slash);
        const current = perMonitor
            ? String(SessionData.getMonitorCyclingSettings(screenName).folderPath || "")
            : String(SessionData.wallpaperCyclingFolderPath || "");
        const internal = root.isInternalBridgeFolder(current);
        if (current === folder)
            return true;
        if (current !== "" && !internal)
            return false;
        if (perMonitor && typeof SessionData.setMonitorCyclingFolderPath === "function") {
            SessionData.setMonitorCyclingFolderPath(screenName, folder);
            return true;
        }
        if (!perMonitor) {
            SessionData.wallpaperCyclingFolderPath = folder;
            if (typeof SessionData.saveSettings === "function")
                SessionData.saveSettings();
            return true;
        }
        return false;
    }

    function rememberVideoBridgeSessionPath(videoId, sessionPath) {
        const cleanId = String(videoId || "").toLowerCase();
        const cleanPath = stripFileScheme(sessionPath);
        if (!cleanId || !cleanPath)
            return;
        const next = Object.assign({}, root._videoBridgeSessionPaths);
        next[cleanId] = cleanPath;
        root._videoBridgeSessionPaths = next;
    }

    function rememberVideoBridgeLegacyPath(videoId, legacyPath) {
        const cleanId = String(videoId || "").toLowerCase();
        const cleanPath = stripFileScheme(legacyPath);
        const slash = cleanPath.lastIndexOf("/");
        if (!cleanId || slash <= 0)
            return;
        const next = Object.assign({}, root._videoBridgeLegacyDirs);
        next[cleanId] = cleanPath.substring(0, slash);
        root._videoBridgeLegacyDirs = next;
    }

    function isInternalBridgeFolder(folder) {
        const clean = stripFileScheme(folder).replace(/\/+$/, "");
        if (!clean)
            return false;
        const master = stripFileScheme(root._videoBridgeMasterDir).replace(/\/+$/, "");
        if (master !== "" && (clean === master || clean.indexOf(master + "/") === 0))
            return true;
        for (const id in root._videoBridgeLegacyDirs) {
            if (clean === root._videoBridgeLegacyDirs[id])
                return true;
        }
        return false;
    }

    function isSessionBridgePath(path) {
        const clean = stripFileScheme(path);
        if (!clean)
            return false;
        for (const id in root._videoBridgeSessionPaths) {
            if (root._videoBridgeSessionPaths[id] === clean)
                return true;
        }
        return false;
    }

    function resolveCyclingFolderForScreen(screenName, fallbackPath) {
        let fallbackRecursive = !!SessionData.wallpaperCyclingRecursive;
        if (screenName && SessionData.perMonitorWallpaper && typeof SessionData.getMonitorCyclingSettings === "function") {
            const ms = SessionData.getMonitorCyclingSettings(screenName);
            if (ms && ms.recursive !== undefined)
                fallbackRecursive = !!ms.recursive;
            if (ms && ms.folderPath)
                return { folder: stripFileScheme(String(ms.folderPath)), recursive: !!ms.recursive };
        }
        if (SessionData.wallpaperCyclingFolderPath) {
            return {
                folder: stripFileScheme(String(SessionData.wallpaperCyclingFolderPath)),
                recursive: !!SessionData.wallpaperCyclingRecursive
            };
        }
        const clean = stripFileScheme(fallbackPath);
        let folder = "";
        const slashIdx = clean.lastIndexOf("/");
        if (slashIdx > 0) {
            folder = clean.substring(0, slashIdx);
        }
        if (!folder || folder.indexOf("/video-bridges") >= 0) {
            folder = stripFileScheme(String(pluginData.downloadFolder || pluginData.wallpapersFolder || ""));
        }
        return { folder: folder, recursive: fallbackRecursive };
    }

    function _folderCacheKey(folder, recursive) {
        return String(folder || "") + "|" + (recursive ? "1" : "0");
    }

    function storeFolderEntriesCache(folder, recursive, entries) {
        if (!folder || !Array.isArray(entries))
            return;
        const copy = Object.assign({}, root._folderEntriesCache);
        copy[_folderCacheKey(folder, recursive)] = { entries: entries, ts: Date.now() };
        root._folderEntriesCache = copy;
    }

    function prefetchFolderEntries(folder, recursive, screenName, onReady) {
        if (!folder) {
            if (onReady) onReady(null);
            return;
        }
        const useLibrary = typeof WallpaperLibraryService !== "undefined"
            && typeof WallpaperLibraryService.list === "function"
            && !!WallpaperLibraryService.connected;
        if (useLibrary) {
            WallpaperLibraryService.list([{ "path": folder, "recursive": !!recursive }], result => {
                if (result && Array.isArray(result.items) && result.items.length > 0) {
                    const mapped = [];
                    for (let i = 0; i < result.items.length; i++) {
                        const it = result.items[i];
                        if (!it || !it.path) continue;
                        const resolved = (typeof WallpaperLibraryService.variantFor === "function")
                            ? (WallpaperLibraryService.variantFor(it, screenName) || it.path)
                            : it.path;
                        mapped.push({
                            path: String(resolved),
                            is_static: root.isStaticWallpaperPath(it.path) && root.isStaticWallpaperPath(resolved)
                        });
                    }
                    root.storeFolderEntriesCache(folder, recursive, mapped);
                    if (onReady) onReady(mapped);
                } else {
                    if (onReady) onReady(null);
                }
            });
            return;
        }
        if (onReady) onReady(null);
    }

    function _findEntryIndex(entries, targetPath) {
        const norm = stripFileScheme(targetPath);
        if (!norm) return -1;
        for (let i = 0; i < entries.length; i++) {
            if (stripFileScheme(entries[i].path) === norm)
                return i;
        }
        const slash = norm.lastIndexOf("/");
        const base = slash >= 0 ? norm.substring(slash + 1) : norm;
        if (base) {
            for (let i = 0; i < entries.length; i++) {
                const ep = stripFileScheme(entries[i].path);
                const es = ep.lastIndexOf("/");
                if ((es >= 0 ? ep.substring(es + 1) : ep) === base)
                    return i;
            }
        }
        return -1;
    }

    function pickNextStaticEntry(entries, prevPath, skippedPath, isRandom) {
        if (!Array.isArray(entries) || entries.length === 0)
            return "";
        const staticIndices = [];
        for (let i = 0; i < entries.length; i++) {
            if (entries[i] && entries[i].is_static)
                staticIndices.push(i);
        }
        if (staticIndices.length === 0)
            return "";
        const prevNorm = stripFileScheme(prevPath);
        const skippedNorm = stripFileScheme(skippedPath);
        if (isRandom) {
            if (staticIndices.length === 1)
                return String(entries[staticIndices[0]].path);
            const pool = staticIndices.filter(idx => stripFileScheme(entries[idx].path) !== prevNorm);
            const chosen = pool.length > 0 ? pool : staticIndices;
            return String(entries[chosen[Math.floor(Math.random() * chosen.length)]].path);
        }
        const n = entries.length;
        const curIdx = _findEntryIndex(entries, skippedNorm);
        const prevIdx = _findEntryIndex(entries, prevNorm);
        let step = 1;
        if (prevIdx >= 0 && curIdx >= 0) {
            if (curIdx === prevIdx - 1 || (prevIdx === 0 && curIdx === n - 1)) {
                step = -1;
            }
        }
        if (curIdx >= 0) {
            for (let k = 1; k <= n; k++) {
                const idx = (curIdx + step * k + n * 2) % n;
                if (entries[idx] && entries[idx].is_static) {
                    if (staticIndices.length === 1 || stripFileScheme(entries[idx].path) !== prevNorm)
                        return String(entries[idx].path);
                }
            }
        } else if (prevIdx >= 0) {
            for (let k = 1; k <= n; k++) {
                const idx = (prevIdx + k) % n;
                if (entries[idx] && entries[idx].is_static) {
                    if (staticIndices.length === 1 || stripFileScheme(entries[idx].path) !== prevNorm)
                        return String(entries[idx].path);
                }
            }
        } else {
            const skLow = skippedNorm.toLowerCase();
            let ins = 0;
            while (ins < n && stripFileScheme(entries[ins].path).toLowerCase() <= skLow) {
                ins += 1;
            }
            for (let k = 0; k < n; k++) {
                const idx = (ins + k) % n;
                if (entries[idx] && entries[idx].is_static)
                    return String(entries[idx].path);
            }
        }
        return String(entries[staticIndices[0]].path);
    }

    function enforcePowerPolicyForScreen(screenName, rawPath, imagePath, prevStaticPath) {
        if (!root.enabled || !screenName)
            return false;
        const candidate = imagePath || rawPath || "";
        const weId = extractWeBridgeId(candidate) || extractWeBridgeId(rawPath);
        if (weId !== "") {
            if (root.effectiveWeScenePolicy === "skip") {
                stopWeOnScreen(screenName);
                recordSavedAnimated(screenName, rawPath || candidate, "", "we");
                skipToNextStaticWallpaper(screenName, rawPath || candidate, "we", prevStaticPath || "");
                return true;
            }
            if (root.effectiveWeScenePolicy === "static-bridge") {
                stopWeOnScreen(screenName);
                return true;
            }
            if (root.weEnabled && root.activeWeMonitors[screenName] !== weId) {
                syncWeForScreen(screenName, candidate);
            }
            return false;
        }
        const vidId = extractVideoBridgeId(candidate) || extractVideoBridgeId(rawPath);
        const isRawVideo = isVideoPath(rawPath);
        if (isRawVideo || vidId !== "") {
            if (root.effectiveVideoPolicy === "skip") {
                stopWeOnScreen(screenName);
                recordSavedAnimated(screenName, rawPath || candidate, "", "video");
                skipToNextStaticWallpaper(screenName, rawPath || candidate, "video", prevStaticPath || "");
                return true;
            }
            if (root.effectiveVideoPolicy === "static-poster") {
                stopWeOnScreen(screenName);
                if (isRawVideo && !root._videoBridgeFailedPaths[stripFileScheme(rawPath)]) {
                    requestVideoBridge(rawPath, screenName, true, true);
                }
                return true;
            }
            if (root.videoPlaybackBackend === "skwd-paper" && vidId !== "" && root.activeVideoMonitors[screenName] !== vidId) {
                syncVideoForScreen(screenName, candidate);
            }
        }
        return false;
    }

    function isPowerSkipRequestCurrent(screenName, currentPath, profileGen) {
        const effGen = (profileGen === undefined) ? root._powerProfileGen : profileGen;
        if (!root.enabled || !screenName || effGen !== root._powerProfileGen || typeof SessionData === "undefined")
            return false;
        const liveRaw = SessionData.getMonitorWallpaper(screenName) || SessionData.wallpaperPath || "";
        if (!liveRaw || !currentPath)
            return false;
        if (liveRaw !== currentPath && root.stripFileScheme(liveRaw) !== root.stripFileScheme(currentPath))
            return false;
        return root.shouldSkipWallpaperNow(liveRaw, "") !== "";
    }

    function schedulePowerSkipCommit(screenName, skippedPath, targetPath, profileGen, kind) {
        if (!screenName || !targetPath || typeof SessionData === "undefined")
            return;
        root._powerSkipSeq += 1;
        const seq = root._powerSkipSeq;
        const map = Object.assign({}, root._pendingPowerSkip);
        map[screenName] = {
            seq: seq,
            skippedPath: skippedPath || "",
            targetPath: targetPath,
            kind: kind || "",
            profileGen: (profileGen === undefined) ? root._powerProfileGen : profileGen
        };
        root._pendingPowerSkip = map;
        Qt.callLater(() => root.flushPowerSkip(screenName, seq));
    }

    function flushPowerSkip(screenName, seq) {
        const rec = root._pendingPowerSkip[screenName];
        if (!rec || rec.seq !== seq)
            return;
        const map = Object.assign({}, root._pendingPowerSkip);
        delete map[screenName];
        root._pendingPowerSkip = map;
        if (!root.isPowerSkipRequestCurrent(screenName, rec.skippedPath, rec.profileGen))
            return;
        root.recordSavedAnimated(screenName, rec.skippedPath, rec.targetPath, rec.kind);
        root._committingApply = true;
        try {
            if (SessionData.perMonitorWallpaper && typeof SessionData.setMonitorWallpaper === "function") {
                SessionData.setMonitorWallpaper(screenName, rec.targetPath);
            } else {
                SessionData.setWallpaper(rec.targetPath);
            }
        } finally {
            root._committingApply = false;
        }
    }

    function _applyPickedStaticWallpaper(screenName, currentPath, kind, prevStaticPath, entries, profileGen) {
        const effGen = (profileGen === undefined) ? root._powerProfileGen : profileGen;
        if (!root.isPowerSkipRequestCurrent(screenName, currentPath, effGen))
            return false;
        if (!Array.isArray(entries) || entries.length === 0)
            return false;
        let isRandom = !!SessionData.wallpaperCyclingRandom;
        if (screenName && SessionData.perMonitorWallpaper && typeof SessionData.getMonitorCyclingSettings === "function") {
            const ms = SessionData.getMonitorCyclingSettings(screenName);
            if (ms && ms.random !== undefined)
                isRandom = !!ms.random;
        }
        const picked = pickNextStaticEntry(entries, prevStaticPath, currentPath, isRandom);
        if (!picked) {
            if (!root._staticSkipToastShown && typeof ToastService !== "undefined" && typeof ToastService.showInfo === "function") {
                root._staticSkipToastShown = true;
                ToastService.showInfo("Power Saver", "No static wallpapers found in folder; keeping static bridge/poster.");
            }
            if (kind === "video" && root.isVideoPath(currentPath)) {
                root.requestVideoBridge(currentPath, screenName, true, true);
            }
            return false;
        }
        root._staticSkipToastShown = false;
        root.schedulePowerSkipCommit(screenName, currentPath, picked, effGen, kind);
        return true;
    }

    function skipToNextStaticWallpaper(screenName, currentPath, kind, prevStaticPath) {
        const now = Date.now();
        const guard = Object.assign({}, root._powerSkipGuard);
        const entry = guard[screenName] || { count: 0, lastTs: 0, lastSkipped: "" };
        if (now - entry.lastTs > 5000) {
            entry.count = 0;
        }
        if (entry.lastSkipped === currentPath && now - entry.lastTs < 1500) {
            return;
        }
        if (entry.count >= 3) {
            console.warn("DmsSkwdTransitions power skip guard tripped on", screenName, "- keeping static bridge/poster");
            if (kind === "video" && root.isVideoPath(currentPath)) {
                root.requestVideoBridge(currentPath, screenName, true, true);
            }
            return;
        }
        entry.count += 1;
        entry.lastTs = now;
        entry.lastSkipped = currentPath;
        guard[screenName] = entry;
        root._powerSkipGuard = guard;

        const profileGen = root._powerProfileGen;
        const folderInfo = resolveCyclingFolderForScreen(screenName, currentPath);
        const folder = folderInfo.folder;
        const recursive = folderInfo.recursive;
        const cacheKey = _folderCacheKey(folder, recursive);
        const cached = root._folderEntriesCache[cacheKey];
        if (cached && Array.isArray(cached.entries) && cached.entries.length > 0 && (now - cached.ts) < 300000) {
            root._applyPickedStaticWallpaper(screenName, currentPath, kind, prevStaticPath, cached.entries, profileGen);
            if ((now - cached.ts) > 60000) {
                root.prefetchFolderEntries(folder, recursive, screenName, null);
            }
            return;
        }

        root.prefetchFolderEntries(folder, recursive, screenName, entries => {
            if (!root.isPowerSkipRequestCurrent(screenName, currentPath, profileGen))
                return;
            if (entries && entries.length > 0) {
                root._applyPickedStaticWallpaper(screenName, currentPath, kind, prevStaticPath, entries, profileGen);
                return;
            }
            const q = root._staticSkipQueue.filter(e => e.screenName !== screenName);
            q.push({
                screenName: screenName,
                currentPath: currentPath,
                prevStaticPath: prevStaticPath || "",
                folder: folder,
                recursive: recursive,
                kind: kind,
                profileGen: profileGen
            });
            root._staticSkipQueue = q;
            drainStaticSkipQueue();
        });
    }

    function drainStaticSkipQueue() {
        if (staticSkipProc.running || root._staticSkipQueue.length === 0)
            return;
        const q = root._staticSkipQueue.slice();
        const req = q.shift();
        root._staticSkipQueue = q;
        root._staticSkipCurrent = req;
        staticSkipProc.running = true;
    }

    Process {
        id: staticSkipProc
        command: ["python3", root.downloaderScriptPath]
        stdinEnabled: true

        onStarted: {
            if (root._staticSkipCurrent) {
                write(JSON.stringify({
                    action: "list_static_wallpapers",
                    folder: root._staticSkipCurrent.folder || "",
                    recursive: !!root._staticSkipCurrent.recursive
                }) + "\n");
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                const req = root._staticSkipCurrent;
                const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                if (!req || lines.length === 0)
                    return;
                try {
                    const data = JSON.parse(lines[lines.length - 1]);
                    if (data.type !== "static_wallpapers")
                        return;
                    const entries = Array.isArray(data.entries) && data.entries.length > 0
                        ? data.entries
                        : (Array.isArray(data.files) ? data.files.map(p => ({ path: p, is_static: true })) : []);
                    root.storeFolderEntriesCache(req.folder, req.recursive, entries);
                    const reqGen = (req.profileGen === undefined) ? root._powerProfileGen : req.profileGen;
                    if (!root.isPowerSkipRequestCurrent(req.screenName, req.currentPath, reqGen))
                        return;
                    if (entries.length === 0) {
                        if (!root._staticSkipToastShown && typeof ToastService !== "undefined" && typeof ToastService.showInfo === "function") {
                            root._staticSkipToastShown = true;
                            ToastService.showInfo("Power Saver", "No static wallpapers found in folder; keeping static bridge/poster.");
                        }
                        if (req.kind === "video" && root.isVideoPath(req.currentPath)) {
                            root.requestVideoBridge(req.currentPath, req.screenName, true, true);
                        }
                        return;
                    }
                    root._applyPickedStaticWallpaper(req.screenName, req.currentPath, req.kind, req.prevStaticPath, entries, reqGen);
                } catch (e) {
                    console.warn("DmsSkwdTransitions static skip: invalid response");
                }
            }
        }

        onExited: {
            root._staticSkipCurrent = null;
            Qt.callLater(() => root.drainStaticSkipQueue());
        }
    }

    Component.onDestruction: {
        if (root._pendingApplyPath !== "") {
            root.commitPendingApply(root._applySeq);
        }
        if (Object.keys(root.activeWeMonitors).length > 0 || Object.keys(root.activeVideoMonitors).length > 0 || weControlProc.running || root._weQueue.length > 0) {
            weControlProc.running = false;
            Quickshell.execDetached(["python3", root.downloaderScriptPath, "--stop-we-all"]);
        }
    }

    onEnabledChanged: {
        if (!enabled) {
            videoBridgeProc.running = false;
            videoResolveProc.running = false;
            videoBridgeCleanupProc.running = false;
            root._videoBridgeCurrent = null;
            root._videoResolveCurrent = null;
            root._videoBridgeQueue = [];
            root._videoResolveQueue = [];
            root._deferredApplyQueue = [];
            root._activeDeferredApply = null;
            root._videoBridgeExpectedPaths = ({});
            root._videoBridgeCleanupPending = false;
            root._videoBridgeSessionChecked = ({});
            if (root._pendingApplyPath !== "" || root._waitingVideoPoster)
                root.cancelPendingApply();
            root.bumpVideoBridgeGen("");
            stopAllWe();
        } else {
            _lastAppliedPowerProfileKey = activePowerProfileKey;
            applyActivePowerProfileToAllScreens();
            if (videoPlaybackBackend === "skwd-paper" && root.effectiveVideoPolicy === "allow") {
                syncAllVideoScreens(true);
            }
        }
    }

    onWeEnabledChanged: {
        if (!weEnabled) {
            const outs = Object.keys(root.activeWeMonitors);
            for (let i = 0; i < outs.length; i++) {
                stopWeOnScreen(outs[i]);
            }
        } else if (enabled) {
            syncAllWeScreens();
        }
    }

    onWePaperLayerChanged: {
        if (enabled && weEnabled) {
            syncAllWeScreens();
        }
    }

    onWeMuteChanged: {
        if (enabled && weEnabled) {
            syncAllWeScreens();
        }
    }

    onSteamWorkshopDirChanged: {
        if (enabled && weEnabled) {
            syncAllWeScreens();
        }
    }

    onVideoPlaybackBackendChanged: {
        root._videoBridgeBackendGeneration += 1;
        const generation = root._videoBridgeBackendGeneration;
        root._deferredApplyQueue = root._deferredApplyQueue.filter(
            e => e.backendGeneration === undefined || e.backendGeneration === generation
        );
        root._videoResolveQueue = root._videoResolveQueue.filter(
            e => e.backendGeneration === undefined || e.backendGeneration === generation
        );
        if (videoPlaybackBackend !== "skwd-paper") {
            root._videoBridgeQueue = root._videoBridgeQueue.filter(e => e.purpose === "power-poster");
            const toRestore = {};
            const activeOuts = Object.keys(root.activeVideoMonitors);
            for (let i = 0; i < activeOuts.length; i++) {
                const out = activeOuts[i];
                const vidId = String(root.activeVideoMonitors[out] || "").toLowerCase();
                if (vidId) {
                    toRestore[out] = vidId;
                }
                stopWeOnScreen(out);
            }
            const screens = Quickshell.screens || [];
            for (let i = 0; i < screens.length; i++) {
                const scr = screens[i];
                if (!scr || !scr.name)
                    continue;
                const bridgeVidId = extractVideoBridgeId(resolveScreenWallpaper(scr.name));
                if (bridgeVidId !== "" && !toRestore[scr.name]) {
                    toRestore[scr.name] = bridgeVidId;
                }
            }
            const restoreOuts = Object.keys(toRestore);
            for (let i = 0; i < restoreOuts.length; i++) {
                const out = restoreOuts[i];
                root.restoreOriginalVideoOnScreen(out, toRestore[out], true, false);
            }
        } else if (enabled) {
            syncAllVideoScreens();
        }
    }

    onWeSceneOptNonceChanged: {
        if (!_weSceneOptNonceInitialized) {
            lastWeSceneOptNonce = weSceneOptNonce;
            return;
        }
        if (weSceneOptNonce > 0 && weSceneOptNonce !== lastWeSceneOptNonce) {
            lastWeSceneOptNonce = weSceneOptNonce;
            reapplyActiveWeScenes();
        }
    }

    function buildSceneOptPayload() {
        return {
            max_dimension: root.weSceneMaxDimension,
            fps: root.weSceneMaxFps,
            effect_preset: root.weSceneEffectLimit || "unlimited",
            disable_particles: root.weSceneDisableParticles,
            idle_seconds: root.weIdlePauseSeconds
        };
    }

    function buildDaemonEnvPayload() {
        return {
            low_vram: root.weLowVramMode,
            gpu_preference: root.weGpuPreference || "auto-igpu"
        };
    }

    function reapplyActiveWeScenes() {
        if (!root.enabled || (!root.weEnabled && root.videoPlaybackBackend !== "skwd-paper"))
            return;
        const payload = {
            action: "we_control",
            command: "reapply_active",
            workshop_dir: root.steamWorkshopDir,
            scene_opt: root.buildSceneOptPayload(),
            daemon_env: root.buildDaemonEnvPayload(),
            video_max_fps: root.videoMaxFps,
            video_idle_seconds: root.weIdlePauseSeconds,
            surface_namespace: (CompositorService.isNiri && root.wePaperLayer === "background") ? "skwd-paper" : "",
            surface_blur: root.weOverviewBlurActive ? 24 : 0,
            surface_dim: 0
        };
        if (root.powerSceneCap) {
            payload.power_scene_cap = root.powerSceneCap;
        }
        enqueueWeControl(payload);
    }

    function extractWeBridgeId(path) {
        let clean = stripFileScheme(path);
        if (!clean) return "";
        try {
            clean = decodeURIComponent(clean);
        } catch (e) {
        }
        const match = clean.match(/(?:^|\/)(?:we-([0-9]{1,20})|.+ \[we-([0-9]{1,20})\])\.(?:jpg|jpeg|png|webp|gif|bmp|avif|heic)$/i);
        const id = match ? (match[1] || match[2] || "") : "";
        if (!id || /^0+$/.test(id)) return "";
        return id;
    }

    function extractVideoBridgeId(path) {
        let clean = stripFileScheme(path);
        if (!clean) return "";
        try {
            clean = decodeURIComponent(clean);
        } catch (e) {
        }
        const match = clean.match(/(?:^|\/)(?:vid-([0-9a-f]{8,16})|.+ \[vid-([0-9a-f]{8,16})\])\.(?:jpg|jpeg|png|webp)$/i);
        const id = match ? (match[1] || match[2] || "") : "";
        return id ? id.toLowerCase() : "";
    }

    function setActiveVideoMonitor(screenName, videoId) {
        const updated = Object.assign({}, root.activeVideoMonitors);
        if (videoId) {
            updated[screenName] = videoId;
        } else {
            delete updated[screenName];
        }
        root.activeVideoMonitors = updated;
    }

    function currentVideoBridgeGen(screenName) {
        return String(root._videoBridgeGlobalGen) + ":" + String(root._videoBridgeGenByScreen[screenName || ""] || 0);
    }

    function bumpVideoBridgeGen(screenName) {
        const scr = screenName || "";
        if (!scr) {
            root._videoBridgeGlobalGen += 1;
            root._videoBridgeQueue = [];
            return;
        }
        const copy = Object.assign({}, root._videoBridgeGenByScreen);
        copy[scr] = (copy[scr] || 0) + 1;
        root._videoBridgeGenByScreen = copy;
        root._videoBridgeQueue = root._videoBridgeQueue.filter(e => e.screenName !== scr);
    }

    function isVideoBridgeRequestCurrent(req) {
        if (!req || !root.enabled || req.gen !== root.currentVideoBridgeGen(req.screenName))
            return false;
        if (req.profileGen !== undefined && req.profileGen !== root._powerProfileGen)
            return false;
        if (req.purpose === "power-poster") {
            if (root.effectiveVideoPolicy !== "static-poster" && root.effectiveVideoPolicy !== "skip")
                return false;
        } else {
            if (root.videoPlaybackBackend !== "skwd-paper" || root.effectiveVideoPolicy !== "allow")
                return false;
        }
        if (typeof SessionData !== "undefined") {
            if (req.perMonitorAtRequest !== undefined && !!SessionData.perMonitorWallpaper !== req.perMonitorAtRequest)
                return false;
            const curRaw = stripFileScheme(
                req.screenName
                    ? (SessionData.getMonitorWallpaper(req.screenName) || SessionData.wallpaperPath || "")
                    : (SessionData.wallpaperPath || "")
            );
            if (curRaw && curRaw !== req.sessionPathAtRequest && curRaw !== req.videoPath)
                return false;
        }
        return true;
    }

    function requestVideoBridge(videoPath, screenName, applyToDms, saveForPowerRestore, preserveCycling) {
        if (!root.enabled)
            return;
        const clean = stripFileScheme(videoPath);
        if (!clean || !root.isVideoPath(clean))
            return;
        if (root._videoBridgeFailedPaths[clean])
            return;
        const scr = screenName || "";
        const effPreserve = (preserveCycling === undefined) ? true : !!preserveCycling;
        const preserveExplicit = (preserveCycling !== undefined);
        if (
            root._videoBridgeCurrent
            && root._videoBridgeCurrent.screenName === scr
            && root._videoBridgeCurrent.videoPath === clean
            && root._videoBridgeCurrent.applyToDms === !!applyToDms
            && root._videoBridgeCurrent.saveForPowerRestore === !!saveForPowerRestore
            && (!preserveExplicit || root._videoBridgeCurrent.preserveCycling === effPreserve)
            && root.isVideoBridgeRequestCurrent(root._videoBridgeCurrent)
        ) {
            return;
        }
        if (
            root._videoBridgeQueue.some(e =>
                e.screenName === scr
                && e.videoPath === clean
                && e.applyToDms === !!applyToDms
                && e.saveForPowerRestore === !!saveForPowerRestore
                && (!preserveExplicit || e.preserveCycling === effPreserve)
                && root.isVideoBridgeRequestCurrent(e)
            )
        ) {
            return;
        }
        root.bumpVideoBridgeGen(scr);
        const gen = root.currentVideoBridgeGen(scr);
        const sessionPathAtRequest = (typeof SessionData !== "undefined")
            ? stripFileScheme(
                scr
                    ? (SessionData.getMonitorWallpaper(scr) || SessionData.wallpaperPath || "")
                    : (SessionData.wallpaperPath || "")
            )
            : "";
        const nextQueue = root._videoBridgeQueue.filter(e => !(e.screenName === scr && e.videoPath === clean));
        nextQueue.push({
            videoPath: clean,
            screenName: scr,
            applyToDms: !!applyToDms,
            saveForPowerRestore: !!saveForPowerRestore,
            preserveCycling: effPreserve,
            purpose: saveForPowerRestore ? "power-poster" : "playback",
            profileGen: root._powerProfileGen,
            gen: gen,
            sessionPathAtRequest: sessionPathAtRequest,
            perMonitorAtRequest: (typeof SessionData !== "undefined") ? !!SessionData.perMonitorWallpaper : false
        });
        root._videoBridgeQueue = nextQueue;
        drainVideoBridgeQueue();
    }

    function drainVideoBridgeQueue() {
        if (!root.enabled) {
            root._videoBridgeQueue = [];
            return;
        }
        if (videoBridgeCleanupProc.running || videoResolveProc.running || videoBridgeProc.running || root._videoBridgeQueue.length === 0)
            return;
        const nextQueue = root._videoBridgeQueue.slice();
        const item = nextQueue.shift();
        root._videoBridgeQueue = nextQueue;
        root._videoBridgeCurrent = item;
        root._videoBridgeAppliedFallback = false;
        videoBridgeProc.running = true;
    }

    function restoreOriginalVideoOnScreen(screenName, videoId, preserveCycling, markBridgeFailed) {
        const cleanId = String(videoId || "").toLowerCase();
        if (!screenName || !cleanId)
            return;
        const expectedPath = (typeof SessionData !== "undefined")
            ? stripFileScheme(SessionData.getMonitorWallpaper(screenName) || SessionData.wallpaperPath || "")
            : "";
        const expectedPerMonitor = (typeof SessionData !== "undefined") ? !!SessionData.perMonitorWallpaper : undefined;
        const cached = root._videoBridgeSourceById[cleanId] || "";
        if (cached) {
            if (markBridgeFailed) {
                const failed = Object.assign({}, root._videoBridgeFailedPaths);
                failed[root.stripFileScheme(cached)] = true;
                root._videoBridgeFailedPaths = failed;
            }
            root.enqueueDeferredApply({
                path: cached,
                screenName: screenName,
                preserveCycling: !!preserveCycling,
                bypassBridge: true,
                powerRestoreKey: "",
                expectedVideoBridgeId: cleanId,
                requireNonSkwdBackend: !markBridgeFailed,
                expectedWallpaperPath: expectedPath,
                expectedPerMonitor: expectedPerMonitor,
                requiredBackend: root.videoPlaybackBackend,
                backendGeneration: root._videoBridgeBackendGeneration
            });
            return;
        }
        const nextQueue = root._videoResolveQueue.filter(e => !(e.screenName === screenName || (!e.applyAfterResolve && e.videoId === cleanId)));
        nextQueue.push({
            screenName: screenName,
            videoId: cleanId,
            preserveCycling: !!preserveCycling,
            markBridgeFailed: !!markBridgeFailed,
            applyAfterResolve: true,
            expectedPath: expectedPath,
            expectedPerMonitor: expectedPerMonitor,
            backendAtRequest: root.videoPlaybackBackend,
            backendGeneration: root._videoBridgeBackendGeneration,
            mode: "migrate"
        });
        root._videoResolveQueue = nextQueue;
        drainVideoResolveQueue();
    }

    function resolveVideoBridgePathOnly(videoId, screenName, force, expectedPath, expectedPerMonitor, mode) {
        if (!root.enabled)
            return;
        const cleanId = String(videoId || "").toLowerCase();
        if (!cleanId)
            return;
        const scr = screenName || "";
        const requestMode = mode === "query" ? "query" : "migrate";
        if (!force && root._videoBridgeSourceById[cleanId])
            return;
        if (root._videoResolveCurrent
                && root._videoResolveCurrent.videoId === cleanId
                && root._videoResolveCurrent.screenName === scr
                && (root._videoResolveCurrent.mode || "migrate") === requestMode)
            return;
        if (root._videoResolveQueue.some(e =>
            e.videoId === cleanId
            && e.screenName === scr
            && (e.mode || "migrate") === requestMode))
            return;
        // Snapshot the exact selection and scope now; an omitted path is
        // resolved from the current monitor/global state, never left implicit.
        let requestPath = (expectedPath !== undefined) ? String(expectedPath) : "";
        let requestPerMonitor = expectedPerMonitor;
        if (typeof SessionData !== "undefined") {
            if (requestPath === "") {
                requestPath = scr
                    ? (SessionData.getMonitorWallpaper(scr) || SessionData.wallpaperPath || "")
                    : (SessionData.wallpaperPath || "");
            }
            if (requestPerMonitor === undefined)
                requestPerMonitor = !!SessionData.perMonitorWallpaper;
        }
        const nextQueue = root._videoResolveQueue.slice();
        nextQueue.push({
            screenName: scr,
            videoId: cleanId,
            preserveCycling: true,
            markBridgeFailed: false,
            applyAfterResolve: false,
            expectedPath: stripFileScheme(requestPath),
            expectedPerMonitor: requestPerMonitor,
            backendAtRequest: root.videoPlaybackBackend,
            backendGeneration: root._videoBridgeBackendGeneration,
            mode: requestMode
        });
        root._videoResolveQueue = nextQueue;
        drainVideoResolveQueue();
    }

    function drainVideoResolveQueue() {
        if (!root.enabled) {
            root._videoResolveQueue = [];
            return;
        }
        if (videoBridgeCleanupProc.running || videoBridgeProc.running || videoResolveProc.running || root._videoResolveQueue.length === 0)
            return;
        const nextQueue = root._videoResolveQueue.slice();
        const item = nextQueue.shift();
        root._videoResolveQueue = nextQueue;
        root._videoResolveCurrent = item;
        videoResolveProc.running = true;
    }

    function currentWallpaperPaths() {
        const active = [];
        if (typeof SessionData === "undefined")
            return active;
        if (SessionData.perMonitorWallpaper) {
            const screens = Quickshell.screens || [];
            for (let i = 0; i < screens.length; i++) {
                const scr = screens[i];
                if (scr && scr.name)
                    active.push(stripFileScheme(SessionData.getMonitorWallpaper(scr.name) || ""));
            }
        } else {
            active.push(stripFileScheme(SessionData.wallpaperPath || ""));
        }
        const saved = root._savedAnimatedBeforePower || ({});
        for (const screen in saved) {
            const rec = saved[screen];
            const original = rec ? stripFileScheme(rec.originalPath || "") : "";
            if (original !== "" && active.indexOf(original) === -1)
                active.push(original);
        }
        return active.filter(path => path !== "");
    }

    function queueVideoBridgeCleanup() {
        root._videoBridgeCleanupPending = true;
        videoBridgeCleanupTimer.restart();
    }

    function videoBridgeWorkPending() {
        return videoBridgeProc.running
            || videoResolveProc.running
            || root._videoBridgeCurrent !== null
            || root._videoResolveCurrent !== null
            || root._videoBridgeQueue.length > 0
            || root._videoResolveQueue.length > 0
            || root._pendingApplyPath !== ""
            || root._waitingVideoPoster
            || root._activeDeferredApply !== null
            || root._deferredApplyQueue.length > 0;
    }

    function drainVideoBridgeCleanup() {
        if (videoBridgeCleanupProc.running || !root._videoBridgeCleanupPending)
            return;
        if (videoBridgeWorkPending()) {
            videoBridgeCleanupTimer.restart();
            return;
        }
        root._videoBridgeCleanupPending = false;
        videoBridgeCleanupProc.running = true;
    }

    function syncVideoForScreen(screenName, wallpaperPath) {
        if (!screenName)
            return;
        const vidId = extractVideoBridgeId(wallpaperPath);
        if (vidId !== "" && root.enabled && root.videoPlaybackBackend === "skwd-paper" && root.effectiveVideoPolicy === "allow") {
            setActiveWeMonitor(screenName, "");
            setActiveVideoMonitor(screenName, vidId);
            const knownSource = root._videoBridgeSourceById[vidId] || "";
            if (knownSource && root.isSessionBridgePath(wallpaperPath)) {
                root.setCyclingFolderForVideoSource(knownSource, screenName, wallpaperPath, SessionData.perMonitorWallpaper);
            }
            if (!root.isSessionBridgePath(wallpaperPath)) {
                const sessionKey = screenName + "|" + vidId;
                if (!root._videoBridgeSessionChecked[sessionKey]) {
                    root.resolveVideoBridgePathOnly(vidId, screenName, true, wallpaperPath, SessionData.perMonitorWallpaper);
                }
            }
            const payload = {
                action: "we_control",
                command: "apply_video",
                output: screenName,
                video_id: vidId,
                workshop_dir: root.steamWorkshopDir,
                layer: root.wePaperLayer,
                mute: true,
                max_fps: root.videoMaxFps,
                idle_seconds: root.weIdlePauseSeconds,
                overview_live_blur: root.videoOverviewLiveBlur,
                scene_opt: root.buildSceneOptPayload(),
                daemon_env: root.buildDaemonEnvPayload(),
                surface_namespace: (CompositorService.isNiri && root.wePaperLayer === "background") ? "skwd-paper" : "",
                surface_blur: (root.videoOverviewLiveBlur && root.weOverviewBlurActive) ? 24 : 0,
                surface_dim: 0
            };
            if (root.powerSceneCap) {
                payload.power_scene_cap = root.powerSceneCap;
            }
            const expected = Object.assign({}, root._videoBridgeExpectedPaths);
            expected[screenName] = {
                path: stripFileScheme(wallpaperPath),
                perMonitor: !!SessionData.perMonitorWallpaper
            };
            root._videoBridgeExpectedPaths = expected;
            enqueueWeControl(payload);
        } else if (root.activeVideoMonitors[screenName]) {
            setActiveVideoMonitor(screenName, "");
            enqueueWeControl({
                action: "we_control",
                command: "stop",
                output: screenName
            });
        }
    }

    function stopWeForVideoFallback(screenName) {
        if (screenName && (typeof SessionData === "undefined" || SessionData.perMonitorWallpaper)) {
            if (root.hasWeStateForScreen(screenName)) {
                root.stopWeOnScreen(screenName);
            }
            return;
        }
        const hasAny = Object.keys(root.activeWeMonitors).length > 0
            || Object.keys(root.activeVideoMonitors).length > 0
            || (root._weCurrentPayload && root._weCurrentPayload.command !== "stop")
            || root._weQueue.some(e => e.command !== "stop");
        if (hasAny) {
            root.stopAllWe();
        }
    }

    Process {
        id: videoBridgeCleanupProc
        command: ["python3", root.downloaderScriptPath]
        stdinEnabled: true

        onStarted: {
            if (!root.enabled) {
                videoBridgeCleanupProc.running = false;
                return;
            }
            const active = root.currentWallpaperPaths();
            write(JSON.stringify({
                action: "video_bridge_cleanup",
                active_paths: active
            }) + "\n");
        }

        onExited: {
            Qt.callLater(() => {
                root.drainVideoBridgeQueue();
                root.drainVideoResolveQueue();
                root.drainDeferredApplyQueue();
                root.drainVideoBridgeCleanup();
            });
        }
    }

    Timer {
        id: videoBridgeCleanupTimer
        interval: 1000
        repeat: false
        onTriggered: root.drainVideoBridgeCleanup()
    }

    Process {
        id: videoBridgeProc
        command: ["python3", root.downloaderScriptPath]
        stdinEnabled: true

        onStarted: {
            if (!root.enabled) {
                videoBridgeProc.running = false;
                return;
            }
            if (root._videoBridgeCurrent) {
                write(JSON.stringify({
                    action: "video_bridge_prepare",
                    video_path: root._videoBridgeCurrent.videoPath
                }) + "\n");
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                const req = root._videoBridgeCurrent;
                const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                if (!req || lines.length === 0)
                    return;
                try {
                    const res = JSON.parse(lines[lines.length - 1]);
                    if (res.type === "video_bridge" && (res.session_path || res.bridge_path)) {
                        if (res.master_bridge_dir)
                            root._videoBridgeMasterDir = String(res.master_bridge_dir);
                        if (res.video_id && res.video_path) {
                            const srcMap = Object.assign({}, root._videoBridgeSourceById);
                            srcMap[String(res.video_id).toLowerCase()] = String(res.video_path);
                            root._videoBridgeSourceById = srcMap;
                            if (res.session_path_is_alias === true)
                                root.rememberVideoBridgeSessionPath(res.video_id, res.session_path || "");
                        }
                        if (!root.isVideoBridgeRequestCurrent(req)) {
                            return;
                        }
                        if (req.saveForPowerRestore && req.screenName) {
                            root.recordSavedAnimated(req.screenName, req.videoPath, String(res.session_path || res.bridge_path), "video");
                        }
                        if (req.applyToDms) {
                            root._videoBridgeAppliedFallback = true;
                            root._applyBridgeBypass = true;
                            try {
                                root.applyWallpaperWithCover(String(res.session_path || res.bridge_path), req.screenName, req.preserveCycling);
                            } finally {
                                root._applyBridgeBypass = false;
                            }
                        }
                        return;
                    }
                    if (res.type === "error") {
                        const failed = Object.assign({}, root._videoBridgeFailedPaths);
                        failed[req.videoPath] = true;
                        root._videoBridgeFailedPaths = failed;
                        console.warn("DmsSkwdTransitions video bridge:", res.message || "failed");
                        if (req.applyToDms && root.isVideoBridgeRequestCurrent(req)) {
                            root.stopWeForVideoFallback(req.screenName);
                            root._videoBridgeAppliedFallback = true;
                            root._applyBridgeBypass = true;
                            try {
                                root.applyWallpaperWithCover(req.videoPath, req.screenName, req.preserveCycling);
                            } finally {
                                root._applyBridgeBypass = false;
                            }
                        }
                    }
                } catch (e) {
                    console.warn("DmsSkwdTransitions video bridge: invalid response");
                }
            }
        }

        onExited: exitCode => {
            const req = root._videoBridgeCurrent;
            let fallbackApplied = root._videoBridgeAppliedFallback;
            root._videoBridgeCurrent = null;
            root._videoBridgeAppliedFallback = false;
            if (!fallbackApplied && exitCode !== 0 && req && req.applyToDms && !root._videoBridgeFailedPaths[req.videoPath]) {
                const failed = Object.assign({}, root._videoBridgeFailedPaths);
                failed[req.videoPath] = true;
                root._videoBridgeFailedPaths = failed;
                if (root.isVideoBridgeRequestCurrent(req)) {
                    root.stopWeForVideoFallback(req.screenName);
                    fallbackApplied = true;
                    root._applyBridgeBypass = true;
                    try {
                        root.applyWallpaperWithCover(req.videoPath, req.screenName, req.preserveCycling);
                    } finally {
                        root._applyBridgeBypass = false;
                    }
                }
            }
            if (!fallbackApplied && req) {
                const isStillCurrent = req.gen === root.currentVideoBridgeGen(req.screenName)
                    && !root._videoBridgeQueue.some(e => e.screenName === req.screenName);
                if (isStillCurrent) {
                    if (root._pendingApplyPath !== "" && root._pendingApplyScreen === req.screenName && root.stripFileScheme(root._pendingApplyPath) === req.videoPath) {
                        root.cancelPendingApply();
                    } else if (root._activeDeferredApply && root._activeDeferredApply.screenName === req.screenName) {
                        root._activeDeferredApply = null;
                        Qt.callLater(() => root.drainDeferredApplyQueue());
                    }
                    if (req.applyToDms) {
                        const curWp = (typeof SessionData !== "undefined")
                            ? (req.screenName ? root.resolveScreenWallpaper(req.screenName) : (SessionData.wallpaperPath || ""))
                            : "";
                        if (typeof SessionData !== "undefined"
                            && root.extractWeBridgeId(curWp) === ""
                            && root.extractVideoBridgeId(curWp) === "") {
                            root.stopWeForVideoFallback(req.screenName);
                        }
                        root.videoBridgeAborted(req.screenName);
                    }
                }
            }
            Qt.callLater(() => {
                root.drainVideoBridgeQueue();
                root.drainVideoResolveQueue();
                root.drainDeferredApplyQueue();
                root.drainVideoBridgeCleanup();
            });
        }
    }

    Process {
        id: videoResolveProc
        command: ["python3", root.downloaderScriptPath]
        stdinEnabled: true

        onStarted: {
            if (!root.enabled) {
                videoResolveProc.running = false;
                return;
            }
            if (root._videoResolveCurrent) {
                write(JSON.stringify({
                    action: "video_bridge_resolve",
                    video_id: root._videoResolveCurrent.videoId,
                    mode: root._videoResolveCurrent.mode || "migrate"
                }) + "\n");
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                const req = root._videoResolveCurrent;
                const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                if (!req || lines.length === 0)
                    return;
                try {
                    const res = JSON.parse(lines[lines.length - 1]);
                    if (res.type === "error") {
                        console.warn("DmsSkwdTransitions video resolve:", res.message || "failed");
                        return;
                    }
                    if (res.type === "video_bridge_resolved" && res.video_path) {
                        if (!root.enabled)
                            return;
                        if (req.expectedPath && !root.isExpectedWallpaperPath(req.screenName, req.expectedPath))
                            return;
                        if (req.expectedPerMonitor !== undefined && typeof SessionData !== "undefined"
                                && !!SessionData.perMonitorWallpaper !== req.expectedPerMonitor)
                            return;
                        const vp = String(res.video_path);
                        const srcMap = Object.assign({}, root._videoBridgeSourceById);
                        srcMap[req.videoId] = vp;
                        root._videoBridgeSourceById = srcMap;
                        if (res.master_bridge_dir)
                            root._videoBridgeMasterDir = String(res.master_bridge_dir);
                        const isQuery = (req.mode || "migrate") === "query";
                        const posterAvailable = res.poster_available === true;
                        const sessionPath = posterAvailable ? String(res.session_path || "") : "";
                        const masterPath = String(res.bridge_path || "");
                        const legacyPath = String(res.legacy_session_path || "");
                        if (!isQuery) {
                            if (sessionPath && res.session_path_is_alias === true)
                                root.rememberVideoBridgeSessionPath(req.videoId, sessionPath);
                            if (legacyPath)
                                root.rememberVideoBridgeLegacyPath(req.videoId, legacyPath);
                        }
                        if (req.applyAfterResolve === false) {
                            if (isQuery)
                                return;
                            if (req.backendAtRequest !== undefined && req.backendGeneration !== undefined) {
                                if (req.backendAtRequest !== root.videoPlaybackBackend
                                        || req.backendGeneration !== root._videoBridgeBackendGeneration
                                        || req.backendAtRequest !== "skwd-paper"
                                        || root.effectiveVideoPolicy !== "allow")
                                    return;
                            }
                            if (req.screenName) {
                                const checked = Object.assign({}, root._videoBridgeSessionChecked);
                                checked[req.screenName + "|" + req.videoId] = true;
                                root._videoBridgeSessionChecked = checked;
                            }
                            if (req.screenName && root.enabled) {
                                const currentWp = root.resolveScreenWallpaper(req.screenName);
                                const currentPath = root.stripFileScheme(currentWp);
                                const legacyMaster = masterPath !== "" && currentPath === masterPath;
                                const legacyAlias = legacyPath !== "" && currentPath === legacyPath;
                                const knownSession = root.isSessionBridgePath(currentWp);
                                if (knownSession && root.extractVideoBridgeId(currentWp) === req.videoId)
                                    root.setCyclingFolderForVideoSource(vp, req.screenName, req.expectedPath, req.expectedPerMonitor);
                                if (sessionPath !== ""
                                    && root.extractVideoBridgeId(currentWp) === req.videoId
                                    && currentPath !== sessionPath
                                    && (legacyMaster || legacyAlias || knownSession)) {
                                    root.enqueueDeferredApply({
                                        path: sessionPath,
                                        screenName: req.screenName,
                                        preserveCycling: true,
                                        bypassBridge: true,
                                        powerRestoreKey: "",
                                        expectedVideoBridgeId: req.videoId,
                                        requireNonSkwdBackend: false,
                                        requiredBackend: "skwd-paper",
                                        backendGeneration: req.backendGeneration,
                                        expectedWallpaperPath: req.expectedPath || "",
                                        expectedPerMonitor: req.expectedPerMonitor
                                    });
                                }
                            }
                            return;
                        }
                        if (req.powerRestoreKey) {
                            if (!root.enabled
                                    || (req.profileGen !== undefined && req.profileGen !== root._powerProfileGen)
                                    || root.effectiveVideoPolicy !== "allow") {
                                return;
                            }
                            const savedRec = root._savedAnimatedBeforePower[req.powerRestoreKey];
                            if (!savedRec || savedRec.originalPath !== req.expectedOriginalPath)
                                return;
                            const liveCur = (typeof SessionData !== "undefined")
                                ? (SessionData.getMonitorWallpaper(req.screenName) || SessionData.wallpaperPath || "")
                                : "";
                            if (!root.isSavedAnimatedStillActive(liveCur, savedRec)) {
                                const copy = Object.assign({}, root._savedAnimatedBeforePower);
                                if (copy[req.powerRestoreKey] && copy[req.powerRestoreKey].originalPath === req.expectedOriginalPath) {
                                    delete copy[req.powerRestoreKey];
                                    root._savedAnimatedBeforePower = copy;
                                }
                                return;
                            }
                            const useSkwdBridge = root.videoPlaybackBackend === "skwd-paper";
                            root.enqueueDeferredApply({
                                path: useSkwdBridge ? savedRec.originalPath : vp,
                                screenName: req.screenName,
                                preserveCycling: !!req.preserveCycling,
                                bypassBridge: !useSkwdBridge,
                                powerRestoreKey: req.powerRestoreKey,
                                expectedOriginalPath: req.expectedOriginalPath,
                                requireNonSkwdBackend: !useSkwdBridge,
                                expectedWallpaperPath: req.expectedPath || "",
                                expectedPerMonitor: req.expectedPerMonitor
                            });
                            return;
                        }
                        if (!req.markBridgeFailed && root.videoPlaybackBackend === "skwd-paper")
                            return;
                        if (root.extractVideoBridgeId(root.resolveScreenWallpaper(req.screenName)) !== req.videoId)
                            return;
                        if (req.markBridgeFailed) {
                            const failed = Object.assign({}, root._videoBridgeFailedPaths);
                            failed[root.stripFileScheme(vp)] = true;
                            root._videoBridgeFailedPaths = failed;
                        }
                        root.enqueueDeferredApply({
                            path: vp,
                            screenName: req.screenName,
                            preserveCycling: !!req.preserveCycling,
                            bypassBridge: true,
                            powerRestoreKey: "",
                            expectedVideoBridgeId: req.videoId,
                            requireNonSkwdBackend: !req.markBridgeFailed,
                            expectedWallpaperPath: req.expectedPath || "",
                            expectedPerMonitor: req.expectedPerMonitor
                        });
                    }
                } catch (e) {
                    console.warn("DmsSkwdTransitions video resolve: invalid response");
                }
            }
        }

        onExited: {
            root._videoResolveCurrent = null;
            Qt.callLater(() => {
                root.drainVideoResolveQueue();
                root.drainVideoBridgeQueue();
                root.drainDeferredApplyQueue();
                root.drainVideoBridgeCleanup();
            });
        }
    }

    property bool _applyBridgeBypass: false

    function resolveScreenWallpaper(screenName) {
        if (!screenName) return "";
        const monitorImg = (typeof SessionData.getMonitorWallpaperImage === "function")
            ? SessionData.getMonitorWallpaperImage(screenName)
            : "";
        if (monitorImg) return monitorImg;
        return SessionData.getMonitorWallpaper(screenName) || SessionData.wallpaperPath || "";
    }

    onWeOverviewBlurActiveChanged: {
        syncWeOverviewSurface();
    }

    function syncWeOverviewSurface() {
        if (!CompositorService.isNiri || root.wePaperLayer !== "background")
            return;
        if (Object.keys(root.activeWeMonitors).length === 0 && Object.keys(root.activeVideoMonitors).length === 0 && !weControlProc.running && root._weQueue.length === 0)
            return;
        const shouldBlur = root.weOverviewBlurActive
            && (Object.keys(root.activeWeMonitors).length > 0 || root.videoOverviewLiveBlur);
        enqueueWeControl({
            action: "we_control",
            command: "surface",
            surface_namespace: "skwd-paper",
            blur: shouldBlur ? 24 : 0,
            dim: 0
        });
    }

    function enqueueWeControl(payload) {
        if (!payload) return;
        const nextQueue = root._weQueue.slice();
        if (payload.command === "stop" && !payload.output) {
            root._weQueue = [payload];
        } else if (payload.command === "surface" || payload.command === "reapply_active") {
            const filtered = nextQueue.filter(entry => entry.command !== payload.command);
            filtered.push(payload);
            root._weQueue = filtered;
        } else {
            const filtered = nextQueue.filter(entry => !(entry.command !== "surface" && entry.output === payload.output));
            filtered.push(payload);
            root._weQueue = filtered;
        }
        drainWeQueue();
    }

    function drainWeQueue() {
        if (weControlProc.running) return;
        if (root._weQueue.length === 0) return;
        const nextQueue = root._weQueue.slice();
        const payload = nextQueue.shift();
        root._weQueue = nextQueue;
        root._weCurrentPayload = payload;
        root._weLastPayload = payload;
        weControlProc.running = true;
    }

    function hasWeStateForScreen(screenName) {
        if (!screenName) return false;
        if (root.activeWeMonitors[screenName] || root.activeVideoMonitors[screenName]) return true;
        if (root._weCurrentPayload && root._weCurrentPayload.output === screenName && root._weCurrentPayload.command !== "stop")
            return true;
        return root._weQueue.some(e => e.output === screenName && e.command !== "stop");
    }

    function setActiveWeMonitor(screenName, weId) {
        const updated = Object.assign({}, root.activeWeMonitors);
        if (weId) {
            updated[screenName] = weId;
        } else {
            delete updated[screenName];
        }
        root.activeWeMonitors = updated;
    }

    function syncWeForScreen(screenName, wallpaperPath) {
        if (!screenName) return;
        const weId = extractWeBridgeId(wallpaperPath);
        if (weId !== "" && root.enabled && root.weEnabled && (root.effectiveWeScenePolicy === "allow" || root.effectiveWeScenePolicy === "optimize")) {
            if (root.activeVideoMonitors[screenName]) {
                setActiveVideoMonitor(screenName, "");
            }
            setActiveWeMonitor(screenName, weId);
            const payload = {
                action: "we_control",
                command: "apply",
                output: screenName,
                workshop_id: weId,
                workshop_dir: root.steamWorkshopDir,
                layer: root.wePaperLayer,
                mute: root.weMute,
                scene_opt: root.buildSceneOptPayload(),
                daemon_env: root.buildDaemonEnvPayload(),
                surface_namespace: (CompositorService.isNiri && root.wePaperLayer === "background") ? "skwd-paper" : "",
                surface_blur: root.weOverviewBlurActive ? 24 : 0,
                surface_dim: 0
            };
            if (root.powerSceneCap) {
                payload.power_scene_cap = root.powerSceneCap;
            }
            enqueueWeControl(payload);
        } else {
            stopWeOnScreen(screenName);
        }
    }

    function stopWeOnScreen(screenName) {
        if (!screenName) return;
        setActiveWeMonitor(screenName, "");
        setActiveVideoMonitor(screenName, "");
        enqueueWeControl({
            action: "we_control",
            command: "stop",
            output: screenName
        });
    }

    function stopAllWe() {
        root.activeWeMonitors = ({});
        root.activeVideoMonitors = ({});
        root._weQueue = [];
        enqueueWeControl({
            action: "we_control",
            command: "stop",
            output: ""
        });
    }

    function syncAllWeScreens() {
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const scr = Quickshell.screens[i];
            if (scr && scr.name) {
                const wp = resolveScreenWallpaper(scr.name);
                if (extractWeBridgeId(wp) !== "") {
                    syncWeForScreen(scr.name, wp);
                } else if (!root.activeVideoMonitors[scr.name]) {
                    stopWeOnScreen(scr.name);
                }
            }
        }
    }

    function syncAllVideoScreens(onlyMissing) {
        if (!root.enabled || root.videoPlaybackBackend !== "skwd-paper" || root.effectiveVideoPolicy !== "allow")
            return;
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const scr = Quickshell.screens[i];
            if (!scr || !scr.name)
                continue;
            const wp = resolveScreenWallpaper(scr.name);
            const raw = SessionData.getMonitorWallpaper(scr.name) || SessionData.wallpaperPath || "";
            const vidId = extractVideoBridgeId(wp);
            if (vidId !== "") {
                if (!onlyMissing || root.activeVideoMonitors[scr.name] !== vidId) {
                    syncVideoForScreen(scr.name, wp);
                }
            } else if (root.videoInterceptExternal && isVideoPath(raw)) {
                requestVideoBridge(raw, scr.name, true);
            }
        }
    }

    function reapplyWeWorkshopId(workshopId) {
        if (!workshopId || !root.enabled || !root.weEnabled)
            return;
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const scr = Quickshell.screens[i];
            if (!scr || !scr.name)
                continue;
            const wp = resolveScreenWallpaper(scr.name);
            if (extractWeBridgeId(wp) === String(workshopId)) {
                syncWeForScreen(scr.name, wp);
            }
        }
    }

    Process {
        id: weControlProc
        command: ["python3", root.downloaderScriptPath]
        stdinEnabled: true

        onStarted: {
            if (root._weCurrentPayload) {
                write(JSON.stringify(root._weCurrentPayload) + "\n");
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                if (lines.length === 0) return;
                try {
                    const msg = JSON.parse(lines[lines.length - 1]);
                    if (msg.type === "done" && msg.kind === "video" && msg.video_id && msg.video_path) {
                        const srcMap = Object.assign({}, root._videoBridgeSourceById);
                        srcMap[String(msg.video_id).toLowerCase()] = String(msg.video_path);
                        root._videoBridgeSourceById = srcMap;
                        const videoOutput = String(msg.output || "");
                        if (root.enabled && videoOutput && typeof SessionData !== "undefined") {
                            const expected = root._videoBridgeExpectedPaths[videoOutput];
                            const currentVideoWp = root.resolveScreenWallpaper(videoOutput);
                            const scopeOk = expected && expected.perMonitor === !!SessionData.perMonitorWallpaper;
                            if (expected && scopeOk
                                    && root.isExpectedWallpaperPath(videoOutput, expected.path)
                                    && root.extractVideoBridgeId(currentVideoWp) === String(msg.video_id).toLowerCase()) {
                                root.setCyclingFolderForVideoSource(String(msg.video_path), videoOutput, expected.path, expected.perMonitor);
                            }
                        }
                    }
                    if (msg.type === "error") {
                        const errMsg = String(msg.message || msg.code || "control error");
                        console.warn("DmsSkwdTransitions WE:", errMsg);
                        const errOut = msg.output ? String(msg.output) : "";
                        const fallbackPayload = root._weCurrentPayload || root._weLastPayload;
                        const errCmd = msg.command ? String(msg.command) : (fallbackPayload ? String(fallbackPayload.command || "") : "");
                        const errId = msg.workshop_id ? String(msg.workshop_id) : (fallbackPayload ? String(fallbackPayload.workshop_id || "") : "");
                        const errVidId = String(msg.video_id || (fallbackPayload && fallbackPayload.video_id) || "").toLowerCase();
                        const curPayload = root._weCurrentPayload;
                        const curIsNewer = !!curPayload && curPayload.output === errOut && (
                            errCmd === "apply_video"
                                ? (String(curPayload.command || "") !== "apply_video" || String(curPayload.video_id || "").toLowerCase() !== errVidId)
                                : (String(curPayload.command || "") !== "apply" || String(curPayload.workshop_id || "") !== errId)
                        );
                        const hasNewerForOut = curIsNewer || root._weQueue.some(e => e.output === errOut);
                        if (errOut && (errCmd === "apply" || errCmd === "apply_video") && !hasNewerForOut) {
                            if (errCmd === "apply" && errId && root.activeWeMonitors[errOut] === errId) {
                                root.setActiveWeMonitor(errOut, "");
                            } else if (errCmd === "apply_video") {
                                if (root.activeVideoMonitors[errOut]) {
                                    root.setActiveVideoMonitor(errOut, "");
                                }
                                if (String(msg.code || "") === "skwd_paper_missing") {
                                    const curVidId = root.extractVideoBridgeId(root.resolveScreenWallpaper(errOut));
                                    if (!errVidId || curVidId === errVidId) {
                                        if (msg.video_path) {
                                            const vp = String(msg.video_path);
                                            if (errVidId) {
                                                const srcMap = Object.assign({}, root._videoBridgeSourceById);
                                                srcMap[errVidId] = vp;
                                                root._videoBridgeSourceById = srcMap;
                                            }
                                            const failed = Object.assign({}, root._videoBridgeFailedPaths);
                                            failed[root.stripFileScheme(vp)] = true;
                                            root._videoBridgeFailedPaths = failed;
                                            const expectedVidId = errVidId || curVidId;
                                            const expectedPath = (typeof SessionData !== "undefined")
                                                ? (SessionData.getMonitorWallpaper(errOut) || SessionData.wallpaperPath || "")
                                                : "";
                                            root.enqueueDeferredApply({
                                                path: vp,
                                                screenName: errOut,
                                                preserveCycling: true,
                                                bypassBridge: true,
                                                powerRestoreKey: "",
                                                expectedVideoBridgeId: expectedVidId,
                                                expectedWallpaperPath: expectedPath,
                                                requireNonSkwdBackend: false,
                                                expectedPerMonitor: (typeof SessionData !== "undefined") ? !!SessionData.perMonitorWallpaper : undefined
                                            });
                                        } else if (errVidId) {
                                            root.restoreOriginalVideoOnScreen(errOut, errVidId, true, true);
                                        }
                                    }
                                }
                            }
                        }
                        if (msg.daemon_restarted === true && msg.other_outputs_restored === false && Array.isArray(msg.preserved_outputs)) {
                            for (let i = 0; i < msg.preserved_outputs.length; i++) {
                                const pOut = String(msg.preserved_outputs[i] || "");
                                if (!pOut || pOut === errOut)
                                    continue;
                                if (root._weQueue.some(e => e.output === pOut))
                                    continue;
                                if (root.activeWeMonitors[pOut])
                                    root.setActiveWeMonitor(pOut, "");
                                if (root.activeVideoMonitors[pOut])
                                    root.setActiveVideoMonitor(pOut, "");
                                if (root.enabled) {
                                    const pWp = root.resolveScreenWallpaper(pOut);
                                    if (root.extractWeBridgeId(pWp) !== "") {
                                        root.syncWeForScreen(pOut, pWp);
                                    } else if (root.extractVideoBridgeId(pWp) !== "") {
                                        root.syncVideoForScreen(pOut, pWp);
                                    }
                                }
                            }
                        }
                        if (typeof ToastService !== "undefined" && typeof ToastService.showWarning === "function") {
                            ToastService.showWarning("Wallpaper Engine Scene", errMsg);
                        }
                    }
                } catch (e) {
                    console.warn("DmsSkwdTransitions WE: invalid control response");
                }
            }
        }

        stderr: StdioCollector {
            id: weControlStderr
        }

        onExited: exitCode => {
            const payload = root._weCurrentPayload;
            if (exitCode !== 0 && payload && (payload.command === "apply" || payload.command === "apply_video") && payload.output) {
                if (!root._weQueue.some(e => e.output === payload.output)) {
                    if (payload.command === "apply" && root.activeWeMonitors[payload.output] === payload.workshop_id) {
                        root.setActiveWeMonitor(payload.output, "");
                    } else if (payload.command === "apply_video" && root.activeVideoMonitors[payload.output]) {
                        root.setActiveVideoMonitor(payload.output, "");
                    }
                }
                const errText = (weControlStderr.text || "").trim();
                if (errText) {
                    console.warn("DmsSkwdTransitions WE stderr:", errText);
                }
            }
            root._weCurrentPayload = null;
            Qt.callLater(() => root.drainWeQueue());
        }
    }

    onPreviewNonceChanged: {
        if (!_previewInitialized) {
            lastPreviewNonce = previewNonce;
            return;
        }
        if (previewNonce > 0 && previewNonce !== lastPreviewNonce) {
            lastPreviewNonce = previewNonce;
            root.previewRequested();
        }
    }

    onDownloaderOpenNonceChanged: {
        if (!_downloaderNonceInitialized) {
            lastDownloaderOpenNonce = downloaderOpenNonce;
            return;
        }
        if (downloaderOpenNonce > 0 && downloaderOpenNonce !== lastDownloaderOpenNonce) {
            lastDownloaderOpenNonce = downloaderOpenNonce;
            root.openDownloader("");
        }
    }

    function openDownloader(screenName) {
        downloaderUnloadTimer.stop();
        _pendingDownloaderScreen = screenName ? String(screenName) : "";
        if (downloaderModalLoader.item) {
            Qt.callLater(() => {
                if (downloaderModalLoader.item)
                    downloaderModalLoader.item.openForScreen(root._pendingDownloaderScreen);
            });
            return;
        }
        downloaderModalLoader.active = true;
    }

    onDownloaderIdleUnloadMinChanged: {
        if (!downloaderModalLoader.active || !downloaderModalLoader.item) {
            downloaderUnloadTimer.stop();
            return;
        }
        if (downloaderModalLoader.item.visible) {
            downloaderUnloadTimer.stop();
        } else {
            scheduleDownloaderUnload();
        }
    }

    function scheduleDownloaderUnload() {
        if (!downloaderModalLoader.active || !downloaderModalLoader.item || downloaderModalLoader.item.visible) {
            downloaderUnloadTimer.stop();
            return;
        }
        if (root.downloaderIdleUnloadMin < 0) {
            downloaderUnloadTimer.stop();
            return;
        }
        downloaderUnloadTimer.interval = root.downloaderIdleUnloadMin === 0 ? 250 : root.downloaderIdleUnloadMin * 60000;
        downloaderUnloadTimer.restart();
    }

    function openPluginSettings() {
        if (downloaderModalLoader.active && downloaderModalLoader.item && downloaderModalLoader.item.visible) {
            downloaderModalLoader.item.hide();
        }
        const pid = root.pluginId || "dmsSkwdTransitions";
        const prefix = (typeof SettingsTabs !== "undefined" && SettingsTabs.pluginPrefix) ? SettingsTabs.pluginPrefix : "plugin:";
        const tabName = prefix + pid;
        if (typeof PopoutService !== "undefined") {
            if (typeof PopoutService.openSettingsWithTab === "function") {
                PopoutService.openSettingsWithTab(tabName);
                return;
            }
            if (PopoutService.settingsModal && typeof PopoutService.settingsModal.openPluginSettings === "function") {
                PopoutService.settingsModal.openPluginSettings(pid);
                return;
            }
            if (typeof PopoutService.openSettings === "function") {
                PopoutService.openSettings();
            }
        }
    }

    function stripFileScheme(path) {
        if (!path) return "";
        return path.startsWith("file://") ? path.substring(7) : path;
    }

    function toFileUrl(path) {
        if (!path) return "";
        if (path.startsWith("file://")) return path;
        return "file://" + path.split("/").map(s => encodeURIComponent(s)).join("/");
    }

    function isVideoPath(path) {
        const clean = stripFileScheme(path);
        if (!clean) return false;
        if (typeof VideoWallpaperService !== "undefined" && typeof VideoWallpaperService.isVideo === "function") {
            return VideoWallpaperService.isVideo(clean);
        }
        return /\.(mp4|mkv|webm|mov|m4v|avi|ogv)$/i.test(clean);
    }

    function enqueuePrep(path) {
        const clean = stripFileScheme(path);
        if (!clean || clean.startsWith("#")) return;
        if (isVideoPath(clean)) return;
        if (root._preppedPaths[clean] === true) return;
        if (clean === activePrepPath) return;
        if (prepProcess.running) {
            pendingPrepPath = clean;
            return;
        }
        activePrepPath = clean;
        prepProcess.command = [
            root.prepBin,
            "prep",
            "--input", clean,
            "--device", root.drawingDevice,
            "--profile", root.drawingModelProfile,
            "--choreography", root.drawingChoreography,
            "--pens", String(root.drawingPenCount),
            "--detail", root.drawingDetailLevel
        ];
        prepProcess.running = true;
    }

    Process {
        id: prepProcess

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                const trimmed = line.trim();
                if (!trimmed) return;
                try {
                    const msg = JSON.parse(trimmed);
                    if (msg.event === "result") {
                        if (root.activePrepPath) {
                            const updated = Object.assign({}, root._preppedPaths);
                            updated[root.activePrepPath] = true;
                            root._preppedPaths = updated;
                        }
                        console.info("DmsSkwdTransitions prep finished:", msg.sha256, "backend:", msg.backend, "cached:", msg.cached);
                    }
                } catch (e) {
                }
            }
        }

        stderr: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                if (line.trim()) {
                    console.info("DmsSkwdTransitions prep:", line.trim());
                }
            }
        }

        onExited: (exitCode, exitStatus) => {
            root.activePrepPath = "";
            if (root.pendingPrepPath !== "") {
                const nextPath = root.pendingPrepPath;
                root.pendingPrepPath = "";
                root.enqueuePrep(nextPath);
            }
        }
    }

    Scope {
        Variants {
            model: Quickshell.screens

            PanelWindow {
                id: transWindow
                required property var modelData

                screen: modelData
                WlrLayershell.namespace: (CompositorService.isNiri && root.skwdPaperActiveMode && root.renderLayer === "background")
                    ? "dms:wallpaper-transition-stage"
                    : "dms:wallpaper-transition"
                WlrLayershell.layer: root.effectiveLayer
                WlrLayershell.exclusionMode: ExclusionMode.Ignore

                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true

                color: "transparent"
                visible: root.enabled && !surfaceBounce && (!idleUnmapped || isPreparing || isTransitioning || clearingFrame || _preCoverActive)
                updatesEnabled: isPreparing || isTransitioning || clearingFrame

                Region {
                    id: emptyRegion
                }
                mask: emptyRegion

                readonly property string currentScreenWallpaper: typeof SessionData.getMonitorWallpaperImage === "function"
                    ? (SessionData.getMonitorWallpaperImage(modelData.name) || "")
                    : (SessionData.getMonitorWallpaper(modelData.name) || SessionData.wallpaperPath || "")
                readonly property string rawScreenWallpaper: SessionData.getMonitorWallpaper(modelData.name)
                    || SessionData.wallpaperPath || ""
                readonly property bool videoPosterPending: root.isVideoPath(rawScreenWallpaper)
                    && typeof VideoWallpaperService !== "undefined"
                    && typeof VideoWallpaperService.framePending === "function"
                    && VideoWallpaperService.framePending(rawScreenWallpaper)
                property bool _holdingVideoCover: false
                property bool _holdingPowerSkipCover: false
                property bool _preCoverActive: false
                property int _preCoverSeq: 0
                property int _preCoverSwapsRemaining: 0
                property string lastWallpaper: ""
                property string targetWallpaper: ""
                property string pendingTargetWallpaper: ""
                property string checkingPath: ""
                property string activeEffect: root.selectedEffects[0] || "slat-turn"
                property string lastPickedEffect: ""
                readonly property bool activeNeedsStudioEnv: !root.useFastIBL && root.needsStudioEnv(activeEffect)
                readonly property int renderW: Math.max(1, Math.round(modelData.width * root.effectiveRenderScale))
                readonly property int renderH: Math.max(1, Math.round(modelData.height * root.effectiveRenderScale))
                property real transitionProgress: 0.0
                property bool isTransitioning: false
                property bool isPreparing: false
                property bool waitingForImages: false
                property bool waitingForFirstEffectFrame: false
                property bool clearingFrame: false
                property bool pendingClearFrame: false
                property int _effectReadyFrames: 0
                property int requestId: 0
                property int activeCheckRequestId: 0
                property bool surfaceBounce: false
                property bool idleUnmapped: false
                property bool _wedgeBounced: false
                property bool _isPreviewTransition: false
                property string _wePreloadedId: ""
                readonly property bool screenHasAnimatedWallpaper: root.isVideoPath(rawScreenWallpaper)
                    || root.extractWeBridgeId(rawScreenWallpaper) !== ""
                    || root.extractVideoBridgeId(rawScreenWallpaper) !== ""
                    || !!root.activeWeMonitors[modelData.name]
                    || !!root.activeVideoMonitors[modelData.name]
                readonly property bool shouldUnmapAtIdle: root.effectiveIdleOverlayMode === "always-unmap"
                    || (root.effectiveIdleOverlayMode === "unmap-on-animated" && screenHasAnimatedWallpaper)
                readonly property var _ss: shaderSourcesLoader.item
                property bool drawingHasCache: false
                readonly property url lastWallpaperUrl: root.toFileUrl(lastWallpaper)
                readonly property url targetWallpaperUrl: root.toFileUrl(targetWallpaper)
                property url drawingTexPath: ""
                property url timingTexPath: ""
                property real drawOriginX: 0.5
                property real drawOriginY: 0.38
                property real activeDurationSec: 1.5
                readonly property bool screenOccludedByFullscreen: root.renderLayer !== "overlay" && (
                    (CompositorService.isNiri
                        && !CompositorService.overviewActiveOnScreen(modelData.name)
                        && CompositorService.visibleNiriFullscreenToplevelOnScreen(modelData))
                    || (!CompositorService.isNiri && CompositorService.fullscreenToplevelOnScreen(modelData))
                )
                readonly property bool overviewBlurActive: CompositorService.isNiri && root.blurOnOverview && SettingsData.blurWallpaperOnOverview && NiriService.inOverview && (isPreparing || isTransitioning)

                function invalidate() {
                    if (screenOccludedByFullscreen || !(isPreparing || isTransitioning)) {
                        wedgeWatchdog.stop();
                        return;
                    }
                    contentRoot.backingWindow?.update();
                    if (!_wedgeBounced && !IdleService.isShellLocked) {
                        wedgeWatchdog.restart();
                    }
                }

                onIsPreparingChanged: invalidate()
                onIsTransitioningChanged: invalidate()
                onOverviewBlurActiveChanged: invalidate()
                onScreenOccludedByFullscreenChanged: {
                    if (screenOccludedByFullscreen) {
                        wedgeWatchdog.stop();
                        if (clearingFrame) {
                            pendingClearFrame = true;
                            clearingFrame = false;
                            clearFrameSafetyTimer.stop();
                        }
                        if (isPreparing || isTransitioning) {
                            cancelTransition(true);
                        }
                    } else {
                        _wedgeBounced = false;
                        if (pendingClearFrame && !isPreparing && !isTransitioning) {
                            pendingClearFrame = false;
                            requestClearFrame();
                        }
                        scheduleRaiseSurface(3500);
                    }
                }

                Component.onCompleted: {
                    if (currentScreenWallpaper && !root.isVideoPath(currentScreenWallpaper)) {
                        lastWallpaper = currentScreenWallpaper;
                    }
                    requestClearFrame();
                    scheduleRaiseSurface(2500);
                    scheduleIdleUnmap();
                    const startupVidId = root.extractVideoBridgeId(rawScreenWallpaper) || root.extractVideoBridgeId(currentScreenWallpaper);
                    if (startupVidId !== "") {
                        root.resolveVideoBridgePathOnly(startupVidId, modelData.name, true);
                    }
                    const fi = root.resolveCyclingFolderForScreen(modelData.name, rawScreenWallpaper || currentScreenWallpaper);
                    if (fi.folder && (root.effectiveWeScenePolicy === "skip" || root.effectiveVideoPolicy === "skip")) {
                        Qt.callLater(() => root.prefetchFolderEntries(fi.folder, fi.recursive, modelData.name, null));
                    }
                    Qt.callLater(() => {
                        if (!root.enabled)
                            return;
                        const enforced = root.enforcePowerPolicyForScreen(modelData.name, transWindow.rawScreenWallpaper, transWindow.currentScreenWallpaper, "");
                        if (enforced)
                            return;
                        if (root.weEnabled && root.extractWeBridgeId(transWindow.currentScreenWallpaper) !== "") {
                            root.syncWeForScreen(modelData.name, transWindow.currentScreenWallpaper);
                        } else if (root.videoPlaybackBackend === "skwd-paper" && root.extractVideoBridgeId(transWindow.currentScreenWallpaper) !== "") {
                            root.syncVideoForScreen(modelData.name, transWindow.currentScreenWallpaper);
                        } else if (root.videoPlaybackBackend === "skwd-paper" && root.videoInterceptExternal && root.isVideoPath(transWindow.rawScreenWallpaper)) {
                            root.requestVideoBridge(transWindow.rawScreenWallpaper, modelData.name, true, false);
                        } else if (root.weEnabled || root.videoPlaybackBackend === "skwd-paper") {
                            root.stopWeOnScreen(modelData.name);
                        }
                    });
                }

                onScreenHasAnimatedWallpaperChanged: {
                    if (shouldUnmapAtIdle) {
                        scheduleIdleUnmap();
                    } else {
                        idleUnmapTimer.stop();
                        if (idleUnmapped) {
                            idleUnmapped = false;
                            scheduleRaiseSurface(1500);
                        }
                    }
                }

                Timer {
                    id: idleUnmapTimer
                    interval: 5000
                    repeat: false
                    onTriggered: {
                        if (!root.enabled || !transWindow.shouldUnmapAtIdle)
                            return;
                        if (transWindow.isPreparing || transWindow.isTransitioning || transWindow.clearingFrame || transWindow._preCoverActive || transWindow.waitingForImages)
                            return;
                        raiseDelayTimer.stop();
                        transWindow.idleUnmapped = true;
                    }
                }

                function scheduleIdleUnmap() {
                    if (!root.enabled || !shouldUnmapAtIdle) {
                        idleUnmapTimer.stop();
                        return;
                    }
                    if (isPreparing || isTransitioning || clearingFrame || _preCoverActive || waitingForImages) {
                        return;
                    }
                    idleUnmapTimer.restart();
                }

                Timer {
                    id: clearFrameSafetyTimer
                    interval: 500
                    repeat: false
                    onTriggered: {
                        transWindow.clearingFrame = false;
                        transWindow.scheduleIdleUnmap();
                    }
                }

                Timer {
                    id: videoPosterTimeoutTimer
                    interval: 6000
                    repeat: false
                    onTriggered: {
                        transWindow._holdingVideoCover = false;
                        if (transWindow.isPreparing && !transWindow.isTransitioning && !transWindow.waitingForImages && !checkProcess.running) {
                            transWindow.cancelTransition(true);
                        }
                    }
                }

                Timer {
                    id: preCoverSafetyTimer
                    interval: 1500
                    repeat: false
                    onTriggered: {
                        transWindow._preCoverActive = false;
                        transWindow._preCoverSeq = 0;
                        transWindow._preCoverSwapsRemaining = 0;
                        if (transWindow.isPreparing && !transWindow.isTransitioning && !transWindow.waitingForImages && !checkProcess.running && !transWindow._holdingVideoCover) {
                            transWindow.cancelTransition(true);
                        }
                    }
                }

                Timer {
                    id: powerSkipCoverSafetyTimer
                    interval: 1500
                    repeat: false
                    onTriggered: {
                        transWindow._holdingPowerSkipCover = false;
                        if (transWindow.isPreparing && !transWindow.isTransitioning && !transWindow.waitingForImages && !checkProcess.running && !transWindow._holdingVideoCover) {
                            transWindow.cancelTransition(false);
                        }
                    }
                }

                function holdCoverForPowerSkip() {
                    if (!root.enabled || screenOccludedByFullscreen || !lastWallpaper)
                        return;
                    if (isTransitioning && targetWallpaper && root.isStaticWallpaperPath(targetWallpaper)) {
                        lastWallpaper = targetWallpaper;
                    }
                    requestId += 1;
                    activeCheckRequestId = 0;
                    pendingTargetWallpaper = "";
                    checkingPath = "";
                    checkProcess.running = false;
                    targetWallpaper = "";
                    raiseDelayTimer.stop();
                    idleUnmapTimer.stop();
                    surfaceBounceRestoreTimer.stop();
                    clearFrameSafetyTimer.stop();
                    imageLoadTimeoutTimer.stop();
                    firstFrameSafetyTimer.stop();
                    animTimeoutTimer.stop();
                    preCoverSafetyTimer.stop();
                    videoPosterTimeoutTimer.stop();
                    surfaceBounce = false;
                    idleUnmapped = false;
                    clearingFrame = false;
                    pendingClearFrame = false;
                    _holdingVideoCover = false;
                    _preCoverActive = false;
                    _preCoverSeq = 0;
                    _preCoverSwapsRemaining = 0;
                    springAnim.running = false;
                    waitingForImages = false;
                    waitingForFirstEffectFrame = false;
                    _holdingPowerSkipCover = true;
                    isPreparing = true;
                    isTransitioning = false;
                    powerSkipCoverSafetyTimer.restart();
                    invalidate();
                }

                function holdCoverForVideoPoster() {
                    if (!root.enabled || screenOccludedByFullscreen || !lastWallpaper)
                        return;
                    if (isTransitioning && targetWallpaper && !targetWallpaper.startsWith("#") && !root.isVideoPath(targetWallpaper)) {
                        lastWallpaper = targetWallpaper;
                    }
                    requestId += 1;
                    activeCheckRequestId = 0;
                    pendingTargetWallpaper = "";
                    checkingPath = "";
                    checkProcess.running = false;
                    targetWallpaper = "";
                    raiseDelayTimer.stop();
                    idleUnmapTimer.stop();
                    surfaceBounceRestoreTimer.stop();
                    clearFrameSafetyTimer.stop();
                    imageLoadTimeoutTimer.stop();
                    firstFrameSafetyTimer.stop();
                    animTimeoutTimer.stop();
                    preCoverSafetyTimer.stop();
                    surfaceBounce = false;
                    idleUnmapped = false;
                    clearingFrame = false;
                    pendingClearFrame = false;
                    _preCoverActive = false;
                    _preCoverSeq = 0;
                    _preCoverSwapsRemaining = 0;
                    springAnim.running = false;
                    waitingForImages = false;
                    waitingForFirstEffectFrame = false;
                    _holdingPowerSkipCover = false;
                    powerSkipCoverSafetyTimer.stop();
                    _holdingVideoCover = true;
                    isPreparing = true;
                    isTransitioning = false;
                    videoPosterTimeoutTimer.restart();
                    invalidate();
                }

                function requestClearFrame() {
                    if (!root.enabled) {
                        pendingClearFrame = false;
                        clearingFrame = false;
                        clearFrameSafetyTimer.stop();
                        return;
                    }
                    if (screenOccludedByFullscreen) {
                        pendingClearFrame = true;
                        clearingFrame = false;
                        clearFrameSafetyTimer.stop();
                        return;
                    }
                    idleUnmapTimer.stop();
                    idleUnmapped = false;
                    pendingClearFrame = false;
                    clearingFrame = true;
                    clearFrameSafetyTimer.restart();
                    contentRoot.backingWindow?.update();
                }

                Timer {
                    id: raiseDelayTimer
                    repeat: false
                    onTriggered: transWindow.raiseSurface()
                }

                Timer {
                    id: surfaceBounceRestoreTimer
                    interval: 50
                    repeat: false
                    onTriggered: {
                        transWindow.surfaceBounce = false;
                        transWindow.requestClearFrame();
                    }
                }

                function scheduleRaiseSurface(delayMs) {
                    if (!root.enabled || root.renderLayer !== "background") return;
                    raiseDelayTimer.interval = delayMs;
                    raiseDelayTimer.restart();
                }

                function raiseSurface() {
                    if (!root.enabled || root.renderLayer !== "background" || screenOccludedByFullscreen || IdleService.isShellLocked || idleUnmapped) {
                        return;
                    }
                    if (isPreparing || isTransitioning || clearingFrame) {
                        return;
                    }
                    surfaceBounce = true;
                    surfaceBounceRestoreTimer.restart();
                }

                Timer {
                    id: wedgeWatchdog
                    interval: 3000
                    repeat: false
                    onTriggered: {
                        if (!contentRoot.backingWindow || !transWindow.visible || transWindow.screenOccludedByFullscreen || IdleService.isShellLocked) {
                            return;
                        }
                        console.warn("DmsSkwdTransitions: no frame swapped on", transWindow.modelData.name, "since last invalidate, cancelling transition");
                        transWindow._wedgeBounced = true;
                        transWindow.cancelTransition(true);
                    }
                }

                function cancelTransition(commitTarget) {
                    const wasActive = isPreparing || isTransitioning;
                    const abortedPreCoverSeq = _preCoverActive ? _preCoverSeq : 0;
                    requestId += 1;
                    activeCheckRequestId = 0;
                    pendingTargetWallpaper = "";
                    checkingPath = "";
                    checkProcess.running = false;
                    springAnim.running = false;
                    imageLoadTimeoutTimer.stop();
                    firstFrameSafetyTimer.stop();
                    animTimeoutTimer.stop();
                    waitingForImages = false;
                    waitingForFirstEffectFrame = false;
                    _holdingVideoCover = false;
                    _holdingPowerSkipCover = false;
                    _preCoverActive = false;
                    _preCoverSeq = 0;
                    _preCoverSwapsRemaining = 0;
                    videoPosterTimeoutTimer.stop();
                    powerSkipCoverSafetyTimer.stop();
                    preCoverSafetyTimer.stop();
                    isTransitioning = false;
                    isPreparing = false;
                    drawingHasCache = false;
                    drawingTexPath = "";
                    timingTexPath = "";
                    transitionProgress = 0.0;
                    if (commitTarget && targetWallpaper && !targetWallpaper.startsWith("#") && !root.isVideoPath(targetWallpaper)) {
                        lastWallpaper = targetWallpaper;
                    }
                    targetWallpaper = "";
                    invalidate();
                    if (wasActive) {
                        requestClearFrame();
                        scheduleRaiseSurface(3500);
                    } else {
                        scheduleIdleUnmap();
                    }
                    if (root.enabled && !transWindow._isPreviewTransition) {
                        const currentWeId = root.extractWeBridgeId(transWindow.currentScreenWallpaper);
                        const currentVidId = root.extractVideoBridgeId(transWindow.currentScreenWallpaper);
                        if (commitTarget) {
                            const endWeId = root.extractWeBridgeId(transWindow.lastWallpaper);
                            const endVidId = root.extractVideoBridgeId(transWindow.lastWallpaper);
                            if (root.weEnabled && endWeId !== "" && currentWeId === endWeId && transWindow._wePreloadedId !== endWeId) {
                                root.syncWeForScreen(modelData.name, transWindow.lastWallpaper);
                            } else if (root.videoPlaybackBackend === "skwd-paper" && endVidId !== "" && currentVidId === endVidId) {
                                root.syncVideoForScreen(modelData.name, transWindow.lastWallpaper);
                            } else if (((endWeId === "" && endVidId === "") || (currentWeId === "" && currentVidId === "")) && root.hasWeStateForScreen(modelData.name)) {
                                root.stopWeOnScreen(modelData.name);
                            }
                        } else if (root.weEnabled && currentWeId !== "" && root.activeWeMonitors[modelData.name] !== currentWeId) {
                            root.syncWeForScreen(modelData.name, transWindow.currentScreenWallpaper);
                        } else if (root.videoPlaybackBackend === "skwd-paper" && currentVidId !== "" && root.activeVideoMonitors[modelData.name] !== currentVidId) {
                            root.syncVideoForScreen(modelData.name, transWindow.currentScreenWallpaper);
                        } else if (currentWeId === "" && currentVidId === "" && root.hasWeStateForScreen(modelData.name)) {
                            root.stopWeOnScreen(modelData.name);
                        }
                    }
                    transWindow._wePreloadedId = "";
                    transWindow._isPreviewTransition = false;
                    if (abortedPreCoverSeq > 0) {
                        root.notifyPreCoverReady(abortedPreCoverSeq, modelData.name);
                    }
                }

                function scheduleEffectSources() {
                    if (!_ss) return;
                    _ss.srcPrevious.scheduleUpdate();
                    _ss.srcTarget.scheduleUpdate();
                    if (activeNeedsStudioEnv) {
                        _ss.srcStudioEnv.scheduleUpdate();
                    }
                    if (drawingHasCache) {
                        _ss.srcDrawing.scheduleUpdate();
                        _ss.srcTiming.scheduleUpdate();
                    }
                }

                function beginImageWait() {
                    waitingForImages = true;
                    imageLoadTimeoutTimer.restart();
                    checkImagesReady();
                }

                function beginAnimationAfterFirstFrame() {
                    if (!waitingForFirstEffectFrame) return;
                    waitingForFirstEffectFrame = false;
                    firstFrameSafetyTimer.stop();
                    isPreparing = false;
                    springAnim.startSpring();
                    invalidate();
                    if (root.canPreloadWeUnderTransition && !transWindow._isPreviewTransition) {
                        const preloadWeId = root.extractWeBridgeId(transWindow.targetWallpaper);
                        if (preloadWeId !== "" && root.extractWeBridgeId(transWindow.currentScreenWallpaper) === preloadWeId) {
                            transWindow._wePreloadedId = preloadWeId;
                            root.syncWeForScreen(modelData.name, transWindow.targetWallpaper);
                        }
                    }
                }

                function checkImagesReady() {
                    if (!waitingForImages || !_ss) return;
                    const expectedPrev = transWindow.lastWallpaperUrl.toString();
                    const expectedTarget = transWindow.targetWallpaperUrl.toString();
                    if (expectedPrev && _ss.imgPrevious.status === Image.Error) {
                        cancelTransition(!!expectedTarget && _ss.imgTarget.status !== Image.Error && !root.isVideoPath(targetWallpaper));
                        return;
                    }
                    if (expectedPrev && (_ss.imgPrevious.status !== Image.Ready || _ss.imgPrevious.source.toString() !== expectedPrev)) {
                        return;
                    }
                    if (!expectedTarget || _ss.imgTarget.status === Image.Error) {
                        cancelTransition(false);
                        return;
                    }
                    if (drawingHasCache) {
                        if (_ss.imgDrawing.status === Image.Error || _ss.imgTiming.status === Image.Error) {
                            drawingHasCache = false;
                            drawingTexPath = "";
                            timingTexPath = "";
                            applyUncachedFallback(targetWallpaper);
                            return;
                        }
                        if (_ss.imgDrawing.status !== Image.Ready || _ss.imgTiming.status !== Image.Ready
                                || _ss.imgDrawing.source.toString() !== transWindow.drawingTexPath.toString()
                                || _ss.imgTiming.source.toString() !== transWindow.timingTexPath.toString()) {
                            return;
                        }
                    }
                    if (_ss.imgTarget.status !== Image.Ready || _ss.imgTarget.source.toString() !== expectedTarget) {
                        return;
                    }
                    if (activeNeedsStudioEnv) {
                        if (_ss.imgStudioEnv.status === Image.Error) {
                            console.warn("DmsSkwdTransitions: failed to load studio_environment.png");
                            cancelTransition(true);
                            return;
                        }
                        if (_ss.imgStudioEnv.status !== Image.Ready) {
                            return;
                        }
                    }
                    imageLoadTimeoutTimer.stop();
                    transitionProgress = 0.0;
                    isTransitioning = true;
                    waitingForImages = false;
                    scheduleEffectSources();
                    waitingForFirstEffectFrame = true;
                    _effectReadyFrames = 2;
                    firstFrameSafetyTimer.restart();
                    invalidate();
                }

                function triggerTransition(prevPath, nextPath, isPreview) {
                    if (!nextPath || nextPath.startsWith("#") || root.isVideoPath(nextPath)) return;

                    if (screenOccludedByFullscreen) {
                        if (root.effectiveAutoProcessAI && !isPreview) {
                            root.enqueuePrep(nextPath);
                        }
                        lastWallpaper = nextPath;
                        targetWallpaper = nextPath;
                        if (root.enabled && root.weEnabled && (root.effectiveWeScenePolicy === "allow" || root.effectiveWeScenePolicy === "optimize")) {
                            root.syncWeForScreen(modelData.name, nextPath);
                        }
                        return;
                    }

                    if (!isPreview && root.effectiveTransitionMode === "none") {
                        lastWallpaper = nextPath;
                        targetWallpaper = "";
                        cancelTransition(false);
                        return;
                    }

                    requestId += 1;
                    _wedgeBounced = false;
                    _isPreviewTransition = !!isPreview;
                    _wePreloadedId = "";
                    springAnim.running = false;
                    imageLoadTimeoutTimer.stop();
                    firstFrameSafetyTimer.stop();
                    animTimeoutTimer.stop();
                    waitingForImages = false;
                    waitingForFirstEffectFrame = false;
                    _holdingVideoCover = false;
                    _holdingPowerSkipCover = false;
                    _preCoverActive = false;
                    _preCoverSeq = 0;
                    _preCoverSwapsRemaining = 0;
                    videoPosterTimeoutTimer.stop();
                    powerSkipCoverSafetyTimer.stop();
                    preCoverSafetyTimer.stop();
                    clearingFrame = false;
                    pendingClearFrame = false;
                    clearFrameSafetyTimer.stop();
                    raiseDelayTimer.stop();
                    idleUnmapTimer.stop();
                    surfaceBounceRestoreTimer.stop();
                    if (surfaceBounce) {
                        surfaceBounce = false;
                    }
                    idleUnmapped = false;
                    isPreparing = true;
                    isTransitioning = false;
                    transitionProgress = 0.0;

                    if (prevPath && !prevPath.startsWith("#") && !root.isVideoPath(prevPath)) {
                        lastWallpaper = prevPath;
                    }

                    invalidate();

                    if (!isPreview && root.effectiveTransitionMode === "drawing-fallback") {
                        drawingHasCache = false;
                        drawingTexPath = "";
                        timingTexPath = "";
                        targetWallpaper = nextPath;
                        activeEffect = "crossfade";
                        activeDurationSec = Math.max(root.durationMs / 1000.0, 0.3);
                        beginImageWait();
                        return;
                    }

                    const chosenEffect = root.pickNextEffect(lastPickedEffect);
                    lastPickedEffect = chosenEffect;

                    if (chosenEffect === "drawing") {
                        pendingTargetWallpaper = nextPath;
                        checkingPath = root.stripFileScheme(nextPath);
                        activeCheckRequestId = requestId;
                        checkProcess.running = false;
                        checkProcess.command = [root.prepBin, "check", "--input", checkingPath];
                        checkProcess.running = true;
                        return;
                    }

                    if (root.effectiveAutoProcessAI && !isPreview) {
                        root.enqueuePrep(nextPath);
                    }

                    drawingHasCache = false;
                    drawingTexPath = "";
                    timingTexPath = "";
                    targetWallpaper = nextPath;
                    activeEffect = chosenEffect;
                    if (root.isStudioEffect(chosenEffect) && root.useStudioPresetDuration) {
                        activeDurationSec = root.studioPresetSec(chosenEffect);
                    } else {
                        activeDurationSec = Math.max(root.durationMs / 1000.0, 0.2);
                    }
                    beginImageWait();
                }

                function shouldInterceptVideoBridgeNow(rawPath) {
                    return root.enabled
                        && root.videoPlaybackBackend === "skwd-paper"
                        && root.videoInterceptExternal
                        && root.effectiveVideoPolicy === "allow"
                        && root.isVideoPath(rawPath)
                        && !root._videoBridgeFailedPaths[root.stripFileScheme(rawPath)];
                }

                onRawScreenWallpaperChanged: {
                    const skipKind = root.shouldSkipWallpaperNow(rawScreenWallpaper, currentScreenWallpaper);
                    if (skipKind !== "") {
                        if (!screenOccludedByFullscreen && lastWallpaper !== "") {
                            holdCoverForPowerSkip();
                        }
                        root.enforcePowerPolicyForScreen(modelData.name, rawScreenWallpaper, currentScreenWallpaper, lastWallpaper);
                        return;
                    }
                    if (shouldInterceptVideoBridgeNow(rawScreenWallpaper)) {
                        if (!screenOccludedByFullscreen && lastWallpaper !== "" && !_holdingVideoCover) {
                            holdCoverForVideoPoster();
                        }
                        root.requestVideoBridge(rawScreenWallpaper, modelData.name, true, false);
                        return;
                    }
                    if (videoPosterPending) {
                        holdCoverForVideoPoster();
                    } else if (_holdingVideoCover) {
                        videoPosterTimeoutTimer.stop();
                        _holdingVideoCover = false;
                        if (isPreparing && !isTransitioning && !waitingForImages && !checkProcess.running) {
                            cancelTransition(true);
                        }
                    }
                }

                onVideoPosterPendingChanged: {
                    if (_holdingPowerSkipCover || root.shouldSkipWallpaperNow(rawScreenWallpaper, currentScreenWallpaper) !== "" || shouldInterceptVideoBridgeNow(rawScreenWallpaper))
                        return;
                    if (videoPosterPending) {
                        holdCoverForVideoPoster();
                    } else if (_holdingVideoCover) {
                        Qt.callLater(() => {
                            if (transWindow._holdingVideoCover && !transWindow.videoPosterPending && !transWindow.currentScreenWallpaper) {
                                transWindow._holdingVideoCover = false;
                                videoPosterTimeoutTimer.stop();
                                if (transWindow.isPreparing && !transWindow.isTransitioning && !transWindow.waitingForImages && !checkProcess.running) {
                                    transWindow.cancelTransition(true);
                                }
                            }
                        });
                    }
                }

                onCurrentScreenWallpaperChanged: {
                    const newPath = currentScreenWallpaper;
                    const nextWeId = root.extractWeBridgeId(newPath);
                    const nextVidId = root.extractVideoBridgeId(newPath);
                    const rawNow = SessionData.getMonitorWallpaper(modelData.name) || SessionData.wallpaperPath || "";
                    const skipKind = root.shouldSkipWallpaperNow(rawNow, newPath);
                    if (skipKind !== "") {
                        if (!screenOccludedByFullscreen && lastWallpaper !== "" && !_holdingPowerSkipCover) {
                            holdCoverForPowerSkip();
                        }
                        root.enforcePowerPolicyForScreen(modelData.name, rawNow, newPath, lastWallpaper);
                        return;
                    }
                    if (root.enabled && root.enforcePowerPolicyForScreen(modelData.name, rawNow, newPath, lastWallpaper)) {
                        if (root.effectiveWeScenePolicy === "skip" || root.effectiveVideoPolicy === "skip") {
                            return;
                        }
                    }
                    const fi = root.resolveCyclingFolderForScreen(modelData.name, rawNow || newPath);
                    if (fi.folder && (root.effectiveWeScenePolicy === "skip" || root.effectiveVideoPolicy === "skip")) {
                        const ck = root._folderCacheKey(fi.folder, fi.recursive);
                        if (!root._folderEntriesCache[ck]) {
                            root.prefetchFolderEntries(fi.folder, fi.recursive, modelData.name, null);
                        }
                    }
                    if (shouldInterceptVideoBridgeNow(rawNow)) {
                        if (!screenOccludedByFullscreen && lastWallpaper !== "" && !_holdingVideoCover) {
                            holdCoverForVideoPoster();
                        }
                        root.requestVideoBridge(rawNow, modelData.name, true, false);
                        return;
                    }
                    const posterPendingNow = root.isVideoPath(rawNow)
                        && typeof VideoWallpaperService !== "undefined"
                        && typeof VideoWallpaperService.framePending === "function"
                        && VideoWallpaperService.framePending(rawNow);
                    const shouldStopNow = root.hasWeStateForScreen(modelData.name)
                        && ((nextWeId === "" && nextVidId === "")
                            || (nextWeId !== "" && !root.canPreloadWeUnderTransition && nextWeId !== root.activeWeMonitors[modelData.name])
                            || (nextVidId !== "" && nextVidId !== root.activeVideoMonitors[modelData.name]));
                    if (shouldStopNow) {
                        root.stopWeOnScreen(modelData.name);
                    }
                    if (!root.enabled) return;
                    if (!newPath || newPath.startsWith("#") || root.isVideoPath(newPath)) {
                        if (posterPendingNow && !screenOccludedByFullscreen && lastWallpaper !== "") {
                            holdCoverForVideoPoster();
                            return;
                        }
                        _holdingVideoCover = false;
                        videoPosterTimeoutTimer.stop();
                        if (isPreparing || isTransitioning || checkProcess.running) {
                            cancelTransition(false);
                        }
                        return;
                    }

                    _holdingVideoCover = false;
                    videoPosterTimeoutTimer.stop();

                    if (!lastWallpaper) {
                        _holdingPowerSkipCover = false;
                        powerSkipCoverSafetyTimer.stop();
                        if (isPreparing) {
                            cancelTransition(false);
                        }
                        lastWallpaper = newPath;
                        if (nextWeId !== "" && root.weEnabled) {
                            root.syncWeForScreen(modelData.name, newPath);
                        } else if (nextVidId !== "" && root.videoPlaybackBackend === "skwd-paper") {
                            root.syncVideoForScreen(modelData.name, newPath);
                        }
                        return;
                    }

                    if (newPath === lastWallpaper && !isTransitioning) {
                        if (isPreparing) {
                            cancelTransition(false);
                        }
                        if (nextWeId !== "" && root.weEnabled && root.activeWeMonitors[modelData.name] !== nextWeId) {
                            root.syncWeForScreen(modelData.name, newPath);
                        } else if (nextVidId !== "" && root.videoPlaybackBackend === "skwd-paper" && root.activeVideoMonitors[modelData.name] !== nextVidId) {
                            root.syncVideoForScreen(modelData.name, newPath);
                        }
                        return;
                    }

                    const prev = (isTransitioning && targetWallpaper) ? targetWallpaper : lastWallpaper;
                    triggerTransition(prev, newPath, false);
                }

                Connections {
                    target: root
                    function onVideoBridgeAborted(screenName) {
                        if (screenName !== "" && screenName !== modelData.name)
                            return;
                        if (transWindow._holdingVideoCover && !transWindow.isTransitioning) {
                            transWindow._holdingVideoCover = false;
                            videoPosterTimeoutTimer.stop();
                            if (transWindow.isPreparing && !transWindow.waitingForImages && !checkProcess.running) {
                                transWindow.cancelTransition(true);
                            }
                        }
                    }
                    function onEnabledChanged() {
                        if (!root.enabled) {
                            if (transWindow.isPreparing || transWindow.isTransitioning || checkProcess.running || transWindow._holdingVideoCover || transWindow._preCoverActive) {
                                transWindow.cancelTransition(false);
                            }
                        } else {
                            const cur = transWindow.currentScreenWallpaper;
                            if (cur && !cur.startsWith("#") && !root.isVideoPath(cur)) {
                                transWindow.lastWallpaper = cur;
                            }
                        }
                    }
                    function onPreviewRequested() {
                        if (!transWindow._isPreviewTransition && (transWindow.isPreparing || transWindow.isTransitioning || checkProcess.running))
                            return;
                        const wp = transWindow.currentScreenWallpaper || transWindow.lastWallpaper;
                        if (!wp || wp.startsWith("#") || root.isVideoPath(wp)) return;
                        transWindow.triggerTransition(wp, wp, true);
                    }
                    function onEffectiveIdleOverlayModeChanged() {
                        if (transWindow.shouldUnmapAtIdle) {
                            transWindow.scheduleIdleUnmap();
                        } else {
                            idleUnmapTimer.stop();
                            if (transWindow.idleUnmapped) {
                                transWindow.idleUnmapped = false;
                                transWindow.scheduleRaiseSurface(1500);
                            }
                        }
                    }
                    function onPreCoverRequested(seq, targetScreen) {
                        if (targetScreen !== "" && SessionData.perMonitorWallpaper && targetScreen !== modelData.name)
                            return;
                        if (!root.enabled || transWindow.screenOccludedByFullscreen || !transWindow.lastWallpaper || !contentRoot.backingWindow) {
                            root.notifyPreCoverReady(seq, modelData.name);
                            return;
                        }
                        const needsExtraSwap = transWindow.surfaceBounce || transWindow.clearingFrame || transWindow.idleUnmapped;
                        if (transWindow.isTransitioning && transWindow.targetWallpaper && !transWindow.targetWallpaper.startsWith("#") && !root.isVideoPath(transWindow.targetWallpaper)) {
                            transWindow.lastWallpaper = transWindow.targetWallpaper;
                        }
                        transWindow.requestId += 1;
                        transWindow.activeCheckRequestId = 0;
                        transWindow.pendingTargetWallpaper = "";
                        transWindow.checkingPath = "";
                        checkProcess.running = false;
                        transWindow.targetWallpaper = "";
                        transWindow._holdingVideoCover = false;
                        videoPosterTimeoutTimer.stop();
                        raiseDelayTimer.stop();
                        idleUnmapTimer.stop();
                        surfaceBounceRestoreTimer.stop();
                        clearFrameSafetyTimer.stop();
                        imageLoadTimeoutTimer.stop();
                        firstFrameSafetyTimer.stop();
                        animTimeoutTimer.stop();
                        transWindow.surfaceBounce = false;
                        transWindow.idleUnmapped = false;
                        transWindow.clearingFrame = false;
                        transWindow.pendingClearFrame = false;
                        transWindow._preCoverSeq = seq;
                        transWindow._preCoverActive = true;
                        transWindow._preCoverSwapsRemaining = needsExtraSwap ? 2 : 1;
                        transWindow.isPreparing = true;
                        transWindow.isTransitioning = false;
                        transWindow.waitingForImages = false;
                        transWindow.waitingForFirstEffectFrame = false;
                        springAnim.running = false;
                        preCoverSafetyTimer.restart();
                        transWindow.invalidate();
                    }
                    function onReleasePreCoverRequested(seq) {
                        if (transWindow._preCoverActive && transWindow._preCoverSeq === seq) {
                            transWindow._preCoverActive = false;
                            transWindow._preCoverSeq = 0;
                            transWindow._preCoverSwapsRemaining = 0;
                            preCoverSafetyTimer.stop();
                            if (transWindow.isPreparing && !transWindow.isTransitioning && !transWindow.waitingForImages && !checkProcess.running && !transWindow._holdingVideoCover) {
                                transWindow.cancelTransition(true);
                            }
                        }
                    }
                }

                Connections {
                    target: IdleService
                    function onIsShellLockedChanged() {
                        if (!IdleService.isShellLocked) {
                            transWindow.scheduleRaiseSurface(3500);
                        }
                    }
                }

                function applyUncachedFallback(checkedRawPath) {
                    if (root.effectiveAutoProcessAI) {
                        root.enqueuePrep(checkedRawPath);
                    }

                    if (root.drawingFallback === "none") {
                        targetWallpaper = checkedRawPath;
                        cancelTransition(true);
                        return;
                    }

                    targetWallpaper = checkedRawPath;
                    drawingHasCache = false;
                    drawingTexPath = "";
                    timingTexPath = "";
                    if (root.drawingFallback === "slat-turn") {
                        activeEffect = "slat-turn";
                        activeDurationSec = root.useStudioPresetDuration ? root.studioPresetSec("slat-turn") : Math.max(root.durationMs / 1000.0, 0.2);
                    } else {
                        activeEffect = "drawing";
                        activeDurationSec = Math.max(root.durationMs / 1000.0, 0.3);
                    }
                    beginImageWait();
                }

                Process {
                    id: checkProcess

                    stdout: StdioCollector {
                        onStreamFinished: {
                            if (transWindow.activeCheckRequestId !== transWindow.requestId) {
                                return;
                            }
                            const checkedRaw = transWindow.pendingTargetWallpaper;
                            if (!checkedRaw || root.stripFileScheme(checkedRaw) !== transWindow.checkingPath) {
                                return;
                            }

                            try {
                                const res = JSON.parse(text.trim());
                                if (res.hit && res.drawing_path && res.timing_path) {
                                    const meta = res.meta || {};
                                    if (root.drawingFocusMode === "center") {
                                        transWindow.drawOriginX = 0.5;
                                        transWindow.drawOriginY = 0.5;
                                    } else if (root.drawingFocusMode === "random") {
                                        transWindow.drawOriginX = 0.25 + Math.random() * 0.5;
                                        transWindow.drawOriginY = 0.25 + Math.random() * 0.5;
                                    } else {
                                        const fx = (meta.focus && meta.focus.length >= 2) ? meta.focus[0] : 0.5;
                                        const fy = (meta.focus && meta.focus.length >= 2) ? meta.focus[1] : 0.38;
                                        const imgW = (meta.width && meta.width > 0) ? meta.width : transWindow.modelData.width;
                                        const imgH = (meta.height && meta.height > 0) ? meta.height : transWindow.modelData.height;
                                        const scrW = transWindow.modelData.width;
                                        const scrH = transWindow.modelData.height;
                                        const scale = Math.max(scrW / imgW, scrH / imgH);
                                        const scaledW = imgW * scale;
                                        const scaledH = imgH * scale;
                                        const offX = (scaledW - scrW) * 0.5;
                                        const offY = (scaledH - scrH) * 0.5;

                                        transWindow.drawOriginX = Math.max(0.0, Math.min(1.0, (fx * scaledW - offX) / scrW));
                                        transWindow.drawOriginY = Math.max(0.0, Math.min(1.0, (fy * scaledH - offY) / scrH));
                                    }

                                    transWindow.drawingTexPath = root.toFileUrl(res.drawing_path);
                                    transWindow.timingTexPath = root.toFileUrl(res.timing_path);
                                    transWindow.drawingHasCache = true;
                                    transWindow.targetWallpaper = checkedRaw;
                                    transWindow.activeEffect = "drawing";
                                    transWindow.activeDurationSec = Math.max(root.drawingDurationMs / 1000.0, 1.5);
                                    transWindow.beginImageWait();
                                    return;
                                }
                            } catch (e) {
                            }

                            transWindow.applyUncachedFallback(checkedRaw);
                        }
                    }

                    onExited: (exitCode, exitStatus) => {
                        if (exitCode !== 0) {
                            if (transWindow.activeCheckRequestId !== transWindow.requestId) {
                                return;
                            }
                            const checkedRaw = transWindow.pendingTargetWallpaper;
                            if (checkedRaw && root.stripFileScheme(checkedRaw) === transWindow.checkingPath && !transWindow.isTransitioning && !transWindow.waitingForImages) {
                                transWindow.applyUncachedFallback(checkedRaw);
                            }
                        }
                    }
                }

                Timer {
                    id: imageLoadTimeoutTimer
                    interval: 1500
                    repeat: false
                    onTriggered: transWindow.cancelTransition(true)
                }

                Timer {
                    id: firstFrameSafetyTimer
                    interval: 200
                    repeat: false
                    onTriggered: transWindow.beginAnimationAfterFirstFrame()
                }

                Timer {
                    id: animTimeoutTimer
                    repeat: false
                    onTriggered: {
                        if (transWindow.isTransitioning || springAnim.running) {
                            console.warn("DmsSkwdTransitions: animation timed out on", transWindow.modelData.name, "- resetting transition");
                            transWindow.cancelTransition(true);
                        }
                    }
                }

                FrameAnimation {
                    id: springAnim
                    running: false

                    property real currentX: 0.0
                    property real velocity: 0.0
                    property real elapsedTime: 0.0
                    readonly property real targetVal: 1.0

                    function startSpring() {
                        currentX = 0.0;
                        velocity = 0.0;
                        elapsedTime = 0.0;
                        transWindow.transitionProgress = 0.0;
                        animTimeoutTimer.interval = Math.round(transWindow.activeDurationSec * 1000) + 2500;
                        animTimeoutTimer.restart();
                        running = true;
                    }

                    onTriggered: {
                        const dt = Math.min(frameTime > 0.0 ? frameTime : 0.016, 0.05);

                        if (transWindow.activeEffect !== "cosmic-vortex" && transWindow.activeEffect !== "glitch") {
                            elapsedTime += dt;
                            const t = Math.min(elapsedTime / transWindow.activeDurationSec, 1.0);
                            transWindow.transitionProgress = t;

                            if (t >= 1.0) {
                                transWindow.transitionProgress = 1.0;
                                running = false;
                                animTimeoutTimer.stop();
                                transWindow.isTransitioning = false;
                                transWindow.isPreparing = false;
                                transWindow.lastWallpaper = transWindow.targetWallpaper;
                                transWindow.targetWallpaper = "";
                                transWindow.drawingHasCache = false;
                                transWindow.drawingTexPath = "";
                                transWindow.timingTexPath = "";
                                transWindow.invalidate();
                                transWindow.requestClearFrame();
                                transWindow.scheduleRaiseSurface(3500);
                                if (root.enabled && !transWindow._isPreviewTransition) {
                                    const endWeId = root.extractWeBridgeId(transWindow.lastWallpaper);
                                    const endVidId = root.extractVideoBridgeId(transWindow.lastWallpaper);
                                    const currentWeId = root.extractWeBridgeId(transWindow.currentScreenWallpaper);
                                    const currentVidId = root.extractVideoBridgeId(transWindow.currentScreenWallpaper);
                                    if (root.weEnabled && endWeId !== "" && currentWeId === endWeId && transWindow._wePreloadedId !== endWeId) {
                                        root.syncWeForScreen(modelData.name, transWindow.lastWallpaper);
                                    } else if (root.videoPlaybackBackend === "skwd-paper" && endVidId !== "" && currentVidId === endVidId) {
                                        root.syncVideoForScreen(modelData.name, transWindow.lastWallpaper);
                                    } else if (endWeId === "" && endVidId === "" && root.hasWeStateForScreen(modelData.name)) {
                                        root.stopWeOnScreen(modelData.name);
                                    }
                                }
                                transWindow._wePreloadedId = "";
                                transWindow._isPreviewTransition = false;
                            }
                        } else {
                            // Critically damped spring from skwd-wall: omega = 6.64 / sec
                            const durationSec = Math.max(root.durationMs / 1000.0, 0.2);
                            const omega = 6.64 / durationSec;
                            const k = omega * omega;
                            const c = 2.0 * omega;

                            let remaining = dt;
                            const hop = 1.0 / 240.0;
                            while (remaining > 0.0) {
                                const step = Math.min(remaining, hop);
                                velocity += (-k * (currentX - targetVal) - c * velocity) * step;
                                currentX += velocity * step;
                                remaining -= step;
                            }

                            transWindow.transitionProgress = Math.max(0.0, Math.min(1.0, currentX));

                            if (Math.abs(currentX - targetVal) < 0.002 && Math.abs(velocity) < 0.01) {
                                transWindow.transitionProgress = 1.0;
                                running = false;
                                animTimeoutTimer.stop();
                                transWindow.isTransitioning = false;
                                transWindow.isPreparing = false;
                                transWindow.lastWallpaper = transWindow.targetWallpaper;
                                transWindow.targetWallpaper = "";
                                transWindow.drawingHasCache = false;
                                transWindow.drawingTexPath = "";
                                transWindow.timingTexPath = "";
                                transWindow.invalidate();
                                transWindow.requestClearFrame();
                                transWindow.scheduleRaiseSurface(3500);
                                if (root.enabled && !transWindow._isPreviewTransition) {
                                    const endWeId = root.extractWeBridgeId(transWindow.lastWallpaper);
                                    const endVidId = root.extractVideoBridgeId(transWindow.lastWallpaper);
                                    const currentWeId = root.extractWeBridgeId(transWindow.currentScreenWallpaper);
                                    const currentVidId = root.extractVideoBridgeId(transWindow.currentScreenWallpaper);
                                    if (root.weEnabled && endWeId !== "" && currentWeId === endWeId && transWindow._wePreloadedId !== endWeId) {
                                        root.syncWeForScreen(modelData.name, transWindow.lastWallpaper);
                                    } else if (root.videoPlaybackBackend === "skwd-paper" && endVidId !== "" && currentVidId === endVidId) {
                                        root.syncVideoForScreen(modelData.name, transWindow.lastWallpaper);
                                    } else if (endWeId === "" && endVidId === "" && root.hasWeStateForScreen(modelData.name)) {
                                        root.stopWeOnScreen(modelData.name);
                                    }
                                }
                                transWindow._wePreloadedId = "";
                                transWindow._isPreviewTransition = false;
                            }
                        }
                    }
                }

                Item {
                    id: contentRoot
                    anchors.fill: parent

                    readonly property var backingWindow: Window.window

                    Connections {
                        target: contentRoot.backingWindow
                        function onVisibleChanged() {
                            if (transWindow.visible && (transWindow.isPreparing || transWindow.isTransitioning)) {
                                if (transWindow.isTransitioning) {
                                    transWindow.scheduleEffectSources();
                                }
                                transWindow.invalidate();
                            }
                        }
                        function onFrameSwapped() {
                            transWindow._wedgeBounced = false;
                            wedgeWatchdog.stop();
                            if (transWindow._preCoverActive && transWindow._preCoverSwapsRemaining > 0) {
                                transWindow._preCoverSwapsRemaining -= 1;
                                if (transWindow._preCoverSwapsRemaining <= 0) {
                                    root.notifyPreCoverReady(transWindow._preCoverSeq, modelData.name);
                                } else {
                                    transWindow.invalidate();
                                }
                            }
                            if (transWindow.clearingFrame && !transWindow.isPreparing && !transWindow.isTransitioning) {
                                transWindow.clearingFrame = false;
                                transWindow.pendingClearFrame = false;
                                clearFrameSafetyTimer.stop();
                                transWindow.scheduleIdleUnmap();
                            }
                            if (transWindow.waitingForFirstEffectFrame) {
                                if (transWindow._effectReadyFrames === 2) {
                                    transWindow.scheduleEffectSources();
                                }
                                if (transWindow._effectReadyFrames > 0) {
                                    transWindow._effectReadyFrames--;
                                }
                                if (transWindow._effectReadyFrames <= 0) {
                                    transWindow.beginAnimationAfterFirstFrame();
                                } else {
                                    transWindow.invalidate();
                                }
                            }
                        }
                    }

                    Loader {
                        id: shaderSourcesLoader
                        active: transWindow.waitingForImages || transWindow.isTransitioning
                        onLoaded: transWindow.checkImagesReady()

                        sourceComponent: Item {
                            id: shaderSourcesItem
                            property alias imgPrevious: imgPrevious
                            property alias srcPrevious: srcPrevious
                            property alias imgTarget: imgTarget
                            property alias srcTarget: srcTarget
                            property alias imgDrawing: imgDrawing
                            property alias srcDrawing: srcDrawing
                            property alias imgTiming: imgTiming
                            property alias srcTiming: srcTiming
                            property alias imgStudioEnv: imgStudioEnv
                            property alias srcStudioEnv: srcStudioEnv

                            Image {
                                id: imgPrevious
                                width: modelData.width
                                height: modelData.height
                                sourceSize: Qt.size(modelData.width, modelData.height)
                                source: transWindow.lastWallpaperUrl
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                retainWhileLoading: true
                                cache: true
                                onStatusChanged: {
                                    if (status === Image.Ready) {
                                        srcPrevious.scheduleUpdate();
                                        transWindow.checkImagesReady();
                                    }
                                }
                            }

                            ShaderEffectSource {
                                id: srcPrevious
                                width: 0
                                height: 0
                                sourceItem: imgPrevious
                                hideSource: true
                                live: false
                                textureSize: Qt.size(modelData.width, modelData.height)
                            }

                            Image {
                                id: imgTarget
                                width: modelData.width
                                height: modelData.height
                                sourceSize: Qt.size(modelData.width, modelData.height)
                                source: transWindow.targetWallpaperUrl
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                retainWhileLoading: true
                                cache: true
                                onStatusChanged: transWindow.checkImagesReady()
                            }

                            ShaderEffectSource {
                                id: srcTarget
                                width: 0
                                height: 0
                                sourceItem: imgTarget
                                hideSource: true
                                live: false
                                textureSize: Qt.size(modelData.width, modelData.height)
                            }

                            Image {
                                id: imgDrawing
                                width: modelData.width
                                height: modelData.height
                                sourceSize: Qt.size(modelData.width, modelData.height)
                                source: transWindow.drawingHasCache ? transWindow.drawingTexPath : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                retainWhileLoading: false
                                cache: false
                                smooth: true
                                onStatusChanged: transWindow.checkImagesReady()
                            }

                            ShaderEffectSource {
                                id: srcDrawing
                                width: 0
                                height: 0
                                sourceItem: imgDrawing
                                hideSource: true
                                live: false
                                textureSize: transWindow.drawingHasCache ? Qt.size(modelData.width, modelData.height) : Qt.size(1, 1)
                            }

                            Image {
                                id: imgTiming
                                width: modelData.width
                                height: modelData.height
                                sourceSize: Qt.size(modelData.width, modelData.height)
                                source: transWindow.drawingHasCache ? transWindow.timingTexPath : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                retainWhileLoading: false
                                cache: false
                                smooth: false
                                onStatusChanged: transWindow.checkImagesReady()
                            }

                            ShaderEffectSource {
                                id: srcTiming
                                width: 0
                                height: 0
                                sourceItem: imgTiming
                                hideSource: true
                                live: false
                                textureSize: transWindow.drawingHasCache ? Qt.size(modelData.width, modelData.height) : Qt.size(1, 1)
                                smooth: false
                            }

                            Image {
                                id: imgStudioEnv
                                width: 1536
                                height: 1024
                                sourceSize: Qt.size(1536, 1024)
                                source: (!root.useFastIBL && transWindow.activeNeedsStudioEnv)
                                    ? Qt.resolvedUrl("./shaders/assets/studio_environment.png")
                                    : ""
                                asynchronous: true
                                cache: true
                                smooth: false
                                onStatusChanged: transWindow.checkImagesReady()
                            }

                            ShaderEffectSource {
                                id: srcStudioEnv
                                width: 0
                                height: 0
                                sourceItem: imgStudioEnv
                                hideSource: true
                                live: false
                                smooth: false
                                textureSize: (!root.useFastIBL && transWindow.activeNeedsStudioEnv) ? Qt.size(1536, 1024) : Qt.size(1, 1)
                            }
                        }
                    }

                    Item {
                        id: visualStage
                        anchors.fill: parent
                        visible: transWindow.isPreparing || transWindow.isTransitioning

                        Image {
                            id: coverImage
                            anchors.fill: parent
                            visible: transWindow.isPreparing
                            source: transWindow.lastWallpaperUrl
                            sourceSize: Qt.size(modelData.width, modelData.height)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: false
                            cache: true
                        }

                        Loader {
                            id: effectLoader
                            anchors.fill: parent
                            active: transWindow.isTransitioning && !!transWindow._ss
                            layer.enabled: root.effectiveRenderScale < 0.99
                            layer.smooth: true
                            layer.textureSize: Qt.size(transWindow.renderW, transWindow.renderH)
                            sourceComponent: {
                                if (root.isSandEffect(transWindow.activeEffect)) {
                                    return sandComp;
                                }
                                switch (transWindow.activeEffect) {
                                case "photo-cutout":
                                    return photoCutoutComp;
                                case "slat-turn":
                                    return slatTurnComp;
                                case "crop-relay":
                                    return cropRelayComp;
                                case "sunlit-arcade":
                                    return sunlitArcadeComp;
                                case "paper-heart":
                                    return paperHeartComp;
                                case "drawing":
                                    return drawingComp;
                                case "cosmic-vortex":
                                    return cosmicVortexComp;
                                case "glitch":
                                    return glitchComp;
                                default:
                                    return standardComp;
                                }
                            }
                        }
                    }

                    Loader {
                        id: overviewBlurLoader
                        anchors.fill: parent
                        active: transWindow.overviewBlurActive

                        sourceComponent: MultiEffect {
                            anchors.fill: parent
                            source: visualStage
                            blurEnabled: true
                            blur: 0.8
                            blurMax: 75
                            autoPaddingEnabled: false
                        }
                    }

                    Component {
                        id: cosmicVortexComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property real progress: transWindow.transitionProgress
                            property real twistStrength: root.vortexTwist
                            property real chromatic: root.vortexChromatic / 100.0
                            property real fillMode: 2.0
                            property real imageWidth1: transWindow.renderW
                            property real imageHeight1: transWindow.renderH
                            property real imageWidth2: transWindow.renderW
                            property real imageHeight2: transWindow.renderH
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property vector4d fillColor: Qt.vector4d(0, 0, 0, 1)
                            property color glowPrimary: root.effectiveVortexGlowPrimary
                            property color glowSecondary: root.effectiveVortexGlowSecondary

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_cosmic_vortex.frag.qsb")
                        }
                    }

                    Component {
                        id: photoCutoutComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property real progress: transWindow.transitionProgress
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property real cutoutLobes: root.cutoutLobes
                            property real cutoutMonochrome: root.cutoutMonochrome ? 1.0 : 0.0
                            property color cutoutBgColor: root.effectiveCutoutBgColor
                            property color cutoutAccent1Color: root.effectiveCutoutAccent1Color
                            property color cutoutAccent2Color: root.effectiveCutoutAccent2Color

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_photo_cutout.frag.qsb")
                        }
                    }

                    Component {
                        id: cropRelayComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property real progress: transWindow.transitionProgress
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property real relayZoom: root.relayZoom / 100.0
                            property color relaySeamColor: root.effectiveRelaySeamColor

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_crop_relay.frag.qsb")
                        }
                    }

                    Component {
                        id: paperHeartComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property real progress: transWindow.transitionProgress
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property color heartFillColor: root.effectiveHeartFillColor
                            property color heartBorderColor: root.effectiveHeartBorderColor
                            property color heartFrameColor: root.effectiveHeartFrameColor
                            property color heartWashColor: root.effectiveHeartWashColor

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_paper_heart.frag.qsb")
                        }
                    }

                    Component {
                        id: slatTurnComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property variant studioEnv: (!transWindow._ss || root.useFastIBL) ? (transWindow._ss ? transWindow._ss.srcPrevious : null) : transWindow._ss.srcStudioEnv
                            property real progress: transWindow.transitionProgress
                            property real slatCount: root.slatCount
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property real useFastIBL: root.useFastIBL ? 1.0 : 0.0
                            property color slatBgColor: root.effectiveSlatBgColor
                            property color slatEdgeColor: root.effectiveSlatEdgeColor

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_slat_turn.frag.qsb")
                        }
                    }

                    Component {
                        id: sunlitArcadeComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property variant studioEnv: (!transWindow._ss || root.useFastIBL) ? (transWindow._ss ? transWindow._ss.srcPrevious : null) : transWindow._ss.srcStudioEnv
                            property real progress: transWindow.transitionProgress
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property real useFastIBL: root.useFastIBL ? 1.0 : 0.0
                            property color studioSurface: root.effectiveArcadeBgColor
                            property color studioSurfaceVariant: root.effectiveArcadeFloorColor
                            property color studioPrimaryContainer: root.effectiveArcadeColumnColor
                            property color studioSecondaryContainer: root.effectiveArcadeStoneColor

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_sunlit_arcade.frag.qsb")
                        }
                    }

                    Component {
                        id: glitchComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property real progress: transWindow.transitionProgress
                            property real glitchScale: root.glitchScale / 100.0
                            property real chromatic: root.glitchChromatic / 100.0
                            property real fillMode: 2.0
                            property real imageWidth1: transWindow.renderW
                            property real imageHeight1: transWindow.renderH
                            property real imageWidth2: transWindow.renderW
                            property real imageHeight2: transWindow.renderH
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property real glitchRows: root.glitchRows
                            property vector4d fillColor: Qt.vector4d(0, 0, 0, 1)

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_glitch.frag.qsb")
                        }
                    }

                    Component {
                        id: standardComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property real progress: transWindow.transitionProgress
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property real useFastMode: root.useFastIBL ? 1.0 : 0.0
                            property color tintColor: root.effectiveStandardTintColor(transWindow.activeEffect)

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_" + transWindow.activeEffect.replace(/-/g, "_") + ".frag.qsb")
                        }
                    }

                    Component {
                        id: drawingComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                            property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                            property variant drawingTex: (transWindow._ss && transWindow.drawingHasCache) ? transWindow._ss.srcDrawing : (transWindow._ss ? transWindow._ss.srcTarget : null)
                            property variant timingTex: (transWindow._ss && transWindow.drawingHasCache) ? transWindow._ss.srcTiming : (transWindow._ss ? transWindow._ss.srcTarget : null)
                            property real progress: transWindow.transitionProgress
                            property real durationSec: transWindow.activeDurationSec
                            property real screenWidth: transWindow.renderW
                            property real screenHeight: transWindow.renderH
                            property real focusX: transWindow.drawOriginX
                            property real focusY: transWindow.drawOriginY
                            property real inkStyle: root.drawingInkStyle === "rainbow" ? 1.0 : 0.0
                            property real hasCache: transWindow.drawingHasCache ? 1.0 : 0.0
                            property real sketchRatio: root.drawingSketchRatio / 100.0
                            property real inkIntensity: root.drawingInkIntensity / 100.0
                            property real drySeconds: root.drawingDryMs / 1000.0
                            property real paperGrain: root.drawingPaperGrain / 100.0
                            property real revealStyle: root.revealStyleIndex
                            property real refractionStrength: root.drawingRefraction / 100.0
                            property real lobeCount: root.drawingLobes
                            property real rainbowSpeed: root.drawingRainbowSpeed / 100.0
                            property color paperColor: root.effectivePaperColor
                            property color inkColor: root.effectiveInkColor

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_drawing.frag.qsb")
                        }
                    }

                    Component {
                        id: sandComp
                        Item {
                            id: sandContainer
                            anchors.fill: parent
                            readonly property int styleId: root.sandStyleId(transWindow.activeEffect)
                            readonly property int sd: root.sandSubDiv()
                            readonly property int layerCount: sd * sd
                            readonly property bool isDualPass: styleId < 8

                            Rectangle {
                                anchors.fill: parent
                                color: "#000000"
                            }

                            ShaderEffect {
                                anchors.fill: parent
                                property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                                property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                                property real progress: transWindow.transitionProgress
                                property real screenWidth: transWindow.renderW
                                property real screenHeight: transWindow.renderH
                                property real sandStyle: sandContainer.styleId

                                fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_sand_base.frag.qsb")
                            }

                            Repeater {
                                model: sandContainer.isDualPass ? (sandContainer.layerCount * 2) : sandContainer.layerCount

                                ShaderEffect {
                                    anchors.fill: parent
                                    blending: true
                                    readonly property int li: index % sandContainer.layerCount
                                    readonly property bool isRoleB: sandContainer.isDualPass && index >= sandContainer.layerCount
                                    visible: !sandContainer.isDualPass || (isRoleB ? transWindow.transitionProgress >= 0.18 : transWindow.transitionProgress <= 0.75)

                                    mesh: GridMesh {
                                        resolution: Qt.size(335, 188)
                                    }

                                    property variant source1: transWindow._ss ? transWindow._ss.srcPrevious : null
                                    property variant source2: transWindow._ss ? transWindow._ss.srcTarget : null
                                    property real progress: transWindow.transitionProgress
                                    property real screenWidth: width
                                    property real screenHeight: height
                                    property real sandStyle: sandContainer.styleId
                                    property real subDiv: sandContainer.sd
                                    property real layerIndex: li
                                    property real roleB: isRoleB ? 1.0 : 0.0

                                    vertexShader: Qt.resolvedUrl("./shaders/qsb/wp_sand_grain.vert.qsb")
                                    fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_sand_grain.frag.qsb")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Loader {
        id: dashHookLoader
        active: root.enabled && (root.downloaderDashHook || root.videoPlaybackBackend === "skwd-paper")
        source: Qt.resolvedUrl("./DankDashWallpaperHook.qml")
        onLoaded: {
            if (item) {
                item.hookEnabled = Qt.binding(() => root.enabled && (root.downloaderDashHook || root.videoPlaybackBackend === "skwd-paper"));
                item.buttonsEnabled = Qt.binding(() => root.enabled && root.downloaderDashHook);
                item.videoBridgeSourceById = Qt.binding(() => root._videoBridgeSourceById);
            }
        }
    }

    Connections {
        target: dashHookLoader.item
        ignoreUnknownSignals: true
        function onOpenDownloaderRequested(screenName) {
            root.openDownloader(screenName);
        }
        function onOpenSettingsRequested() {
            root.openPluginSettings();
        }
        function onWallpaperManagerOpened() {
            if (downloaderModalLoader.active && downloaderModalLoader.item && downloaderModalLoader.item.visible) {
                downloaderModalLoader.item.hide();
            }
        }
        function onResolveVideoBridgeRequested(videoId, screenName) {
            root.resolveVideoBridgePathOnly(videoId, screenName || "", false, undefined, undefined, "query");
        }
    }

    property int _applySeq: 0
    property string _pendingApplyPath: ""
    property string _pendingApplyScreen: ""
    property bool _waitingVideoPoster: false
    property bool _committingApply: false
    property var _pendingPreCoverScreens: ({})
    signal videoBridgeAborted(string screenName)

    signal preCoverRequested(int seq, string targetScreen)
    signal releasePreCoverRequested(int seq)

    Timer {
        id: videoPrewarmTimer
        interval: 2500
        repeat: false
        onTriggered: {
            if (root._waitingVideoPoster) {
                root._waitingVideoPoster = false;
                videoPrewarmCheckTimer.stop();
                root.beginPreCoverApply(root._applySeq);
            }
        }
    }

    Timer {
        id: videoPrewarmCheckTimer
        interval: 120
        repeat: true
        onTriggered: root.checkPendingVideoPrewarm()
    }

    Timer {
        id: preCoverCommitFallbackTimer
        interval: 250
        repeat: false
        onTriggered: root.commitPendingApply(root._applySeq)
    }

    Connections {
        target: typeof VideoWallpaperService !== "undefined" ? VideoWallpaperService : null
        ignoreUnknownSignals: true
        function onPostersChanged() {
            root.checkPendingVideoPrewarm();
        }
        function onFfmpegMissingChanged() {
            root.checkPendingVideoPrewarm();
        }
    }

    Connections {
        target: typeof SessionData !== "undefined" ? SessionData : null
        ignoreUnknownSignals: true
        function onWallpaperPathChanged() {
            root.cancelPendingApply();
            Qt.callLater(root.queueVideoBridgeCleanup);
        }
        function onPerMonitorWallpaperChanged() {
            root.cancelPendingApply();
        }
        function onMonitorWallpapersChanged() {
            root.cancelPendingApply();
            Qt.callLater(root.queueVideoBridgeCleanup);
        }
    }

    function cancelPendingApply() {
        if (root._committingApply)
            return;
        if (!root._pendingApplyPath && !root._waitingVideoPoster && Object.keys(root._pendingPreCoverScreens).length === 0)
            return;
        const prevSeq = root._applySeq;
        root._applySeq += 1;
        root._pendingApplyPath = "";
        root._pendingApplyScreen = "";
        root._waitingVideoPoster = false;
        root._pendingPreCoverScreens = ({});
        videoPrewarmTimer.stop();
        videoPrewarmCheckTimer.stop();
        preCoverCommitFallbackTimer.stop();
        if (prevSeq > 0)
            root.releasePreCoverRequested(prevSeq);
        if (root._activeDeferredApply) {
            const interrupted = root._activeDeferredApply;
            root._activeDeferredApply = null;
            if (interrupted.powerRestoreKey && !root._deferredApplyQueue.some(e => e.screenName === interrupted.screenName)) {
                root._deferredApplyQueue = [interrupted].concat(root._deferredApplyQueue);
            }
        }
        if (root._deferredApplyQueue.length > 0) {
            Qt.callLater(() => root.drainDeferredApplyQueue());
        }
    }

    function enqueueDeferredApply(entry) {
        if (!entry || !entry.path || !root.enabled)
            return;
        const scr = entry.screenName || "";
        const nextQueue = root._deferredApplyQueue.filter(e => e.screenName !== scr);
        nextQueue.push({
            path: entry.path,
            screenName: scr,
            preserveCycling: !!entry.preserveCycling,
            bypassBridge: !!entry.bypassBridge,
            powerRestoreKey: entry.powerRestoreKey || "",
            expectedOriginalPath: entry.expectedOriginalPath || "",
            expectedVideoBridgeId: String(entry.expectedVideoBridgeId || "").toLowerCase(),
            expectedWallpaperPath: entry.expectedWallpaperPath ? root.stripFileScheme(entry.expectedWallpaperPath) : "",
            requireNonSkwdBackend: !!entry.requireNonSkwdBackend,
            requiredBackend: entry.requiredBackend || "",
            backendGeneration: entry.backendGeneration,
            expectedPerMonitor: entry.expectedPerMonitor === undefined ? undefined : !!entry.expectedPerMonitor
        });
        root._deferredApplyQueue = nextQueue;
        drainDeferredApplyQueue();
    }

    function drainDeferredApplyQueue() {
        if (!root.enabled) {
            root._deferredApplyQueue = [];
            root._activeDeferredApply = null;
            return;
        }
        if (videoBridgeCleanupProc.running)
            return;
        if (root._activeDeferredApply !== null || root._pendingApplyPath !== "" || root._waitingVideoPoster || root._deferredApplyQueue.length === 0)
            return;
        const nextQueue = root._deferredApplyQueue.slice();
        const entry = nextQueue.shift();
        root._deferredApplyQueue = nextQueue;
        if (entry.requiredBackend && entry.requiredBackend !== root.videoPlaybackBackend) {
            Qt.callLater(() => root.drainDeferredApplyQueue());
            return;
        }
        if (entry.backendGeneration !== undefined && entry.backendGeneration !== root._videoBridgeBackendGeneration) {
            Qt.callLater(() => root.drainDeferredApplyQueue());
            return;
        }
        if (entry.expectedPerMonitor !== undefined && typeof SessionData !== "undefined"
                && !!SessionData.perMonitorWallpaper !== entry.expectedPerMonitor) {
            Qt.callLater(() => root.drainDeferredApplyQueue());
            return;
        }
        if (entry.powerRestoreKey) {
            const rec = root._savedAnimatedBeforePower[entry.powerRestoreKey];
            if (!rec || !rec.originalPath) {
                Qt.callLater(() => root.drainDeferredApplyQueue());
                return;
            }
            if (entry.expectedOriginalPath && rec.originalPath !== entry.expectedOriginalPath) {
                Qt.callLater(() => root.drainDeferredApplyQueue());
                return;
            }
            const canRestoreWe = rec.kind === "we" && (root.effectiveWeScenePolicy === "allow" || root.effectiveWeScenePolicy === "optimize");
            const canRestoreVideo = rec.kind === "video" && root.effectiveVideoPolicy === "allow";
            if (!canRestoreWe && !canRestoreVideo) {
                Qt.callLater(() => root.drainDeferredApplyQueue());
                return;
            }
            const rawCur = (typeof SessionData !== "undefined")
                ? (SessionData.getMonitorWallpaper(entry.screenName) || SessionData.wallpaperPath || "")
                : "";
            if (!root.isSavedAnimatedStillActive(rawCur, rec)) {
                const copy = Object.assign({}, root._savedAnimatedBeforePower);
                if (copy[entry.powerRestoreKey] && copy[entry.powerRestoreKey].originalPath === rec.originalPath) {
                    delete copy[entry.powerRestoreKey];
                    root._savedAnimatedBeforePower = copy;
                }
                Qt.callLater(() => root.drainDeferredApplyQueue());
                return;
            }
            if (entry.requireNonSkwdBackend && root.videoPlaybackBackend === "skwd-paper") {
                entry.path = rec.originalPath;
                entry.bypassBridge = false;
                entry.requireNonSkwdBackend = false;
            }
        } else {
            if (entry.requireNonSkwdBackend && root.videoPlaybackBackend === "skwd-paper") {
                Qt.callLater(() => root.drainDeferredApplyQueue());
                return;
            }
            if (entry.expectedVideoBridgeId) {
                const curWp = (typeof SessionData !== "undefined")
                    ? (entry.screenName ? root.resolveScreenWallpaper(entry.screenName) : (SessionData.wallpaperPath || ""))
                    : "";
                if (typeof SessionData !== "undefined" && root.extractVideoBridgeId(curWp) !== entry.expectedVideoBridgeId) {
                    Qt.callLater(() => root.drainDeferredApplyQueue());
                    return;
                }
            }
            if (entry.expectedWallpaperPath) {
                if (typeof SessionData !== "undefined" && !root.isExpectedWallpaperPath(entry.screenName, entry.expectedWallpaperPath)) {
                    Qt.callLater(() => root.drainDeferredApplyQueue());
                    return;
                }
            }
        }
        root._activeDeferredApply = entry;
        root._drainingDeferredApply = true;
        root._applyBridgeBypass = !!entry.bypassBridge;
        try {
            root.applyWallpaperWithCover(entry.path, entry.screenName, !!entry.preserveCycling);
        } finally {
            root._applyBridgeBypass = false;
            root._drainingDeferredApply = false;
        }
        const waitingBridge = (root._videoBridgeCurrent && root._videoBridgeCurrent.screenName === entry.screenName)
            || root._videoBridgeQueue.some(e => e.screenName === entry.screenName);
        if (root._activeDeferredApply === entry && root._pendingApplyPath === "" && !root._waitingVideoPoster && !waitingBridge) {
            root._activeDeferredApply = null;
            Qt.callLater(() => root.drainDeferredApplyQueue());
        }
    }

    function checkPendingVideoPrewarm() {
        if (!root._waitingVideoPoster || !root._pendingApplyPath) {
            videoPrewarmCheckTimer.stop();
            return;
        }
        const stillPending = typeof VideoWallpaperService !== "undefined"
            && typeof VideoWallpaperService.framePending === "function"
            && VideoWallpaperService.framePending(root._pendingApplyPath);
        if (!stillPending) {
            root._waitingVideoPoster = false;
            videoPrewarmTimer.stop();
            videoPrewarmCheckTimer.stop();
            root.beginPreCoverApply(root._applySeq);
        }
    }

    function applyWallpaperWithCover(path, screenName, preserveCycling) {
        if (!path || typeof SessionData === "undefined" || !root.enabled)
            return;
        const scrName = screenName || "";
        if (!root._applyBridgeBypass) {
            root.bumpVideoBridgeGen(scrName);
            if (!root._drainingDeferredApply) {
                root._deferredApplyQueue = scrName
                    ? root._deferredApplyQueue.filter(e => e.screenName !== scrName)
                    : [];
            }
        }
        if (!root._drainingDeferredApply && root._activeDeferredApply) {
            if (!root._applyBridgeBypass && (!scrName || root._activeDeferredApply.screenName === scrName)) {
                root._activeDeferredApply = null;
            } else if (scrName && root._activeDeferredApply.screenName !== scrName) {
                const interrupted = root._activeDeferredApply;
                root._activeDeferredApply = null;
                if (!root._deferredApplyQueue.some(e => e.screenName === interrupted.screenName)) {
                    const requeued = root._deferredApplyQueue.slice();
                    requeued.unshift(interrupted);
                    root._deferredApplyQueue = requeued;
                }
            }
        }
        const prevSeq = root._applySeq;
        root._applySeq += 1;
        const seq = root._applySeq;
        videoPrewarmTimer.stop();
        videoPrewarmCheckTimer.stop();
        preCoverCommitFallbackTimer.stop();
        root._waitingVideoPoster = false;
        root._pendingPreCoverScreens = ({});
        root._pendingApplyPath = path;
        root._pendingApplyScreen = scrName;
        root._pendingPreserveCycling = !!preserveCycling;
        root._pendingApplyPerMonitor = !!SessionData.perMonitorWallpaper;

        if (prevSeq > 0)
            root.releasePreCoverRequested(prevSeq);
        if (
            !root._applyBridgeBypass
            && root.videoPlaybackBackend === "skwd-paper"
            && root.effectiveVideoPolicy === "allow"
            && root.isVideoPath(path)
            && !root._videoBridgeFailedPaths[root.stripFileScheme(path)]
        ) {
            root.requestVideoBridge(path, scrName, true, false, !!preserveCycling);
            return;
        }
        if (
            root.isVideoPath(path)
            && typeof VideoWallpaperService !== "undefined"
            && typeof VideoWallpaperService.framePending === "function"
            && VideoWallpaperService.framePending(path)
        ) {
            if (typeof VideoWallpaperService.request === "function") {
                VideoWallpaperService.request(path);
            }
            root._waitingVideoPoster = true;
            videoPrewarmTimer.restart();
            videoPrewarmCheckTimer.restart();
            return;
        }
        root.beginPreCoverApply(seq);
    }

    function beginPreCoverApply(seq) {
        if (seq !== root._applySeq || !root._pendingApplyPath)
            return;
        const screens = Quickshell.screens || [];
        const pending = {};
        for (let i = 0; i < screens.length; i++) {
            const name = screens[i].name;
            if (root._pendingApplyScreen === "" || !SessionData.perMonitorWallpaper || name === root._pendingApplyScreen) {
                pending[name] = true;
            }
        }
        if (Object.keys(pending).length === 0) {
            root.commitPendingApply(seq);
            return;
        }
        root._pendingPreCoverScreens = pending;
        preCoverCommitFallbackTimer.restart();
        root.preCoverRequested(seq, root._pendingApplyScreen);
    }

    function notifyPreCoverReady(seq, screenName) {
        if (seq !== root._applySeq)
            return;
        const copy = Object.assign({}, root._pendingPreCoverScreens);
        delete copy[screenName];
        root._pendingPreCoverScreens = copy;
        if (Object.keys(copy).length === 0) {
            preCoverCommitFallbackTimer.stop();
            root.commitPendingApply(seq);
        }
    }

    function commitPendingApply(seq) {
        if (seq !== root._applySeq || !root._pendingApplyPath)
            return;
        if (!root.enabled) {
            root.cancelPendingApply();
            return;
        }
        const path = root._pendingApplyPath;
        const screenName = root._pendingApplyScreen;
        const preserveCycling = root._pendingPreserveCycling;
        root._pendingApplyPath = "";
        root._pendingApplyScreen = "";
        root._pendingPreserveCycling = false;
        root._waitingVideoPoster = false;
        root._pendingPreCoverScreens = ({});
        videoPrewarmTimer.stop();
        videoPrewarmCheckTimer.stop();
        preCoverCommitFallbackTimer.stop();

        root._committingApply = true;
        try {
            const bridgeId = root.extractVideoBridgeId(path);
            const bridgeSource = bridgeId ? (root._videoBridgeSourceById[bridgeId] || "") : "";
            const bridgeFolderHandled = bridgeSource
                ? root.setCyclingFolderForVideoSource(bridgeSource, screenName)
                : false;
            if (bridgeId && !bridgeSource) {
                root.resolveVideoBridgePathOnly(bridgeId, screenName, false, path, root._pendingApplyPerMonitor);
            }
            if (screenName !== "" && SessionData.perMonitorWallpaper && typeof SessionData.setMonitorWallpaper === "function") {
                SessionData.setMonitorWallpaper(screenName, path);
                if (!preserveCycling && !bridgeFolderHandled && typeof SessionData.setMonitorCyclingFolderPath === "function") {
                    SessionData.setMonitorCyclingFolderPath(screenName, "");
                }
            } else {
                SessionData.setWallpaper(path);
                if (!preserveCycling && !bridgeFolderHandled) {
                    SessionData.wallpaperCyclingFolderPath = "";
                    if (typeof SessionData.saveSettings === "function") {
                        SessionData.saveSettings();
                    }
                }
            }
        } finally {
            root._committingApply = false;
        }
        Qt.callLater(() => root.queueVideoBridgeCleanup());
        if (root._activeDeferredApply && (!root._activeDeferredApply.screenName || root._activeDeferredApply.screenName === screenName)) {
            const doneEntry = root._activeDeferredApply;
            root._activeDeferredApply = null;
            if (doneEntry.powerRestoreKey && root._savedAnimatedBeforePower[doneEntry.powerRestoreKey]) {
                const copy = Object.assign({}, root._savedAnimatedBeforePower);
                if (!doneEntry.expectedOriginalPath || copy[doneEntry.powerRestoreKey].originalPath === doneEntry.expectedOriginalPath) {
                    delete copy[doneEntry.powerRestoreKey];
                    root._savedAnimatedBeforePower = copy;
                }
            }
        }
        if (root._deferredApplyQueue.length > 0) {
            Qt.callLater(() => root.drainDeferredApplyQueue());
        }
        Qt.callLater(() => {
            if (root)
                root.releasePreCoverRequested(seq);
        });
    }

    Timer {
        id: downloaderUnloadTimer
        repeat: false
        onTriggered: {
            if (!downloaderModalLoader.active || !downloaderModalLoader.item)
                return;
            const modal = downloaderModalLoader.item;
            if (modal.visible)
                return;
            if (modal.hasActiveBackgroundOps || modal.downloadBusy || modal.steamDeleteBusy || modal.steamPropsSaving || modal.steamOptSaving) {
                interval = 15000;
                restart();
                return;
            }
            if (typeof modal.saveDownloaderState === "function")
                modal.saveDownloaderState();
            downloaderModalLoader.active = false;
        }
    }

    Loader {
        id: downloaderModalLoader
        active: false
        source: Qt.resolvedUrl("./WallpaperDownloaderModal.qml")
        onLoaded: {
            if (!item)
                return;
            downloaderUnloadTimer.stop();
            item.pluginId = root.pluginId || "dmsSkwdTransitions";
            item.pluginData = Qt.binding(() => root.pluginData);
            item.externalApplyHandler = true;
            Qt.callLater(() => {
                if (downloaderModalLoader.item)
                    downloaderModalLoader.item.openForScreen(root._pendingDownloaderScreen);
            });
        }
    }

    Connections {
        target: downloaderModalLoader.item
        ignoreUnknownSignals: true
        function onVisibleChanged() {
            if (downloaderModalLoader.item && downloaderModalLoader.item.visible) {
                downloaderUnloadTimer.stop();
            } else {
                root.scheduleDownloaderUnload();
            }
        }
        function onWeScenePropertiesUpdated(workshopId) {
            root.reapplyWeWorkshopId(workshopId);
        }
        function onApplyWallpaperRequested(path, screenName) {
            root.applyWallpaperWithCover(path, screenName);
        }
        function onOpenSettingsRequested() {
            root.openPluginSettings();
        }
    }

    IpcHandler {
        target: "skwdDownloader"

        function open(): string {
            root.openDownloader("");
            return "ok";
        }

        function toggle(): string {
            if (downloaderModalLoader.active && downloaderModalLoader.item && downloaderModalLoader.item.visible) {
                downloaderModalLoader.item.hide();
                return "closed";
            }
            root.openDownloader("");
            return "opened";
        }
    }
}
