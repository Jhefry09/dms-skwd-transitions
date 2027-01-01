import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.Widgets
import Quickshell
import qs.Services

CategoryPage {
    id: generalPage

    SearchGate {
        view: generalPage.view
        settingKeys: ["renderLayer"]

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
    }

    SearchGate {
        view: generalPage.view
        settingKeys: ["blurOnOverview"]

        ToggleSetting {
            visible: CompositorService.isNiri
            settingKey: "blurOnOverview"
            label: "Follow DMS Overview Blur"
            description: "Blurs active transitions during Niri Overview when DMS 'Blur on overview' is enabled."
            defaultValue: true
        }
    }

    StyledText {
        visible: CompositorService.isNiri
        width: parent.width
        text: "Niri Overview backdrop uses a layer-rule for namespace \"^dms:wallpaper-transition$\" with place-within-backdrop true in ~/.config/niri/config.kdl. When Wallpaper Engine is enabled on Background, transitions use \"dms:wallpaper-transition-stage\" above the backdrop so skwd-paper scenes preload underneath without covering desktop widgets."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    SearchGate {
        view: generalPage.view
        settingKeys: ["useStudioPresetDuration"]

        ToggleSetting {
            id: studioPresetSetting
            visible: settings.hasAnyStudio()
            settingKey: "useStudioPresetDuration"
            label: "Use Studio Preset Timing"
            description: "Uses each Studio transition's designed duration (3.0s - 3.9s). Turn off to override with Transition Duration."
            defaultValue: true
        }
    }

    SearchGate {
        view: generalPage.view
        settingKeys: ["durationMs"]

        SliderSetting {
            visible: settings.hasNonDrawing() && (!settings.hasAnyStudio() || !studioPresetSetting.value || settings.hasStandardOrClassic())
            settingKey: "durationMs"
            label: "Transition Duration"
            description: "Animation length in milliseconds for Standard/Classic effects (and Studio effects when preset timing is off)."
            defaultValue: 1500
            minimum: 500
            maximum: 6000
            unit: "ms"
            leftIcon: "timer"
        }
    }

    SearchGate {
        view: generalPage.view
        settingKeys: ["idleOverlayMode"]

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
    }

    SearchGate {
        view: generalPage.view
        settingKeys: ["shaderQuality"]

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
    }

    SearchGate {
        view: generalPage.view
        settingKeys: ["renderScale"]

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
    }
}
