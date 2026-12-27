import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.Widgets
import qs.DCommon.Widgets as DCommon

CategoryPage {
    id: downloadsPage

    SearchGate {
        view: downloadsPage.view
        settingKeys: ["bingMarket", "downloadFolder", "downloaderDashHook", "downloaderIdleUnloadMin", "pexelsApiKey", "pixabayApiKey", "unsplashApiKey", "wallhavenApiKey", "wallhavenUsername"]

        SettingsSection {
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
                onClicked: settings.saveValue("downloaderOpenNonce", Date.now())
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["downloaderDashHook"]

                ToggleSetting {
                    settingKey: "downloaderDashHook"
                    label: "Integrate in DankDash / Dank Island Wallpapers"
                    description: "Injects Download (Ctrl+D) and Skwd Transitions Settings (Ctrl+S) buttons and shortcuts into DankDash / Dank Island's Wallpapers footer without modifying DMS files."
                    defaultValue: true
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["downloaderIdleUnloadMin"]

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
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["downloadFolder"]

                StringSetting {
                    id: downloadFolderSetting
                    settingKey: "downloadFolder"
                    label: "Download Folder"
                    description: "Where downloaded images and videos are saved (defaults to Wallpapers Folder when empty)."
                    placeholder: "~/Pictures/Wallpapers"
                    defaultValue: ""
                    onValueChanged: {
                        settings.refreshStatus();
                        settings.invalidateVideoOptStatus();
                    }
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["bingMarket"]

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
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["wallhavenApiKey"]

                SecretSetting {

                    settings: downloadsPage.settings
                    settingKey: "wallhavenApiKey"
                    label: "Wallhaven API Key (optional)"
                    description: "Needed only for NSFW results and private collections (wallhaven.cc/settings/account)."
                    linkUrl: "https://wallhaven.cc/settings/account"
                    placeholder: "Optional API key"
                    defaultValue: ""
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["wallhavenUsername"]

                StringSetting {
                    settingKey: "wallhavenUsername"
                    label: "Wallhaven Username (optional)"
                    description: "Loads your Wallhaven collections as filter chips in the downloader."
                    placeholder: "Optional username"
                    defaultValue: ""
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["unsplashApiKey"]

                SecretSetting {

                    settings: downloadsPage.settings
                    settingKey: "unsplashApiKey"
                    label: "Unsplash Access Key"
                    description: "Free developer key from unsplash.com/developers."
                    linkUrl: "https://unsplash.com/developers"
                    placeholder: "Access key"
                    defaultValue: ""
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["pexelsApiKey"]

                SecretSetting {

                    settings: downloadsPage.settings
                    settingKey: "pexelsApiKey"
                    label: "Pexels API Key"
                    description: "Free key from pexels.com/api (unlocks both Pexels Photos and Pexels Videos)."
                    linkUrl: "https://www.pexels.com/api/"
                    placeholder: "API key"
                    defaultValue: ""
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["pixabayApiKey"]

                SecretSetting {

                    settings: downloadsPage.settings
                    settingKey: "pixabayApiKey"
                    label: "Pixabay API Key"
                    description: "Free key from pixabay.com/api/docs (unlocks Pixabay Videos)."
                    linkUrl: "https://pixabay.com/api/docs/"
                    placeholder: "API key"
                    defaultValue: ""
                }
            }
        }
    }

    SearchGate {
        view: downloadsPage.view
        settingKeys: ["videoEncoderMode", "videoInterceptExternal", "videoMaxFps", "videoMaxResolution", "videoOptimizeEnabled", "videoOverviewLiveBlur", "videoPlaybackBackend", "videoStripAudio"]

        SettingsSection {
            id: videoOptSection
            title: "Video Optimization"
            subtitle: "Cap video wallpaper resolution and FPS to reduce CPU, RAM, and GPU usage"
            iconName: "tune"
            expanded: false

            onExpandedChanged: {
                settings.videoOptSectionExpanded = expanded;
                if (expanded && !settings.videoOptStatusLoading
                    && (!settings.videoOptStatusLoaded || settings._videoOptScannedDir !== settings.resolvedDownloadDir())) {
                    settings.refreshVideoOptStatus();
                }
            }

            Component.onCompleted: settings.videoOptSectionExpanded = expanded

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

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["videoPlaybackBackend", "videoInterceptExternal", "videoOverviewLiveBlur"]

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
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["videoInterceptExternal"]

                ToggleSetting {
                    visible: videoPlaybackBackendSetting.value === "skwd-paper"
                    settingKey: "videoInterceptExternal"
                    label: "Intercept External Video Wallpapers"
                    description: "When DMS sets a raw .mp4/.webm wallpaper directly (e.g., cycling), automatically bridge it to skwd-paper-v2 instead of decoding in QtMultimedia."
                    defaultValue: true
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["videoOverviewLiveBlur"]

                ToggleSetting {
                    visible: videoPlaybackBackendSetting.value === "skwd-paper"
                    settingKey: "videoOverviewLiveBlur"
                    label: "Live Overview Blur for Videos"
                    description: "Blurs skwd-paper-v2 videos live in Niri Overview (blur: 24). Note: on Niri, namespace \"skwd-paper\" stays enabled so videos stay in the backdrop; disabling blur saves compositor work."
                    defaultValue: false
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["videoOptimizeEnabled"]

                ToggleSetting {
                    id: videoOptimizeEnabledSetting
                    settingKey: "videoOptimizeEnabled"
                    label: "Auto-optimize downloaded videos"
                    description: "Automatically transcode future video downloads and Steam Workshop video preparations that exceed the limits below."
                    defaultValue: false
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["videoMaxResolution"]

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
                            settings.refreshVideoOptStatus();
                        }
                    }
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["videoMaxFps"]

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
                            settings.refreshVideoOptStatus();
                        }
                    }
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["videoEncoderMode"]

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
                            settings.refreshVideoOptStatus();
                        }
                    }
                }
            }

            SearchGate {
                view: downloadsPage.view
                settingKeys: ["videoStripAudio"]

                ToggleSetting {
                    id: videoStripAudioSetting
                    settingKey: "videoStripAudio"
                    label: "Remove audio track"
                    description: "Strips unused audio when a video is re-encoded (DMS video wallpapers are muted). Does not re-encode already-optimal files."
                    defaultValue: true
                }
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
                                    if (settings.videoOptStatusLoading)
                                        return "Checking ffmpeg, GPU encoder, and video library...";
                                    if (!settings.videoOptStatusLoaded)
                                        return "Expand or click refresh to inspect encoder and library.";
                                    if (!settings.videoOptFfmpegReady || !settings.videoOptFfprobeReady)
                                        return "ffmpeg / ffprobe not found — install ffmpeg to enable optimization.";
                                    if (settings.videoOptEncoderName === "")
                                        return "Selected encoder (" + (videoEncoderModeSetting.value || "auto")
                                            + ") is unavailable on this system — switch Video Encoder to Auto or CPU.";
                                    const kind = settings.videoOptEncoderHardware ? "hardware" : "software";
                                    const capRes = videoMaxResolutionSetting.value === "original"
                                        ? "Original"
                                        : (videoMaxResolutionSetting.value || "1080p");
                                    const capFps = videoMaxFpsSetting.value === "0"
                                        ? "Original FPS"
                                        : ((videoMaxFpsSetting.value || "30") + " FPS");
                                    return "Encoder: " + settings.videoOptEncoderLabel + " (" + kind + ") · "
                                        + settings.videoOptNeedsCount + " of " + settings.videoOptTotalVideos
                                        + " videos exceed " + capRes + " / " + capFps;
                                }
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: (!settings.videoOptStatusLoaded || settings.videoOptStatusLoading || (settings.videoOptFfmpegReady && settings.videoOptFfprobeReady && settings.videoOptEncoderName !== ""))
                                    ? Theme.surfaceText
                                    : Theme.error
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                width: parent.width
                                visible: settings.videoOptStatusLoaded && !settings.videoOptStatusLoading
                                text: "Folder: " + settings.resolvedVideoOptDir
                                    + (settings.videoOptTotalBytes > 0 ? (" · Library size: " + settings.formatSize(settings.videoOptTotalBytes)) : "")
                                font.pixelSize: Theme.fontSizeSmall - 1
                                color: Theme.surfaceVariantText
                                elide: Text.ElideMiddle
                            }
                        }

                        DCommon.DActionButton {
                            id: refreshVideoOptBtn
                            iconName: "refresh"
                            tooltipText: "Re-scan encoder & video library"
                            enabled: !settings.videoOptStatusLoading && !settings.videoOptBatchBusy
                            onClicked: settings.refreshVideoOptStatus()
                        }
                    }

                    Column {
                        width: parent.width
                        visible: settings.videoOptStatusLoaded && (!settings.videoOptFfmpegReady || !settings.videoOptFfprobeReady)
                        spacing: Theme.spacingXS

                        CopyableCommandRow {

                            settings: downloadsPage.settings
                            label: "Fedora / Nobara"
                            command: "sudo dnf install ffmpeg"
                        }

                        CopyableCommandRow {

                            settings: downloadsPage.settings
                            label: "Arch Linux"
                            command: "sudo pacman -S ffmpeg"
                        }

                        CopyableCommandRow {

                            settings: downloadsPage.settings
                            label: "Debian / Ubuntu"
                            command: "sudo apt install ffmpeg"
                        }
                    }

                    DCommon.M3WaveProgress {
                        width: parent.width
                        height: Theme.spacingM
                        visible: settings.videoOptBatchBusy
                        value: settings.videoOptBatchProgress
                        isPlaying: settings.videoOptBatchBusy
                    }

                    StyledText {
                        width: parent.width
                        visible: settings.videoOptBatchStage !== ""
                        text: settings.videoOptBatchStage
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.primary
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        visible: settings.videoOptBatchSummary !== ""
                        text: settings.videoOptBatchSummary
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceText
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        visible: settings.videoOptBatchError !== ""
                        text: settings.videoOptBatchError
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.error
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        visible: settings.videoOptError !== "" && settings.videoOptError !== settings.videoOptBatchError
                        text: settings.videoOptError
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
                            enabled: !settings.videoOptBatchBusy
                                && !settings.videoOptStatusLoading
                                && settings.videoOptStatusLoaded
                                && settings.videoOptFfmpegReady
                                && settings.videoOptFfprobeReady
                                && settings.videoOptEncoderName !== ""
                                && settings.videoOptNeedsCount > 0
                            onClicked: settings.startVideoOptBatch()
                        }

                        DCommon.DButton {
                            text: "Cancel"
                            iconName: "close"
                            danger: true
                            visible: settings.videoOptBatchBusy
                            onClicked: settings.cancelVideoOptBatch()
                        }
                    }
                }
            }
        }
    }
}
