import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins
import qs.Modals.FileBrowser
import qs.DCommon.Widgets as DCommon
import qs.Widgets

PluginSettings {
    id: root
    pluginId: "dmsSkwdTransitions"

    readonly property string prepBin: String(Qt.resolvedUrl("./tools/dms-draw-prep/target/release/dms-draw-prep")).replace("file://", "")
    readonly property string lockFile: String(Qt.resolvedUrl("./models.lock.json")).replace("file://", "")
    readonly property string downloaderScript: {
        const raw = String(Qt.resolvedUrl("./scripts/wallpaper_downloader.py")).replace(/^file:\/\//, "");
        try {
            return decodeURIComponent(raw);
        } catch (e) {
            return raw;
        }
    }

    property bool packReady: false
    property string packSource: "checking"
    property string packError: ""
    property int cachedEntries: 0
    property real cacheBytes: 0
    property int folderImages: -1
    property int folderCached: -1
    property int folderPending: -1
    property bool folderExists: true

    property bool packBusy: false
    property real packProgress: 0.0
    property string packStageText: ""

    property bool workBusy: false
    property real workProgress: 0.0
    property string workStageText: ""

    property bool weSteamcmdReady: false
    property string weSteamcmdPath: ""
    property bool weSteamRunning: false
    property bool wePaperReady: false
    property string wePaperPath: ""
    property int weLocalTotal: 0
    property int weLocalVideos: 0
    property int weLocalScenes: 0
    property bool weInstallBusy: false
    property real weInstallProgress: 0.0
    property string weStatusMessage: ""
    property string weErrorMessage: ""
    property bool _weInstallDone: false
    property bool _weInstallCancelled: false
    property var _weStatusPayload: null
    property var _weLoginPayload: null

    property bool videoOptStatusLoaded: false
    property bool videoOptStatusLoading: false
    property bool videoOptFfmpegReady: false
    property bool videoOptFfprobeReady: false
    property string videoOptEncoderName: ""
    property bool videoOptEncoderHardware: false
    property string videoOptEncoderLabel: "Unavailable"
    property int videoOptTotalVideos: 0
    property int videoOptNeedsCount: 0
    property real videoOptTotalBytes: 0
    property bool videoOptBatchBusy: false
    property real videoOptBatchProgress: 0.0
    property string videoOptBatchStage: ""
    property string videoOptBatchSummary: ""
    property string videoOptError: ""
    property string videoOptBatchError: ""
    property string _videoOptScannedDir: ""
    property int _videoOptStatusSeq: 0
    property int _videoOptStatusActiveSeq: 0
    property bool _videoOptStatusRestartPending: false
    property bool _videoOptBatchCancelled: false
    property bool _videoOptBatchDone: false
    property var _videoOptStatusPayload: null
    property var _videoOptBatchPayload: null

    property bool sceneOptListLoaded: false
    property string sceneOptGpuSummary: ""
    property string sceneOptGpuEffective: ""
    property bool sceneOptListLoading: false
    property var sceneOptScenes: []
    property int sceneOptTotal: 0
    property int sceneOptCustomCount: 0
    property string sceneOptError: ""
    property string sceneOptStatusMessage: ""
    property string sceneOptExpandedId: ""
    property var sceneOptDraft: ({})
    property bool sceneOptSaving: false
    property var _sceneOptListPayload: null
    property var _sceneOptSavePayload: null

    property string scenePropsTargetId: ""
    property bool scenePropsLoading: false
    property bool scenePropsSaving: false
    property var scenePropsList: []
    property var scenePropsDraft: ({})
    property string scenePropsError: ""
    property var _scenePropsPayload: null

    property string powerExpandedId: ""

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

    property var powerProfilesList: {
        const raw = root.loadValue("powerProfiles", null);
        return (Array.isArray(raw) && raw.length > 0) ? raw : defaultPowerProfiles();
    }

    readonly property bool hostHasBattery: typeof BatteryService !== "undefined" && !!BatteryService.batteryAvailable
    readonly property bool hostOnBattery: hostHasBattery && !BatteryService.isPluggedIn
    readonly property int hostBatteryLevel: hostHasBattery ? Math.round(BatteryService.batteryLevel || 0) : 100
    readonly property string hostSystemPowerProfile: (typeof PowerProfileWatcher !== "undefined" && PowerProfileWatcher.available && typeof PowerProfileWatcher.profileSlug === "function")
        ? String(PowerProfileWatcher.profileSlug(PowerProfileWatcher.currentProfile) || "unknown")
        : "unknown"

    function matchedPowerProfileName() {
        if (!root.loadValue("powerProfilesEnabled", true))
            return "Disabled";
        const ov = String(root.loadValue("powerProfileOverride", "") || "");
        const list = root.powerProfilesList || [];
        if (ov !== "") {
            for (let i = 0; i < list.length; i++) {
                if (list[i] && String(list[i].id || "") === ov)
                    return String(list[i].name || ov) + " (manual)";
            }
        }
        for (let i = 0; i < list.length; i++) {
            const p = list[i];
            if (!p || p.enabled === false) continue;
            const src = String(p.matchPowerSource || "any").toLowerCase();
            if (src === "battery" && !root.hostOnBattery) continue;
            if (src === "ac" && root.hostOnBattery) continue;
            const sp = String(p.matchSystemProfile || "any").toLowerCase();
            if (sp !== "any" && root.hostSystemPowerProfile !== sp) continue;
            const mp = parseInt(String(p.matchMaxBatteryPct || 0), 10);
            if (!isNaN(mp) && mp > 0 && (!root.hostHasBattery || root.hostBatteryLevel > mp)) continue;
            return String(p.name || p.id || "Matched");
        }
        return "None (Global defaults)";
    }

    function powerOverrideOptions() {
        const opts = [{ label: "Automatic (Match Rules)", value: "" }];
        const list = root.powerProfilesList || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].id) {
                opts.push({ label: String(list[i].name || list[i].id), value: String(list[i].id) });
            }
        }
        return opts;
    }

    function persistPowerProfiles(nextList) {
        const cloned = nextList.map(p => Object.assign({}, p));
        root.powerProfilesList = cloned;
        root.saveValue("powerProfiles", cloned);
    }

    function updatePowerProfileField(idx, key, val) {
        const next = (root.powerProfilesList || []).map((p, i) => {
            const copy = Object.assign({}, p);
            if (i === idx)
                copy[key] = val;
            return copy;
        });
        persistPowerProfiles(next);
    }

    function movePowerProfile(idx, delta) {
        const target = idx + delta;
        const next = (root.powerProfilesList || []).slice();
        if (target < 0 || target >= next.length)
            return;
        const tmp = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        persistPowerProfiles(next);
    }

    function duplicatePowerProfile(idx) {
        const src = (root.powerProfilesList || [])[idx];
        if (!src) return;
        const copy = Object.assign({}, src);
        copy.id = "custom-" + Date.now();
        copy.name = String(src.name || "Profile") + " (Copy)";
        const next = (root.powerProfilesList || []).slice();
        next.splice(idx + 1, 0, copy);
        persistPowerProfiles(next);
        root.powerExpandedId = copy.id;
    }

    function deletePowerProfile(idx) {
        const next = (root.powerProfilesList || []).slice();
        if (next.length <= 1) return;
        const removed = next.splice(idx, 1)[0];
        if (removed && String(root.powerExpandedId) === String(removed.id))
            root.powerExpandedId = "";
        persistPowerProfiles(next);
    }

    function createNewPowerProfile() {
        const newProf = {
            id: "custom-" + Date.now(),
            name: "Custom Profile",
            enabled: true,
            matchPowerSource: "battery",
            matchSystemProfile: "any",
            matchMaxBatteryPct: 40,
            videoPolicy: "static-poster",
            weScenePolicy: "optimize",
            transitionMode: "drawing-fallback",
            qualityOverride: "performance",
            renderScaleOverride: 0.5,
            disableAutoPrepAI: true,
            idleOverlayOverride: "always-unmap",
            sceneMaxDimension: 1280,
            sceneMaxFps: 24,
            sceneDisableParticles: true,
            sceneIdleSeconds: 30
        };
        const next = (root.powerProfilesList || []).slice();
        next.unshift(newProf);
        persistPowerProfiles(next);
        root.powerExpandedId = newProf.id;
    }

    function powerProfileSummary(prof) {
        if (!prof) return "";
        const srcMap = { any: "Any power", ac: "AC", battery: "Battery" };
        const sysMap = { any: "Any mode", "power-saver": "Power Saver", balanced: "Balanced", performance: "Performance" };
        const pct = (parseInt(String(prof.matchMaxBatteryPct || 0), 10) > 0) ? (" ≤" + prof.matchMaxBatteryPct + "%") : "";
        return (srcMap[prof.matchPowerSource] || "Any") + " · " + (sysMap[prof.matchSystemProfile] || "Any") + pct
            + " → Video: " + (prof.videoPolicy || "allow")
            + " · WE: " + (prof.weScenePolicy || "allow")
            + " · Trans: " + (prof.transitionMode || "normal");
    }

    function sceneOptConfigPayload() {
        const dimParsed = parseInt(String(root.loadValue("weSceneMaxDimension", "1920")), 10);
        const fpsParsed = parseInt(String(root.loadValue("weSceneMaxFps", "30")), 10);
        const idleParsed = parseInt(String(root.loadValue("weIdlePauseSeconds", "60")), 10);
        return {
            max_dimension: isNaN(dimParsed) ? 1920 : dimParsed,
            fps: isNaN(fpsParsed) ? 30 : fpsParsed,
            effect_preset: String(root.loadValue("weSceneEffectLimit", "unlimited") || "unlimited"),
            disable_particles: !!root.loadValue("weSceneDisableParticles", false),
            idle_seconds: isNaN(idleParsed) ? 60 : idleParsed
        };
    }

    function refreshSceneOptList() {
        if (sceneOptListProc.running) {
            sceneOptListProc.running = false;
        }
        sceneOptListLoading = true;
        sceneOptError = "";
        _sceneOptListPayload = {
            action: "we_scene_opt_list",
            workshop_dir: String(root.loadValue("steamWorkshopDir", "") || ""),
            scene_opt: root.sceneOptConfigPayload(),
            gpu_preference: String(
                (typeof weGpuPreferenceSetting !== "undefined" && weGpuPreferenceSetting.value)
                    ? weGpuPreferenceSetting.value
                    : root.loadValue("weGpuPreference", "auto-igpu")
            || "auto-igpu")
        };
        sceneOptListProc.running = true;
    }

    function toggleSceneOptRow(sceneItem) {
        const sid = String(sceneItem && sceneItem.id ? sceneItem.id : "");
        if (!sid)
            return;
        if (sceneOptExpandedId === sid) {
            sceneOptExpandedId = "";
            scenePropsTargetId = "";
            scenePropsList = [];
            return;
        }
        sceneOptExpandedId = sid;
        scenePropsTargetId = "";
        scenePropsList = [];
        scenePropsError = "";
        const ov = (sceneItem && sceneItem.overrides && typeof sceneItem.overrides === "object")
            ? sceneItem.overrides
            : {};
        sceneOptDraft = {
            max_dimension: ov.max_dimension !== undefined ? String(ov.max_dimension) : "inherit",
            fps: ov.fps !== undefined ? String(ov.fps) : "inherit",
            effect_preset: ov.effect_preset !== undefined ? String(ov.effect_preset) : "inherit",
            disable_particles: ov.disable_particles !== undefined ? (ov.disable_particles ? "true" : "false") : "inherit",
            idle_seconds: ov.idle_seconds !== undefined ? String(ov.idle_seconds) : "inherit"
        };
    }

    function updateSceneOptDraft(key, val) {
        const next = Object.assign({}, sceneOptDraft);
        next[key] = val;
        sceneOptDraft = next;
    }

    function saveSceneOptOverride(sceneId, resetAll) {
        if (!sceneId || sceneOptSaving)
            return;
        sceneOptSaving = true;
        sceneOptError = "";
        sceneOptStatusMessage = "";
        if (resetAll) {
            _sceneOptSavePayload = {
                action: "we_scene_opt_set",
                id: String(sceneId),
                reset: true
            };
        } else {
            const ov = {};
            if (sceneOptDraft.max_dimension && sceneOptDraft.max_dimension !== "inherit")
                ov.max_dimension = parseInt(String(sceneOptDraft.max_dimension), 10);
            if (sceneOptDraft.fps && sceneOptDraft.fps !== "inherit")
                ov.fps = parseInt(String(sceneOptDraft.fps), 10);
            if (sceneOptDraft.effect_preset && sceneOptDraft.effect_preset !== "inherit")
                ov.effect_preset = String(sceneOptDraft.effect_preset);
            if (sceneOptDraft.disable_particles && sceneOptDraft.disable_particles !== "inherit")
                ov.disable_particles = sceneOptDraft.disable_particles === "true";
            if (sceneOptDraft.idle_seconds && sceneOptDraft.idle_seconds !== "inherit")
                ov.idle_seconds = parseInt(String(sceneOptDraft.idle_seconds), 10);
            _sceneOptSavePayload = {
                action: "we_scene_opt_set",
                id: String(sceneId),
                reset: false,
                overrides: ov
            };
        }
        sceneOptSaveProc.running = false;
        sceneOptSaveProc.running = true;
    }

    function openScenePropsFor(sceneId) {
        const sid = String(sceneId || "");
        if (!sid)
            return;
        if (scenePropsTargetId === sid) {
            scenePropsTargetId = "";
            scenePropsList = [];
            return;
        }
        if (scenePropsSaving)
            return;
        scenePropsTargetId = sid;
        scenePropsLoading = true;
        scenePropsError = "";
        scenePropsList = [];
        scenePropsDraft = ({});
        _scenePropsPayload = {
            action: "steam_properties_get",
            id: sid,
            workshop_dir: String(root.loadValue("steamWorkshopDir", "") || "")
        };
        scenePropsProc.running = false;
        scenePropsProc.running = true;
    }

    function updateScenePropDraft(name, val) {
        const next = Object.assign({}, scenePropsDraft);
        next[name] = val;
        scenePropsDraft = next;
    }

    function saveScenePropsFor(sceneId, resetAll) {
        if (!sceneId || scenePropsSaving)
            return;
        scenePropsSaving = true;
        scenePropsError = "";
        _scenePropsPayload = resetAll ? {
            action: "steam_properties_set",
            id: String(sceneId),
            reset: true,
            workshop_dir: String(root.loadValue("steamWorkshopDir", "") || "")
        } : {
            action: "steam_properties_set",
            id: String(sceneId),
            reset: false,
            properties: scenePropsDraft,
            workshop_dir: String(root.loadValue("steamWorkshopDir", "") || "")
        };
        scenePropsProc.running = false;
        scenePropsProc.running = true;
    }

    function formatSceneBytes(bytes) {
        const n = Number(bytes) || 0;
        if (n <= 0) return "—";
        if (n < 1024 * 1024) return Math.round(n / 1024) + " KB";
        if (n < 1024 * 1024 * 1024) return (n / (1024 * 1024)).toFixed(1) + " MB";
        return (n / (1024 * 1024 * 1024)).toFixed(2) + " GB";
    }

    property bool _imagePickerShowQueued: false
    readonly property string activeCurrentFile: currentWallpaperFile()
    readonly property string resolvedVideoOptDir: resolvedDownloadDir()

    onResolvedVideoOptDirChanged: root.invalidateVideoOptStatus()

    readonly property var effectFamilies: [
        { id: "studio", label: "Studio" },
        { id: "sand", label: "Sand 3D" },
        { id: "break", label: "Break Up" },
        { id: "warp", label: "Warp" },
        { id: "wipe", label: "Wipe" },
        { id: "fade", label: "Fade" },
        { id: "special", label: "AI & Classic" },
        { id: "all", label: "All" }
    ]
    property string activeFamilyTab: "studio"

    readonly property var effectCatalog: [
        { label: "Photo Cutout", value: "photo-cutout", family: "studio", studio: true, colorStandard: false },
        { label: "Spinning Slats 3D", value: "slat-turn", family: "studio", studio: true, colorStandard: false },
        { label: "Crop Relay", value: "crop-relay", family: "studio", studio: true, colorStandard: false },
        { label: "Sunlit Arcade 3D", value: "sunlit-arcade", family: "studio", studio: true, colorStandard: false },
        { label: "Framed Paper Heart", value: "paper-heart", family: "studio", studio: true, colorStandard: false },

        { label: "Sand Bloom", value: "sand-bloom", family: "sand", studio: false, colorStandard: false },
        { label: "Sand Maelstrom", value: "sand-maelstrom", family: "sand", studio: false, colorStandard: false },
        { label: "Sand Murmuration", value: "sand-murmuration", family: "sand", studio: false, colorStandard: false },
        { label: "Sand Donut", value: "sand-donut", family: "sand", studio: false, colorStandard: false },
        { label: "Sand Globe", value: "sand-globe", family: "sand", studio: false, colorStandard: false },
        { label: "Sand Helix", value: "sand-helix", family: "sand", studio: false, colorStandard: false },
        { label: "Sand Galaxy", value: "sand-galaxy", family: "sand", studio: false, colorStandard: false },
        { label: "Sand Mobius", value: "sand-mobius", family: "sand", studio: false, colorStandard: false },
        { label: "Sand Tornado", value: "sand-tornado", family: "sand", studio: false, colorStandard: false },

        { label: "Voronoi Shatter", value: "voronoi-shatter", family: "break", studio: false, colorStandard: false },
        { label: "Ink Splash", value: "ink-splash", family: "break", studio: false, colorStandard: true },
        { label: "Inkwell Drop", value: "inkwell-drop", family: "break", studio: false, colorStandard: true },
        { label: "Smoke", value: "smoke", family: "break", studio: false, colorStandard: false },
        { label: "Chromatic Bloom", value: "chromatic-bloom", family: "break", studio: false, colorStandard: false },
        { label: "Plasma Flow", value: "plasma-flow", family: "break", studio: false, colorStandard: false },
        { label: "Mosaic Tumble", value: "mosaic-tumble", family: "break", studio: false, colorStandard: false },
        { label: "Pixelate", value: "pixelate", family: "break", studio: false, colorStandard: false },
        { label: "Glitch Displace", value: "glitch-displace", family: "break", studio: false, colorStandard: false },
        { label: "Parametric Glitch", value: "parametric-glitch", family: "break", studio: false, colorStandard: false },

        { label: "Heat Melt", value: "heat-melt", family: "warp", studio: false, colorStandard: false },
        { label: "Zoom Blur Pull", value: "zoom-blur-pull", family: "warp", studio: false, colorStandard: false },
        { label: "Crosswarp", value: "crosswarp", family: "warp", studio: false, colorStandard: false },
        { label: "Morph", value: "morph", family: "warp", studio: false, colorStandard: false },

        { label: "Iris", value: "iris", family: "wipe", studio: false, colorStandard: false },
        { label: "Circle Crop", value: "circle-crop", family: "wipe", studio: false, colorStandard: true },
        { label: "Crosshatch", value: "crosshatch", family: "wipe", studio: false, colorStandard: false },
        { label: "Directional", value: "directional", family: "wipe", studio: false, colorStandard: false },
        { label: "Directional Scaled", value: "directional-scaled", family: "wipe", studio: false, colorStandard: false },
        { label: "Directional Wipe", value: "directional-wipe", family: "wipe", studio: false, colorStandard: false },
        { label: "Polka Dots Curtain", value: "polka-dots-curtain", family: "wipe", studio: false, colorStandard: false },
        { label: "Puzzle Flip", value: "puzzle-right", family: "wipe", studio: false, colorStandard: true },
        { label: "Random Squares", value: "randomsquares", family: "wipe", studio: false, colorStandard: false },

        { label: "Pixel Fade Wave", value: "pixelfade-wave", family: "fade", studio: false, colorStandard: false },
        { label: "Soft Warp Fade", value: "soft-warp-fade", family: "fade", studio: false, colorStandard: false },
        { label: "Colour Distance", value: "colour-distance", family: "fade", studio: false, colorStandard: false },
        { label: "Crossfade", value: "crossfade", family: "fade", studio: false, colorStandard: false },
        { label: "Fade Color", value: "fadecolor", family: "fade", studio: false, colorStandard: true },
        { label: "Perlin Dissolve", value: "perlin", family: "fade", studio: false, colorStandard: false },

        { label: "Drawing Reveal (AI)", value: "drawing", family: "special", studio: false, colorStandard: false },
        { label: "Cosmic Vortex", value: "cosmic-vortex", family: "special", studio: false, colorStandard: false },
        { label: "Digital Glitch", value: "glitch", family: "special", studio: false, colorStandard: false }
    ]
    property var selectedEffects: ["slat-turn"]

    function validEffectIds() {
        const ids = [];
        for (let i = 0; i < effectCatalog.length; i++) {
            ids.push(effectCatalog[i].value);
        }
        return ids;
    }

    function studioEffectIds() {
        const ids = [];
        for (let i = 0; i < effectCatalog.length; i++) {
            if (effectCatalog[i].studio) {
                ids.push(effectCatalog[i].value);
            }
        }
        return ids;
    }

    function filteredEffects() {
        if (activeFamilyTab === "all") return effectCatalog;
        const list = [];
        for (let i = 0; i < effectCatalog.length; i++) {
            if (effectCatalog[i].family === activeFamilyTab) {
                list.push(effectCatalog[i]);
            }
        }
        return list;
    }

    function familyButtonText(fam) {
        let total = 0;
        let active = 0;
        for (let i = 0; i < effectCatalog.length; i++) {
            const entry = effectCatalog[i];
            if (fam.id === "all" || entry.family === fam.id) {
                total++;
                if (selectedEffects.indexOf(entry.value) !== -1) active++;
            }
        }
        return fam.label + " (" + active + "/" + total + ")";
    }

    function selectCurrentTab() {
        const next = selectedEffects.slice();
        const visibleItems = filteredEffects();
        for (let i = 0; i < visibleItems.length; i++) {
            if (next.indexOf(visibleItems[i].value) === -1) {
                next.push(visibleItems[i].value);
            }
        }
        saveSelectedEffects(next);
    }

    function clearCurrentTab() {
        const visibleIds = filteredEffects().map(e => e.value);
        const remaining = [];
        for (let i = 0; i < selectedEffects.length; i++) {
            if (visibleIds.indexOf(selectedEffects[i]) === -1) {
                remaining.push(selectedEffects[i]);
            }
        }
        if (remaining.length > 0) {
            saveSelectedEffects(remaining);
        } else {
            saveSelectedEffects([selectedEffects[0]]);
        }
    }

    function normalizeEffects(rawSelected, legacyEffect) {
        const validIds = validEffectIds();
        const out = [];
        if (Array.isArray(rawSelected)) {
            for (let i = 0; i < validIds.length; i++) {
                if (rawSelected.indexOf(validIds[i]) !== -1) {
                    out.push(validIds[i]);
                }
            }
        }
        if (out.length > 0) return out;
        if (legacyEffect === "random") return studioEffectIds();
        if (legacyEffect && validIds.indexOf(legacyEffect) !== -1) return [legacyEffect];
        return ["slat-turn"];
    }

    function saveSelectedEffects(nextList) {
        const normalized = normalizeEffects(nextList, "slat-turn");
        selectedEffects = normalized;
        saveValue("selectedEffects", normalized);
        saveValue("effect", normalized.length === 1 ? normalized[0] : "random");
    }

    function toggleEffect(id) {
        const idx = selectedEffects.indexOf(id);
        if (idx !== -1) {
            if (selectedEffects.length <= 1) return;
            const next = [];
            for (let i = 0; i < selectedEffects.length; i++) {
                if (selectedEffects[i] !== id) next.push(selectedEffects[i]);
            }
            saveSelectedEffects(next);
        } else {
            const next = selectedEffects.slice();
            next.push(id);
            saveSelectedEffects(next);
        }
    }

    function hasEffect(id) {
        return selectedEffects.indexOf(id) !== -1;
    }

    function hasAnyStudio() {
        for (let i = 0; i < effectCatalog.length; i++) {
            if (effectCatalog[i].studio && hasEffect(effectCatalog[i].value)) return true;
        }
        return false;
    }

    function hasNonDrawing() {
        for (let i = 0; i < selectedEffects.length; i++) {
            if (selectedEffects[i] !== "drawing") return true;
        }
        return false;
    }

    function hasStandardOrClassic() {
        for (let i = 0; i < effectCatalog.length; i++) {
            const entry = effectCatalog[i];
            if (!entry.studio && entry.value !== "drawing" && hasEffect(entry.value)) return true;
        }
        return false;
    }

    function hasColorStandard() {
        for (let i = 0; i < effectCatalog.length; i++) {
            if (effectCatalog[i].colorStandard && hasEffect(effectCatalog[i].value)) return true;
        }
        return false;
    }

    function hasAnySandSelected() {
        for (let i = 0; i < effectCatalog.length; i++) {
            if (effectCatalog[i].family === "sand" && hasEffect(effectCatalog[i].value)) return true;
        }
        return false;
    }

    function effectLabel(id) {
        for (let i = 0; i < effectCatalog.length; i++) {
            if (effectCatalog[i].value === id) return effectCatalog[i].label;
        }
        return id;
    }

    function stripFileScheme(path) {
        if (!path) return "";
        return path.startsWith("file://") ? path.substring(7) : path;
    }

    function isVideoPath(path) {
        const clean = stripFileScheme(path);
        if (!clean) return false;
        if (typeof VideoWallpaperService !== "undefined" && typeof VideoWallpaperService.isVideo === "function") {
            return VideoWallpaperService.isVideo(clean);
        }
        return /\.(mp4|mkv|webm|mov|m4v|avi|ogv)$/i.test(clean);
    }

    function isInternalCachePath(path) {
        const p = stripFileScheme(path);
        return p.indexOf("/.cache/dms/") >= 0;
    }

    function currentWallpaperFile() {
        const screens = Quickshell.screens || [];
        for (let i = 0; i < screens.length; i++) {
            const name = screens[i].name;
            const raw = (SessionData.getMonitorWallpaper(name) || "")
                || (typeof SessionData.getMonitorWallpaperImage === "function"
                    ? (SessionData.getMonitorWallpaperImage(name) || "")
                    : "");
            const candidate = stripFileScheme(raw);
            if (candidate && !candidate.startsWith("#") && !isVideoPath(candidate) && !isInternalCachePath(candidate)) {
                return candidate;
            }
        }
        const fallback = stripFileScheme(SessionData.wallpaperPath || "");
        return (fallback && !fallback.startsWith("#") && !isVideoPath(fallback) && !isInternalCachePath(fallback)) ? fallback : "";
    }

    function baseName(path) {
        if (!path) return "";
        const slash = path.lastIndexOf("/");
        return slash >= 0 ? path.substring(slash + 1) : path;
    }

    function resolvedFolder() {
        const configured = stripFileScheme(String(folderSetting.value || "").trim());
        if (configured !== "") return configured;
        const dl = stripFileScheme(String(
            (typeof downloadFolderSetting !== "undefined" && downloadFolderSetting.value !== undefined)
                ? downloadFolderSetting.value
                : root.loadValue("downloadFolder", "")
        || "").trim());
        if (dl !== "") return dl;
        if (typeof SessionData !== "undefined") {
            const cycling = stripFileScheme(String(SessionData.wallpaperCyclingFolderPath || "").trim());
            if (cycling !== "") return cycling;
        }
        const wp = activeCurrentFile;
        if (wp) {
            const slash = wp.lastIndexOf("/");
            if (slash > 0) return wp.substring(0, slash);
        }
        if (typeof SessionData !== "undefined") {
            const screens = Quickshell.screens || [];
            for (let i = 0; i < screens.length; i++) {
                const name = screens[i].name;
                const raw = (SessionData.getMonitorWallpaper(name) || "")
                    || (typeof SessionData.getMonitorWallpaperImage === "function"
                        ? (SessionData.getMonitorWallpaperImage(name) || "")
                        : "");
                const candidate = stripFileScheme(raw);
                if (candidate && !candidate.startsWith("#") && !isInternalCachePath(candidate)) {
                    const idx = candidate.lastIndexOf("/");
                    if (idx > 0) return candidate.substring(0, idx);
                }
            }
            const fallback = stripFileScheme(SessionData.wallpaperPath || "");
            if (fallback && !fallback.startsWith("#") && !isInternalCachePath(fallback)) {
                const idx = fallback.lastIndexOf("/");
                if (idx > 0) return fallback.substring(0, idx);
            }
        }
        return "~/Pictures/Wallpapers";
    }

    function resolvedDownloadDir() {
        const dl = stripFileScheme(String(
            (typeof downloadFolderSetting !== "undefined" && downloadFolderSetting.value !== undefined)
                ? downloadFolderSetting.value
                : root.loadValue("downloadFolder", "")
        || "").trim());
        if (dl !== "")
            return dl;
        const wf = stripFileScheme(String(
            (typeof folderSetting !== "undefined" && folderSetting.value !== undefined)
                ? folderSetting.value
                : root.loadValue("wallpapersFolder", "")
        || "").trim());
        if (wf !== "")
            return wf;
        if (typeof SessionData !== "undefined") {
            const cycling = stripFileScheme(String(SessionData.wallpaperCyclingFolderPath || "").trim());
            if (cycling !== "" && !isInternalCachePath(cycling))
                return cycling;
            const wp = stripFileScheme(String(SessionData.wallpaperPath || "").trim());
            if (wp !== "" && !wp.startsWith("#") && !isInternalCachePath(wp)) {
                const idx = wp.lastIndexOf("/");
                if (idx > 0)
                    return wp.substring(0, idx);
            }
        }
        return "~/Pictures/Wallpapers";
    }

    function videoOptConfigPayload(enabledOverride) {
        const resVal = String(
            (typeof videoMaxResolutionSetting !== "undefined" && videoMaxResolutionSetting.value)
                ? videoMaxResolutionSetting.value
                : root.loadValue("videoMaxResolution", "1080p")
        ).trim().toLowerCase() || "1080p";
        const fpsStr = String(
            (typeof videoMaxFpsSetting !== "undefined" && videoMaxFpsSetting.value !== undefined && videoMaxFpsSetting.value !== "")
                ? videoMaxFpsSetting.value
                : root.loadValue("videoMaxFps", "30")
        ).trim();
        const fpsParsed = parseInt(fpsStr, 10);
        const maxFps = isNaN(fpsParsed) ? 30 : fpsParsed;
        const encVal = String(
            (typeof videoEncoderModeSetting !== "undefined" && videoEncoderModeSetting.value)
                ? videoEncoderModeSetting.value
                : root.loadValue("videoEncoderMode", "auto")
        ).trim().toLowerCase() || "auto";
        const stripVal = (typeof videoStripAudioSetting !== "undefined")
            ? !!videoStripAudioSetting.value
            : !!root.loadValue("videoStripAudio", true);
        const enabledVal = enabledOverride !== undefined
            ? !!enabledOverride
            : !!root.loadValue("videoOptimizeEnabled", false);
        return {
            enabled: enabledVal,
            max_resolution: resVal,
            max_fps: maxFps,
            encoder: encVal,
            strip_audio: stripVal
        };
    }

    function formatSize(bytes) {
        if (bytes >= 1073741824) return (bytes / 1073741824).toFixed(1) + " GB";
        if (bytes >= 1048576) return (bytes / 1048576).toFixed(1) + " MB";
        if (bytes >= 1024) return Math.round(bytes / 1024) + " KB";
        return bytes + " B";
    }

    function appendPrepOptionArgs(cmd) {
        cmd.push("--device", deviceSetting.value || "auto");
        cmd.push("--profile", profileSetting.value || "full");
        cmd.push("--choreography", choreographySetting.value || "subject-first");
        cmd.push("--pens", String(Math.round(penCountSetting.value || 5)));
        cmd.push("--detail", detailSetting.value || "full");
    }

    function prepareSelectedFiles(paths) {
        if (!paths || paths.length === 0) return;
        const clean = [];
        for (let i = 0; i < paths.length; i++) {
            const p = stripFileScheme(String(paths[i]));
            if (p && !p.startsWith("#")) {
                clean.push(p);
            }
        }
        if (clean.length === 0) return;

        root.workBusy = true;
        root.workProgress = 0.0;
        root.workStageText = "Preparing " + clean.length + " selected image(s)...";
        const cmd = [root.prepBin, "batch", "--force"];
        for (let i = 0; i < clean.length; i++) {
            cmd.push("--input", clean[i]);
        }
        appendPrepOptionArgs(cmd);
        workProc.command = cmd;
        workProc.running = true;
    }

    function openImagePicker() {
        imagePickerLoader.active = true;
        if (imagePickerLoader.item) {
            imagePickerLoader.item.startPath = resolvedFolder();
            imagePickerLoader.item.show();
            return;
        }
        _imagePickerShowQueued = true;
    }

    function refreshStatus() {
        const folder = resolvedFolder();
        const cmd = [root.prepBin, "status"];
        if (folder !== "") {
            cmd.push("--folder", folder);
        }
        statusProc.running = false;
        statusProc.command = cmd;
        statusProc.running = true;
    }

    function refreshWeStatus() {
        root._weStatusPayload = {
            action: "steam_status",
            workshop_dir: String(root.loadValue("steamWorkshopDir", "") || "").trim()
        };
        weStatusProc.running = false;
        weStatusProc.running = true;
    }

    function _launchVideoOptStatusProc() {
        if (!root._videoOptStatusRestartPending || root.videoOptBatchBusy || videoOptStatusProc.running)
            return;
        const targetDir = root.resolvedDownloadDir();
        root._videoOptScannedDir = targetDir;
        root._videoOptStatusRestartPending = false;
        root._videoOptStatusActiveSeq = root._videoOptStatusSeq;
        root.videoOptStatusLoading = true;
        root.videoOptError = "";
        root._videoOptStatusPayload = {
            action: "video_opt_status",
            dest_dir: targetDir,
            video_optimize: root.videoOptConfigPayload(false)
        };
        videoOptStatusProc.running = true;
    }

    function invalidateVideoOptStatus() {
        const currentDir = root.resolvedDownloadDir();
        if (root._videoOptScannedDir !== "" && currentDir === root._videoOptScannedDir)
            return;
        if (!root.videoOptStatusLoaded && !root.videoOptStatusLoading && root._videoOptScannedDir === ""
            && !videoOptStatusProc.running && !root._videoOptStatusRestartPending)
            return;

        root._videoOptStatusSeq += 1;
        root._videoOptStatusRestartPending = false;
        root.videoOptStatusLoaded = false;
        root.videoOptTotalVideos = 0;
        root.videoOptNeedsCount = 0;
        root.videoOptTotalBytes = 0;
        root.videoOptError = "";
        root._videoOptScannedDir = "";
        if (!root.videoOptBatchBusy) {
            root.videoOptBatchSummary = "";
            root.videoOptBatchError = "";
        }

        if (videoOptSection.expanded && !root.videoOptBatchBusy) {
            root.refreshVideoOptStatus();
        } else {
            root.videoOptStatusLoading = false;
            if (videoOptStatusProc.running)
                videoOptStatusProc.running = false;
        }
    }

    function refreshVideoOptStatus() {
        if (root.videoOptBatchBusy)
            return;
        root._videoOptStatusSeq += 1;
        root._videoOptStatusRestartPending = true;
        root.videoOptStatusLoading = true;
        root.videoOptError = "";
        if (videoOptStatusProc.running) {
            videoOptStatusProc.running = false;
            return;
        }
        root._launchVideoOptStatusProc();
    }

    function startVideoOptBatch() {
        if (root.videoOptBatchBusy || !root.videoOptFfmpegReady || !root.videoOptFfprobeReady || root.videoOptEncoderName === "")
            return;
        root._videoOptStatusRestartPending = false;
        root._videoOptBatchCancelled = false;
        root._videoOptBatchDone = false;
        root.videoOptBatchBusy = true;
        root.videoOptBatchProgress = 0.0;
        root.videoOptBatchStage = "Scanning video library...";
        root.videoOptBatchSummary = "";
        root.videoOptBatchError = "";
        root._videoOptBatchPayload = {
            action: "video_opt_batch",
            dest_dir: root.resolvedDownloadDir(),
            video_optimize: root.videoOptConfigPayload(true)
        };
        videoOptBatchProc.running = false;
        videoOptBatchProc.running = true;
    }

    function cancelVideoOptBatch() {
        if (!root.videoOptBatchBusy)
            return;
        root._videoOptBatchCancelled = true;
        root.videoOptBatchStage = "Cancelling...";
        videoOptBatchProc.running = false;
    }

    function launchSteamLogin() {
        const username = String(root.loadValue("steamUsername", "") || "").trim();
        if (!username) {
            root.weErrorMessage = "Enter your Steam username above before launching SteamCMD login.";
            return;
        }
        root.weErrorMessage = "";
        root.weStatusMessage = "Opening terminal with official SteamCMD login...";
        root._weLoginPayload = {
            action: "steam_launch_login",
            username: username
        };
        weLoginProc.running = false;
        weLoginProc.running = true;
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

    Component.onCompleted: statusInitTimer.restart()

    Component.onDestruction: {
        root._videoOptStatusSeq += 1;
        root._videoOptStatusRestartPending = false;
        root._videoOptBatchCancelled = true;
        root._weInstallCancelled = true;
        if (videoOptStatusProc.running)
            videoOptStatusProc.running = false;
        if (videoOptBatchProc.running)
            videoOptBatchProc.running = false;
        if (weInstallProc.running)
            weInstallProc.running = false;
        if (weStatusProc.running)
            weStatusProc.running = false;
    }

    Item {
        visible: false
        width: 0
        height: 0

        Timer {
            id: statusInitTimer
            interval: 120
            repeat: false
            onTriggered: {
                root.refreshStatus();
                if (root.loadValue("weEnabled", false)) {
                    root.refreshWeStatus();
                }
            }
        }

        LazyLoader {
            id: imagePickerLoader
            active: false

            FileBrowserSurfaceModal {
                browserTitle: "Select Wallpaper(s) to Prepare"
                bucket: "wallpaper"
                multiple: true
                fileExtensions: ["*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp", "*.tiff"]
                startPath: root.resolvedFolder()
                onAccepted: paths => root.prepareSelectedFiles(paths)
                onDialogClosed: imagePickerLoader.active = false
            }
        }

        Connections {
            target: imagePickerLoader
            function onItemChanged() {
                if (!root._imagePickerShowQueued || !imagePickerLoader.item)
                    return;
                root._imagePickerShowQueued = false;
                imagePickerLoader.item.startPath = root.resolvedFolder();
                imagePickerLoader.item.show();
            }
        }

        Process {
            id: statusProc

            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const data = JSON.parse(text.trim());
                        if (data.pack) {
                            root.packReady = !!data.pack.ready;
                            root.packSource = data.pack.source || "none";
                            root.packError = data.pack.error || "";
                        }
                        if (data.cache) {
                            root.cachedEntries = data.cache.cached_entries || 0;
                            root.cacheBytes = data.cache.cache_bytes || 0;
                            root.folderImages = data.cache.folder_images !== undefined ? data.cache.folder_images : -1;
                            root.folderCached = data.cache.folder_cached !== undefined ? data.cache.folder_cached : -1;
                            root.folderPending = data.cache.folder_pending !== undefined ? data.cache.folder_pending : -1;
                            root.folderExists = data.cache.folder_exists !== undefined ? !!data.cache.folder_exists : true;
                        }
                    } catch (e) {
                        root.packError = "Failed to inspect draw-prep status";
                    }
                }
            }
        }

        Process {
            id: fetchProc

            stdout: SplitParser {
                splitMarker: "\n"
                onRead: line => {
                    const trimmed = line.trim();
                    if (!trimmed) return;
                    try {
                        const msg = JSON.parse(trimmed);
                        if (msg.event === "progress") {
                            root.packProgress = msg.progress || 0.0;
                            root.packStageText = (msg.stage || "") + " (" + msg.index + "/" + msg.total + "): " + (msg.file || "");
                        } else if (msg.event === "result") {
                            root.packProgress = 1.0;
                            root.packStageText = "Models ready (" + (msg.verified + msg.copied + msg.downloaded) + " files)";
                        }
                    } catch (e) {
                    }
                }
            }

            stderr: SplitParser {
                splitMarker: "\n"
                onRead: line => {
                    if (line.trim()) {
                        root.packStageText = line.trim();
                    }
                }
            }

            onExited: (exitCode, exitStatus) => {
                root.packBusy = false;
                if (exitCode !== 0 && root.packStageText === "") {
                    root.packStageText = "Model download failed (exit " + exitCode + ")";
                }
                root.refreshStatus();
            }
        }

        Process {
            id: workProc

            stdout: SplitParser {
                splitMarker: "\n"
                onRead: line => {
                    const trimmed = line.trim();
                    if (!trimmed) return;
                    try {
                        const msg = JSON.parse(trimmed);
                        if (msg.event === "progress") {
                            const frac = msg.total > 0 ? ((msg.index - 1) + (msg.progress || 0.0)) / msg.total : (msg.progress || 0.0);
                            root.workProgress = Math.max(0.0, Math.min(1.0, frac));
                            const skippedNote = msg.skipped_cached > 0 ? (" (" + msg.skipped_cached + " cached skipped)") : "";
                            const prefix = msg.total > 0 ? (msg.index + "/" + msg.total + skippedNote + " — ") : "";
                            const name = msg.input ? (root.baseName(msg.input) + ": ") : "";
                            root.workStageText = prefix + name + (msg.stage || "");
                        } else if (msg.event === "result") {
                            root.workProgress = 1.0;
                            if (msg.total !== undefined) {
                                if (msg.total === 0) {
                                    root.workStageText = "No supported images found in " + root.resolvedFolder();
                                } else if (msg.processed === 0 && msg.failed === 0 && msg.cached > 0) {
                                    root.workStageText = "Up to date: all " + msg.cached + " image(s) already cached";
                                } else {
                                    root.workStageText = "Done: " + msg.processed + " new prepared, " + msg.cached + " cached skipped, " + msg.failed + " failed";
                                }
                            } else {
                                root.workStageText = msg.cached ? "Already cached" : ("Prepared (" + msg.backend + ", " + (msg.meta ? msg.meta.stroke_count : 0) + " strokes)");
                            }
                        }
                    } catch (e) {
                    }
                }
            }

            stderr: SplitParser {
                splitMarker: "\n"
                onRead: line => {
                    const t = line.trim();
                    if (t && !t.startsWith("Warning:")) {
                        root.workStageText = t;
                    }
                }
            }

            onExited: (exitCode, exitStatus) => {
                root.workBusy = false;
                if (exitCode !== 0 && root.workStageText === "") {
                    root.workStageText = "Preparation failed (exit " + exitCode + ")";
                }
                root.refreshStatus();
            }
        }

        Process {
            id: clearProc

            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const res = JSON.parse(text.trim());
                        root.workStageText = "Cleared " + res.removed_entries + " entries (" + root.formatSize(res.freed_bytes || 0) + ")";
                    } catch (e) {
                    }
                }
            }

            onExited: root.refreshStatus()
        }

        Process {
            id: weStatusProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._weStatusPayload) {
                    write(JSON.stringify(root._weStatusPayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0) return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "steam_status") {
                            root.weSteamcmdReady = !!data.steamcmd_ready;
                            root.weSteamcmdPath = String(data.steamcmd_path || "");
                            root.weSteamRunning = !!data.steam_client_running;
                            root.wePaperReady = !!data.skwd_paper_ready;
                            root.wePaperPath = String(data.skwd_paper_path || "");
                            root.weLocalTotal = Number(data.local_total) || 0;
                            root.weLocalVideos = Number(data.local_videos) || 0;
                            root.weLocalScenes = Number(data.local_scenes) || 0;
                        } else if (data.type === "error") {
                            root.weErrorMessage = String(data.message || "Failed to check Wallpaper Engine status");
                        }
                    } catch (e) {
                        root.weErrorMessage = "Failed to parse Wallpaper Engine status";
                    }
                }
            }
        }

        Process {
            id: weInstallProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root.weInstallBusy) {
                    write(JSON.stringify({ action: "steam_install_steamcmd" }) + "\n");
                }
            }

            stdout: SplitParser {
                splitMarker: "\n"
                onRead: line => {
                    if (root._weInstallCancelled)
                        return;
                    const trimmed = String(line || "").trim();
                    if (!trimmed) return;
                    try {
                        const evt = JSON.parse(trimmed);
                        if (evt.type === "progress") {
                            root.weInstallProgress = Math.max(0.0, Math.min(1.0, Number(evt.percent) || 0));
                            root.weStatusMessage = String(evt.stage || "Installing official SteamCMD...");
                        } else if (evt.type === "done") {
                            root._weInstallDone = true;
                            root.weErrorMessage = "";
                            root.weStatusMessage = "Official SteamCMD installed at " + String(evt.steamcmd_path || "");
                        } else if (evt.type === "error") {
                            root.weErrorMessage = String(evt.message || "SteamCMD installation failed");
                            root.weStatusMessage = "";
                        }
                    } catch (e) {
                    }
                }
            }

            stderr: StdioCollector {
                id: weInstallStderr
            }

            onExited: exitCode => {
                const cancelled = root._weInstallCancelled;
                const doneOk = root._weInstallDone;
                root.weInstallBusy = false;
                root.weInstallProgress = 0.0;
                if (!cancelled && !doneOk && exitCode !== 0 && root.weErrorMessage === "") {
                    const err = (weInstallStderr.text || "").trim();
                    root.weErrorMessage = err !== "" ? err : ("SteamCMD installation failed (exit " + exitCode + ")");
                }
                root.refreshWeStatus();
            }
        }

        Process {
            id: videoOptStatusProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._videoOptStatusPayload) {
                    write(JSON.stringify(root._videoOptStatusPayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    if (root._videoOptStatusActiveSeq === 0
                        || root._videoOptStatusActiveSeq !== root._videoOptStatusSeq
                        || root._videoOptScannedDir !== root.resolvedDownloadDir())
                        return;
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0)
                        return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "video_opt_status") {
                            root.videoOptStatusLoaded = true;
                            root.videoOptFfmpegReady = !!data.ffmpeg_ready;
                            root.videoOptFfprobeReady = !!data.ffprobe_ready;
                            const enc = data.encoder || {};
                            root.videoOptEncoderName = String(enc.name || "");
                            root.videoOptEncoderHardware = !!enc.hardware;
                            root.videoOptEncoderLabel = String(enc.label || "Unavailable");
                            root.videoOptTotalVideos = Number(data.total_videos) || 0;
                            root.videoOptNeedsCount = Number(data.needs_optimization) || 0;
                            root.videoOptTotalBytes = Number(data.total_bytes) || 0;
                            root.videoOptError = "";
                        } else if (data.type === "error") {
                            root.videoOptError = String(data.message || "Failed to inspect video library");
                        }
                    } catch (e) {
                        root.videoOptError = "Failed to parse video optimization status";
                    }
                }
            }

            stderr: StdioCollector {
                id: videoOptStatusStderr
            }

            onExited: exitCode => {
                const isCurrent = root._videoOptStatusActiveSeq !== 0
                    && root._videoOptStatusActiveSeq === root._videoOptStatusSeq;
                if (root._videoOptStatusRestartPending) {
                    Qt.callLater(root._launchVideoOptStatusProc);
                    return;
                }
                if (!videoOptStatusProc.running)
                    root.videoOptStatusLoading = false;
                if (isCurrent && exitCode !== 0 && root.videoOptError === "") {
                    const err = (videoOptStatusStderr.text || "").trim();
                    root.videoOptError = err !== "" ? err : ("Video status check failed (exit " + exitCode + ")");
                }
            }
        }

        Process {
            id: videoOptBatchProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._videoOptBatchPayload) {
                    write(JSON.stringify(root._videoOptBatchPayload) + "\n");
                }
            }

            stdout: SplitParser {
                splitMarker: "\n"
                onRead: line => {
                    if (root._videoOptBatchCancelled)
                        return;
                    const trimmed = String(line || "").trim();
                    if (!trimmed)
                        return;
                    try {
                        const evt = JSON.parse(trimmed);
                        if (evt.type === "progress") {
                            root.videoOptBatchProgress = Math.max(0.0, Math.min(1.0, Number(evt.percent) || 0));
                            root.videoOptBatchStage = String(evt.stage || "Optimizing videos...");
                        } else if (evt.type === "video_opt_batch_done") {
                            root._videoOptBatchDone = true;
                            const opt = Number(evt.optimized) || 0;
                            const skipped = Number(evt.skipped) || 0;
                            const failed = Number(evt.failed) || 0;
                            const before = Number(evt.bytes_before) || 0;
                            const after = Number(evt.bytes_after) || 0;
                            const delta = before - after;
                            const savedStr = delta > 0
                                ? (" · saved " + root.formatSize(delta))
                                : (delta < 0 ? (" · +" + root.formatSize(-delta)) : "");
                            root.videoOptBatchSummary = "Optimized: " + opt
                                + " · Skipped: " + skipped
                                + " · Failed: " + failed
                                + savedStr;
                            const warnings = Array.isArray(evt.warnings) ? evt.warnings : [];
                            if (warnings.length > 0) {
                                root.videoOptBatchError = warnings[0]
                                    + (warnings.length > 1 ? (" (+" + (warnings.length - 1) + " more)") : "");
                            } else {
                                root.videoOptBatchError = "";
                            }
                        } else if (evt.type === "error") {
                            root.videoOptBatchError = String(evt.message || "Batch optimization failed");
                        }
                    } catch (e) {
                    }
                }
            }

            stderr: StdioCollector {
                id: videoOptBatchStderr
            }

            onExited: exitCode => {
                const cancelled = root._videoOptBatchCancelled;
                const doneOk = root._videoOptBatchDone;
                root.videoOptBatchBusy = false;
                root.videoOptBatchProgress = 0.0;
                root.videoOptBatchStage = cancelled ? "Cancelled" : "";
                if (!cancelled && !doneOk && exitCode !== 0 && root.videoOptBatchError === "") {
                    const err = (videoOptBatchStderr.text || "").trim();
                    root.videoOptBatchError = err !== "" ? err : ("Batch optimization failed (exit " + exitCode + ")");
                }
                if (videoOptSection.expanded) {
                    root.refreshVideoOptStatus();
                } else {
                    root.videoOptStatusLoaded = false;
                }
            }
        }

        Process {
            id: weStopProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                write(JSON.stringify({ action: "we_control", command: "stop", output: "" }) + "\n");
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0) return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "done") {
                            root.weErrorMessage = "";
                            root.weStatusMessage = data.stopped ? "Stopped active Wallpaper Engine scenes." : "No active scenes were running.";
                        } else if (data.type === "error") {
                            root.weErrorMessage = String(data.message || "Failed to stop active scenes");
                        }
                    } catch (e) {
                        root.weErrorMessage = "Failed to stop active scenes";
                    }
                }
            }

            stderr: StdioCollector {
                id: weStopStderr
            }

            onExited: exitCode => {
                if (exitCode !== 0 && root.weErrorMessage === "") {
                    const err = (weStopStderr.text || "").trim();
                    root.weErrorMessage = err !== "" ? err : ("Failed to stop active scenes (exit " + exitCode + ")");
                }
            }
        }

        Process {
            id: sceneOptListProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._sceneOptListPayload)
                    write(JSON.stringify(root._sceneOptListPayload) + "\n");
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0) return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "error") {
                            root.sceneOptError = String(data.message || "Failed to list scenes");
                            return;
                        }
                        if (data.type === "we_scene_opt_list") {
                            root.sceneOptScenes = data.scenes || [];
                            root.sceneOptTotal = Number(data.total) || 0;
                            root.sceneOptCustomCount = Number(data.custom_count) || 0;
                            root.sceneOptGpuSummary = (data.gpu_info && data.gpu_info.summary) ? String(data.gpu_info.summary) : "";
                            root.sceneOptGpuEffective = (data.gpu_info && data.gpu_info.effective_mode) ? String(data.gpu_info.effective_mode) : "";
                            root.sceneOptListLoaded = true;
                            root.sceneOptError = "";
                        }
                    } catch (e) {
                        root.sceneOptError = "Invalid scene optimization list response";
                    }
                }
            }

            stderr: StdioCollector {
                id: sceneOptListStderr
            }

            onExited: exitCode => {
                root.sceneOptListLoading = false;
                if (exitCode !== 0 && root.sceneOptError === "") {
                    const err = (sceneOptListStderr.text || "").trim();
                    root.sceneOptError = err !== "" ? err : ("Failed to list scenes (exit " + exitCode + ")");
                }
            }
        }

        Process {
            id: sceneOptSaveProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._sceneOptSavePayload)
                    write(JSON.stringify(root._sceneOptSavePayload) + "\n");
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0) return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "error") {
                            root.sceneOptError = String(data.message || "Failed to save scene override");
                            return;
                        }
                        if (data.type === "done" && data.action === "we_scene_opt_set") {
                            root.sceneOptStatusMessage = data.reset ? "Scene override reset to global defaults." : "Scene override saved.";
                            root.saveValue("weSceneOptNonce", Date.now());
                            if (data.reset && String(data.id || "") === String(root.sceneOptExpandedId || "")) {
                                root.sceneOptDraft = {
                                    max_dimension: "inherit",
                                    fps: "inherit",
                                    effect_preset: "inherit",
                                    disable_particles: "inherit",
                                    idle_seconds: "inherit"
                                };
                            }
                            Qt.callLater(() => root.refreshSceneOptList());
                        }
                    } catch (e) {
                        root.sceneOptError = "Invalid scene override response";
                    }
                }
            }

            stderr: StdioCollector {
                id: sceneOptSaveStderr
            }

            onExited: exitCode => {
                root.sceneOptSaving = false;
                if (exitCode !== 0 && root.sceneOptError === "") {
                    const err = (sceneOptSaveStderr.text || "").trim();
                    root.sceneOptError = err !== "" ? err : ("Failed to save scene override (exit " + exitCode + ")");
                }
            }
        }

        Process {
            id: scenePropsProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._scenePropsPayload)
                    write(JSON.stringify(root._scenePropsPayload) + "\n");
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0) return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "error") {
                            root.scenePropsError = String(data.message || "Failed to update scene properties");
                            return;
                        }
                        if (data.type === "steam_properties") {
                            const props = data.properties || [];
                            const draft = {};
                            for (let i = 0; i < props.length; i++) {
                                draft[props[i].name] = props[i].value;
                            }
                            root.scenePropsList = props;
                            root.scenePropsDraft = draft;
                            root.scenePropsError = "";
                        } else if (data.type === "done" && data.action === "steam_properties_set") {
                            root.sceneOptStatusMessage = data.reset ? "Scene properties reset." : "Scene properties saved.";
                            root.saveValue("weSceneOptNonce", Date.now());
                            root.scenePropsSaving = false;
                            if (data.reset) {
                                const sid = String(data.id || "");
                                Qt.callLater(() => {
                                    if (root.scenePropsTargetId === sid) {
                                        root.scenePropsTargetId = "";
                                        root.openScenePropsFor(sid);
                                    }
                                });
                            }
                        }
                    } catch (e) {
                        root.scenePropsError = "Invalid scene properties response";
                    }
                }
            }

            stderr: StdioCollector {
                id: scenePropsStderr
            }

            onExited: exitCode => {
                root.scenePropsLoading = false;
                root.scenePropsSaving = false;
                if (exitCode !== 0 && root.scenePropsError === "") {
                    const err = (scenePropsStderr.text || "").trim();
                    root.scenePropsError = err !== "" ? err : ("Scene properties request failed (exit " + exitCode + ")");
                }
            }
        }

        Process {
            id: weLoginProc
            command: ["python3", root.downloaderScript]
            stdinEnabled: true

            onStarted: {
                if (root._weLoginPayload) {
                    write(JSON.stringify(root._weLoginPayload) + "\n");
                }
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n").filter(l => l.trim() !== "");
                    if (lines.length === 0) return;
                    try {
                        const data = JSON.parse(lines[lines.length - 1]);
                        if (data.type === "done") {
                            root.weErrorMessage = "";
                            root.weStatusMessage = "Opened " + String(data.terminal || "terminal") + ". Complete official Steam Guard login there, then close it.";
                        } else if (data.type === "error") {
                            root.weErrorMessage = String(data.message || "Failed to launch terminal");
                            root.weStatusMessage = "";
                        }
                    } catch (e) {
                        root.weErrorMessage = "Failed to launch SteamCMD login terminal";
                    }
                }
            }

            stderr: StdioCollector {
                id: weLoginStderr
            }

            onExited: exitCode => {
                if (exitCode !== 0 && root.weErrorMessage === "") {
                    const err = (weLoginStderr.text || "").trim();
                    root.weErrorMessage = err !== "" ? err : ("Failed to launch SteamCMD login terminal (exit " + exitCode + ")");
                    root.weStatusMessage = "";
                }
            }
        }
    }

    StyledText {
        width: parent.width
        text: "Skwd Transitions & GPU Shaders"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        text: "Autonomous GPU shader animations and neural-guided progressive drawing reveal."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    ToggleSetting {
        settingKey: "enabled"
        label: "Enable Shader Transitions"
        description: "Replaces instant wallpaper cuts with cinematic GPU shader animations."
        defaultValue: true
    }

    Rectangle {
        id: effectsCard
        width: parent.width
        implicitHeight: effectsCardCol.implicitHeight + Theme.spacingM * 2
        radius: Theme.cornerRadius
        color: Theme.cardSurface
        border.width: 1
        border.color: Theme.outlineMedium

        function loadValue() {
            const rawSel = root.loadValue("selectedEffects", null);
            const legacyEff = root.loadValue("effect", "slat-turn");
            root.selectedEffects = root.normalizeEffects(rawSel, legacyEff);
        }

        Component.onCompleted: loadValue()

        Column {
            id: effectsCardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.spacingM
            spacing: Theme.spacingS

            StyledText {
                width: parent.width
                text: "Transition Effects"
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Bold
                color: Theme.surfaceText
            }

            StyledText {
                width: parent.width
                text: root.selectedEffects.length === 1
                      ? ("Single mode: " + root.effectLabel(root.selectedEffects[0]) + " (pick more than 1 for random mode)")
                      : ("Random mode: " + root.selectedEffects.length + " selected (rotates randomly without repeats)")
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }

            Flow {
                width: parent.width
                spacing: Theme.spacingXS

                Repeater {
                    model: root.effectFamilies

                    delegate: DCommon.DButton {
                        required property var modelData
                        text: root.familyButtonText(modelData)
                        variant: root.activeFamilyTab === modelData.id ? "filled" : "tonal"
                        onClicked: root.activeFamilyTab = modelData.id
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: Theme.outlineMedium
                opacity: 0.4
            }

            Flow {
                width: parent.width
                spacing: Theme.spacingS

                Repeater {
                    model: root.filteredEffects()

                    delegate: DCommon.DButton {
                        required property var modelData
                        readonly property bool active: root.selectedEffects.indexOf(modelData.value) !== -1
                        text: modelData.label
                        iconName: active ? "check" : ""
                        variant: active ? "filled" : "tonal"
                        onClicked: root.toggleEffect(modelData.value)
                    }
                }
            }

            Flow {
                width: parent.width
                spacing: Theme.spacingS

                DCommon.DButton {
                    text: "Select Tab"
                    iconName: "done_all"
                    variant: "tonal"
                    onClicked: root.selectCurrentTab()
                }

                DCommon.DButton {
                    text: "Clear Tab"
                    iconName: "remove_done"
                    variant: "tonal"
                    onClicked: root.clearCurrentTab()
                }

                DCommon.DButton {
                    text: "Studio Pack (5)"
                    iconName: "auto_awesome"
                    variant: "tonal"
                    onClicked: root.saveSelectedEffects(root.studioEffectIds())
                }

                DCommon.DButton {
                    text: "All (" + root.effectCatalog.length + ")"
                    iconName: "select_all"
                    variant: "tonal"
                    onClicked: root.saveSelectedEffects(root.validEffectIds())
                }

                DCommon.DButton {
                    text: "Preview Transition"
                    iconName: "play_arrow"
                    enabled: root.activeCurrentFile !== ""
                    onClicked: root.saveValue("previewNonce", Date.now())
                }
            }
        }
    }

    SelectionSetting {
        settingKey: "renderLayer"
        label: "Layer Placement"
        description: "Control where the transition is rendered relative to desktop widgets and windows."
        defaultValue: "background"
        options: [
            { label: "Background (Behind Desktop Widgets)", value: "background" },
            { label: "Desktop Surface (Above Desktop Widgets)", value: "bottom" },
            { label: "Fullscreen Overlay (Above All Windows)", value: "overlay" }
        ]
    }

    ToggleSetting {
        visible: CompositorService.isNiri
        settingKey: "blurOnOverview"
        label: "Follow DMS Overview Blur"
        description: "Blurs active transitions during Niri Overview when DMS 'Blur on overview' is enabled."
        defaultValue: true
    }

    StyledText {
        visible: CompositorService.isNiri
        width: parent.width
        text: "Niri Overview backdrop uses a layer-rule for namespace \"^dms:wallpaper-transition$\" with place-within-backdrop true in ~/.config/niri/config.kdl. When Wallpaper Engine is enabled on Background, transitions use \"dms:wallpaper-transition-stage\" above the backdrop so skwd-paper scenes preload underneath without covering desktop widgets."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    ToggleSetting {
        id: studioPresetSetting
        visible: root.hasAnyStudio()
        settingKey: "useStudioPresetDuration"
        label: "Use Studio Preset Timing"
        description: "Uses each Studio transition's designed duration (3.0s - 3.9s). Turn off to override with Transition Duration."
        defaultValue: true
    }

    SliderSetting {
        visible: root.hasNonDrawing() && (!root.hasAnyStudio() || !studioPresetSetting.value || root.hasStandardOrClassic())
        settingKey: "durationMs"
        label: "Transition Duration"
        description: "Animation length in milliseconds for Standard/Classic effects (and Studio effects when preset timing is off)."
        defaultValue: 1500
        minimum: 500
        maximum: 6000
        unit: "ms"
        leftIcon: "timer"
    }

    SelectionSetting {
        settingKey: "idleOverlayMode"
        label: "Idle Overlay Surface"
        description: "Unmapping the transition overlay while idle avoids an extra full-screen RGBA layer composited over animated wallpapers."
        defaultValue: "unmap-on-animated"
        options: [
            { label: "Unmap on Animated Wallpapers (Recommended)", value: "unmap-on-animated" },
            { label: "Always Unmap When Idle", value: "always-unmap" },
            { label: "Keep Mapped (Zero External Flash)", value: "mapped" }
        ]
    }

    SelectionSetting {
        settingKey: "shaderQuality"
        label: "Shader Quality"
        description: "Balanced uses fast analytic studio lighting (60 FPS on integrated GPU); High enables full 3D environment map sampling."
        defaultValue: "balanced"
        options: [
            { label: "Balanced (Recommended)", value: "balanced" },
            { label: "High (Full PMREM Lighting)", value: "high" },
            { label: "Fast (Max Compatibility)", value: "fast" }
        ]
    }

    SelectionSetting {
        settingKey: "renderScale"
        label: "Transition Render Scale"
        description: "Lower scales render transitions at reduced resolution and upscale smoothly for higher FPS on integrated graphics."
        defaultValue: "1.0"
        options: [
            { label: "100% Native", value: "1.0" },
            { label: "75% Balanced", value: "0.75" },
            { label: "50% Performance", value: "0.5" }
        ]
    }

    SelectionSetting {
        id: studioColorModeSetting
        visible: root.hasAnyStudio()
        settingKey: "studioColorMode"
        label: "Studio Color Palette"
        description: "Keep original Skwd colors, follow your active DMS/Matugen theme, or customize per transition below."
        defaultValue: "original"
        options: [
            { label: "Original (Skwd Defaults)", value: "original" },
            { label: "Auto (DMS Theme)", value: "theme" },
            { label: "Custom Colors", value: "custom" }
        ]
    }

    CollapsibleSection {
        id: powerProfilesSection
        title: "Power & Performance Profiles"
        subtitle: "Automatically skip heavy wallpapers and switch to lightweight transitions on battery or power saver"
        iconName: "battery_saver"
        expanded: false

        Rectangle {
            width: parent.width
            implicitHeight: powerLiveCol.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.cardSurface
            border.width: 1
            border.color: Theme.outlineMedium

            Column {
                id: powerLiveCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.spacingM
                spacing: 4

                StyledText {
                    width: parent.width
                    text: "System: " + (root.hostHasBattery
                        ? ((root.hostOnBattery ? "On Battery " : "Plugged In ") + root.hostBatteryLevel + "%")
                        : "No battery detected (AC)")
                        + " · Profile: " + root.hostSystemPowerProfile
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    width: parent.width
                    text: "Active Plugin Profile: " + root.matchedPowerProfileName()
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.primary
                    wrapMode: Text.WordWrap
                }
            }
        }

        ToggleSetting {
            settingKey: "powerProfilesEnabled"
            label: "Enable Automatic Power Profiles"
            description: "Evaluates profiles top-to-bottom using live UPower/BatteryService and PowerProfileWatcher signals (zero polling)."
            defaultValue: true
        }

        SelectionSetting {
            settingKey: "powerProfileOverride"
            label: "Profile Selection"
            description: "Leave on Automatic to follow system power state, or force a profile manually."
            defaultValue: ""
            options: root.powerOverrideOptions()
        }

        ToggleSetting {
            settingKey: "powerRestoreWallpaperOnAC"
            label: "Restore Animated Wallpaper on AC Reconnect"
            description: "When returning to a profile that allows videos/scenes, restores the wallpaper that was skipped on battery (unless you manually picked another)."
            defaultValue: true
        }

        Flow {
            width: parent.width
            spacing: Theme.spacingS

            DCommon.DButton {
                text: "New Profile"
                iconName: "add"
                variant: "filled"
                onClicked: root.createNewPowerProfile()
            }

            DCommon.DButton {
                text: "Reset Default Profiles"
                iconName: "restart_alt"
                variant: "outlined"
                onClicked: root.persistPowerProfiles(root.defaultPowerProfiles())
            }
        }

        Repeater {
            model: root.powerProfilesList

            delegate: Rectangle {
                id: profCard
                required property var modelData
                required property int index
                readonly property bool isExpanded: root.powerExpandedId === String(modelData.id || "")

                width: parent ? parent.width : 400
                implicitHeight: profCol.implicitHeight + Theme.spacingS * 2
                radius: Math.max(6, Theme.cornerRadius - 2)
                color: isExpanded ? Theme.surfaceContainerHigh : Theme.surfaceContainer
                border.width: 1
                border.color: (modelData.enabled !== false) ? Theme.outlineMedium : Theme.surfaceContainerHighest

                Column {
                    id: profCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.spacingS
                    spacing: Theme.spacingS

                    Row {
                        width: parent.width
                        spacing: Theme.spacingXS

                        DCommon.DToggle {
                            anchors.verticalCenter: parent.verticalCenter
                            checked: profCard.modelData.enabled !== false
                            onToggled: checked => root.updatePowerProfileField(profCard.index, "enabled", checked)
                        }

                        Column {
                            width: Math.max(80, parent.width - 210)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            StyledText {
                                width: parent.width
                                text: String(profCard.modelData.name || profCard.modelData.id || "Profile")
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: Theme.surfaceText
                                elide: Text.ElideRight
                            }

                            StyledText {
                                width: parent.width
                                text: root.powerProfileSummary(profCard.modelData)
                                font.pixelSize: Math.max(10, Theme.fontSizeSmall - 1)
                                color: Theme.surfaceVariantText
                                elide: Text.ElideRight
                            }
                        }

                        DCommon.DActionButton {
                            iconName: "arrow_upward"
                            tooltipText: "Higher priority"
                            enabled: profCard.index > 0
                            onClicked: root.movePowerProfile(profCard.index, -1)
                        }

                        DCommon.DActionButton {
                            iconName: "arrow_downward"
                            tooltipText: "Lower priority"
                            enabled: profCard.index < root.powerProfilesList.length - 1
                            onClicked: root.movePowerProfile(profCard.index, 1)
                        }

                        DCommon.DActionButton {
                            iconName: profCard.isExpanded ? "expand_less" : "edit"
                            tooltipText: profCard.isExpanded ? "Collapse" : "Edit profile"
                            onClicked: root.powerExpandedId = profCard.isExpanded ? "" : String(profCard.modelData.id || "")
                        }
                    }

                    Column {
                        width: parent.width
                        visible: profCard.isExpanded
                        spacing: Theme.spacingS

                        DCommon.DTextField {
                            width: parent.width
                            text: String(profCard.modelData.name || "")
                            placeholderText: "Profile name"
                            onEditingFinished: root.updatePowerProfileField(profCard.index, "name", text.trim() || "Profile")
                        }

                        StyledText { width: parent.width; text: "Power Source Trigger"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        Flow {
                            width: parent.width; spacing: Theme.spacingXS
                            Repeater {
                                model: [{ label: "Any", value: "any" }, { label: "Plugged In (AC)", value: "ac" }, { label: "On Battery", value: "battery" }]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: String(profCard.modelData.matchPowerSource || "any") === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "matchPowerSource", modelData.value)
                                }
                            }
                        }

                        StyledText { width: parent.width; text: "System Power Profile Trigger"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        Flow {
                            width: parent.width; spacing: Theme.spacingXS
                            Repeater {
                                model: [
                                    { label: "Any", value: "any" },
                                    { label: "Power Saver", value: "power-saver" },
                                    { label: "Balanced", value: "balanced" },
                                    { label: "Performance", value: "performance" }
                                ]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: String(profCard.modelData.matchSystemProfile || "any") === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "matchSystemProfile", modelData.value)
                                }
                            }
                        }

                        StyledText { width: parent.width; text: "Battery Level Threshold"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        Flow {
                            width: parent.width; spacing: Theme.spacingXS
                            Repeater {
                                model: [
                                    { label: "Any %", value: 0 },
                                    { label: "≤ 80%", value: 80 },
                                    { label: "≤ 50%", value: 50 },
                                    { label: "≤ 30%", value: 30 },
                                    { label: "≤ 20%", value: 20 }
                                ]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: Number(profCard.modelData.matchMaxBatteryPct || 0) === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "matchMaxBatteryPct", modelData.value)
                                }
                            }
                        }

                        StyledText { width: parent.width; text: "Video Wallpapers"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        Flow {
                            width: parent.width; spacing: Theme.spacingXS
                            Repeater {
                                model: [
                                    { label: "Allow", value: "allow" },
                                    { label: "Static Poster", value: "static-poster" },
                                    { label: "Skip to Static", value: "skip" }
                                ]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: String(profCard.modelData.videoPolicy || "allow") === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "videoPolicy", modelData.value)
                                }
                            }
                        }

                        StyledText { width: parent.width; text: "Wallpaper Engine Scenes"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        Flow {
                            width: parent.width; spacing: Theme.spacingXS
                            Repeater {
                                model: [
                                    { label: "Allow", value: "allow" },
                                    { label: "Optimize Caps", value: "optimize" },
                                    { label: "Static Bridge (Stop)", value: "static-bridge" },
                                    { label: "Skip to Static", value: "skip" }
                                ]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: String(profCard.modelData.weScenePolicy || "allow") === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "weScenePolicy", modelData.value)
                                }
                            }
                        }

                        Column {
                            width: parent.width
                            visible: String(profCard.modelData.weScenePolicy || "allow") === "optimize"
                            spacing: Theme.spacingXS

                            StyledText { width: parent.width; text: "WE Optimize Caps (Max Res / FPS / Idle)"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                            Flow {
                                width: parent.width; spacing: Theme.spacingXS
                                Repeater {
                                    model: [{ label: "720p", value: 1280 }, { label: "1080p", value: 1920 }]
                                    delegate: DCommon.DButton {
                                        required property var modelData
                                        text: modelData.label
                                        variant: Number(profCard.modelData.sceneMaxDimension || 0) === modelData.value ? "filled" : "outlined"
                                        buttonHeight: 24; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                        onClicked: root.updatePowerProfileField(profCard.index, "sceneMaxDimension", modelData.value)
                                    }
                                }
                                Repeater {
                                    model: [{ label: "15 FPS", value: 15 }, { label: "24 FPS", value: 24 }, { label: "30 FPS", value: 30 }]
                                    delegate: DCommon.DButton {
                                        required property var modelData
                                        text: modelData.label
                                        variant: Number(profCard.modelData.sceneMaxFps || 0) === modelData.value ? "filled" : "outlined"
                                        buttonHeight: 24; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                        onClicked: root.updatePowerProfileField(profCard.index, "sceneMaxFps", modelData.value)
                                    }
                                }
                            }
                            DCommon.DToggle {
                                width: parent.width
                                text: "Disable particles in Optimize mode"
                                checked: !!profCard.modelData.sceneDisableParticles
                                onToggled: checked => root.updatePowerProfileField(profCard.index, "sceneDisableParticles", checked)
                            }
                        }

                        StyledText { width: parent.width; text: "Transitions"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        Flow {
                            width: parent.width; spacing: Theme.spacingXS
                            Repeater {
                                model: [
                                    { label: "Normal", value: "normal" },
                                    { label: "Light Crossfade (Drawing Fallback)", value: "drawing-fallback" },
                                    { label: "Disabled (Instant)", value: "none" }
                                ]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: String(profCard.modelData.transitionMode || "normal") === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "transitionMode", modelData.value)
                                }
                            }
                        }

                        StyledText { width: parent.width; text: "Quality & Render Scale"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        Flow {
                            width: parent.width; spacing: Theme.spacingXS
                            Repeater {
                                model: [
                                    { label: "Inherit", value: "inherit" },
                                    { label: "Balanced", value: "balanced" },
                                    { label: "Performance", value: "performance" }
                                ]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: String(profCard.modelData.qualityOverride || "inherit") === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "qualityOverride", modelData.value)
                                }
                            }
                            Repeater {
                                model: [{ label: "Inherit Scale", value: 0 }, { label: "0.5x", value: 0.5 }, { label: "0.75x", value: 0.75 }, { label: "1.0x", value: 1.0 }]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: Number(profCard.modelData.renderScaleOverride || 0) === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "renderScaleOverride", modelData.value)
                                }
                            }
                        }

                        DCommon.DToggle {
                            width: parent.width
                            text: "Pause AI Auto-Preparation (dms-draw-prep)"
                            checked: !!profCard.modelData.disableAutoPrepAI
                            onToggled: checked => root.updatePowerProfileField(profCard.index, "disableAutoPrepAI", checked)
                        }

                        StyledText { width: parent.width; text: "Idle Overlay Surface"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        Flow {
                            width: parent.width; spacing: Theme.spacingXS
                            Repeater {
                                model: [
                                    { label: "Inherit", value: "inherit" },
                                    { label: "Always Unmap", value: "always-unmap" },
                                    { label: "Unmap Animated", value: "unmap-on-animated" },
                                    { label: "Mapped", value: "mapped" }
                                ]
                                delegate: DCommon.DButton {
                                    required property var modelData
                                    text: modelData.label
                                    variant: String(profCard.modelData.idleOverlayOverride || "inherit") === modelData.value ? "filled" : "outlined"
                                    buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                    onClicked: root.updatePowerProfileField(profCard.index, "idleOverlayOverride", modelData.value)
                                }
                            }
                        }

                        Flow {
                            width: parent.width
                            spacing: Theme.spacingS

                            DCommon.DButton {
                                text: "Duplicate"
                                iconName: "content_copy"
                                variant: "tonal"
                                buttonHeight: 26
                                onClicked: root.duplicatePowerProfile(profCard.index)
                            }

                            DCommon.DButton {
                                text: "Delete"
                                iconName: "delete"
                                variant: "tonal"
                                danger: true
                                buttonHeight: 26
                                enabled: root.powerProfilesList.length > 1
                                onClicked: root.deletePowerProfile(profCard.index)
                            }
                        }
                    }
                }
            }
        }
    }

    component CollapsibleSection: Rectangle {
        id: sectionRoot
        required property string title
        property string subtitle: ""
        property string iconName: "tune"
        property bool expanded: false
        default property alias sectionContent: bodyCol.data

        width: parent ? parent.width : 400
        implicitHeight: headerRow.height + Theme.spacingM * 2 + (expanded ? bodyCol.implicitHeight + Theme.spacingM : 0)
        radius: Theme.cornerRadius
        color: Theme.cardSurface
        border.width: 1
        border.color: Theme.outlineMedium

        function loadValue() {
            function loadTree(node) {
                if (!node || !node.children)
                    return;
                for (let i = 0; i < node.children.length; i++) {
                    const child = node.children[i];
                    if (!child)
                        continue;
                    if (typeof child.loadValue === "function") {
                        child.loadValue();
                    } else if (child.children && child.children.length > 0) {
                        loadTree(child);
                    }
                }
            }
            loadTree(bodyCol);
        }

        MouseArea {
            id: headerArea
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: headerRow.height + Theme.spacingM * 2
            cursorShape: Qt.PointingHandCursor
            onClicked: sectionRoot.expanded = !sectionRoot.expanded
        }

        Row {
            id: headerRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.spacingM
            spacing: Theme.spacingS

            DCommon.DIcon {
                name: sectionRoot.iconName
                size: 20
                color: Theme.primary
                anchors.verticalCenter: parent.verticalCenter
            }

            Column {
                width: parent.width - 56
                spacing: 2
                anchors.verticalCenter: parent.verticalCenter

                StyledText {
                    width: parent.width
                    text: sectionRoot.title
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.Bold
                    color: Theme.surfaceText
                }

                StyledText {
                    width: parent.width
                    visible: sectionRoot.subtitle !== ""
                    text: sectionRoot.subtitle
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    elide: Text.ElideRight
                }
            }

            DCommon.DIcon {
                name: sectionRoot.expanded ? "expand_less" : "expand_more"
                size: 22
                color: Theme.surfaceVariantText
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Column {
            id: bodyCol
            visible: sectionRoot.expanded
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: headerArea.bottom
            anchors.margins: Theme.spacingM
            anchors.topMargin: 0
            spacing: Theme.spacingM
        }
    }

    CollapsibleSection {
        visible: root.hasEffect("photo-cutout")
        title: "Photo Cutout (Studio)"
        subtitle: "Scallop lobes, monochrome phase & cutout colors"
        iconName: "content_cut"

        SliderSetting {
            settingKey: "cutoutLobes"
            label: "Scallop Lobes"
            description: "Number of lobes around the cutout silhouette."
            defaultValue: 12
            minimum: 4
            maximum: 20
            unit: "lobes"
            leftIcon: "flare"
        }

        ToggleSetting {
            settingKey: "cutoutMonochrome"
            label: "Monochrome Phase"
            description: "Passes the cutout through a high-contrast monochrome stage before revealing color."
            defaultValue: true
        }

        StyledText {
            visible: studioColorModeSetting.value !== "custom"
            width: parent.width
            text: "Set 'Studio Color Palette' above to Custom Colors to edit Photo Cutout colors."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "cutoutBgColor"
            label: "Backdrop Color"
            description: "Paper frame shown behind the scalloped cutout."
            defaultValue: "#f1ebd8"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "cutoutAccent1Color"
            label: "Right Panel Color"
            description: "First accent stripe sliding in from the right."
            defaultValue: "#b9c8ff"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "cutoutAccent2Color"
            label: "Bottom Panel Color"
            description: "Second accent stripe rising from the bottom."
            defaultValue: "#ff542e"
        }
    }

    CollapsibleSection {
        visible: root.hasEffect("slat-turn")
        title: "Spinning Slats 3D (Studio)"
        subtitle: "Slat count & 3D edge/backdrop colors"
        iconName: "view_column"

        SliderSetting {
            settingKey: "slatCount"
            label: "Slat Count"
            description: "Number of rotating 3D vertical slats across the screen."
            defaultValue: 12
            minimum: 4
            maximum: 32
            unit: "slats"
            leftIcon: "view_column"
        }

        StyledText {
            visible: studioColorModeSetting.value !== "custom"
            width: parent.width
            text: "Set 'Studio Color Palette' above to Custom Colors to edit Spinning Slats colors."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "slatBgColor"
            label: "Studio Backdrop Color"
            description: "Background color visible behind rotating 3D slats."
            defaultValue: "#e9e5dd"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "slatEdgeColor"
            label: "Slat Edge Material Color"
            description: "Color of the lit 3D sides while slats rotate."
            defaultValue: "#e9e4d8"
        }
    }

    CollapsibleSection {
        visible: root.hasEffect("crop-relay")
        title: "Crop Relay (Studio)"
        subtitle: "Sliding band zoom & seam divider color"
        iconName: "crop"

        SliderSetting {
            settingKey: "relayZoom"
            label: "Sliding Band Zoom"
            description: "Magnification of the horizontal crop relay window."
            defaultValue: 122
            minimum: 100
            maximum: 150
            unit: "%"
            leftIcon: "zoom_in"
        }

        StyledText {
            visible: studioColorModeSetting.value !== "custom"
            width: parent.width
            text: "Set 'Studio Color Palette' above to Custom Colors to edit Seam Color."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "relaySeamColor"
            label: "Divider Seam Color"
            description: "Color of the thin vertical split line."
            defaultValue: "#f1ebd8"
        }
    }

    CollapsibleSection {
        visible: root.hasEffect("sunlit-arcade")
        title: "Sunlit Arcade 3D (Studio)"
        subtitle: "3D architectural palette (sky, floor, columns & stone)"
        iconName: "account_balance"

        StyledText {
            visible: studioColorModeSetting.value !== "custom"
            width: parent.width
            text: "Set 'Studio Color Palette' above to Custom Colors to override arcade colors (Auto follows your DMS Theme)."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "arcadeBgColor"
            label: "Sky / Backdrop Color"
            description: "Ambient background behind the arcade."
            defaultValue: "#0c1015"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "arcadeFloorColor"
            label: "Floor Color"
            description: "Reflective floor plane pigment."
            defaultValue: "#1f252c"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "arcadeColumnColor"
            label: "Columns & Cornice Color"
            description: "Primary architectural column surfaces."
            defaultValue: "#b5bfcb"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "arcadeStoneColor"
            label: "Capitals & Dentils Color"
            description: "Trim bases, capitals, and dentil details."
            defaultValue: "#46494e"
        }
    }

    CollapsibleSection {
        visible: root.hasEffect("paper-heart")
        title: "Framed Paper Heart (Studio)"
        subtitle: "Heart fill, paper border, ink frame & background wash"
        iconName: "favorite"

        StyledText {
            visible: studioColorModeSetting.value !== "custom"
            width: parent.width
            text: "Set 'Studio Color Palette' above to Custom Colors to edit Paper Heart colors."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "heartFillColor"
            label: "Heart Fill Color"
            description: "Initial cutout color before the new wallpaper prints inside."
            defaultValue: "#e94b42"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "heartBorderColor"
            label: "Paper Border Color"
            description: "Accent border while the heart rises as paper."
            defaultValue: "#ffbeb3"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "heartFrameColor"
            label: "Print Frame Color"
            description: "Matting outline shown when the photo prints into the heart."
            defaultValue: "#f1ebd8"
        }

        ColorSetting {
            visible: studioColorModeSetting.value === "custom"
            settingKey: "heartWashColor"
            label: "Backdrop Wash Color"
            description: "Tint overlaid onto the outgoing wallpaper."
            defaultValue: "#1b1824"
        }
    }

    CollapsibleSection {
        visible: root.hasColorStandard()
        title: "Standard Transitions Style"
        subtitle: "Tint / fade color for Ink Splash, Inkwell Drop, Circle Crop, Puzzle Flip & Fade Color"
        iconName: "palette"

        SelectionSetting {
            id: standardColorModeSetting
            settingKey: "standardColorMode"
            label: "Standard Tint Mode"
            description: "Use original shader defaults, adapt to your DMS Theme, or pick a custom tint color."
            defaultValue: "original"
            options: [
                { label: "Original (Defaults)", value: "original" },
                { label: "Auto (DMS Theme)", value: "theme" },
                { label: "Custom Color", value: "custom" }
            ]
        }

        ColorSetting {
            visible: standardColorModeSetting.value === "custom"
            settingKey: "standardTintColor"
            label: "Tint / Backdrop Color"
            description: "Used for Fade Color, Circle Crop backdrop, Puzzle Flip divider, and Ink accent."
            defaultValue: "#000000"
        }
    }

    CollapsibleSection {
        visible: root.hasAnySandSelected()
        title: "Sand 3D"
        subtitle: "Particle grain density for all 9 Sand 3D transitions"
        iconName: "grain"

        SelectionSetting {
            settingKey: "sandDensity"
            label: "Particle Density"
            description: "Higher density renders finer sand grains using more GPU particle layers."
            defaultValue: "medium"
            options: [
                { label: "Low (28k)", value: "low" },
                { label: "Medium (63k)", value: "medium" },
                { label: "High (112k)", value: "high" }
            ]
        }
    }

    CollapsibleSection {
        visible: root.hasEffect("cosmic-vortex")
        title: "Cosmic Vortex"
        subtitle: "Gravitational twist, chromatic split & nebula glow colors"
        iconName: "cyclone"

        SliderSetting {
            settingKey: "vortexTwist"
            label: "Twist Strength"
            description: "Angular swirl intensity around the singularity."
            defaultValue: 8
            minimum: 2
            maximum: 16
            unit: "x"
            leftIcon: "cyclone"
        }

        SliderSetting {
            settingKey: "vortexChromatic"
            label: "Chromatic Dispersion"
            description: "RGB prismatic split around the shockwave."
            defaultValue: 100
            minimum: 0
            maximum: 200
            unit: "%"
            leftIcon: "lens_blur"
        }

        SelectionSetting {
            id: vortexColorModeSetting
            settingKey: "vortexColorMode"
            label: "Glow Color Mode"
            description: "Palette used for the accretion ring and cosmic shockwave."
            defaultValue: "original"
            options: [
                { label: "Original (Violet -> Cyan)", value: "original" },
                { label: "Auto (DMS Theme)", value: "theme" },
                { label: "Custom Colors", value: "custom" }
            ]
        }

        ColorSetting {
            visible: vortexColorModeSetting.value === "custom"
            settingKey: "vortexGlowPrimary"
            label: "Primary Glow Color"
            description: "Initial accretion ring color."
            defaultValue: "#8c33ff"
        }

        ColorSetting {
            visible: vortexColorModeSetting.value === "custom"
            settingKey: "vortexGlowSecondary"
            label: "Secondary Glow Color"
            description: "Final shockwave tint as the horizon expands."
            defaultValue: "#1ad9ff"
        }
    }

    CollapsibleSection {
        visible: root.hasEffect("glitch")
        title: "Digital Glitch"
        subtitle: "Slice displacement, chromatic split & scanline density"
        iconName: "bolt"

        SliderSetting {
            settingKey: "glitchScale"
            label: "Glitch Displacement"
            description: "Horizontal slice jitter magnitude."
            defaultValue: 100
            minimum: 25
            maximum: 200
            unit: "%"
            leftIcon: "graphic_eq"
        }

        SliderSetting {
            settingKey: "glitchChromatic"
            label: "Chromatic Aberration"
            description: "RGB horizontal channel separation."
            defaultValue: 100
            minimum: 0
            maximum: 200
            unit: "%"
            leftIcon: "tune"
        }

        SliderSetting {
            settingKey: "glitchRows"
            label: "Scanline Slice Bands"
            description: "Number of horizontal glitch bands across the screen."
            defaultValue: 36
            minimum: 12
            maximum: 72
            unit: "rows"
            leftIcon: "view_stream"
        }
    }

    CollapsibleSection {
        visible: root.hasEffect("drawing") || autoProcessSetting.value
        title: "Drawing Reveal & AI Engine"
        subtitle: "Ink/paper style, reveal wave, ONNX models & wallpaper cache"
        iconName: "brush"

        StyledText {
            width: parent.width
            text: "Drawing Appearance (Real-Time GPU)"
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Bold
            color: Theme.surfaceText
        }

        SliderSetting {
            settingKey: "drawingDurationMs"
            label: "Drawing Duration"
            description: "Total duration of sketch strokes and final reveal."
            defaultValue: 4500
            minimum: 2000
            maximum: 12000
            unit: "ms"
            leftIcon: "brush"
        }

        SliderSetting {
            settingKey: "drawingSketchRatio"
            label: "Sketch vs Reveal Split"
            description: "Percentage of duration spent drawing strokes before the final reveal begins."
            defaultValue: 64
            minimum: 40
            maximum: 85
            unit: "%"
            leftIcon: "timeline"
        }

        SelectionSetting {
            id: inkStyleSetting
            settingKey: "drawingInkStyle"
            label: "Ink Style"
            description: "Choose plain pigment or animated rainbow spectrum with wet-ink darkening."
            defaultValue: "plain"
            options: [
                { label: "Plain Ink", value: "plain" },
                { label: "Rainbow Spectrum", value: "rainbow" }
            ]
        }

        SliderSetting {
            visible: inkStyleSetting.value === "rainbow"
            settingKey: "drawingRainbowSpeed"
            label: "Rainbow Drift Speed"
            description: "How fast rainbow ink hues shift along strokes during the animation."
            defaultValue: 100
            minimum: 0
            maximum: 300
            unit: "%"
            leftIcon: "palette"
        }

        SliderSetting {
            settingKey: "drawingInkIntensity"
            label: "Ink Intensity"
            description: "Multiplier for lineart stroke contrast and opacity."
            defaultValue: 100
            minimum: 50
            maximum: 200
            unit: "%"
            leftIcon: "contrast"
        }

        SliderSetting {
            settingKey: "drawingDryMs"
            label: "Wet Ink Drying Time"
            description: "How long newly drawn strokes stay darker and wet behind the pen tip."
            defaultValue: 400
            minimum: 0
            maximum: 1500
            unit: "ms"
            leftIcon: "water_drop"
        }

        SelectionSetting {
            id: paperModeSetting
            settingKey: "drawingPaperMode"
            label: "Paper & Ink Theme"
            description: "Use custom colors, follow your active DMS/Matugen theme, or pick a sketchbook preset."
            defaultValue: "custom"
            options: [
                { label: "Custom Colors", value: "custom" },
                { label: "Auto (DMS Theme)", value: "theme" },
                { label: "Light Sketchbook", value: "light" },
                { label: "Dark Sketchbook", value: "dark" }
            ]
        }

        ColorSetting {
            visible: paperModeSetting.value === "custom"
            settingKey: "drawingPaperColor"
            label: "Paper Color"
            description: "Background sketchbook tone shown while strokes are drawn."
            defaultValue: "#f2ece0"
        }

        ColorSetting {
            visible: paperModeSetting.value === "custom" && inkStyleSetting.value === "plain"
            settingKey: "drawingInkColor"
            label: "Ink Color"
            description: "Stroke pigment color in Plain Ink mode."
            defaultValue: "#1a1a1a"
        }

        SliderSetting {
            settingKey: "drawingPaperGrain"
            label: "Paper Grain Texture"
            description: "Adds subtle sketchbook paper fiber noise to the drawing surface."
            defaultValue: 0
            minimum: 0
            maximum: 100
            unit: "%"
            leftIcon: "texture"
        }

        SelectionSetting {
            id: revealStyleSetting
            settingKey: "drawingRevealStyle"
            label: "Reveal Wave Style"
            description: "Transition effect that expands from focus once sketching completes."
            defaultValue: "liquid"
            options: [
                { label: "Liquid Glass (Refraction + Chromatic Rim)", value: "liquid" },
                { label: "Clean Bloom (Smooth Organic Wave)", value: "bloom" },
                { label: "Watercolor Wash (FBM Bleed)", value: "watercolor" }
            ]
        }

        SliderSetting {
            visible: revealStyleSetting.value === "liquid"
            settingKey: "drawingRefraction"
            label: "Liquid Refraction Strength"
            description: "Scales glass UV distortion, RGB chromatic split, and specular highlight."
            defaultValue: 100
            minimum: 0
            maximum: 200
            unit: "%"
            leftIcon: "blur_on"
        }

        SliderSetting {
            visible: revealStyleSetting.value === "liquid" || revealStyleSetting.value === "bloom"
            settingKey: "drawingLobes"
            label: "Wave Organic Lobes"
            description: "Number of sinusoidal petals on the expanding reveal boundary (0 = circle)."
            defaultValue: 3
            minimum: 0
            maximum: 8
            unit: "lobes"
            leftIcon: "waves"
        }

        SelectionSetting {
            settingKey: "drawingFocusMode"
            label: "Reveal Focus Origin"
            description: "Where the final reveal wave originates."
            defaultValue: "ai"
            options: [
                { label: "AI Subject / Eyes (Cached Focus)", value: "ai" },
                { label: "Screen Center", value: "center" },
                { label: "Random Point", value: "random" }
            ]
        }

        SelectionSetting {
            settingKey: "drawingFallback"
            label: "Uncached Fallback"
            description: "Transition used immediately when a newly selected wallpaper is not yet prepared."
            defaultValue: "crossfade"
            options: [
                { label: "Crossfade", value: "crossfade" },
                { label: "Slat Turn", value: "slat-turn" },
                { label: "Instant Cut", value: "none" }
            ]
        }

        StyledText {
            width: parent.width
            text: "AI Engine & Generation Options"
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Bold
            color: Theme.surfaceText
        }

        SelectionSetting {
            id: profileSetting
            settingKey: "drawingModelProfile"
            label: "AI Model Profile"
            description: "Full uses all 7 ONNX models for subject-aware focus and ordering; Lite uses only lineart.onnx (~4x faster)."
            defaultValue: "full"
            options: [
                { label: "Full (7 ONNX Models)", value: "full" },
                { label: "Lite (Lineart Only - Fast)", value: "lite" }
            ]
        }

        SelectionSetting {
            id: deviceSetting
            settingKey: "drawingDevice"
            label: "Compute Device"
            description: "Hardware backend used by dms-draw-prep for ONNX inference."
            defaultValue: "auto"
            options: [
                { label: "Auto (CUDA -> WebGPU -> CPU)", value: "auto" },
                { label: "CUDA", value: "cuda" },
                { label: "WebGPU", value: "webgpu" },
                { label: "CPU", value: "cpu" }
            ]
        }

        SelectionSetting {
            id: choreographySetting
            visible: profileSetting.value === "full"
            settingKey: "drawingChoreography"
            label: "Stroke Choreography (Regenerates Cache)"
            description: "Order in which subject and background strokes are scheduled."
            defaultValue: "subject-first"
            options: [
                { label: "Subject -> Background (Default)", value: "subject-first" },
                { label: "Background -> Subject", value: "background-first" },
                { label: "Simultaneous", value: "simultaneous" }
            ]
        }

        SliderSetting {
            id: penCountSetting
            settingKey: "drawingPenCount"
            label: "Simultaneous Pens (Regenerates Cache)"
            description: "Parallel drawing paths active at once (1 = single hand, 5 = Skwd default, 12 = fast fill)."
            defaultValue: 5
            minimum: 1
            maximum: 12
            unit: "pens"
            leftIcon: "edit"
        }

        SelectionSetting {
            id: detailSetting
            settingKey: "drawingDetailLevel"
            label: "Stroke Detail Level (Regenerates Cache)"
            description: "Controls maximum traced strokes and contour simplification."
            defaultValue: "full"
            options: [
                { label: "Full (7000 strokes)", value: "full" },
                { label: "Balanced (4000 strokes)", value: "balanced" },
                { label: "Minimal (1500 strokes)", value: "minimal" }
            ]
        }

        Rectangle {
            width: parent.width
            implicitHeight: modelsCardCol.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.cardSurface
            border.width: 1
            border.color: Theme.outlineMedium

            Column {
                id: modelsCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.spacingM
                spacing: Theme.spacingS

                StyledText {
                    width: parent.width
                    text: root.packReady
                          ? ("Model Pack: Ready (" + (root.packSource === "system" ? "System /usr/share/skwd-deck" : "Local") + ")")
                          : "Model Pack: Missing (~565 MB required for AI drawing prep)"
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    color: root.packReady ? Theme.surfaceText : Theme.error
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    width: parent.width
                    visible: root.packError !== "" && !root.packReady
                    text: root.packError
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    wrapMode: Text.WordWrap
                }

                DCommon.M3WaveProgress {
                    width: parent.width
                    height: Theme.spacingM
                    visible: root.packBusy
                    value: root.packProgress
                    isPlaying: root.packBusy
                }

                StyledText {
                    width: parent.width
                    visible: root.packBusy || root.packStageText !== ""
                    text: root.packStageText
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    wrapMode: Text.WordWrap
                }

                Flow {
                    width: parent.width
                    spacing: Theme.spacingS

                    DCommon.DButton {
                        text: root.packReady ? "Verify Models" : "Download Models"
                        iconName: root.packReady ? "verified" : "download"
                        enabled: !root.packBusy && !root.workBusy
                        onClicked: {
                            root.packBusy = true;
                            root.packProgress = 0.0;
                            root.packStageText = "Checking model pack...";
                            fetchProc.command = [root.prepBin, "fetch-models", "--lock", root.lockFile];
                            fetchProc.running = true;
                        }
                    }

                    DCommon.DButton {
                        text: "Cancel"
                        iconName: "stop"
                        variant: "tonal"
                        danger: true
                        visible: root.packBusy
                        onClicked: {
                            fetchProc.running = false;
                            root.packBusy = false;
                            root.packStageText = "Download cancelled";
                        }
                    }
                }
            }
        }

        StyledText {
            width: parent.width
            text: "Wallpaper Preparation & Cache"
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Bold
            color: Theme.surfaceText
        }

        ToggleSetting {
            id: autoProcessSetting
            settingKey: "autoProcessAI"
            label: "Auto-Prepare New Wallpapers"
            description: "Prepares uncached wallpapers in the background when switched to."
            defaultValue: false
        }

        StringSetting {
            id: folderSetting
            settingKey: "wallpapersFolder"
            label: "Wallpapers Folder"
            description: "Directory scanned by Prepare Folder (falls back to Download Folder or active wallpaper directory when empty)."
            placeholder: "~/Pictures/Wallpapers"
            defaultValue: ""
            onValueChanged: {
                root.refreshStatus();
                root.invalidateVideoOptStatus();
            }
        }

        Rectangle {
            width: parent.width
            implicitHeight: cacheCardCol.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.cardSurface
            border.width: 1
            border.color: Theme.outlineMedium

            Column {
                id: cacheCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.spacingM
                spacing: Theme.spacingS

                Row {
                    width: parent.width
                    spacing: Theme.spacingS

                    Column {
                        width: parent.width - refreshCacheBtn.width - Theme.spacingS
                        spacing: 2

                        StyledText {
                            width: parent.width
                            text: {
                                let line = "Cache: " + root.cachedEntries + " prepared · " + root.formatSize(root.cacheBytes);
                                if (root.folderImages >= 0) {
                                    if (!root.folderExists) {
                                        line = "Folder not found — update Wallpapers Folder above (or leave it empty to auto-detect)";
                                    } else if (root.folderCached >= 0 && root.folderPending >= 0) {
                                        line += " · Folder: " + root.folderImages + " images (" + root.folderCached + " cached, " + root.folderPending + " new)";
                                    } else {
                                        line += " · " + root.folderImages + " images in folder";
                                    }
                                }
                                return line;
                            }
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Medium
                            color: (root.folderImages >= 0 && !root.folderExists) ? Theme.error : Theme.surfaceText
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            width: parent.width
                            text: "Folder: " + root.resolvedFolder()
                            font.pixelSize: Theme.fontSizeSmall - 1
                            color: Theme.surfaceVariantText
                            elide: Text.ElideMiddle
                        }
                    }

                    DCommon.DActionButton {
                        id: refreshCacheBtn
                        iconName: "refresh"
                        tooltipText: "Re-scan folder and cache"
                        enabled: !root.workBusy && !statusProc.running
                        onClicked: root.refreshStatus()
                    }
                }

                StyledText {
                    width: parent.width
                    text: "Current: " + (root.activeCurrentFile ? root.baseName(root.activeCurrentFile) : "none detected")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    wrapMode: Text.WordWrap
                }

                DCommon.M3WaveProgress {
                    width: parent.width
                    height: Theme.spacingM
                    visible: root.workBusy
                    value: root.workProgress
                    isPlaying: root.workBusy
                }

                StyledText {
                    width: parent.width
                    visible: root.workBusy || root.workStageText !== ""
                    text: root.workStageText
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    wrapMode: Text.WordWrap
                }

                Flow {
                    width: parent.width
                    spacing: Theme.spacingS

                    DCommon.DButton {
                        text: "Select Image(s)..."
                        iconName: "photo_library"
                        enabled: !root.workBusy && !root.packBusy && root.packReady
                        onClicked: root.openImagePicker()
                    }

                    DCommon.DButton {
                        text: "Prepare Current"
                        iconName: "image"
                        enabled: !root.workBusy && !root.packBusy && root.packReady && root.activeCurrentFile !== ""
                        onClicked: {
                            const wp = root.activeCurrentFile;
                            if (!wp) return;
                            root.workBusy = true;
                            root.workProgress = 0.0;
                            root.workStageText = "Preparing " + root.baseName(wp) + "...";
                            const cmd = [root.prepBin, "prep", "--force", "--input", wp];
                            root.appendPrepOptionArgs(cmd);
                            workProc.command = cmd;
                            workProc.running = true;
                        }
                    }

                    DCommon.DButton {
                        text: root.folderPending > 0 ? ("Prepare New (" + root.folderPending + ")") : "Prepare Folder"
                        iconName: "folder_open"
                        enabled: !root.workBusy && !root.packBusy && root.packReady && root.resolvedFolder() !== "" && root.folderExists
                        onClicked: {
                            const dir = root.resolvedFolder();
                            if (!dir) return;
                            root.workBusy = true;
                            root.workProgress = 0.0;
                            root.workStageText = "Scanning folder...";
                            const cmd = [root.prepBin, "batch", "--folder", dir];
                            root.appendPrepOptionArgs(cmd);
                            workProc.command = cmd;
                            workProc.running = true;
                        }
                    }

                    DCommon.DButton {
                        text: "Cancel"
                        iconName: "stop"
                        variant: "tonal"
                        danger: true
                        visible: root.workBusy
                        onClicked: {
                            workProc.running = false;
                            root.workBusy = false;
                            root.workStageText = "Preparation cancelled";
                        }
                    }

                    DCommon.DButton {
                        text: "Clear Cache"
                        iconName: "delete"
                        variant: "tonal"
                        danger: true
                        enabled: !root.workBusy && !clearProc.running && root.cachedEntries > 0
                        onClicked: {
                            clearProc.command = [root.prepBin, "clear-cache"];
                            clearProc.running = true;
                        }
                    }
                }
            }
        }
    }

    component CopyableCommandRow: Rectangle {
        id: cmdRow

        required property string label
        required property string command

        width: parent ? parent.width : 400
        implicitHeight: cmdInnerRow.implicitHeight + Theme.spacingS * 2
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh
        border.width: 1
        border.color: Theme.outlineMedium

        Row {
            id: cmdInnerRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.spacingS
            spacing: Theme.spacingS

            Column {
                width: Math.max(80, parent.width - copyCmdBtn.width - Theme.spacingS)
                spacing: 2

                StyledText {
                    width: parent.width
                    text: cmdRow.label
                    font.pixelSize: Theme.fontSizeSmall - 1
                    font.weight: Font.Medium
                    color: Theme.surfaceVariantText
                }

                StyledText {
                    width: parent.width
                    text: cmdRow.command
                    font.family: "monospace"
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceText
                    wrapMode: Text.WrapAnywhere
                }
            }

            DCommon.DActionButton {
                id: copyCmdBtn
                anchors.verticalCenter: parent.verticalCenter
                iconName: "content_copy"
                tooltipText: "Copy command"
                onClicked: root.copyToClipboard(cmdRow.command, cmdRow.label)
            }
        }
    }

    component SecretSetting: Column {
        id: secretRoot

        required property string settingKey
        required property string label
        property string description: ""
        property string linkUrl: ""
        property string placeholder: ""
        property string defaultValue: ""
        property string value: defaultValue
        property bool isInitialized: false

        width: parent ? parent.width : 400
        spacing: Theme.spacingS

        function loadValue() {
            if (!root.pluginService)
                return;
            const loadedValue = root.loadValue(settingKey, defaultValue);
            if (secretField.inputFocused && isInitialized)
                return;
            value = loadedValue;
            secretField.text = loadedValue;
            isInitialized = true;
        }

        function commit() {
            if (!isInitialized)
                return;
            if (secretField.text === value)
                return;
            value = secretField.text;
            root.saveValue(settingKey, value);
        }

        Component.onCompleted: Qt.callLater(loadValue)

        StyledText {
            text: secretRoot.label
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            color: Theme.surfaceText
        }

        StyledText {
            width: parent.width
            visible: secretRoot.description !== ""
            text: secretRoot.description
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        Flow {
            width: parent.width
            spacing: Theme.spacingXS
            visible: secretRoot.linkUrl !== ""

            DCommon.DButton {
                text: "Open Key Page"
                iconName: "open_in_new"
                variant: "tonal"
                buttonHeight: 28
                horizontalPadding: Theme.spacingS
                onClicked: root.openExternalUrl(secretRoot.linkUrl)
            }

            DCommon.DButton {
                text: "Copy Link"
                iconName: "content_copy"
                variant: "outlined"
                buttonHeight: 28
                horizontalPadding: Theme.spacingS
                onClicked: root.copyToClipboard(secretRoot.linkUrl, secretRoot.label + " URL")
            }
        }

        DCommon.DTextField {
            id: secretField
            width: parent.width
            placeholderText: secretRoot.placeholder
            echoMode: TextInput.Password
            showPasswordToggle: true
            onEditingFinished: secretRoot.commit()
            onFocusStateChanged: hasFocus => {
                if (!hasFocus)
                    secretRoot.commit();
            }
        }
    }

    CollapsibleSection {
        title: "Wallpaper Downloader"
        subtitle: "Browse and download images & MP4 videos (Wallhaven, Bing, Unsplash, Pexels, Pixabay)"
        iconName: "cloud_download"
        expanded: false

        StyledText {
            width: parent.width
            text: "Open from DankDash / Dank Island Wallpapers (download button or Ctrl+D), from the button below, or via: dms ipc call skwdDownloader toggle"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        DCommon.DButton {
            text: "Open Wallpaper Downloader"
            iconName: "download"
            variant: "filled"
            onClicked: root.saveValue("downloaderOpenNonce", Date.now())
        }

        ToggleSetting {
            settingKey: "downloaderDashHook"
            label: "Integrate in DankDash / Dank Island Wallpapers"
            description: "Injects Download (Ctrl+D) and Skwd Transitions Settings (Ctrl+S) buttons and shortcuts into DankDash / Dank Island's Wallpapers footer without modifying DMS files."
            defaultValue: true
        }

        SelectionSetting {
            settingKey: "downloaderIdleUnloadMin"
            label: "Unload Downloader After Idle"
            description: "Keeps the downloader UI and thumbnails warm briefly after closing, then unloads it to free RAM. Search text and filters are saved automatically."
            defaultValue: "5"
            options: [
                { label: "Immediately on close", value: "0" },
                { label: "1 minute", value: "1" },
                { label: "3 minutes", value: "3" },
                { label: "5 minutes (Default)", value: "5" },
                { label: "10 minutes", value: "10" },
                { label: "15 minutes", value: "15" },
                { label: "30 minutes", value: "30" },
                { label: "Never (Keep in memory)", value: "-1" }
            ]
        }

        StringSetting {
            id: downloadFolderSetting
            settingKey: "downloadFolder"
            label: "Download Folder"
            description: "Where downloaded images and videos are saved (defaults to Wallpapers Folder when empty)."
            placeholder: "~/Pictures/Wallpapers"
            defaultValue: ""
            onValueChanged: {
                root.refreshStatus();
                root.invalidateVideoOptStatus();
            }
        }

        SelectionSetting {
            settingKey: "bingMarket"
            label: "Bing Daily Region"
            description: "Market code used for Bing Daily 4K wallpapers."
            defaultValue: "en-US"
            options: [
                { label: "English (US)", value: "en-US" },
                { label: "Spanish (Spain)", value: "es-ES" },
                { label: "Spanish (Mexico)", value: "es-MX" },
                { label: "Japanese (Japan)", value: "ja-JP" },
                { label: "German (Germany)", value: "de-DE" },
                { label: "French (France)", value: "fr-FR" },
                { label: "English (UK)", value: "en-GB" },
                { label: "Chinese (China)", value: "zh-CN" }
            ]
        }

        SecretSetting {
            settingKey: "wallhavenApiKey"
            label: "Wallhaven API Key (optional)"
            description: "Needed only for NSFW results and private collections (wallhaven.cc/settings/account)."
            linkUrl: "https://wallhaven.cc/settings/account"
            placeholder: "Optional API key"
            defaultValue: ""
        }

        StringSetting {
            settingKey: "wallhavenUsername"
            label: "Wallhaven Username (optional)"
            description: "Loads your Wallhaven collections as filter chips in the downloader."
            placeholder: "Optional username"
            defaultValue: ""
        }

        SecretSetting {
            settingKey: "unsplashApiKey"
            label: "Unsplash Access Key"
            description: "Free developer key from unsplash.com/developers."
            linkUrl: "https://unsplash.com/developers"
            placeholder: "Access key"
            defaultValue: ""
        }

        SecretSetting {
            settingKey: "pexelsApiKey"
            label: "Pexels API Key"
            description: "Free key from pexels.com/api (unlocks both Pexels Photos and Pexels Videos)."
            linkUrl: "https://www.pexels.com/api/"
            placeholder: "API key"
            defaultValue: ""
        }

        SecretSetting {
            settingKey: "pixabayApiKey"
            label: "Pixabay API Key"
            description: "Free key from pixabay.com/api/docs (unlocks Pixabay Videos)."
            linkUrl: "https://pixabay.com/api/docs/"
            placeholder: "API key"
            defaultValue: ""
        }
    }

    CollapsibleSection {
        id: videoOptSection
        title: "Video Optimization"
        subtitle: "Cap video wallpaper resolution and FPS to reduce CPU, RAM, and GPU usage"
        iconName: "tune"
        expanded: false

        onExpandedChanged: {
            if (expanded && !root.videoOptStatusLoading
                && (!root.videoOptStatusLoaded || root._videoOptScannedDir !== root.resolvedDownloadDir())) {
                root.refreshVideoOptStatus();
            }
        }

        Rectangle {
            width: parent.width
            implicitHeight: warningCol.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Qt.rgba(Theme.warning.r, Theme.warning.g, Theme.warning.b, 0.12)
            border.width: 1
            border.color: Qt.rgba(Theme.warning.r, Theme.warning.g, Theme.warning.b, 0.45)

            Column {
                id: warningCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: Theme.spacingM
                }
                spacing: Theme.spacingXS

                Row {
                    width: parent.width
                    spacing: Theme.spacingS

                    DCommon.DIcon {
                        name: "warning"
                        size: 18
                        color: Theme.warning
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    StyledText {
                        text: "Before Enabling Video Optimization"
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.DemiBold
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                StyledText {
                    width: parent.width
                    text: "• What happens: Videos exceeding the selected resolution, FPS, or bitrate limit are re-encoded to H.264 MP4 (yuv420p) to lower CPU, RAM, and VRAM load during DMS playback."
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceText
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    width: parent.width
                    text: "• Time & resource notice: Optimization runs right after each download and takes extra time (typically a few seconds on GPU hardware encoding, or 15–60+ seconds on CPU for 4K videos) with a temporary GPU/CPU spike."
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceText
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    width: parent.width
                    text: "• Auto-apply & file safety: Leaving this enabled automatically optimizes all future video downloads (Pexels Videos, Pixabay Videos, and Wallpaper Engine Videos). Original Steam Workshop files are never modified."
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceText
                    wrapMode: Text.WordWrap
                }
            }
        }

        SelectionSetting {
            id: videoPlaybackBackendSetting
            settingKey: "videoPlaybackBackend"
            label: "Video Playback Engine"
            description: "Native DMS uses QtMultimedia (may fall back to CPU decoding). skwd-paper-v2 uses Vulkan Video / VAAPI hardware decoding via a static poster bridge so DMS never double-renders."
            defaultValue: "dms"
            options: [
                { label: "DMS Native (QtMultimedia)", value: "dms" },
                { label: "skwd-paper-v2 (HW Decode — Recommended)", value: "skwd-paper" }
            ]
        }

        ToggleSetting {
            visible: videoPlaybackBackendSetting.value === "skwd-paper"
            settingKey: "videoInterceptExternal"
            label: "Intercept External Video Wallpapers"
            description: "When DMS sets a raw .mp4/.webm wallpaper directly (e.g., cycling), automatically bridge it to skwd-paper-v2 instead of decoding in QtMultimedia."
            defaultValue: true
        }

        ToggleSetting {
            visible: videoPlaybackBackendSetting.value === "skwd-paper"
            settingKey: "videoOverviewLiveBlur"
            label: "Live Overview Blur for Videos"
            description: "Blurs skwd-paper-v2 videos live in Niri Overview (blur: 24). Note: on Niri, namespace \"skwd-paper\" stays enabled so videos stay in the backdrop; disabling blur saves compositor work."
            defaultValue: false
        }

        ToggleSetting {
            id: videoOptimizeEnabledSetting
            settingKey: "videoOptimizeEnabled"
            label: "Auto-optimize downloaded videos"
            description: "Automatically transcode future video downloads and Steam Workshop video preparations that exceed the limits below."
            defaultValue: false
        }

        SelectionSetting {
            id: videoMaxResolutionSetting
            settingKey: "videoMaxResolution"
            label: "Max Resolution"
            description: "Orientation-aware cap (never upscales). Also enforces bitrate ceilings (720p: 8 Mbps, 1080p: 15 Mbps, 1440p/Original: 25 Mbps)."
            defaultValue: "1080p"
            options: [
                { label: "720p (1280×720)", value: "720p" },
                { label: "1080p (Recommended)", value: "1080p" },
                { label: "1440p (2560×1440)", value: "1440p" },
                { label: "Original", value: "original" }
            ]
            onValueChanged: {
                if (videoOptSection.expanded) {
                    root.refreshVideoOptStatus();
                }
            }
        }

        SelectionSetting {
            id: videoMaxFpsSetting
            settingKey: "videoMaxFps"
            label: "Max Frame Rate (FPS)"
            description: "Lower FPS cuts GPU/CPU frame uploads proportionally (never upsamples)."
            defaultValue: "30"
            options: [
                { label: "24 FPS", value: "24" },
                { label: "30 FPS (Recommended)", value: "30" },
                { label: "60 FPS", value: "60" },
                { label: "Original (No cap)", value: "0" }
            ]
            onValueChanged: {
                if (videoOptSection.expanded) {
                    root.refreshVideoOptStatus();
                }
            }
        }

        SelectionSetting {
            id: videoEncoderModeSetting
            settingKey: "videoEncoderMode"
            label: "Video Encoder"
            description: "Auto tries NVIDIA NVENC, then Intel/AMD VAAPI, then CPU libx264."
            defaultValue: "auto"
            options: [
                { label: "Auto (Hardware GPU)", value: "auto" },
                { label: "NVIDIA NVENC", value: "nvenc" },
                { label: "Intel/AMD VAAPI", value: "vaapi" },
                { label: "CPU (libx264)", value: "cpu" }
            ]
            onValueChanged: {
                if (videoOptSection.expanded) {
                    root.refreshVideoOptStatus();
                }
            }
        }

        ToggleSetting {
            id: videoStripAudioSetting
            settingKey: "videoStripAudio"
            label: "Remove audio track"
            description: "Strips unused audio when a video is re-encoded (DMS video wallpapers are muted). Does not re-encode already-optimal files."
            defaultValue: true
        }

        Rectangle {
            width: parent.width
            implicitHeight: videoOptStatusCol.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.cardSurface
            border.width: 1
            border.color: Theme.outlineMedium

            Column {
                id: videoOptStatusCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: Theme.spacingM
                }
                spacing: Theme.spacingS

                Row {
                    width: parent.width
                    spacing: Theme.spacingS

                    Column {
                        width: parent.width - refreshVideoOptBtn.width - Theme.spacingS
                        spacing: 2

                        StyledText {
                            width: parent.width
                            text: {
                                if (root.videoOptStatusLoading)
                                    return "Checking ffmpeg, GPU encoder, and video library...";
                                if (!root.videoOptStatusLoaded)
                                    return "Expand or click refresh to inspect encoder and library.";
                                if (!root.videoOptFfmpegReady || !root.videoOptFfprobeReady)
                                    return "ffmpeg / ffprobe not found — install ffmpeg to enable optimization.";
                                if (root.videoOptEncoderName === "")
                                    return "Selected encoder (" + (videoEncoderModeSetting.value || "auto")
                                        + ") is unavailable on this system — switch Video Encoder to Auto or CPU.";
                                const kind = root.videoOptEncoderHardware ? "hardware" : "software";
                                const capRes = videoMaxResolutionSetting.value === "original"
                                    ? "Original"
                                    : (videoMaxResolutionSetting.value || "1080p");
                                const capFps = videoMaxFpsSetting.value === "0"
                                    ? "Original FPS"
                                    : ((videoMaxFpsSetting.value || "30") + " FPS");
                                return "Encoder: " + root.videoOptEncoderLabel + " (" + kind + ") · "
                                    + root.videoOptNeedsCount + " of " + root.videoOptTotalVideos
                                    + " videos exceed " + capRes + " / " + capFps;
                            }
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Medium
                            color: (!root.videoOptStatusLoaded || root.videoOptStatusLoading || (root.videoOptFfmpegReady && root.videoOptFfprobeReady && root.videoOptEncoderName !== ""))
                                ? Theme.surfaceText
                                : Theme.error
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            width: parent.width
                            visible: root.videoOptStatusLoaded && !root.videoOptStatusLoading
                            text: "Folder: " + root.resolvedVideoOptDir
                                + (root.videoOptTotalBytes > 0 ? (" · Library size: " + root.formatSize(root.videoOptTotalBytes)) : "")
                            font.pixelSize: Theme.fontSizeSmall - 1
                            color: Theme.surfaceVariantText
                            elide: Text.ElideMiddle
                        }
                    }

                    DCommon.DActionButton {
                        id: refreshVideoOptBtn
                        iconName: "refresh"
                        tooltipText: "Re-scan encoder & video library"
                        enabled: !root.videoOptStatusLoading && !root.videoOptBatchBusy
                        onClicked: root.refreshVideoOptStatus()
                    }
                }

                Column {
                    width: parent.width
                    visible: root.videoOptStatusLoaded && (!root.videoOptFfmpegReady || !root.videoOptFfprobeReady)
                    spacing: Theme.spacingXS

                    CopyableCommandRow {
                        label: "Fedora / Nobara"
                        command: "sudo dnf install ffmpeg"
                    }

                    CopyableCommandRow {
                        label: "Arch Linux"
                        command: "sudo pacman -S ffmpeg"
                    }

                    CopyableCommandRow {
                        label: "Debian / Ubuntu"
                        command: "sudo apt install ffmpeg"
                    }
                }

                DCommon.M3WaveProgress {
                    width: parent.width
                    height: Theme.spacingM
                    visible: root.videoOptBatchBusy
                    value: root.videoOptBatchProgress
                    isPlaying: root.videoOptBatchBusy
                }

                StyledText {
                    width: parent.width
                    visible: root.videoOptBatchStage !== ""
                    text: root.videoOptBatchStage
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.primary
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    width: parent.width
                    visible: root.videoOptBatchSummary !== ""
                    text: root.videoOptBatchSummary
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceText
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    width: parent.width
                    visible: root.videoOptBatchError !== ""
                    text: root.videoOptBatchError
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.error
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    width: parent.width
                    visible: root.videoOptError !== "" && root.videoOptError !== root.videoOptBatchError
                    text: root.videoOptError
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.error
                    wrapMode: Text.WordWrap
                }

                Row {
                    spacing: Theme.spacingS

                    DCommon.DButton {
                        text: "Optimize Existing Videos"
                        iconName: "auto_fix_high"
                        variant: "tonal"
                        enabled: !root.videoOptBatchBusy
                            && !root.videoOptStatusLoading
                            && root.videoOptStatusLoaded
                            && root.videoOptFfmpegReady
                            && root.videoOptFfprobeReady
                            && root.videoOptEncoderName !== ""
                            && root.videoOptNeedsCount > 0
                        onClicked: root.startVideoOptBatch()
                    }

                    DCommon.DButton {
                        text: "Cancel"
                        iconName: "close"
                        danger: true
                        visible: root.videoOptBatchBusy
                        onClicked: root.cancelVideoOptBatch()
                    }
                }
            }
        }
    }

    CollapsibleSection {
        id: sceneOptSection
        title: "Scene Optimization"
        subtitle: "Global resolution/FPS/effect caps for Wallpaper Engine Scenes, plus per-scene overrides"
        iconName: "memory"
        expanded: false

        onExpandedChanged: {
            if (expanded && !root.sceneOptListLoaded && !root.sceneOptListLoading) {
                root.refreshSceneOptList();
            }
        }

        StyledText {
            width: parent.width
            text: "Global defaults apply to all skwd-paper-v2 scenes. Individual overrides below take precedence, and active Power Profiles can cap them further on battery. Note: FPS and project.json properties are independent per monitor; resolution, effect limits, particles, and idle pause merge conservatively when two different scenes run simultaneously."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        SelectionSetting {
            settingKey: "weSceneMaxDimension"
            label: "Global Max Scene Resolution"
            description: "Caps the scene composition target (longest edge). Lowering from 4096 to 1920 or 1280 cuts GPU fill rate and framebuffer RAM."
            defaultValue: "1920"
            options: [
                { label: "720p (1280)", value: "1280" },
                { label: "1080p (1920 — Recommended)", value: "1920" },
                { label: "1440p (2560)", value: "2560" },
                { label: "Original (4096)", value: "4096" }
            ]
        }

        SelectionSetting {
            settingKey: "weSceneMaxFps"
            label: "Global Max Scene FPS"
            description: "Caps both scene composition FPS and per-output Wayland commit rate."
            defaultValue: "30"
            options: [
                { label: "15 FPS (Ultra Low)", value: "15" },
                { label: "24 FPS (Cinematic)", value: "24" },
                { label: "30 FPS (Recommended)", value: "30" },
                { label: "60 FPS (High)", value: "60" }
            ]
        }

        SelectionSetting {
            settingKey: "weSceneEffectLimit"
            label: "Global Effect Chain Limit"
            description: "Bounds per-layer shader effect chains and passes. Keep Unlimited so multi-pass bloom/blur effects finish their final combine pass (low pass caps can leave a scene blurry)."
            defaultValue: "unlimited"
            options: [
                { label: "Unlimited (Recommended — preserves bloom/blur)", value: "unlimited" },
                { label: "Balanced (8 chains / 24 passes)", value: "balanced" },
                { label: "Low (4 chains / 12 passes — may truncate bloom)", value: "low" }
            ]
        }

        ToggleSetting {
            settingKey: "weSceneDisableParticles"
            label: "Disable Particles by Default"
            description: "Skips particle simulation/rendering inside WE scenes to lower GPU load."
            defaultValue: false
        }

        SelectionSetting {
            settingKey: "weIdlePauseSeconds"
            label: "Idle Pause Timeout"
            description: "Pauses rendering after no user input (via ext-idle-notify-v1)."
            defaultValue: "60"
            options: [
                { label: "Off", value: "0" },
                { label: "30 seconds", value: "30" },
                { label: "60 seconds (Recommended)", value: "60" },
                { label: "2 minutes", value: "120" },
                { label: "5 minutes", value: "300" }
            ]
        }

        ToggleSetting {
            settingKey: "weLowVramMode"
            label: "Low-VRAM Mode (MSAA Off, Mipmaps Off)"
            description: "Sets SKWD_PAPER_SCENE_MSAA=0 and SKWD_PAPER_TEX_MIPS=0 on the skwd-paper-v2 daemon (~33% less texture memory on shared/integrated GPU memory). Restarts skwd-paper-v2 only when applied."
            defaultValue: true
        }

        SelectionSetting {
            id: weGpuPreferenceSetting
            settingKey: "weGpuPreference"
            label: "GPU / Vulkan Preference"
            description: "On hybrid GPU systems, Integrated restricts Vulkan ICDs and VAAPI to the detected integrated GPU (Intel or AMD) so the discrete GPU stays asleep. On single-GPU systems, automatically uses the available GPU."
            defaultValue: "auto-igpu"
            options: [
                { label: "Integrated / Low-Power GPU (Recommended)", value: "auto-igpu" },
                { label: "Discrete / High-Performance GPU", value: "discrete" },
                { label: "System Default (Auto)", value: "system" }
            ]
            onValueChanged: {
                if (sceneOptSection.expanded) {
                    root.refreshSceneOptList();
                }
            }
        }

        StyledText {
            width: parent.width
            visible: root.sceneOptGpuSummary !== ""
            text: "Detected: " + root.sceneOptGpuSummary
                + (root.sceneOptGpuEffective !== "" ? (" · Active: " + root.sceneOptGpuEffective) : "")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

        Flow {
            width: parent.width
            spacing: Theme.spacingS

            DCommon.DButton {
                text: "Apply to Active Scenes"
                iconName: "bolt"
                variant: "filled"
                onClicked: {
                    root.sceneOptStatusMessage = "Applying scene optimization settings to active outputs...";
                    root.saveValue("weSceneOptNonce", Date.now());
                }
            }

            DCommon.DButton {
                text: root.sceneOptListLoading ? "Scanning..." : "Refresh Scenes"
                iconName: "refresh"
                variant: "tonal"
                enabled: !root.sceneOptListLoading
                onClicked: root.refreshSceneOptList()
            }
        }

        StyledText {
            width: parent.width
            visible: root.sceneOptStatusMessage !== ""
            text: root.sceneOptStatusMessage
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.primary
            wrapMode: Text.WordWrap
        }

        StyledText {
            width: parent.width
            visible: root.sceneOptError !== ""
            text: root.sceneOptError
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.error
            wrapMode: Text.WordWrap
        }

        Rectangle {
            width: parent.width
            implicitHeight: sceneListCol.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.cardSurface
            border.width: 1
            border.color: Theme.outlineMedium

            Column {
                id: sceneListCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.spacingM
                spacing: Theme.spacingS

                StyledText {
                    width: parent.width
                    text: root.sceneOptListLoaded
                        ? ("Installed Scenes: " + root.sceneOptTotal + " (" + root.sceneOptCustomCount + " customized)")
                        : (root.sceneOptListLoading ? "Scanning installed Workshop scenes..." : "Click Refresh Scenes to configure individual overrides.")
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                }

                Repeater {
                    model: root.sceneOptScenes

                    delegate: Rectangle {
                        id: sceneCard
                        required property var modelData
                        readonly property bool isExpanded: root.sceneOptExpandedId === String(modelData.id)

                        width: sceneListCol.width
                        implicitHeight: sceneCardCol.implicitHeight + Theme.spacingS * 2
                        radius: Math.max(6, Theme.cornerRadius - 2)
                        color: isExpanded ? Theme.surfaceContainerHigh : Theme.surfaceContainer
                        border.width: 1
                        border.color: modelData.has_opt_override ? Theme.primary : Theme.outlineMedium

                        Column {
                            id: sceneCardCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: Theme.spacingS
                            spacing: Theme.spacingS

                            Row {
                                width: parent.width
                                spacing: Theme.spacingS

                                Column {
                                    width: parent.width - sceneBadge.width - sceneToggleBtn.width - Theme.spacingS * 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2

                                    StyledText {
                                        width: parent.width
                                        text: String(sceneCard.modelData.title || sceneCard.modelData.id)
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: Font.Medium
                                        color: Theme.surfaceText
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        width: parent.width
                                        text: "ID " + sceneCard.modelData.id + " · " + root.formatSceneBytes(sceneCard.modelData.pkg_size_bytes)
                                            + (sceneCard.modelData.has_properties ? " · Editable properties" : "")
                                        font.pixelSize: Math.max(10, Theme.fontSizeSmall - 1)
                                        color: Theme.surfaceVariantText
                                        elide: Text.ElideRight
                                    }
                                }

                                Rectangle {
                                    id: sceneBadge
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: sceneBadgeLabel.implicitWidth + 14
                                    height: 22
                                    radius: 11
                                    color: sceneCard.modelData.has_opt_override ? Theme.primary : Theme.surfaceContainerHighest

                                    StyledText {
                                        id: sceneBadgeLabel
                                        anchors.centerIn: parent
                                        text: sceneCard.modelData.has_opt_override ? "Custom" : "Global"
                                        font.pixelSize: Math.max(10, Theme.fontSizeSmall - 1)
                                        font.weight: Font.Medium
                                        color: sceneCard.modelData.has_opt_override ? Theme.primaryText : Theme.surfaceVariantText
                                    }
                                }

                                DCommon.DButton {
                                    id: sceneToggleBtn
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: sceneCard.isExpanded ? "Close" : "Tune"
                                    iconName: sceneCard.isExpanded ? "expand_less" : "tune"
                                    variant: sceneCard.isExpanded ? "filled" : "outlined"
                                    buttonHeight: 28
                                    horizontalPadding: Theme.spacingS
                                    minimumWidth: 0
                                    onClicked: root.toggleSceneOptRow(sceneCard.modelData)
                                }
                            }

                            Column {
                                width: parent.width
                                visible: sceneCard.isExpanded
                                spacing: Theme.spacingS

                                StyledText {
                                    width: parent.width
                                    text: "Max Resolution"
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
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
                                            variant: String(root.sceneOptDraft.max_dimension || "inherit") === modelData.value ? "filled" : "outlined"
                                            buttonHeight: 26
                                            horizontalPadding: Theme.spacingS
                                            minimumWidth: 0
                                            onClicked: root.updateSceneOptDraft("max_dimension", modelData.value)
                                        }
                                    }
                                }

                                StyledText {
                                    width: parent.width
                                    text: "Max FPS (per monitor)"
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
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
                                            variant: String(root.sceneOptDraft.fps || "inherit") === modelData.value ? "filled" : "outlined"
                                            buttonHeight: 26
                                            horizontalPadding: Theme.spacingS
                                            minimumWidth: 0
                                            onClicked: root.updateSceneOptDraft("fps", modelData.value)
                                        }
                                    }
                                }

                                StyledText {
                                    width: parent.width
                                    text: "Effect Limits"
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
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
                                            variant: String(root.sceneOptDraft.effect_preset || "inherit") === modelData.value ? "filled" : "outlined"
                                            buttonHeight: 26
                                            horizontalPadding: Theme.spacingS
                                            minimumWidth: 0
                                            onClicked: root.updateSceneOptDraft("effect_preset", modelData.value)
                                        }
                                    }
                                }

                                StyledText {
                                    width: parent.width
                                    text: "Particles"
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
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
                                            variant: String(root.sceneOptDraft.disable_particles || "inherit") === modelData.value ? "filled" : "outlined"
                                            buttonHeight: 26
                                            horizontalPadding: Theme.spacingS
                                            minimumWidth: 0
                                            onClicked: root.updateSceneOptDraft("disable_particles", modelData.value)
                                        }
                                    }
                                }

                                StyledText {
                                    width: parent.width
                                    text: "Idle Pause"
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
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
                                            variant: String(root.sceneOptDraft.idle_seconds || "inherit") === modelData.value ? "filled" : "outlined"
                                            buttonHeight: 26
                                            horizontalPadding: Theme.spacingS
                                            minimumWidth: 0
                                            onClicked: root.updateSceneOptDraft("idle_seconds", modelData.value)
                                        }
                                    }
                                }

                                Flow {
                                    width: parent.width
                                    spacing: Theme.spacingS

                                    DCommon.DButton {
                                        text: root.sceneOptSaving ? "Saving..." : "Save Override"
                                        iconName: "check"
                                        variant: "filled"
                                        buttonHeight: 28
                                        enabled: !root.sceneOptSaving
                                        onClicked: root.saveSceneOptOverride(sceneCard.modelData.id, false)
                                    }

                                    DCommon.DButton {
                                        text: "Reset to Global"
                                        iconName: "restart_alt"
                                        variant: "outlined"
                                        buttonHeight: 28
                                        enabled: !root.sceneOptSaving
                                        onClicked: root.saveSceneOptOverride(sceneCard.modelData.id, true)
                                    }

                                    DCommon.DButton {
                                        visible: !!sceneCard.modelData.has_properties
                                        text: root.scenePropsTargetId === String(sceneCard.modelData.id) ? "Hide Scene Properties" : "Edit Scene Properties"
                                        iconName: "palette"
                                        variant: "tonal"
                                        buttonHeight: 28
                                        enabled: !root.scenePropsSaving || root.scenePropsTargetId === String(sceneCard.modelData.id)
                                        onClicked: root.openScenePropsFor(sceneCard.modelData.id)
                                    }
                                }

                                Column {
                                    width: parent.width
                                    visible: root.scenePropsTargetId === String(sceneCard.modelData.id)
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        width: parent.width
                                        visible: root.scenePropsError !== ""
                                        text: root.scenePropsError
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.error
                                        wrapMode: Text.WordWrap
                                    }

                                    StyledText {
                                        width: parent.width
                                        visible: root.scenePropsLoading
                                        text: "Loading scene properties..."
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceVariantText
                                    }

                                    Repeater {
                                        model: root.scenePropsList
                                        delegate: Column {
                                            required property var modelData
                                            readonly property string pName: String(modelData.name || "")
                                            readonly property string pType: String(modelData.type || "")
                                            readonly property var pVal: root.scenePropsDraft[pName] !== undefined ? root.scenePropsDraft[pName] : modelData.value
                                            width: parent ? parent.width : 200
                                            spacing: 2

                                            DCommon.DToggle {
                                                visible: pType === "bool"
                                                width: parent.width
                                                text: String(modelData.label || pName)
                                                checked: !!pVal
                                                onToggled: checked => root.updateScenePropDraft(pName, checked)
                                            }

                                            StyledText {
                                                visible: pType !== "bool"
                                                width: parent.width
                                                text: String(modelData.label || pName) + ": " + String(pVal)
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceText
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    Flow {
                                        width: parent.width
                                        visible: !root.scenePropsLoading && root.scenePropsList.length > 0
                                        spacing: Theme.spacingXS

                                        DCommon.DButton {
                                            text: root.scenePropsSaving ? "Saving..." : "Apply Properties"
                                            iconName: "check"
                                            variant: "filled"
                                            buttonHeight: 26
                                            enabled: !root.scenePropsSaving
                                            onClicked: root.saveScenePropsFor(sceneCard.modelData.id, false)
                                        }

                                        DCommon.DButton {
                                            text: "Reset Properties"
                                            iconName: "restart_alt"
                                            variant: "outlined"
                                            buttonHeight: 26
                                            enabled: !root.scenePropsSaving
                                            onClicked: root.saveScenePropsFor(sceneCard.modelData.id, true)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    CollapsibleSection {
        title: "Wallpaper Engine (Optional)"
        subtitle: "Steam Workshop tab, official SteamCMD downloader & skwd-paper Scene playback"
        iconName: "sports_esports"
        expanded: false

        ToggleSetting {
            id: weEnabledSetting
            settingKey: "weEnabled"
            label: "Enable Wallpaper Engine & Steam Workshop"
            description: "Adds the Steam Workshop tab to Wallpaper Downloader and enables hybrid per-monitor playback (Videos play natively in DMS; Scenes use optional skwd-paper)."
            defaultValue: false
            onValueChanged: {
                if (value) {
                    root.refreshWeStatus();
                }
            }
        }

        Column {
            width: parent.width
            spacing: Theme.spacingM
            visible: weEnabledSetting.value

            Rectangle {
                width: parent.width
                implicitHeight: weStatusCardCol.implicitHeight + Theme.spacingM * 2
                radius: Theme.cornerRadius
                color: Theme.cardSurface
                border.width: 1
                border.color: Theme.outlineMedium

                Column {
                    id: weStatusCardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.spacingM
                    spacing: Theme.spacingS

                    StyledText {
                        width: parent.width
                        text: root.weSteamcmdReady
                              ? ("SteamCMD (Official Valve CLI): Ready (" + root.weSteamcmdPath + ")")
                              : "SteamCMD (Official Valve CLI): Not installed"
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: root.weSteamcmdReady ? Theme.surfaceText : Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        text: "Uses Valve's official SteamCMD (developer.valvesoftware.com/wiki/SteamCMD, downloaded from client-update.steamstatic.com) inside an isolated directory (~/.local/share/dms-skwd-transitions/steamcmd_home) so it never touches your desktop Steam client or library folders. This plugin never asks for, reads, or stores your Steam password."
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    Flow {
                        width: parent.width
                        spacing: Theme.spacingXS

                        DCommon.DButton {
                            text: "SteamCMD Docs"
                            iconName: "open_in_new"
                            variant: "tonal"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            onClicked: root.openExternalUrl("https://developer.valvesoftware.com/wiki/SteamCMD")
                        }

                        DCommon.DButton {
                            text: "Copy Docs URL"
                            iconName: "content_copy"
                            variant: "outlined"
                            buttonHeight: 28
                            horizontalPadding: Theme.spacingS
                            onClicked: root.copyToClipboard("https://developer.valvesoftware.com/wiki/SteamCMD", "SteamCMD Docs URL")
                        }
                    }

                    DCommon.M3WaveProgress {
                        width: parent.width
                        height: Theme.spacingM
                        visible: root.weInstallBusy
                        value: root.weInstallProgress
                        isPlaying: root.weInstallBusy
                    }

                    Flow {
                        width: parent.width
                        spacing: Theme.spacingS

                        DCommon.DButton {
                            text: root.weSteamcmdReady ? "Re-verify SteamCMD" : "Download Official SteamCMD"
                            iconName: root.weSteamcmdReady ? "verified" : "download"
                            enabled: !root.weInstallBusy
                            onClicked: {
                                root.weInstallBusy = true;
                                root._weInstallDone = false;
                                root._weInstallCancelled = false;
                                root.weInstallProgress = 0.0;
                                root.weErrorMessage = "";
                                root.weStatusMessage = "Starting official SteamCMD download...";
                                weInstallProc.running = false;
                                weInstallProc.running = true;
                            }
                        }

                        DCommon.DButton {
                            text: "Cancel"
                            iconName: "stop"
                            variant: "tonal"
                            danger: true
                            visible: root.weInstallBusy
                            onClicked: {
                                root._weInstallCancelled = true;
                                weInstallProc.running = false;
                                root.weInstallBusy = false;
                                root.weInstallProgress = 0.0;
                                root.weStatusMessage = "Download cancelled";
                            }
                        }

                        DCommon.DButton {
                            text: "Sign in with SteamCMD"
                            iconName: "terminal"
                            variant: "tonal"
                            enabled: root.weSteamcmdReady && !root.weInstallBusy
                            onClicked: root.launchSteamLogin()
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Theme.outlineMedium
                    }

                    StyledText {
                        width: parent.width
                        text: root.wePaperReady
                              ? ("skwd-paper Scene Engine: Ready (" + root.wePaperPath + ")")
                              : "skwd-paper Scene Engine: Not installed (required for Scene wallpapers; Video items play natively in DMS)"
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: root.wePaperReady ? Theme.surfaceText : Theme.error
                        wrapMode: Text.WordWrap
                    }

                    Column {
                        width: parent.width
                        visible: !root.wePaperReady
                        spacing: Theme.spacingXS

                        CopyableCommandRow {
                            label: "Fedora / Nobara (COPR)"
                            command: "sudo dnf copr enable piixini/skwd-wall-v2 && sudo dnf install skwd-paper"
                        }

                        CopyableCommandRow {
                            label: "Arch Linux (AUR)"
                            command: "yay -S skwd-paper-bin"
                        }

                        StyledText {
                            width: parent.width
                            text: "Other distros (Debian, Ubuntu, openSUSE, NixOS): build skwd-paper from https://github.com/liixini/skwd-wall"
                            font.pixelSize: Theme.fontSizeSmall - 1
                            color: Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                        }
                    }

                    StyledText {
                        width: parent.width
                        text: "Desktop Steam Client: " + (root.weSteamRunning ? "Running (Auto uses Open in Steam)" : "Not running (Auto uses SteamCMD)")
                        font.pixelSize: Theme.fontSizeSmall
                        color: root.weSteamRunning ? Theme.primary : Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        text: "Local Workshop Library: " + root.weLocalTotal + " items ("
                              + root.weLocalVideos + " videos, " + root.weLocalScenes + " scenes)"
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        visible: root.weStatusMessage !== ""
                        text: root.weStatusMessage
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.primary
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        visible: root.weErrorMessage !== ""
                        text: root.weErrorMessage
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.error
                        wrapMode: Text.WordWrap
                    }

                    Flow {
                        width: parent.width
                        spacing: Theme.spacingS

                        DCommon.DButton {
                            text: "Refresh Status"
                            iconName: "refresh"
                            variant: "tonal"
                            onClicked: root.refreshWeStatus()
                        }

                        DCommon.DButton {
                            text: "Stop Active Scenes"
                            iconName: "stop_circle"
                            variant: "tonal"
                            danger: true
                            enabled: !weStopProc.running
                            onClicked: {
                                weStopProc.running = false;
                                weStopProc.running = true;
                            }
                        }
                    }
                }
            }

            SelectionSetting {
                settingKey: "steamDownloadMode"
                label: "Download Mode"
                description: "Auto opens in desktop Steam while it is running (avoiding Valve's Session Replaced disconnect) and uses SteamCMD 1-click download when desktop Steam is closed."
                defaultValue: "auto"
                options: [
                    { label: "Auto (Smart — Steam if open, SteamCMD if closed)", value: "auto" },
                    { label: "Open in Steam (No Extra Login)", value: "steam-client" },
                    { label: "SteamCMD (1-Click — disconnects desktop Steam)", value: "steamcmd" }
                ]
            }

            SecretSetting {
                settingKey: "steamApiKey"
                label: "Steam Web API Key (optional)"
                description: "Needed for full catalog browsing (free at steamcommunity.com/dev/apikey — enter \"localhost\" as the domain name). Direct Workshop URLs/IDs and Installed (Local) work without a key."
                linkUrl: "https://steamcommunity.com/dev/apikey"
                placeholder: "Steam Web API key"
                defaultValue: ""
            }

            StringSetting {
                settingKey: "steamUsername"
                label: "Steam Username (for SteamCMD)"
                description: "Used only when launching Valve's official SteamCMD login in your terminal. No password is stored."
                placeholder: "Your Steam account name"
                defaultValue: ""
            }

            StringSetting {
                settingKey: "steamWorkshopDir"
                label: "Steam Workshop Directory (optional)"
                description: "Auto-detects native Steam, Flatpak Steam, and plugin downloads when empty."
                placeholder: "~/.local/share/Steam/steamapps/workshop/content/431960"
                defaultValue: ""
                onValueChanged: {
                    if (root.loadValue("weEnabled", false)) {
                        root.refreshWeStatus();
                    }
                }
            }

            SelectionSetting {
                settingKey: "wePaperLayer"
                label: "Scene Layer (skwd-paper)"
                description: "Wayland layer used when displaying Wallpaper Engine Scenes."
                defaultValue: "background"
                options: [
                    { label: "Background (Recommended)", value: "background" },
                    { label: "Bottom (Fallback if hidden)", value: "bottom" }
                ]
            }

            StyledText {
                visible: CompositorService.isNiri
                width: parent.width
                text: "Recommended Niri rule for smooth Scene preloading underneath transitions: layer-rule { match namespace=\"^skwd-paper.*\"; place-within-backdrop true; }"
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }

            ToggleSetting {
                settingKey: "weMute"
                label: "Mute Wallpaper Engine Scenes"
                description: "Starts skwd-paper Scene wallpapers muted."
                defaultValue: true
            }
        }
    }
}
