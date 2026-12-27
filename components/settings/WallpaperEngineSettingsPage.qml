import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.Widgets
import Quickshell
import qs.DCommon.Widgets as DCommon
import qs.Services

CategoryPage {
    id: wallpaperEnginePage

    SearchGate {
        view: wallpaperEnginePage.view
        settingKeys: ["weGpuPreference", "weIdlePauseSeconds", "weLowVramMode", "weSceneDisableParticles", "weSceneEffectLimit", "weSceneMaxDimension", "weSceneMaxFps"]

        SettingsSection {
            id: sceneOptSection
            title: "Scene Optimization"
            subtitle: "Global resolution/FPS/effect caps for Wallpaper Engine Scenes, plus per-scene overrides"
            iconName: "memory"
            expanded: false

            onExpandedChanged: {
                if (expanded && !settings.sceneOptListLoaded && !settings.sceneOptListLoading) {
                    settings.refreshSceneOptList();
                }
            }

            StyledText {
                width: parent.width
                text: "Global defaults apply to all skwd-paper-v2 scenes. Individual overrides below take precedence, and active Power Profiles can cap them further on battery. Note: FPS and project.json properties are independent per monitor; resolution, effect limits, particles, and idle pause merge conservatively when two different scenes run simultaneously."
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["weSceneMaxDimension"]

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
            }

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["weSceneMaxFps"]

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
            }

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["weSceneEffectLimit"]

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
            }

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["weSceneDisableParticles"]

                ToggleSetting {
                    settingKey: "weSceneDisableParticles"
                    label: "Disable Particles by Default"
                    description: "Skips particle simulation/rendering inside WE scenes to lower GPU load."
                    defaultValue: false
                }
            }

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["weIdlePauseSeconds"]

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
            }

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["weLowVramMode"]

                ToggleSetting {
                    settingKey: "weLowVramMode"
                    label: "Low-VRAM Mode (MSAA Off, Mipmaps Off)"
                    description: "Sets SKWD_PAPER_SCENE_MSAA=0 and SKWD_PAPER_TEX_MIPS=0 on the skwd-paper-v2 daemon (~33% less texture memory on shared/integrated GPU memory). Restarts skwd-paper-v2 only when applied."
                    defaultValue: true
                }
            }

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["weGpuPreference"]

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
                            settings.refreshSceneOptList();
                        }
                    }
                }
            }

            StyledText {
                width: parent.width
                visible: settings.sceneOptGpuSummary !== ""
                text: "Detected: " + settings.sceneOptGpuSummary
                    + (settings.sceneOptGpuEffective !== "" ? (" · Active: " + settings.sceneOptGpuEffective) : "")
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
                        settings.sceneOptStatusMessage = "Applying scene optimization settings to active outputs...";
                        settings.saveValue("weSceneOptNonce", Date.now());
                    }
                }

                DCommon.DButton {
                    text: settings.sceneOptListLoading ? "Scanning..." : "Refresh Scenes"
                    iconName: "refresh"
                    variant: "tonal"
                    enabled: !settings.sceneOptListLoading
                    onClicked: settings.refreshSceneOptList()
                }
            }

            StyledText {
                width: parent.width
                visible: settings.sceneOptStatusMessage !== ""
                text: settings.sceneOptStatusMessage
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.primary
                wrapMode: Text.WordWrap
            }

            StyledText {
                width: parent.width
                visible: settings.sceneOptError !== ""
                text: settings.sceneOptError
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
                        text: settings.sceneOptListLoaded
                            ? ("Installed Scenes: " + settings.sceneOptTotal + " (" + settings.sceneOptCustomCount + " customized)")
                            : (settings.sceneOptListLoading ? "Scanning installed Workshop scenes..." : "Click Refresh Scenes to configure individual overrides.")
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                    }

                    Repeater {
                        model: settings.sceneOptScenes

                        delegate: Rectangle {
                            id: sceneCard
                            required property var modelData
                            readonly property bool isExpanded: settings.sceneOptExpandedId === String(modelData.id)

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
                                            text: "ID " + sceneCard.modelData.id + " · " + settings.formatSceneBytes(sceneCard.modelData.pkg_size_bytes)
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
                                        onClicked: settings.toggleSceneOptRow(sceneCard.modelData)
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
                                                variant: String(settings.sceneOptDraft.max_dimension || "inherit") === modelData.value ? "filled" : "outlined"
                                                buttonHeight: 26
                                                horizontalPadding: Theme.spacingS
                                                minimumWidth: 0
                                                onClicked: settings.updateSceneOptDraft("max_dimension", modelData.value)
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
                                                variant: String(settings.sceneOptDraft.fps || "inherit") === modelData.value ? "filled" : "outlined"
                                                buttonHeight: 26
                                                horizontalPadding: Theme.spacingS
                                                minimumWidth: 0
                                                onClicked: settings.updateSceneOptDraft("fps", modelData.value)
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
                                                variant: String(settings.sceneOptDraft.effect_preset || "inherit") === modelData.value ? "filled" : "outlined"
                                                buttonHeight: 26
                                                horizontalPadding: Theme.spacingS
                                                minimumWidth: 0
                                                onClicked: settings.updateSceneOptDraft("effect_preset", modelData.value)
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
                                                variant: String(settings.sceneOptDraft.disable_particles || "inherit") === modelData.value ? "filled" : "outlined"
                                                buttonHeight: 26
                                                horizontalPadding: Theme.spacingS
                                                minimumWidth: 0
                                                onClicked: settings.updateSceneOptDraft("disable_particles", modelData.value)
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
                                                variant: String(settings.sceneOptDraft.idle_seconds || "inherit") === modelData.value ? "filled" : "outlined"
                                                buttonHeight: 26
                                                horizontalPadding: Theme.spacingS
                                                minimumWidth: 0
                                                onClicked: settings.updateSceneOptDraft("idle_seconds", modelData.value)
                                            }
                                        }
                                    }

                                    Flow {
                                        width: parent.width
                                        spacing: Theme.spacingS

                                        DCommon.DButton {
                                            text: settings.sceneOptSaving ? "Saving..." : "Save Override"
                                            iconName: "check"
                                            variant: "filled"
                                            buttonHeight: 28
                                            enabled: !settings.sceneOptSaving
                                            onClicked: settings.saveSceneOptOverride(sceneCard.modelData.id, false)
                                        }

                                        DCommon.DButton {
                                            text: "Reset to Global"
                                            iconName: "restart_alt"
                                            variant: "outlined"
                                            buttonHeight: 28
                                            enabled: !settings.sceneOptSaving
                                            onClicked: settings.saveSceneOptOverride(sceneCard.modelData.id, true)
                                        }

                                        DCommon.DButton {
                                            visible: !!sceneCard.modelData.has_properties
                                            text: settings.scenePropsTargetId === String(sceneCard.modelData.id) ? "Hide Scene Properties" : "Edit Scene Properties"
                                            iconName: "palette"
                                            variant: "tonal"
                                            buttonHeight: 28
                                            enabled: !settings.scenePropsSaving || settings.scenePropsTargetId === String(sceneCard.modelData.id)
                                            onClicked: settings.openScenePropsFor(sceneCard.modelData.id)
                                        }
                                    }

                                    Column {
                                        width: parent.width
                                        visible: settings.scenePropsTargetId === String(sceneCard.modelData.id)
                                        spacing: Theme.spacingXS

                                        StyledText {
                                            width: parent.width
                                            visible: settings.scenePropsError !== ""
                                            text: settings.scenePropsError
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.error
                                            wrapMode: Text.WordWrap
                                        }

                                        StyledText {
                                            width: parent.width
                                            visible: settings.scenePropsLoading
                                            text: "Loading scene properties..."
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceVariantText
                                        }

                                        Repeater {
                                            model: settings.scenePropsList
                                            delegate: Column {
                                                required property var modelData
                                                readonly property string pName: String(modelData.name || "")
                                                readonly property string pType: String(modelData.type || "")
                                                readonly property var pVal: settings.scenePropsDraft[pName] !== undefined ? settings.scenePropsDraft[pName] : modelData.value
                                                width: parent ? parent.width : 200
                                                spacing: 2

                                                DCommon.DToggle {
                                                    visible: pType === "bool"
                                                    width: parent.width
                                                    text: String(modelData.label || pName)
                                                    checked: !!pVal
                                                    onToggled: checked => settings.updateScenePropDraft(pName, checked)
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
                                            visible: !settings.scenePropsLoading && settings.scenePropsList.length > 0
                                            spacing: Theme.spacingXS

                                            DCommon.DButton {
                                                text: settings.scenePropsSaving ? "Saving..." : "Apply Properties"
                                                iconName: "check"
                                                variant: "filled"
                                                buttonHeight: 26
                                                enabled: !settings.scenePropsSaving
                                                onClicked: settings.saveScenePropsFor(sceneCard.modelData.id, false)
                                            }

                                            DCommon.DButton {
                                                text: "Reset Properties"
                                                iconName: "restart_alt"
                                                variant: "outlined"
                                                buttonHeight: 26
                                                enabled: !settings.scenePropsSaving
                                                onClicked: settings.saveScenePropsFor(sceneCard.modelData.id, true)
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
    }

    SearchGate {
        view: wallpaperEnginePage.view
        settingKeys: ["steamApiKey", "steamDownloadMode", "steamUsername", "steamWorkshopDir", "weEnabled", "weMute", "wePaperLayer"]

        SettingsSection {
            title: "Wallpaper Engine (Optional)"
            subtitle: "Steam Workshop tab, official SteamCMD downloader & skwd-paper Scene playback"
            iconName: "sports_esports"
            expanded: false

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["weEnabled", "steamApiKey", "steamDownloadMode", "steamUsername", "steamWorkshopDir", "weMute", "wePaperLayer"]

                ToggleSetting {
                    id: weEnabledSetting
                    settingKey: "weEnabled"
                    label: "Enable Wallpaper Engine & Steam Workshop"
                    description: "Adds the Steam Workshop tab to Wallpaper Downloader and enables hybrid per-monitor playback (Videos play natively in DMS; Scenes use optional skwd-paper)."
                    defaultValue: false
                    onValueChanged: {
                        if (value) {
                            settings.refreshWeStatus();
                        }
                    }
                }
            }

            SearchGate {
                view: wallpaperEnginePage.view
                settingKeys: ["steamApiKey", "steamDownloadMode", "steamUsername", "steamWorkshopDir", "weMute", "wePaperLayer"]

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
                                text: settings.weSteamcmdReady
                                      ? ("SteamCMD (Official Valve CLI): Ready (" + settings.weSteamcmdPath + ")")
                                      : "SteamCMD (Official Valve CLI): Not installed"
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: settings.weSteamcmdReady ? Theme.surfaceText : Theme.surfaceVariantText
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
                                    onClicked: settings.openExternalUrl("https://developer.valvesoftware.com/wiki/SteamCMD")
                                }

                                DCommon.DButton {
                                    text: "Copy Docs URL"
                                    iconName: "content_copy"
                                    variant: "outlined"
                                    buttonHeight: 28
                                    horizontalPadding: Theme.spacingS
                                    onClicked: settings.copyToClipboard("https://developer.valvesoftware.com/wiki/SteamCMD", "SteamCMD Docs URL")
                                }
                            }

                            DCommon.M3WaveProgress {
                                width: parent.width
                                height: Theme.spacingM
                                visible: settings.weInstallBusy
                                value: settings.weInstallProgress
                                isPlaying: settings.weInstallBusy
                            }

                            Flow {
                                width: parent.width
                                spacing: Theme.spacingS

                                DCommon.DButton {
                                    text: settings.weSteamcmdReady ? "Re-verify SteamCMD" : "Download Official SteamCMD"
                                    iconName: settings.weSteamcmdReady ? "verified" : "download"
                                    enabled: !settings.weInstallBusy
                                    onClicked: {
                                        settings.weInstallBusy = true;
                                        settings._weInstallDone = false;
                                        settings._weInstallCancelled = false;
                                        settings.weInstallProgress = 0.0;
                                        settings.weErrorMessage = "";
                                        settings.weStatusMessage = "Starting official SteamCMD download...";
                                        settings.weInstallProcess.running = false;
                                        settings.weInstallProcess.running = true;
                                    }
                                }

                                DCommon.DButton {
                                    text: "Cancel"
                                    iconName: "stop"
                                    variant: "tonal"
                                    danger: true
                                    visible: settings.weInstallBusy
                                    onClicked: {
                                        settings._weInstallCancelled = true;
                                        settings.weInstallProcess.running = false;
                                        settings.weInstallBusy = false;
                                        settings.weInstallProgress = 0.0;
                                        settings.weStatusMessage = "Download cancelled";
                                    }
                                }

                                DCommon.DButton {
                                    text: "Sign in with SteamCMD"
                                    iconName: "terminal"
                                    variant: "tonal"
                                    enabled: settings.weSteamcmdReady && !settings.weInstallBusy
                                    onClicked: settings.launchSteamLogin()
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: Theme.outlineMedium
                            }

                            StyledText {
                                width: parent.width
                                text: settings.wePaperReady
                                      ? ("skwd-paper Scene Engine: Ready (" + settings.wePaperPath + ")")
                                      : "skwd-paper Scene Engine: Not installed (required for Scene wallpapers; Video items play natively in DMS)"
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: settings.wePaperReady ? Theme.surfaceText : Theme.error
                                wrapMode: Text.WordWrap
                            }

                            Column {
                                width: parent.width
                                visible: !settings.wePaperReady
                                spacing: Theme.spacingXS

                                CopyableCommandRow {

                                    settings: wallpaperEnginePage.settings
                                    label: "Fedora / Nobara (COPR)"
                                    command: "sudo dnf copr enable piixini/skwd-wall-v2 && sudo dnf install skwd-paper"
                                }

                                CopyableCommandRow {

                                    settings: wallpaperEnginePage.settings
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
                                text: "Desktop Steam Client: " + (settings.weSteamRunning ? "Running (Auto uses Open in Steam)" : "Not running (Auto uses SteamCMD)")
                                font.pixelSize: Theme.fontSizeSmall
                                color: settings.weSteamRunning ? Theme.primary : Theme.surfaceVariantText
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                width: parent.width
                                text: "Local Workshop Library: " + settings.weLocalTotal + " items ("
                                      + settings.weLocalVideos + " videos, " + settings.weLocalScenes + " scenes)"
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                width: parent.width
                                visible: settings.weStatusMessage !== ""
                                text: settings.weStatusMessage
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.primary
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                width: parent.width
                                visible: settings.weErrorMessage !== ""
                                text: settings.weErrorMessage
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
                                    onClicked: settings.refreshWeStatus()
                                }

                                DCommon.DButton {
                                    text: "Stop Active Scenes"
                                    iconName: "stop_circle"
                                    variant: "tonal"
                                    danger: true
                                    enabled: !settings.weStopProcess.running
                                    onClicked: {
                                        settings.weStopProcess.running = false;
                                        settings.weStopProcess.running = true;
                                    }
                                }
                            }
                        }
                    }

                    SearchGate {
                        view: wallpaperEnginePage.view
                        settingKeys: ["steamDownloadMode"]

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
                    }

                    SearchGate {
                        view: wallpaperEnginePage.view
                        settingKeys: ["steamApiKey"]

                        SecretSetting {

                            settings: wallpaperEnginePage.settings
                            settingKey: "steamApiKey"
                            label: "Steam Web API Key (optional)"
                            description: "Needed for full catalog browsing (free at steamcommunity.com/dev/apikey — enter \"localhost\" as the domain name). Direct Workshop URLs/IDs and Installed (Local) work without a key."
                            linkUrl: "https://steamcommunity.com/dev/apikey"
                            placeholder: "Steam Web API key"
                            defaultValue: ""
                        }
                    }

                    SearchGate {
                        view: wallpaperEnginePage.view
                        settingKeys: ["steamUsername"]

                        StringSetting {
                            settingKey: "steamUsername"
                            label: "Steam Username (for SteamCMD)"
                            description: "Used only when launching Valve's official SteamCMD login in your terminal. No password is stored."
                            placeholder: "Your Steam account name"
                            defaultValue: ""
                        }
                    }

                    SearchGate {
                        view: wallpaperEnginePage.view
                        settingKeys: ["steamWorkshopDir"]

                        StringSetting {
                            settingKey: "steamWorkshopDir"
                            label: "Steam Workshop Directory (optional)"
                            description: "Auto-detects native Steam, Flatpak Steam, and plugin downloads when empty."
                            placeholder: "~/.local/share/Steam/steamapps/workshop/content/431960"
                            defaultValue: ""
                            onValueChanged: {
                                if (settings.loadValue("weEnabled", false)) {
                                    settings.refreshWeStatus();
                                }
                            }
                        }
                    }

                    SearchGate {
                        view: wallpaperEnginePage.view
                        settingKeys: ["wePaperLayer"]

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
                    }

                    StyledText {
                        visible: CompositorService.isNiri
                        width: parent.width
                        text: "Recommended Niri rule for smooth Scene preloading underneath transitions: layer-rule { match namespace=\"^skwd-paper.*\"; place-within-backdrop true; }"
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }

                    SearchGate {
                        view: wallpaperEnginePage.view
                        settingKeys: ["weMute"]

                        ToggleSetting {
                            settingKey: "weMute"
                            label: "Mute Wallpaper Engine Scenes"
                            description: "Starts skwd-paper Scene wallpapers muted."
                            defaultValue: true
                        }
                    }
                }
            }
        }
    }
}
