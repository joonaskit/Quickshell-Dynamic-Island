import "../.."
import QtQuick
import QtQuick.Layouts

// IP settings of one saved connection, inside an opened row on the Network page:
// automatic or manual IPv4, automatic or custom DNS, and IPv6 on or off. Read from
// NetworkService when shown; Apply saves them and, for a connection in use, reconnects.
ColumnLayout {
    id: editor

    property string uuid: ""
    property bool isActive: false

    readonly property var loaded: NetworkService.ipSettings[editor.uuid] || null
    readonly property bool busy: NetworkService.busy[editor.uuid] === true

    // The values being edited, copied from `loaded` until the first change
    property bool dirty: false
    property bool ipv4Manual: false
    property string address: ""
    property string gateway: ""
    property bool dnsCustom: false
    property string dns: ""
    property bool ipv6Enabled: true
    property string error: ""

    function reset() {
        if (!editor.loaded) return;
        editor.ipv4Manual = editor.loaded.ipv4Manual;
        editor.address = editor.loaded.address || editor.loaded.current.address;
        editor.gateway = editor.loaded.gateway || editor.loaded.current.gateway;
        editor.dnsCustom = editor.loaded.dnsCustom;
        editor.dns = editor.loaded.dns || editor.loaded.current.dns;
        editor.ipv6Enabled = editor.loaded.ipv6Enabled;
        editor.error = "";
        editor.dirty = false;
    }

    function edit(name, value) {
        editor[name] = value;
        editor.dirty = true;
        editor.error = "";
    }

    function apply() {
        editor.error = NetworkService.applyIpSettings(editor.uuid, {
            "ipv4Manual": editor.ipv4Manual, "address": editor.address, "gateway": editor.gateway,
            "dnsCustom": editor.dnsCustom, "dns": editor.dns, "ipv6Enabled": editor.ipv6Enabled
        }, editor.isActive);
        if (editor.error === "") editor.dirty = false;
    }

    onLoadedChanged: if (!editor.dirty) editor.reset()
    onVisibleChanged: if (visible && editor.uuid !== "") NetworkService.loadIpSettings(editor.uuid)
    Component.onCompleted: if (visible && editor.uuid !== "") NetworkService.loadIpSettings(editor.uuid)

    Layout.fillWidth: true
    spacing: 6

    // Two-way choice, as small pills
    component Choice: RowLayout {
        id: choice
        property string title: ""
        property string first: ""
        property string second: ""
        property bool secondSelected: false
        signal picked(bool second)

        Layout.fillWidth: true
        spacing: 10

        Text {
            Layout.fillWidth: true
            text: choice.title
            font.family: Theme.fontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
            color: Theme.textPrimary
        }

        Rectangle {
            Layout.preferredHeight: 24
            Layout.preferredWidth: pills.implicitWidth + 4
            radius: Theme.corner(12)
            color: Theme.overlay(0.06)

            RowLayout {
                id: pills
                anchors.centerIn: parent
                spacing: 2

                Repeater {
                    model: [choice.first, choice.second]

                    Rectangle {
                        id: pill
                        required property string modelData
                        required property int index
                        readonly property bool selected: (index === 1) === choice.secondSelected
                        Layout.preferredHeight: 20
                        Layout.preferredWidth: pillLabel.implicitWidth + 18
                        radius: Theme.corner(10)
                        color: selected ? Theme.accentTint(0.3) : (pillMouse.containsMouse ? Theme.overlay(0.08) : "transparent")

                        Text {
                            id: pillLabel
                            anchors.centerIn: parent
                            text: pill.modelData
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: pill.selected ? Font.DemiBold : Font.Normal
                            color: pill.selected ? Theme.accentText : Theme.textSecondary
                        }

                        MouseArea {
                            id: pillMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (!pill.selected) choice.picked(pill.index === 1)
                        }
                    }
                }
            }
        }
    }

    // A labelled text box
    component Field: RowLayout {
        id: field
        property string label: ""
        property string placeholder: ""
        property string value: ""
        signal edited(string text)

        Layout.fillWidth: true
        spacing: 10

        Text {
            Layout.preferredWidth: 70
            text: field.label
            font.family: Theme.fontFamily
            font.pixelSize: 11
            color: Theme.textSecondary
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 26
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
                font.pixelSize: 11
                color: Theme.textPrimary
                selectionColor: Theme.accentTint(0.4)
                selectedTextColor: Theme.textPrimary
                clip: true
                selectByMouse: true
                text: field.value
                onTextEdited: field.edited(text)

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: input.text === ""
                    text: field.placeholder
                    font: input.font
                    color: Theme.textTertiary
                }
            }
        }
    }

    Text {
        visible: !editor.loaded
        text: "Reading IP settings…"
        font.family: Theme.fontFamily
        font.pixelSize: 10
        color: Theme.textSecondary
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: editor.loaded !== null
        spacing: 6

        Choice {
            title: "IPv4 address"
            first: "Automatic"
            second: "Manual"
            secondSelected: editor.ipv4Manual
            onPicked: second => editor.edit("ipv4Manual", second)
        }

        Field {
            visible: editor.ipv4Manual
            label: "Address"
            placeholder: "192.168.1.20/24"
            value: editor.address
            onEdited: text => editor.edit("address", text)
        }

        Field {
            visible: editor.ipv4Manual
            label: "Gateway"
            placeholder: "192.168.1.1"
            value: editor.gateway
            onEdited: text => editor.edit("gateway", text)
        }

        Choice {
            title: "DNS servers"
            first: "Automatic"
            second: "Custom"
            secondSelected: editor.dnsCustom
            onPicked: second => editor.edit("dnsCustom", second)
        }

        Field {
            visible: editor.dnsCustom
            label: "Servers"
            placeholder: "1.1.1.1 9.9.9.9"
            value: editor.dns
            onEdited: text => editor.edit("dns", text)
        }

        Choice {
            title: "IPv6"
            first: "On"
            second: "Off"
            secondSelected: !editor.ipv6Enabled
            onPicked: second => editor.edit("ipv6Enabled", !second)
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: {
                    if (editor.error !== "") return editor.error;
                    if (editor.busy) return editor.isActive ? "Saving and reconnecting…" : "Saving…";
                    if (editor.dirty && editor.isActive) return "Applying reconnects this network";
                    if (!editor.dirty && editor.loaded && editor.loaded.current.address !== "") return "Now " + editor.loaded.current.address;
                    return "";
                }
                font.family: Theme.fontFamily
                font.pixelSize: 10
                color: editor.error !== "" ? Theme.accentOrange : Theme.textSecondary
            }

            SettingButton {
                visible: editor.dirty
                text: "Undo"
                onClicked: editor.reset()
            }

            SettingButton {
                text: "Apply"
                busy: editor.busy || !editor.dirty
                onClicked: editor.apply()
            }
        }
    }
}
