import QtQuick

Rectangle {
    id: root
    property int stage
    color: "#06060b"
    Image {
        anchors.centerIn: parent
        source: "file:///usr/share/icons/hicolor/scalable/places/nova-os.svg"
        sourceSize: Qt.size(160, 160)
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            NumberAnimation { from: 1; to: 0.5; duration: 900 }
            NumberAnimation { from: 0.5; to: 1; duration: 900 }
        }
    }
}
