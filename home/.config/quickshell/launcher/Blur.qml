import QtQuick
import QtQuick.Effects

// blurred wallpaper behind the glass. Loaded separately, so a missing effects module only costs the blur.
Item {
    id: bl
    property url source
    Image {
        id: img
        anchors.fill: parent
        source: bl.source
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize.width: 1920
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: img
        blurEnabled: true
        blurMax: 64
        blur: 1.0
        saturation: 0.15
        brightness: -0.12
        visible: img.status === Image.Ready
    }
}
