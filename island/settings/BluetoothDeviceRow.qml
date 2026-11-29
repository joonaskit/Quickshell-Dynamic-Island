import "../.."
import QtQuick
import QtQuick.Layouts
import "../../services/bluetoothDevices.js" as BluetoothDevices

// One Bluetooth device on the Bluetooth settings page. A paired device connects or
// disconnects from its button and opens to show trust, block and forget; a nearby one
// pairs. `device` is an entry from BluetoothService.pairedDevices or discoveredDevices.
Rectangle {
    id: row

    property var device: ({})
    property bool paired: true
    property bool showDivider: true

    property bool expanded: false
    // Forget asks first: the first click arms it for a few seconds
    property bool confirmForget: false

    readonly property bool matchesSearch: SettingsSearch.matches(device.name || "", BluetoothDevices.statusText(device), "bluetooth device")

    Layout.fillWidth: true
    visible: matchesSearch
    implicitHeight: content.implicitHeight
    color: "transparent"
    radius: Theme.corner(10)
    clip: true

    onExpandedChanged: if (!expanded) confirmForget = false

    Timer {
        id: forgetTimer
        interval: 4000
        onTriggered: row.confirmForget = false
    }

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        // Name, status and the main action
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 52
            radius: Theme.corner(10)
            color: headerMouse.containsMouse && row.paired ? Theme.overlay(0.04) : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.animDurationFast } }

            MouseArea {
                id: headerMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: row.paired ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (row.paired) row.expanded = !row.expanded
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: Theme.corner(7)
                    color: row.device.isConnected ? Theme.accentTint(0.25) : Theme.overlay(0.08)

                    SvgIcon {
                        anchors.centerIn: parent
                        name: row.device.icon || "bluetooth"
                        size: 14
                        color: row.device.isConnected ? Theme.accentText : Theme.textSecondary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: row.device.name || ""
                        elide: Text.ElideRight
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Theme.textPrimary
                    }

                    Text {
                        Layout.fillWidth: true
                        text: BluetoothDevices.statusText(row.device)
                        elide: Text.ElideRight
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        color: row.device.isConnected ? Theme.accentText : Theme.textSecondary
                    }
                }

                SettingButton {
                    visible: row.paired && !row.device.isBlocked
                    text: row.device.isConnected ? "Disconnect" : "Connect"
                    busy: row.device.isConnecting === true
                    onClicked: BluetoothService.toggleConnection(row.device.mac, row.device.isConnected)
                }

                SettingButton {
                    visible: !row.paired
                    text: row.device.isPairing ? "Cancel" : "Pair"
                    onClicked: {
                        if (row.device.isPairing) BluetoothService.cancelPair(row.device.mac);
                        else BluetoothService.pair(row.device.mac);
                    }
                }

                SvgIcon {
                    visible: row.paired
                    name: row.expanded ? "chevron-up" : "chevron-down"
                    size: 12
                    color: Theme.textTertiary
                }
            }
        }

        // Trust, block and forget, for a paired device that is opened
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 48
            Layout.rightMargin: 12
            Layout.bottomMargin: 8
            visible: row.paired && row.expanded
            spacing: 4

            component OptionRow: RowLayout {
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

            OptionRow {
                title: "Trusted"
                description: "Connects on its own, without asking"
                checked: row.device.isTrusted === true
                onToggled: BluetoothService.setTrusted(row.device.mac, !checked)
            }

            OptionRow {
                title: "Blocked"
                description: "Refuses every connection from this device"
                checked: row.device.isBlocked === true
                onToggled: BluetoothService.setBlocked(row.device.mac, !checked)
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    visible: row.confirmForget
                    text: "Pair it again to use it after this"
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Theme.accentOrange
                }

                Item { Layout.fillWidth: !row.confirmForget }

                SettingButton {
                    text: row.confirmForget ? "Forget device" : "Forget…"
                    onClicked: {
                        if (row.confirmForget) {
                            row.confirmForget = false;
                            row.expanded = false;
                            BluetoothService.forget(row.device.mac);
                        } else {
                            row.confirmForget = true;
                            forgetTimer.restart();
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.preferredHeight: 1
            visible: row.showDivider
            color: Theme.overlay(0.06)
        }
    }
}
