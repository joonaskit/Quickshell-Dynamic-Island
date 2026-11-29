import "../.."
import QtQuick
import QtQuick.Layouts

// A small switch with a title and a line of text, for options inside an opened row
// (a Bluetooth device, a saved network)
RowLayout {
    id: option
    property string title: ""
    property string description: ""
    property bool checked: false
    signal toggled()

    Layout.fillWidth: true
    spacing: 10

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 1

        Text {
            text: option.title
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
            color: Theme.textPrimary
        }

        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: option.description
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: 10
            color: Theme.textSecondary
        }
    }

    ToggleSwitch {
        trackWidth: 36
        trackHeight: 20
        knobInset: 2
        checked: option.checked
        onClicked: option.toggled()
    }
}
