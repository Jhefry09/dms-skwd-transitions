import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.Widgets
import qs.DCommon.Widgets as DCommon
import qs.Services

CategoryPage {
    id: powerPage

    SearchGate {
        view: powerPage.view
        settingKeys: ["powerProfileOverride", "powerProfilesEnabled", "powerRestoreWallpaperOnAC"]

        SettingsSection {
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
                        text: "System: " + (settings.hostHasBattery
                            ? ((settings.hostOnBattery ? "On Battery " : "Plugged In ") + settings.hostBatteryLevel + "%")
                            : "No battery detected (AC)")
                            + " · Profile: " + settings.hostSystemPowerProfile
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        width: parent.width
                        text: "Active Plugin Profile: " + settings.matchedPowerProfileName()
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.primary
                        wrapMode: Text.WordWrap
                    }
                }
            }

            SearchGate {
                view: powerPage.view
                settingKeys: ["powerProfilesEnabled"]

                ToggleSetting {
                    settingKey: "powerProfilesEnabled"
                    label: "Enable Automatic Power Profiles"
                    description: "Evaluates profiles top-to-bottom using live UPower/BatteryService and PowerProfileWatcher signals (zero polling)."
                    defaultValue: true
                }
            }

            SearchGate {
                view: powerPage.view
                settingKeys: ["powerProfileOverride"]

                SelectionSetting {
                    settingKey: "powerProfileOverride"
                    label: "Profile Selection"
                    description: "Leave on Automatic to follow system power state, or force a profile manually."
                    defaultValue: ""
                    options: settings.powerOverrideOptions()
                }
            }

            SearchGate {
                view: powerPage.view
                settingKeys: ["powerRestoreWallpaperOnAC"]

                ToggleSetting {
                    settingKey: "powerRestoreWallpaperOnAC"
                    label: "Restore Animated Wallpaper on AC Reconnect"
                    description: "When returning to a profile that allows videos/scenes, restores the wallpaper that was skipped on battery (unless you manually picked another)."
                    defaultValue: true
                }
            }

            Flow {
                width: parent.width
                spacing: Theme.spacingS

                DCommon.DButton {
                    text: "New Profile"
                    iconName: "add"
                    variant: "filled"
                    onClicked: settings.createNewPowerProfile()
                }

                DCommon.DButton {
                    text: "Reset Default Profiles"
                    iconName: "restart_alt"
                    variant: "outlined"
                    onClicked: settings.persistPowerProfiles(settings.defaultPowerProfiles())
                }
            }

            Repeater {
                model: settings.powerProfilesList

                delegate: Rectangle {
                    id: profCard
                    required property var modelData
                    required property int index
                    readonly property bool isExpanded: settings.powerExpandedId === String(modelData.id || "")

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
                                onToggled: checked => settings.updatePowerProfileField(profCard.index, "enabled", checked)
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
                                    text: settings.powerProfileSummary(profCard.modelData)
                                    font.pixelSize: Math.max(10, Theme.fontSizeSmall - 1)
                                    color: Theme.surfaceVariantText
                                    elide: Text.ElideRight
                                }
                            }

                            DCommon.DActionButton {
                                iconName: "arrow_upward"
                                tooltipText: "Higher priority"
                                enabled: profCard.index > 0
                                onClicked: settings.movePowerProfile(profCard.index, -1)
                            }

                            DCommon.DActionButton {
                                iconName: "arrow_downward"
                                tooltipText: "Lower priority"
                                enabled: profCard.index < settings.powerProfilesList.length - 1
                                onClicked: settings.movePowerProfile(profCard.index, 1)
                            }

                            DCommon.DActionButton {
                                iconName: profCard.isExpanded ? "expand_less" : "edit"
                                tooltipText: profCard.isExpanded ? "Collapse" : "Edit profile"
                                onClicked: settings.powerExpandedId = profCard.isExpanded ? "" : String(profCard.modelData.id || "")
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
                                onEditingFinished: settings.updatePowerProfileField(profCard.index, "name", text.trim() || "Profile")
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
                                        onClicked: settings.updatePowerProfileField(profCard.index, "matchPowerSource", modelData.value)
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
                                        onClicked: settings.updatePowerProfileField(profCard.index, "matchSystemProfile", modelData.value)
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
                                        onClicked: settings.updatePowerProfileField(profCard.index, "matchMaxBatteryPct", modelData.value)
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
                                        onClicked: settings.updatePowerProfileField(profCard.index, "videoPolicy", modelData.value)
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
                                        onClicked: settings.updatePowerProfileField(profCard.index, "weScenePolicy", modelData.value)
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
                                            onClicked: settings.updatePowerProfileField(profCard.index, "sceneMaxDimension", modelData.value)
                                        }
                                    }
                                    Repeater {
                                        model: [{ label: "15 FPS", value: 15 }, { label: "24 FPS", value: 24 }, { label: "30 FPS", value: 30 }]
                                        delegate: DCommon.DButton {
                                            required property var modelData
                                            text: modelData.label
                                            variant: Number(profCard.modelData.sceneMaxFps || 0) === modelData.value ? "filled" : "outlined"
                                            buttonHeight: 24; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                            onClicked: settings.updatePowerProfileField(profCard.index, "sceneMaxFps", modelData.value)
                                        }
                                    }
                                }
                                DCommon.DToggle {
                                    width: parent.width
                                    text: "Disable particles in Optimize mode"
                                    checked: !!profCard.modelData.sceneDisableParticles
                                    onToggled: checked => settings.updatePowerProfileField(profCard.index, "sceneDisableParticles", checked)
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
                                        onClicked: settings.updatePowerProfileField(profCard.index, "transitionMode", modelData.value)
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
                                        onClicked: settings.updatePowerProfileField(profCard.index, "qualityOverride", modelData.value)
                                    }
                                }
                                Repeater {
                                    model: [{ label: "Inherit Scale", value: 0 }, { label: "0.5x", value: 0.5 }, { label: "0.75x", value: 0.75 }, { label: "1.0x", value: 1.0 }]
                                    delegate: DCommon.DButton {
                                        required property var modelData
                                        text: modelData.label
                                        variant: Number(profCard.modelData.renderScaleOverride || 0) === modelData.value ? "filled" : "outlined"
                                        buttonHeight: 26; horizontalPadding: Theme.spacingS; minimumWidth: 0
                                        onClicked: settings.updatePowerProfileField(profCard.index, "renderScaleOverride", modelData.value)
                                    }
                                }
                            }

                            DCommon.DToggle {
                                width: parent.width
                                text: "Pause AI Auto-Preparation (dms-draw-prep)"
                                checked: !!profCard.modelData.disableAutoPrepAI
                                onToggled: checked => settings.updatePowerProfileField(profCard.index, "disableAutoPrepAI", checked)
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
                                        onClicked: settings.updatePowerProfileField(profCard.index, "idleOverlayOverride", modelData.value)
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
                                    onClicked: settings.duplicatePowerProfile(profCard.index)
                                }

                                DCommon.DButton {
                                    text: "Delete"
                                    iconName: "delete"
                                    variant: "tonal"
                                    danger: true
                                    buttonHeight: 26
                                    enabled: settings.powerProfilesList.length > 1
                                    onClicked: settings.deletePowerProfile(profCard.index)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
