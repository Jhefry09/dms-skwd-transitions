import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.Widgets
import Quickshell
import qs.DCommon.Widgets as DCommon
import qs.Services

CategoryPage {
    id: drawingPage

    SearchGate {
        view: drawingPage.view
        settingKeys: ["autoProcessAI", "drawingChoreography", "drawingDetailLevel", "drawingDevice", "drawingDryMs", "drawingDurationMs", "drawingFallback", "drawingFocusMode", "drawingInkColor", "drawingInkIntensity", "drawingInkStyle", "drawingLobes", "drawingModelProfile", "drawingPaperColor", "drawingPaperGrain", "drawingPaperMode", "drawingPenCount", "drawingRainbowSpeed", "drawingRefraction", "drawingRevealStyle", "drawingSketchRatio", "wallpapersFolder"]

        Column {
            width: parent.width
            spacing: Theme.spacingM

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
                        text: settings.packReady
                              ? ("Model Pack: Ready (" + (settings.packSource === "system" ? "System /usr/share/skwd-deck" : "Local") + ")")
                              : "Model Pack: Missing (~565 MB required for AI drawing prep)"
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: settings.packReady ? Theme.surfaceText : Theme.error
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        visible: settings.packError !== "" && !settings.packReady
                        text: settings.packError
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    DCommon.M3WaveProgress {
                        width: parent.width
                        height: Theme.spacingM
                        visible: settings.packBusy
                        value: settings.packProgress
                        isPlaying: settings.packBusy
                    }

                    StyledText {
                        width: parent.width
                        visible: settings.packBusy || settings.packStageText !== ""
                        text: settings.packStageText
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    Flow {
                        width: parent.width
                        spacing: Theme.spacingS

                        DCommon.DButton {
                            text: settings.packReady ? "Verify Models" : "Download Models"
                            iconName: settings.packReady ? "verified" : "download"
                            enabled: !settings.packBusy && !settings.workBusy
                            onClicked: {
                                settings.packBusy = true;
                                settings.packProgress = 0.0;
                                settings.packStageText = "Checking model pack...";
                                settings.fetchProcess.command = [settings.prepBin, "fetch-models", "--lock", settings.lockFile];
                                settings.fetchProcess.running = true;
                            }
                        }

                        DCommon.DButton {
                            text: "Cancel"
                            iconName: "stop"
                            variant: "tonal"
                            danger: true
                            visible: settings.packBusy
                            onClicked: {
                                settings.fetchProcess.running = false;
                                settings.packBusy = false;
                                settings.packStageText = "Download cancelled";
                            }
                        }
                    }
                }
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["autoProcessAI"]

                ToggleSetting {
                    id: autoProcessSetting
                    settingKey: "autoProcessAI"
                    label: "Auto-Prepare New Wallpapers"
                    description: "Prepares uncached wallpapers in the background when switched to."
                    defaultValue: false
                }
            }
        }

        Column {
            width: parent.width
            spacing: Theme.spacingM
            visible: drawingPage.view.filtering || drawingPage.view.revealSingle || settings.hasEffect("drawing") || autoProcessSetting.value

            StyledText {
                width: parent.width
                text: "Drawing Appearance (Real-Time GPU)"
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Bold
                color: Theme.surfaceText
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingDurationMs"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingSketchRatio"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingInkStyle", "drawingRainbowSpeed", "drawingInkColor"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingRainbowSpeed"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingInkIntensity"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingDryMs"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingPaperMode", "drawingPaperColor", "drawingInkColor"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingPaperColor"]

                ColorSetting {
                    visible: paperModeSetting.value === "custom"
                    settingKey: "drawingPaperColor"
                    label: "Paper Color"
                    description: "Background sketchbook tone shown while strokes are drawn."
                    defaultValue: "#f2ece0"
                }
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingInkColor"]

                ColorSetting {
                    visible: paperModeSetting.value === "custom" && inkStyleSetting.value === "plain"
                    settingKey: "drawingInkColor"
                    label: "Ink Color"
                    description: "Stroke pigment color in Plain Ink mode."
                    defaultValue: "#1a1a1a"
                }
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingPaperGrain"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingRevealStyle", "drawingRefraction", "drawingLobes"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingRefraction"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingLobes"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingFocusMode"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingFallback"]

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
            }

            StyledText {
                width: parent.width
                text: "AI Engine & Generation Options"
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Bold
                color: Theme.surfaceText
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingModelProfile", "drawingChoreography"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingDevice"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingChoreography"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingPenCount"]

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
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["drawingDetailLevel"]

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
            }

            StyledText {
                width: parent.width
                text: "Wallpaper Preparation & Cache"
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Bold
                color: Theme.surfaceText
            }

            SearchGate {
                view: drawingPage.view
                settingKeys: ["wallpapersFolder"]

                StringSetting {
                    id: folderSetting
                    settingKey: "wallpapersFolder"
                    label: "Wallpapers Folder"
                    description: "Directory scanned by Prepare Folder (falls back to Download Folder or active wallpaper directory when empty)."
                    placeholder: "~/Pictures/Wallpapers"
                    defaultValue: ""
                    onValueChanged: {
                        settings.refreshStatus();
                        settings.invalidateVideoOptStatus();
                    }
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
                                    let line = "Cache: " + settings.cachedEntries + " prepared · " + settings.formatSize(settings.cacheBytes);
                                    if (settings.folderImages >= 0) {
                                        if (!settings.folderExists) {
                                            line = "Folder not found — update Wallpapers Folder above (or leave it empty to auto-detect)";
                                        } else if (settings.folderCached >= 0 && settings.folderPending >= 0) {
                                            line += " · Folder: " + settings.folderImages + " images (" + settings.folderCached + " cached, " + settings.folderPending + " new)";
                                        } else {
                                            line += " · " + settings.folderImages + " images in folder";
                                        }
                                    }
                                    return line;
                                }
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: (settings.folderImages >= 0 && !settings.folderExists) ? Theme.error : Theme.surfaceText
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                width: parent.width
                                text: "Folder: " + settings.resolvedFolder()
                                font.pixelSize: Theme.fontSizeSmall - 1
                                color: Theme.surfaceVariantText
                                elide: Text.ElideMiddle
                            }
                        }

                        DCommon.DActionButton {
                            id: refreshCacheBtn
                            iconName: "refresh"
                            tooltipText: "Re-scan folder and cache"
                            enabled: !settings.workBusy && !settings.statusProcess.running
                            onClicked: settings.refreshStatus()
                        }
                    }

                    StyledText {
                        width: parent.width
                        text: "Current: " + (settings.activeCurrentFile ? settings.baseName(settings.activeCurrentFile) : "none detected")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    DCommon.M3WaveProgress {
                        width: parent.width
                        height: Theme.spacingM
                        visible: settings.workBusy
                        value: settings.workProgress
                        isPlaying: settings.workBusy
                    }

                    StyledText {
                        width: parent.width
                        visible: settings.workBusy || settings.workStageText !== ""
                        text: settings.workStageText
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
                            enabled: !settings.workBusy && !settings.packBusy && settings.packReady
                            onClicked: settings.openImagePicker()
                        }

                        DCommon.DButton {
                            text: "Prepare Current"
                            iconName: "image"
                            enabled: !settings.workBusy && !settings.packBusy && settings.packReady && settings.activeCurrentFile !== ""
                            onClicked: {
                                const wp = settings.activeCurrentFile;
                                if (!wp) return;
                                settings.workBusy = true;
                                settings.workProgress = 0.0;
                                settings.workStageText = "Preparing " + settings.baseName(wp) + "...";
                                const cmd = [settings.prepBin, "prep", "--force", "--input", wp];
                                settings.appendPrepOptionArgs(cmd);
                                settings.workProcess.command = cmd;
                                settings.workProcess.running = true;
                            }
                        }

                        DCommon.DButton {
                            text: settings.folderPending > 0 ? ("Prepare New (" + settings.folderPending + ")") : "Prepare Folder"
                            iconName: "folder_open"
                            enabled: !settings.workBusy && !settings.packBusy && settings.packReady && settings.resolvedFolder() !== "" && settings.folderExists
                            onClicked: {
                                const dir = settings.resolvedFolder();
                                if (!dir) return;
                                settings.workBusy = true;
                                settings.workProgress = 0.0;
                                settings.workStageText = "Scanning folder...";
                                const cmd = [settings.prepBin, "batch", "--folder", dir];
                                settings.appendPrepOptionArgs(cmd);
                                settings.workProcess.command = cmd;
                                settings.workProcess.running = true;
                            }
                        }

                        DCommon.DButton {
                            text: "Cancel"
                            iconName: "stop"
                            variant: "tonal"
                            danger: true
                            visible: settings.workBusy
                            onClicked: {
                                settings.workProcess.running = false;
                                settings.workBusy = false;
                                settings.workStageText = "Preparation cancelled";
                            }
                        }

                        DCommon.DButton {
                            text: "Clear Cache"
                            iconName: "delete"
                            variant: "tonal"
                            danger: true
                            enabled: !settings.workBusy && !settings.clearProcess.running && settings.cachedEntries > 0
                            onClicked: {
                                settings.clearProcess.command = [settings.prepBin, "clear-cache"];
                                settings.clearProcess.running = true;
                            }
                        }
                    }
                }
            }
        }
    }
}
