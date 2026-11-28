import ".."
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower

Item {
    id: root

    signal requestClose()

    property var battery: UPower.displayDevice
    property bool isPresent: battery !== null && battery.isPresent
    property real percentage: isPresent ? Math.min(1.0, Math.max(0.0, battery.percentage <= 1.0 ? battery.percentage : battery.percentage / 100.0)) : 1.0
    property bool isCharging: isPresent && battery.state === UPowerDeviceState.Charging
    property bool isFull: isPresent && (battery.state === UPowerDeviceState.FullyCharged || percentage >= 0.99)

    function formatTimeRemaining(seconds) {
        if (!seconds || isNaN(seconds) || seconds <= 0) return "";
        let hrs = Math.floor(seconds / 3600);
        let mins = Math.floor((seconds % 3600) / 60);
        if (hrs > 0) return hrs + "h " + mins + "m";
        return mins + "m";
    }

    property bool embedded: false

    implicitWidth: embedded ? (parent ? parent.width : Theme.px(340)) : Theme.px(310)
    implicitHeight: mainCard.height

    // Soft Drop Shadow
    Rectangle {
        id: cardShadow
        anchors.centerIn: mainCard
        width: mainCard.width + Theme.px(16)
        height: mainCard.height + Theme.px(12)
        radius: mainCard.radius + Theme.px(4)
        color: Theme.islandShadow
        opacity: 0.7
        visible: !root.embedded
    }

    // Main Control Center Card
    Rectangle {
        id: mainCard
        width: root.embedded ? (root.parent ? root.parent.width : root.width) : root.implicitWidth
        height: contentColumn.implicitHeight + (root.embedded ? Theme.px(14) : Theme.px(28))
        radius: root.embedded ? 0 : Theme.px(18)
        color: root.embedded ? "transparent" : Theme.cardSurface
        border.width: root.embedded ? 0 : 1
        border.color: Theme.overlay(0.12)
        clip: true

        ColumnLayout {
            id: contentColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: root.embedded ? Theme.px(10) : Theme.px(14)
            spacing: Theme.px(14)

            // Top Header: Battery Status Overview
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.px(12)

                // Battery / Power Icon Badge
                Rectangle {
                    Layout.preferredWidth: Theme.px(38)
                    Layout.preferredHeight: Theme.px(38)
                    radius: Theme.px(19)
                    color: !root.isPresent
                        ? Qt.rgba(255/255, 214/255, 10/255, 0.2)
                        : (root.isCharging ? Qt.rgba(48/255, 209/255, 88/255, 0.2) : Theme.overlay(0.08))

                    SvgIcon {
                        anchors.centerIn: parent
                        name: !root.isPresent ? "nuclear" : (root.isCharging ? "bolt" : "battery")
                        size: Theme.px(20)
                        color: !root.isPresent ? Theme.accentYellowStrong : (root.isCharging ? Theme.accentGreenStrong : Theme.textPrimary)
                    }
                }

                // Battery Status Readout
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.px(2)

                    RowLayout {
                        spacing: Theme.px(6)

                        Text {
                            text: !root.isPresent ? "Direct Power" : "Battery"
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontPx(15)
                            font.weight: Font.Bold
                            color: Theme.textPrimary
                        }

                        Text {
                            text: Math.round(root.percentage * 100) + "%"
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontPx(15)
                            font.weight: Font.Bold
                            color: root.isCharging ? Theme.accentGreenStrong : Theme.textPrimary
                            visible: root.isPresent
                        }
                    }

                    Text {
                        text: {
                            if (!root.isPresent) return "Desktop workstation (direct line power)";
                            if (root.isFull) return "Fully Charged";
                            if (root.isCharging) {
                                let rem = root.formatTimeRemaining(root.battery.timeToFull);
                                return rem !== "" ? "Charging (" + rem + " until full)" : "Charging on AC Power";
                            }
                            let rem = root.formatTimeRemaining(root.battery.timeToEmpty);
                            return rem !== "" ? rem + " remaining" : "On Battery Power";
                        }
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontPx(11)
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }

            // Divider
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.overlay(0.08)
            }

            // System Power Actions Title
            Text {
                text: "POWER OPTIONS"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontPx(10)
                font.weight: Font.DemiBold
                color: Theme.textTertiary
            }

            // 5 Action Tiles: Lock, Sleep, Log Out, Restart, Shut Down
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.px(8)

                // 1. Lock Screen
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.px(64)
                    radius: Theme.corner(12)
                    color: lockMouse.containsMouse ? Theme.cardSurfaceHover : Theme.overlay(0.05)

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Theme.px(4)

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Theme.px(28)
                            Layout.preferredHeight: Theme.px(28)
                            radius: Theme.px(14)
                            color: Qt.rgba(10/255, 132/255, 255/255, 0.2)

                            SvgIcon {
                                anchors.centerIn: parent
                                name: "lock"
                                size: Theme.px(14)
                                color: Theme.accentBlue
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Lock"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontPx(11)
                            font.weight: Font.Medium
                            color: Theme.textPrimary
                        }
                    }

                    MouseArea {
                        id: lockMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            PowerService.lock();
                            root.requestClose();
                        }
                    }
                }

                // 2. Sleep / Suspend
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.px(64)
                    radius: Theme.corner(12)
                    color: sleepMouse.containsMouse ? Theme.cardSurfaceHover : Theme.overlay(0.05)

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Theme.px(4)

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Theme.px(28)
                            Layout.preferredHeight: Theme.px(28)
                            radius: Theme.px(14)
                            color: Qt.rgba(94/255, 92/255, 230/255, 0.2)

                            SvgIcon {
                                anchors.centerIn: parent
                                name: "moon"
                                size: Theme.px(14)
                                color: Theme.accentIndigo
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Sleep"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontPx(11)
                            font.weight: Font.Medium
                            color: Theme.textPrimary
                        }
                    }

                    MouseArea {
                        id: sleepMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            PowerService.sleep();
                            root.requestClose();
                        }
                    }
                }

                // 3. Log Out
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.px(64)
                    radius: Theme.corner(12)
                    color: logoutMouse.containsMouse ? Theme.cardSurfaceHover : Theme.overlay(0.05)

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Theme.px(4)

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Theme.px(28)
                            Layout.preferredHeight: Theme.px(28)
                            radius: Theme.px(14)
                            color: Qt.rgba(191/255, 90/255, 242/255, 0.2)

                            SvgIcon {
                                anchors.centerIn: parent
                                name: "logout"
                                size: Theme.px(14)
                                color: Theme.accentPurple
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Log Out"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontPx(11)
                            font.weight: Font.Medium
                            color: Theme.textPrimary
                        }
                    }

                    MouseArea {
                        id: logoutMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            PowerService.logout();
                            root.requestClose();
                        }
                    }
                }

                // 4. Restart
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.px(64)
                    radius: Theme.corner(12)
                    color: restartMouse.containsMouse ? Theme.cardSurfaceHover : Theme.overlay(0.05)

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Theme.px(4)

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Theme.px(28)
                            Layout.preferredHeight: Theme.px(28)
                            radius: Theme.px(14)
                            color: Qt.rgba(255/255, 159/255, 10/255, 0.2)

                            SvgIcon {
                                anchors.centerIn: parent
                                name: "restart"
                                size: Theme.px(14)
                                color: Theme.accentOrangeStrong
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Restart"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontPx(11)
                            font.weight: Font.Medium
                            color: Theme.textPrimary
                        }
                    }

                    MouseArea {
                        id: restartMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            PowerService.restart();
                            root.requestClose();
                        }
                    }
                }

                // 5. Shut Down
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.px(64)
                    radius: Theme.corner(12)
                    color: shutdownMouse.containsMouse ? Theme.cardSurfaceHover : Theme.overlay(0.05)

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Theme.px(4)

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Theme.px(28)
                            Layout.preferredHeight: Theme.px(28)
                            radius: Theme.px(14)
                            color: Qt.rgba(255/255, 69/255, 58/255, 0.2)

                            SvgIcon {
                                anchors.centerIn: parent
                                name: "power"
                                size: Theme.px(14)
                                color: Theme.accentRed
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Shut Down"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontPx(11)
                            font.weight: Font.Medium
                            color: Theme.textPrimary
                        }
                    }

                    MouseArea {
                        id: shutdownMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            PowerService.shutdown();
                            root.requestClose();
                        }
                    }
                }
            }

            // Divider before Settings
            Rectangle {
                visible: PowerService.hasSettings
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Theme.overlay(0.08)
            }

            // Footer Link: Energy & Power Settings...
            Rectangle {
                visible: PowerService.hasSettings
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.px(28)
                radius: Theme.corner(8)
                color: settingsMouse.containsMouse ? Theme.cardSurfaceHover : "transparent"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.px(8)
                    anchors.rightMargin: Theme.px(8)

                    Text {
                        text: "Energy & Battery Settings..."
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontPx(12)
                        font.weight: Font.Medium
                        color: Theme.textSecondary
                        Layout.fillWidth: true
                    }

                    SvgIcon {
                        name: "chevron-right"
                        size: Theme.px(12)
                        color: Theme.textTertiary
                    }
                }

                MouseArea {
                    id: settingsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        PowerService.openSettings();
                        root.requestClose();
                    }
                }
            }
        }
    }
}
