import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.Widgets
import qs.DCommon.Widgets as DCommon

CategoryPage {
    id: effectsPage

    Rectangle {
        id: effectsCard
        width: parent.width
        implicitHeight: effectsCardCol.implicitHeight + Theme.spacingM * 2
        radius: Theme.cornerRadius
        color: Theme.cardSurface
        border.width: 1
        border.color: Theme.outlineMedium

        function loadValue() {
            const rawSel = settings.loadValue("selectedEffects", null);
            const legacyEff = settings.loadValue("effect", "slat-turn");
            settings.selectedEffects = settings.normalizeEffects(rawSel, legacyEff);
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
                text: settings.selectedEffects.length === 1
                      ? ("Single mode: " + settings.effectLabel(settings.selectedEffects[0]) + " (pick more than 1 for random mode)")
                      : ("Random mode: " + settings.selectedEffects.length + " selected (rotates randomly without repeats)")
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }

            Flow {
                width: parent.width
                spacing: Theme.spacingXS

                Repeater {
                    model: settings.effectFamilies

                    delegate: DCommon.DButton {
                        required property var modelData
                        text: settings.familyButtonText(modelData)
                        variant: settings.activeFamilyTab === modelData.id ? "filled" : "tonal"
                        onClicked: settings.activeFamilyTab = modelData.id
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
                    model: settings.filteredEffects()

                    delegate: DCommon.DButton {
                        required property var modelData
                        readonly property bool active: settings.selectedEffects.indexOf(modelData.value) !== -1
                        text: modelData.label
                        iconName: active ? "check" : ""
                        variant: active ? "filled" : "tonal"
                        onClicked: settings.toggleEffect(modelData.value)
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
                    onClicked: settings.selectCurrentTab()
                }

                DCommon.DButton {
                    text: "Clear Tab"
                    iconName: "remove_done"
                    variant: "tonal"
                    onClicked: settings.clearCurrentTab()
                }

                DCommon.DButton {
                    text: "Studio Pack (5)"
                    iconName: "auto_awesome"
                    variant: "tonal"
                    onClicked: settings.saveSelectedEffects(settings.studioEffectIds())
                }

                DCommon.DButton {
                    text: "All (" + settings.effectCatalog.length + ")"
                    iconName: "select_all"
                    variant: "tonal"
                    onClicked: settings.saveSelectedEffects(settings.validEffectIds())
                }

                DCommon.DButton {
                    text: "Preview Transition"
                    iconName: "play_arrow"
                    enabled: settings.activeCurrentFile !== ""
                    onClicked: settings.saveValue("previewNonce", Date.now())
                }
            }
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["studioColorMode", "cutoutBgColor", "cutoutAccent1Color", "cutoutAccent2Color", "slatBgColor", "slatEdgeColor", "relaySeamColor", "arcadeBgColor", "arcadeFloorColor", "arcadeColumnColor", "arcadeStoneColor", "heartFillColor", "heartBorderColor", "heartFrameColor", "heartWashColor"]

        SelectionSetting {
            id: studioColorModeSetting
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasAnyStudio()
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
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["cutoutAccent1Color", "cutoutAccent2Color", "cutoutBgColor", "cutoutLobes", "cutoutMonochrome"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasEffect("photo-cutout")
            title: "Photo Cutout (Studio)"
            subtitle: "Scallop lobes, monochrome phase & cutout colors"
            iconName: "content_cut"

            SearchGate {
                view: effectsPage.view
                settingKeys: ["cutoutLobes"]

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
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["cutoutMonochrome"]

                ToggleSetting {
                    settingKey: "cutoutMonochrome"
                    label: "Monochrome Phase"
                    description: "Passes the cutout through a high-contrast monochrome stage before revealing color."
                    defaultValue: true
                }
            }

            StyledText {
                visible: studioColorModeSetting.value !== "custom"
                width: parent.width
                text: "Set 'Studio Color Palette' above to Custom Colors to edit Photo Cutout colors."
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["cutoutBgColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "cutoutBgColor"
                    label: "Backdrop Color"
                    description: "Paper frame shown behind the scalloped cutout."
                    defaultValue: "#f1ebd8"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["cutoutAccent1Color"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "cutoutAccent1Color"
                    label: "Right Panel Color"
                    description: "First accent stripe sliding in from the right."
                    defaultValue: "#b9c8ff"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["cutoutAccent2Color"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "cutoutAccent2Color"
                    label: "Bottom Panel Color"
                    description: "Second accent stripe rising from the bottom."
                    defaultValue: "#ff542e"
                }
            }
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["slatBgColor", "slatCount", "slatEdgeColor"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasEffect("slat-turn")
            title: "Spinning Slats 3D (Studio)"
            subtitle: "Slat count & 3D edge/backdrop colors"
            iconName: "view_column"

            SearchGate {
                view: effectsPage.view
                settingKeys: ["slatCount"]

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
            }

            StyledText {
                visible: studioColorModeSetting.value !== "custom"
                width: parent.width
                text: "Set 'Studio Color Palette' above to Custom Colors to edit Spinning Slats colors."
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["slatBgColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "slatBgColor"
                    label: "Studio Backdrop Color"
                    description: "Background color visible behind rotating 3D slats."
                    defaultValue: "#e9e5dd"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["slatEdgeColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "slatEdgeColor"
                    label: "Slat Edge Material Color"
                    description: "Color of the lit 3D sides while slats rotate."
                    defaultValue: "#e9e4d8"
                }
            }
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["relaySeamColor", "relayZoom"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasEffect("crop-relay")
            title: "Crop Relay (Studio)"
            subtitle: "Sliding band zoom & seam divider color"
            iconName: "crop"

            SearchGate {
                view: effectsPage.view
                settingKeys: ["relayZoom"]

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
            }

            StyledText {
                visible: studioColorModeSetting.value !== "custom"
                width: parent.width
                text: "Set 'Studio Color Palette' above to Custom Colors to edit Seam Color."
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["relaySeamColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "relaySeamColor"
                    label: "Divider Seam Color"
                    description: "Color of the thin vertical split line."
                    defaultValue: "#f1ebd8"
                }
            }
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["arcadeBgColor", "arcadeColumnColor", "arcadeFloorColor", "arcadeStoneColor"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasEffect("sunlit-arcade")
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

            SearchGate {
                view: effectsPage.view
                settingKeys: ["arcadeBgColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "arcadeBgColor"
                    label: "Sky / Backdrop Color"
                    description: "Ambient background behind the arcade."
                    defaultValue: "#0c1015"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["arcadeFloorColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "arcadeFloorColor"
                    label: "Floor Color"
                    description: "Reflective floor plane pigment."
                    defaultValue: "#1f252c"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["arcadeColumnColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "arcadeColumnColor"
                    label: "Columns & Cornice Color"
                    description: "Primary architectural column surfaces."
                    defaultValue: "#b5bfcb"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["arcadeStoneColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "arcadeStoneColor"
                    label: "Capitals & Dentils Color"
                    description: "Trim bases, capitals, and dentil details."
                    defaultValue: "#46494e"
                }
            }
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["heartBorderColor", "heartFillColor", "heartFrameColor", "heartWashColor"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasEffect("paper-heart")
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

            SearchGate {
                view: effectsPage.view
                settingKeys: ["heartFillColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "heartFillColor"
                    label: "Heart Fill Color"
                    description: "Initial cutout color before the new wallpaper prints inside."
                    defaultValue: "#e94b42"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["heartBorderColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "heartBorderColor"
                    label: "Paper Border Color"
                    description: "Accent border while the heart rises as paper."
                    defaultValue: "#ffbeb3"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["heartFrameColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "heartFrameColor"
                    label: "Print Frame Color"
                    description: "Matting outline shown when the photo prints into the heart."
                    defaultValue: "#f1ebd8"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["heartWashColor"]

                ColorSetting {
                    visible: studioColorModeSetting.value === "custom"
                    settingKey: "heartWashColor"
                    label: "Backdrop Wash Color"
                    description: "Tint overlaid onto the outgoing wallpaper."
                    defaultValue: "#1b1824"
                }
            }
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["standardColorMode", "standardTintColor"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasColorStandard()
            title: "Standard Transitions Style"
            subtitle: "Tint / fade color for Ink Splash, Inkwell Drop, Circle Crop, Puzzle Flip & Fade Color"
            iconName: "palette"

            SearchGate {
                view: effectsPage.view
                settingKeys: ["standardColorMode", "standardTintColor"]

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
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["standardTintColor"]

                ColorSetting {
                    visible: standardColorModeSetting.value === "custom"
                    settingKey: "standardTintColor"
                    label: "Tint / Backdrop Color"
                    description: "Used for Fade Color, Circle Crop backdrop, Puzzle Flip divider, and Ink accent."
                    defaultValue: "#000000"
                }
            }
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["sandDensity"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasAnySandSelected()
            title: "Sand 3D"
            subtitle: "Particle grain density for all 9 Sand 3D transitions"
            iconName: "grain"

            SearchGate {
                view: effectsPage.view
                settingKeys: ["sandDensity"]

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
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["vortexChromatic", "vortexColorMode", "vortexGlowPrimary", "vortexGlowSecondary", "vortexTwist"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasEffect("cosmic-vortex")
            title: "Cosmic Vortex"
            subtitle: "Gravitational twist, chromatic split & nebula glow colors"
            iconName: "cyclone"

            SearchGate {
                view: effectsPage.view
                settingKeys: ["vortexTwist"]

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
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["vortexChromatic"]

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
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["vortexColorMode", "vortexGlowPrimary", "vortexGlowSecondary"]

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
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["vortexGlowPrimary"]

                ColorSetting {
                    visible: vortexColorModeSetting.value === "custom"
                    settingKey: "vortexGlowPrimary"
                    label: "Primary Glow Color"
                    description: "Initial accretion ring color."
                    defaultValue: "#8c33ff"
                }
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["vortexGlowSecondary"]

                ColorSetting {
                    visible: vortexColorModeSetting.value === "custom"
                    settingKey: "vortexGlowSecondary"
                    label: "Secondary Glow Color"
                    description: "Final shockwave tint as the horizon expands."
                    defaultValue: "#1ad9ff"
                }
            }
        }
    }

    SearchGate {
        view: effectsPage.view
        settingKeys: ["glitchChromatic", "glitchRows", "glitchScale"]

        SettingsSection {
            visible: effectsPage.view.filtering || effectsPage.view.revealSingle || settings.hasEffect("glitch")
            title: "Digital Glitch"
            subtitle: "Slice displacement, chromatic split & scanline density"
            iconName: "bolt"

            SearchGate {
                view: effectsPage.view
                settingKeys: ["glitchScale"]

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
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["glitchChromatic"]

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
            }

            SearchGate {
                view: effectsPage.view
                settingKeys: ["glitchRows"]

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
        }
    }
}
