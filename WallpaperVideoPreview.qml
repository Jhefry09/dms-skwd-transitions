import QtQuick
import QtMultimedia

Item {
    id: root

    property url source: ""
    property bool playing: true
    readonly property bool hasVideo: player.hasVideo
    readonly property bool ready: player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia
    readonly property bool failed: player.error !== MediaPlayer.NoError

    function syncPlayback() {
        if (!source || source.toString() === "") {
            player.stop();
            return;
        }
        if (playing) {
            player.play();
        } else {
            player.pause();
        }
    }

    onSourceChanged: syncPlayback()
    onPlayingChanged: syncPlayback()
    Component.onCompleted: syncPlayback()
    Component.onDestruction: player.stop()

    AudioOutput {
        id: silentAudio
        muted: true
        volume: 0.0
    }

    VideoOutput {
        id: videoOut
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
    }

    MediaPlayer {
        id: player
        source: root.source
        loops: MediaPlayer.Infinite
        audioOutput: silentAudio
        videoOutput: videoOut
    }
}
