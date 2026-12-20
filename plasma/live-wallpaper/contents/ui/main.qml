import QtQuick
import QtMultimedia
import org.kde.plasma.plasmoid

// A video that plays on a loop behind the desktop. Without an AudioOutput the
// player is silent, which is what a wallpaper should be.
WallpaperItem {
    id: root

    readonly property string videoSource: root.configuration.VideoSource || ""

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    MediaPlayer {
        id: player
        source: root.videoSource
        loops: MediaPlayer.Infinite
        videoOutput: videoOut
        onErrorOccurred: (error, message) => console.warn("Live wallpaper:", message)
    }

    VideoOutput {
        id: videoOut
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
    }

    onVideoSourceChanged: {
        if (videoSource !== "") {
            player.play()
        } else {
            player.stop()
        }
    }

    Component.onCompleted: {
        if (videoSource !== "") {
            player.play()
        }
    }
}
