import "../.."
import QtQuick
import QtQuick.Layouts

// A saved network connection on the Network settings page: a Wi-Fi network or a wired
// device's connection. Its button connects or disconnects it; opened, it shows whether it
// joins on its own, the Wi-Fi password, its IP settings and Forget.
Rectangle {
    id: row

    property string uuid: ""
    property string title: ""
    property string status: ""
    property string iconName: "wifi"
    property bool isWifi: true
    property bool isActive: false
    property bool autoconnect: true
    // A wired device can be unplugged: then it cannot connect
    property bool canConnect: true
    property bool showDivider: true
    // Move buttons, for the saved Wi-Fi list
    property bool movable: false
    property bool canMoveUp: false
    property bool canMoveDown: false
    signal moved(int delta)

    property bool expanded: false
    property bool confirmForget: false

    readonly property bool busy: NetworkService.busy[row.uuid] === true
    readonly property string error: NetworkService.errors[row.uuid] || ""
    readonly property var password: NetworkService.passwords[row.uuid]

    readonly property bool matchesSearch: SettingsSearch.matches(title, status, "network connection saved")

    Layout.fillWidth: true
    visible: matchesSearch
    implicitHeight: content.implicitHeight
    color: "transparent"
    radius: Theme.corner(10)

    onExpandedChanged: {
        if (expanded) return;
        confirmForget = false;
        NetworkService.hidePassword(row.uuid);
    }
    Component.onDestruction: NetworkService.hidePassword(row.uuid)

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

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 52
            radius: Theme.corner(10)
            color: headerMouse.containsMouse && row.uuid !== "" ? Theme.overlay(0.04) : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.animDurationFast } }

            MouseArea {
                id: headerMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: row.uuid !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (row.uuid !== "") row.expanded = !row.expanded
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
                    color: row.isActive ? Theme.accentTint(0.25) : Theme.overlay(0.08)

                    SvgIcon {
                        anchors.centerIn: parent
                        name: row.iconName
                        size: 14
                        color: row.isActive ? Theme.accentText : Theme.textSecondary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: row.title
                        elide: Text.ElideRight
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Theme.textPrimary
                    }

                    Text {
                        Layout.fillWidth: true
                        text: row.busy ? "Working…" : (row.error !== "" ? row.error : row.status)
                        elide: Text.ElideRight
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        color: !row.busy && row.error !== "" ? Theme.accentOrange : (row.isActive ? Theme.accentText : Theme.textSecondary)
                    }
                }

                SettingMoveButtons {
                    visible: row.movable
                    canMoveUp: row.canMoveUp && !row.busy
                    canMoveDown: row.canMoveDown && !row.busy
                    onMoved: delta => row.moved(delta)
                }

                SettingButton {
                    visible: row.uuid !== "" && (row.isActive || row.canConnect)
                    text: row.isActive ? "Disconnect" : "Connect"
                    busy: row.busy
                    onClicked: row.isActive ? NetworkService.deactivate(row.uuid) : NetworkService.activate(row.uuid)
                }

                SvgIcon {
                    visible: row.uuid !== ""
                    name: row.expanded ? "chevron-up" : "chevron-down"
                    size: 12
                    color: Theme.textTertiary
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 48
            Layout.rightMargin: 12
            Layout.bottomMargin: 8
            visible: row.expanded
            spacing: 8

            SettingOptionRow {
                title: "Connect automatically"
                description: row.isWifi ? "Joins this network whenever it is in range" : "Connects when a cable is plugged in"
                checked: row.autoconnect
                onToggled: NetworkService.setAutoconnect(row.uuid, !checked)
            }

            // The saved password, read only when asked for
            RowLayout {
                Layout.fillWidth: true
                visible: row.isWifi
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    Text {
                        text: "Password"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: Theme.textPrimary
                    }

                    TextEdit {
                        Layout.fillWidth: true
                        readOnly: true
                        selectByMouse: true
                        text: row.password === undefined ? "••••••••" : (row.password === "" ? "No password saved" : row.password)
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        color: Theme.textSecondary
                        selectionColor: Theme.accentTint(0.4)
                        selectedTextColor: Theme.textPrimary
                    }
                }

                SettingButton {
                    text: row.password === undefined ? "Show" : "Hide"
                    onClicked: row.password === undefined ? NetworkService.showPassword(row.uuid) : NetworkService.hidePassword(row.uuid)
                }
            }

            NetworkIpEditor {
                uuid: row.uuid
                isActive: row.isActive
                visible: row.expanded
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    visible: row.confirmForget
                    text: row.isWifi ? "Its password is deleted too" : "Its settings are deleted"
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: Theme.accentOrange
                }

                Item { Layout.fillWidth: !row.confirmForget }

                SettingButton {
                    text: row.confirmForget ? "Forget network" : "Forget…"
                    busy: row.busy
                    onClicked: {
                        if (row.confirmForget) {
                            row.confirmForget = false;
                            row.expanded = false;
                            NetworkService.forget(row.uuid);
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
