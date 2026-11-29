import "../.."
import QtQuick
import QtQuick.Layouts

// One pairing request from the shell's Bluetooth agent (BluetoothService.pairingRequests):
// a code to confirm, a PIN or code to type, or a code to type on the device. The island
// shows the same request as an activity; answering either place answers both.
Rectangle {
    id: row

    property var request: ({})
    property bool showDivider: true

    readonly property bool typed: request.kind === "pin" || request.kind === "passkey"
    readonly property bool displayed: request.kind === "display-pin" || request.kind === "display-passkey"
    readonly property string error: BluetoothService.pairingErrors[request.id] || ""

    readonly property bool matchesSearch: SettingsSearch.matches(request.name || "", "pair pairing code pin", "bluetooth")

    Layout.fillWidth: true
    visible: matchesSearch
    implicitHeight: content.implicitHeight + 16
    color: "transparent"

    function accept() {
        if (row.typed) BluetoothService.acceptPairing(row.request.id, input.text);
        else BluetoothService.acceptPairing(row.request.id);
    }

    // Takes focus when a PIN is asked for, so it can be typed straight away
    Component.onCompleted: if (row.typed) input.forceActiveFocus()

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: Theme.corner(7)
                color: Theme.accentTint(0.25)

                SvgIcon {
                    anchors.centerIn: parent
                    name: "bluetooth"
                    size: 14
                    color: Theme.accentText
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: (row.request.kind === "service" ? "Allow " + row.request.name + " to connect?" : "Pair with " + row.request.name)
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Theme.textPrimary
                }

                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: {
                        if (row.error !== "") return row.error;
                        switch (row.request.kind) {
                        case "confirm": return "Pair if it shows this code:";
                        case "authorize": return "It asks to pair with this computer";
                        case "service": return "It is not paired with this computer";
                        case "pin": return "Type the device's PIN, often 0000 or 1234 (see its manual)";
                        case "passkey": return "Type the code the device shows";
                        default: return "Type this code on the device, then press Enter:";
                        }
                    }
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: row.error !== "" ? Theme.accentOrange : Theme.textSecondary
                }
            }
        }

        // The code to compare or type on the device
        Text {
            Layout.leftMargin: 36
            visible: row.request.code !== "" && row.request.code !== undefined
            text: row.request.code || ""
            font.family: Theme.fontDisplay
            font.pixelSize: 22
            font.weight: Font.Bold
            font.letterSpacing: 4
            color: Theme.textPrimary
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 36
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                visible: row.typed
                radius: Theme.corner(8)
                color: Theme.overlay(0.05)
                border.width: 1
                border.color: input.activeFocus ? Theme.accentTint(0.6) : Theme.overlay(0.08)

                TextInput {
                    id: input
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Theme.textPrimary
                    selectionColor: Theme.accentTint(0.4)
                    selectedTextColor: Theme.textPrimary
                    clip: true
                    maximumLength: row.request.kind === "passkey" ? 6 : 16
                    inputMethodHints: row.request.kind === "passkey" ? Qt.ImhDigitsOnly : Qt.ImhNone
                    onAccepted: row.accept()
                }
            }

            Item { Layout.fillWidth: !row.typed }

            SettingButton {
                visible: !row.displayed
                text: row.request.kind === "service" ? "Allow" : "Pair"
                busy: row.typed && input.text.trim() === ""
                onClicked: row.accept()
            }

            SettingButton {
                text: "Cancel"
                onClicked: BluetoothService.rejectPairing(row.request.id)
            }
        }
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        height: 1
        visible: row.showDivider
        color: Theme.overlay(0.06)
    }
}
