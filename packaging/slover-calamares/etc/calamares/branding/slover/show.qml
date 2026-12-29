import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Item {
    width: parent ? parent.width : 800
    height: parent ? parent.height : 600
    Rectangle { anchors.fill: parent; color: "#12333a" }
    ColumnLayout {
        anchors.centerIn: parent
        spacing: 18
        Text {
            text: "Slover GNU/Linux"
            color: "#35bfa4"
            font.pixelSize: 42
            font.bold: true
            Layout.alignment: Qt.AlignHCenter
        }
        Text {
            text: "Slackware Current · SysVinit · slapt-get · .txz"
            color: "#ffffff"
            font.pixelSize: 18
            Layout.alignment: Qt.AlignHCenter
        }
    }
}
