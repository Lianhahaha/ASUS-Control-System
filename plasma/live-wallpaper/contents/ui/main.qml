import QtQuick
import QtMultimedia
import org.kde.plasma.plasmoid

WallpaperItem {
    id: root

    readonly property string videoSource: root.configuration.VideoSource || ""

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    // One short-lived player per video. Changing the source replaces the
    // whole delegate, so a new video always starts from a clean player
    // instead of reusing one that was already loaded.
    Repeater {
        model: root.videoSource !== "" ? [root.videoSource] : []

        delegate: Item {
            anchors.fill: parent

            MediaPlayer {
                id: player
                source: modelData
                loops: MediaPlayer.Infinite
                videoOutput: output
                onErrorOccurred: (error, message) => console.warn("Live wallpaper:", message)
                Component.onCompleted: play()
            }

            VideoOutput {
                id: output
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
            }
        }
    }
}
