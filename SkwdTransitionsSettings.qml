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

    property bool packReady: false
    property string packSource: "checking"
    property string packError: ""
    property int cachedEntries: 0
    property real cacheBytes: 0
    property int folderImages: -1

    property bool packBusy: false
    property real packProgress: 0.0
    property string packStageText: ""

    property bool workBusy: false
    property real workProgress: 0.0
    property string workStageText: ""

    property bool _imagePickerShowQueued: false
    readonly property string activeCurrentFile: currentWallpaperFile()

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

    function currentWallpaperFile() {
        const screens = Quickshell.screens || [];
        for (let i = 0; i < screens.length; i++) {
            const name = screens[i].name;
            const raw = typeof SessionData.getMonitorWallpaperImage === "function"
                ? (SessionData.getMonitorWallpaperImage(name) || "")
                : (SessionData.getMonitorWallpaper(name) || "");
            const candidate = stripFileScheme(raw);
            if (candidate && !candidate.startsWith("#") && !isVideoPath(candidate)) {
                return candidate;
            }
        }
        const fallback = stripFileScheme(SessionData.wallpaperPath || "");
        return (fallback && !fallback.startsWith("#") && !isVideoPath(fallback)) ? fallback : "";
    }

    function baseName(path) {
        if (!path) return "";
        const slash = path.lastIndexOf("/");
        return slash >= 0 ? path.substring(slash + 1) : path;
    }

    function resolvedFolder() {
        const configured = (folderSetting.value || "").trim();
        if (configured !== "") return stripFileScheme(configured);
        const wp = activeCurrentFile;
        if (!wp) return "";
        const slash = wp.lastIndexOf("/");
        return slash > 0 ? wp.substring(0, slash) : "";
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

    Component.onCompleted: statusInitTimer.restart()

    Item {
        visible: false
        width: 0
        height: 0

        Timer {
            id: statusInitTimer
            interval: 120
            repeat: false
            onTriggered: root.refreshStatus()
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
                            const prefix = msg.total > 0 ? (msg.index + "/" + msg.total + " — ") : "";
                            const name = msg.input ? (root.baseName(msg.input) + ": ") : "";
                            root.workStageText = prefix + name + (msg.stage || "");
                        } else if (msg.event === "result") {
                            root.workProgress = 1.0;
                            if (msg.total !== undefined) {
                                root.workStageText = "Done: " + msg.processed + " prepared, " + msg.cached + " cached, " + msg.failed + " failed";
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
                    text: "All (37)"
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
        text: "Niri Overview backdrop requires a layer-rule for namespace \"^dms:wallpaper-transition$\" with place-within-backdrop true in ~/.config/niri/config.kdl."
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
            for (let i = 0; i < bodyCol.children.length; i++) {
                const child = bodyCol.children[i];
                if (child && typeof child.loadValue === "function") {
                    child.loadValue();
                }
            }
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
            description: "Directory scanned by Prepare Folder (defaults to current wallpaper directory when empty)."
            placeholder: "~/Pictures/Wallpapers"
            defaultValue: ""
            onValueChanged: root.refreshStatus()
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

                StyledText {
                    width: parent.width
                    text: "Cache: " + root.cachedEntries + " prepared · " + root.formatSize(root.cacheBytes)
                          + (root.folderImages >= 0 ? (" · " + root.folderImages + " images in folder") : "")
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                    wrapMode: Text.WordWrap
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
                        text: "Prepare Folder"
                        iconName: "folder_open"
                        enabled: !root.workBusy && !root.packBusy && root.packReady && root.resolvedFolder() !== ""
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
}
