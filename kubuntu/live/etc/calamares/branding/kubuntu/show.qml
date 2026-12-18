// What the installer shows while it copies: the logo and one line that Linda reads.
import QtQuick 2.0
import calamares.slideshow 1.0

Presentation {
    Slide {
        Rectangle { anchors.fill: parent; color: "#06060b" }
        Image {
            id: logo
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -40
            width: Math.min(parent.width, parent.height) * 0.35
            height: width
            fillMode: Image.PreserveAspectFit
            source: "logo.png"
        }
        Text {
            anchors.top: logo.bottom
            anchors.topMargin: 24
            anchors.horizontalCenter: parent.horizontalCenter
            color: "white"
            font.pixelSize: 26
            text: "Installing Nova OS. This takes a few minutes."
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
    }
}
