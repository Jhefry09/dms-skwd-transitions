import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.Widgets

PluginSettings {
    id: root
    pluginId: "dmsSkwdTransitions"

    StyledText {
        width: parent.width
        text: "Skwd Transitions & GPU Shaders"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        text: "Autonomous GPU shader animations and progressive AI drawing reveal for wallpaper transitions."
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

    SelectionSetting {
        settingKey: "effect"
        label: "Transition Effect"
        description: "Select the GPU shader used when switching wallpapers."
        defaultValue: "slat-turn"
        options: [
            { label: "Cosmic Singularity (Gravitational Vortex)", value: "cosmic-vortex" },
            { label: "Spinning Photo Slats (3D)", value: "slat-turn" },
            { label: "Sunlit Arcade (Volumetric Rays)", value: "sunlit-arcade" },
            { label: "Digital Glitch & Chromatic Aberration", value: "glitch" },
            { label: "Drawing & Watercolor Reveal", value: "drawing" }
        ]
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

    SliderSetting {
        settingKey: "durationMs"
        label: "Transition Duration"
        description: "Animation length in milliseconds."
        defaultValue: 1500
        minimum: 500
        maximum: 4000
        unit: "ms"
        leftIcon: "timer"
    }

    SliderSetting {
        settingKey: "slatCount"
        label: "Slat Count (for Slat Turn)"
        description: "Number of rotating vertical slats across the screen."
        defaultValue: 16
        minimum: 6
        maximum: 32
        unit: "slats"
        leftIcon: "view_column"
    }

    ToggleSetting {
        settingKey: "autoProcessAI"
        label: "Background AI Stroke Extraction"
        description: "Automatically extracts lineart maps using onnxruntime when a new wallpaper is selected."
        defaultValue: false
    }
}
