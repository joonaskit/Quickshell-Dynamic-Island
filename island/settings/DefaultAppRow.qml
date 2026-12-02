import "../.."
import QtQuick
import QtQuick.Layouts
import Quickshell

// One kind of file or link on the Default apps page: its current app, and a list of the
// installed apps that can open it, shown under the row when the app is clicked
Rectangle {
    id: appRow

    // { id, title, current, currentName, currentIcon, apps: [{ id, name, icon }] }
    property var category: ({})
    property bool showDivider: true
    property bool expanded: false
    // Other words this row is found by in the search, not shown
    property string keywords: ""

    readonly property var apps: category.apps || []
    readonly property bool matchesSearch: SettingsSearch.matches(category.title || "", category.currentName || "", keywords)

    Layout.fillWidth: true
    visible: matchesSearch
    implicitHeight: rowCol.implicitHeight
    color: "transparent"

    component AppIcon: Image {
        property string iconName: ""
        Layout.preferredWidth: 20
        Layout.preferredHeight: 20
        source: Quickshell.iconPath(iconName, "application-x-executable")
        sourceSize.width: 40
        sourceSize.height: 40
        fillMode: Image.PreserveAspectFit
        mipmap: true
        smooth: true
    }

    ColumnLayout {
        id: rowCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 46
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 10

            Text {
                Layout.fillWidth: true
                text: appRow.category.title || ""
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: Theme.textPrimary
                elide: Text.ElideRight
            }

            // Current app; opens the list
            Rectangle {
                Layout.preferredWidth: Math.min(Theme.px(260), currentRow.implicitWidth + 20)
                Layout.preferredHeight: 30
                radius: Theme.corner(8)
                color: currentMouse.containsMouse ? Theme.overlay(0.12) : Theme.overlay(0.08)
                Behavior on color { ColorAnimation { duration: Theme.animDurationFast } }

                RowLayout {
                    id: currentRow
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 10
                    spacing: 8

                    AppIcon {
                        visible: appRow.category.current !== ""
                        iconName: appRow.category.currentIcon || ""
                    }

                    Text {
                        Layout.fillWidth: true
                        text: appRow.category.current !== "" ? appRow.category.currentName
                              : (appRow.apps.length > 0 ? "Not chosen" : "No app installed")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: appRow.category.current !== "" ? Theme.textPrimary : Theme.textSecondary
                        elide: Text.ElideRight
                    }

                    SvgIcon {
                        visible: appRow.apps.length > 0
                        name: appRow.expanded ? "chevron-up" : "chevron-down"
                        size: 12
                        color: Theme.textSecondary
                    }
                }

                MouseArea {
                    id: currentMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: appRow.apps.length > 0
                    cursorShape: Qt.PointingHandCursor
                    onClicked: appRow.expanded = !appRow.expanded
                }
            }
        }

        // The apps that can open it
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.bottomMargin: 8
            visible: appRow.expanded
            spacing: 2

            Repeater {
                model: appRow.expanded ? appRow.apps : []

                Rectangle {
                    id: option
                    required property var modelData
                    readonly property bool isCurrent: modelData.id === appRow.category.current

                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    radius: Theme.corner(6)
                    color: isCurrent ? Theme.accentTint(0.22) : (optionMouse.containsMouse ? Theme.overlay(0.08) : "transparent")

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        AppIcon { iconName: option.modelData.icon }

                        Text {
                            Layout.fillWidth: true
                            text: option.modelData.name
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                        }

                        SvgIcon {
                            visible: option.isCurrent
                            name: "check"
                            size: 12
                            color: Theme.textPrimary
                        }
                    }

                    MouseArea {
                        id: optionMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!option.isCurrent) DefaultAppsService.setDefault(appRow.category.id, option.modelData.id);
                            appRow.expanded = false;
                        }
                    }
                }
            }
        }

        SettingDivider {
            visible: appRow.showDivider && !SettingsSearch.active
        }
    }
}
