import QtQuick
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
    property real slatCount: pluginData.slatCount || 16.0
    property bool autoProcessAI: pluginData.autoProcessAI || false
    property string renderLayer: pluginData.renderLayer || "background"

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

    Process {
        id: aiProcess
        property string wallpaperPath: ""

        command: ["python3", String(Qt.resolvedUrl("./scripts/draw_extractor.py")).replace("file://", ""), "--input", wallpaperPath]

        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim()) {
                    console.info("DmsSkwdTransitions AI Extractor:", text.trim());
                }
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
                WlrLayershell.namespace: "dms:wallpaper-transition"
                WlrLayershell.layer: root.effectiveLayer
                WlrLayershell.exclusionMode: ExclusionMode.Ignore

                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true

                color: "transparent"
                visible: isTransitioning

                Region {
                    id: emptyRegion
                }
                mask: emptyRegion

                readonly property string currentScreenWallpaper: SessionData.getMonitorWallpaper(modelData.name) || SessionData.wallpaperPath || ""
                property string lastWallpaper: ""
                property string targetWallpaper: ""
                property real transitionProgress: 0.0
                property bool isTransitioning: false
                property real drawOriginX: 0.5
                property real drawOriginY: 0.38

                Component.onCompleted: {
                    if (currentScreenWallpaper) {
                        lastWallpaper = currentScreenWallpaper;
                    }
                }

                onCurrentScreenWallpaperChanged: {
                    if (!root.enabled) return;
                    const newPath = currentScreenWallpaper;
                    if (!newPath || newPath.startsWith("#")) return;

                    if (!lastWallpaper) {
                        lastWallpaper = newPath;
                        return;
                    }

                    if (newPath === lastWallpaper) return;

                    if (isTransitioning) {
                        springAnim.running = false;
                        lastWallpaper = targetWallpaper;
                    }

                    targetWallpaper = newPath;
                    isTransitioning = true;
                    drawOriginX = 0.35 + Math.random() * 0.3;
                    drawOriginY = 0.25 + Math.random() * 0.3;

                    if (root.autoProcessAI) {
                        aiProcess.wallpaperPath = newPath;
                        aiProcess.running = true;
                    }

                    startDelayTimer.restart();
                }

                Timer {
                    id: startDelayTimer
                    interval: 32
                    repeat: false
                    onTriggered: springAnim.startSpring()
                }

                // Motor físico y cinemático de transiciones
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
                        running = true;
                    }

                    onTriggered: {
                        const dt = Math.min(frameTime > 0.0 ? frameTime : 0.016, 0.05);

                        if (root.effect === "drawing") {
                            // Curva cinemática deliberada de 4.5s mínimo para dibujo progresivo y acuarela
                            const totalDuration = Math.max(root.durationMs / 1000.0, 4.5);
                            elapsedTime += dt;
                            const t = Math.min(elapsedTime / totalDuration, 1.0);

                            // InOutQuad suave para que el lápiz trace visiblemente y la acuarela fluya
                            const eased = t < 0.5 ? 2.0 * t * t : 1.0 - Math.pow(-2.0 * t + 2.0, 2) / 2.0;
                            transWindow.transitionProgress = eased;

                            if (t >= 1.0) {
                                transWindow.transitionProgress = 1.0;
                                running = false;
                                transWindow.isTransitioning = false;
                                transWindow.lastWallpaper = transWindow.targetWallpaper;
                            }
                        } else {
                            // Ecuación de resorte críticamente amortiguado de skwd-wall: omega = 6.64 / seg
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
                                transWindow.isTransitioning = false;
                                transWindow.lastWallpaper = transWindow.targetWallpaper;
                            }
                        }
                    }
                }

                Item {
                    anchors.fill: parent

                    Image {
                        id: imgPrevious
                        anchors.fill: parent
                        width: modelData.width
                        height: modelData.height
                        sourceSize: Qt.size(modelData.width, modelData.height)
                        source: transWindow.lastWallpaper ? (transWindow.lastWallpaper.startsWith("file://") ? transWindow.lastWallpaper : "file://" + transWindow.lastWallpaper) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: false
                        cache: true
                    }

                    ShaderEffectSource {
                        id: srcPrevious
                        anchors.fill: parent
                        sourceItem: imgPrevious
                        hideSource: true
                        live: transWindow.isTransitioning
                        textureSize: Qt.size(modelData.width, modelData.height)
                    }

                    Image {
                        id: imgTarget
                        anchors.fill: parent
                        width: modelData.width
                        height: modelData.height
                        sourceSize: Qt.size(modelData.width, modelData.height)
                        source: transWindow.targetWallpaper ? (transWindow.targetWallpaper.startsWith("file://") ? transWindow.targetWallpaper : "file://" + transWindow.targetWallpaper) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: false
                        cache: true
                    }

                    ShaderEffectSource {
                        id: srcTarget
                        anchors.fill: parent
                        sourceItem: imgTarget
                        hideSource: true
                        live: transWindow.isTransitioning
                        textureSize: Qt.size(modelData.width, modelData.height)
                    }

                    Loader {
                        id: effectLoader
                        anchors.fill: parent
                        active: transWindow.isTransitioning
                        sourceComponent: root.effect === "cosmic-vortex" ? cosmicVortexComp
                                       : root.effect === "sunlit-arcade" ? sunlitArcadeComp
                                       : root.effect === "glitch" ? glitchComp
                                       : root.effect === "drawing" ? drawingComp
                                       : slatTurnComp
                    }

                    Component {
                        id: cosmicVortexComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: srcPrevious
                            property variant source2: srcTarget
                            property real progress: transWindow.transitionProgress
                            property real twistStrength: 8.0
                            property real chromatic: 1.0
                            property real fillMode: 2.0
                            property real imageWidth1: modelData.width
                            property real imageHeight1: modelData.height
                            property real imageWidth2: modelData.width
                            property real imageHeight2: modelData.height
                            property real screenWidth: modelData.width
                            property real screenHeight: modelData.height
                            property vector4d fillColor: Qt.vector4d(0, 0, 0, 1)

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_cosmic_vortex.frag.qsb")
                        }
                    }

                    Component {
                        id: slatTurnComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: srcPrevious
                            property variant source2: srcTarget
                            property real progress: transWindow.transitionProgress
                            property real slatCount: root.slatCount
                            property real stagger: 0.35
                            property real fillMode: 2.0
                            property real imageWidth1: modelData.width
                            property real imageHeight1: modelData.height
                            property real imageWidth2: modelData.width
                            property real imageHeight2: modelData.height
                            property real screenWidth: modelData.width
                            property real screenHeight: modelData.height
                            property vector4d fillColor: Qt.vector4d(0, 0, 0, 1)

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_slat_turn.frag.qsb")
                        }
                    }

                    Component {
                        id: sunlitArcadeComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: srcPrevious
                            property variant source2: srcTarget
                            property real progress: transWindow.transitionProgress
                            property real rayIntensity: 1.0
                            property real raySpeed: 1.0
                            property real fillMode: 2.0
                            property real imageWidth1: modelData.width
                            property real imageHeight1: modelData.height
                            property real imageWidth2: modelData.width
                            property real imageHeight2: modelData.height
                            property real screenWidth: modelData.width
                            property real screenHeight: modelData.height
                            property vector4d fillColor: Qt.vector4d(0, 0, 0, 1)

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_sunlit_arcade.frag.qsb")
                        }
                    }

                    Component {
                        id: glitchComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: srcPrevious
                            property variant source2: srcTarget
                            property real progress: transWindow.transitionProgress
                            property real glitchScale: 1.0
                            property real chromatic: 1.0
                            property real fillMode: 2.0
                            property real imageWidth1: modelData.width
                            property real imageHeight1: modelData.height
                            property real imageWidth2: modelData.width
                            property real imageHeight2: modelData.height
                            property real screenWidth: modelData.width
                            property real screenHeight: modelData.height
                            property vector4d fillColor: Qt.vector4d(0, 0, 0, 1)

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_glitch.frag.qsb")
                        }
                    }

                    Component {
                        id: drawingComp
                        ShaderEffect {
                            anchors.fill: parent
                            property variant source1: srcPrevious
                            property variant source2: srcTarget
                            property real progress: transWindow.transitionProgress
                            property real inkDensity: 1.0
                            property real paperShade: 0.05
                            property real fillMode: 2.0
                            property real imageWidth1: modelData.width
                            property real imageHeight1: modelData.height
                            property real imageWidth2: modelData.width
                            property real imageHeight2: modelData.height
                            property real screenWidth: modelData.width
                            property real screenHeight: modelData.height
                            property real originX: transWindow.drawOriginX
                            property real originY: transWindow.drawOriginY
                            property real unused1: 0.0
                            property real unused2: 0.0
                            property vector4d fillColor: Qt.vector4d(0, 0, 0, 1)

                            fragmentShader: Qt.resolvedUrl("./shaders/qsb/wp_drawing.frag.qsb")
                        }
                    }
                }
            }
        }
    }
}
