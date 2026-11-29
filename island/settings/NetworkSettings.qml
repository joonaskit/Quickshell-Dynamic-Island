import "../.."
import QtQuick
import QtQuick.Layouts
import "../../services/networkConnections.js" as NetworkConnections

// Network: Wi-Fi on or off, saved Wi-Fi networks (order, joining on their own, password,
// IP settings, forget), joining a hidden network and wired connections, through
// NetworkService and nmcli. Enterprise Wi-Fi and VPNs are left to the other app it links to.
SettingsCategory {
    id: page

    readonly property bool watching: page.visible && SettingsService.windowOpen
    property bool watchRequested: false

    onWatchingChanged: page.updateWatch()
    Component.onCompleted: page.updateWatch()
    Component.onDestruction: if (page.watchRequested) NetworkService.requestConnections(false)

    function updateWatch() {
        if (page.watching === page.watchRequested) return;
        page.watchRequested = page.watching;
        NetworkService.requestConnections(page.watching);
    }

    readonly property string missing: DepsService.problem(["nmcli"])

    // The other network app's name, for the link to it
    readonly property string appName: {
        let cmd = NetworkService.appCommand[0] || "";
        if (cmd === "kcmshell6") return "KDE System Settings";
        if (cmd === "nm-connection-editor") return "Network Connections";
        return cmd;
    }

    // A line of text in a section, found by the search like a setting row
    component NoteRow: Text {
        property string keywords: ""
        readonly property bool matchesSearch: SettingsSearch.matches(text, "", keywords)
        visible: matchesSearch
        Layout.fillWidth: true
        Layout.leftMargin: 12
        Layout.rightMargin: 12
        Layout.topMargin: 12
        Layout.bottomMargin: 12
        wrapMode: Text.WordWrap
        font.family: Theme.fontFamily
        font.pixelSize: 11
        color: Theme.textSecondary
    }

    SettingsSection {
        key: "wifi"
        title: "WI-FI"

        SettingToggle {
            title: "Wi-Fi"
            description: {
                if (!NetworkService.isWifiEnabled) return "Off";
                if (NetworkService.isConnected && NetworkService.isWifi)
                    return "Connected to " + NetworkService.ssid + (NetworkService.wifiAddress ? " · " + NetworkService.wifiAddress : "");
                return "Not connected";
            }
            warning: page.missing
            keywords: "wireless wlan radio on off internet networkmanager"
            iconName: "wifi"
            enabled: page.missing === ""
            checked: NetworkService.isWifiEnabled
            onToggled: NetworkService.toggleWifi()
        }

        RowLayout {
            readonly property bool matchesSearch: SettingsSearch.matches("More network settings", page.appName, "advanced enterprise eduroam 802.1x vpn")
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            visible: NetworkService.hasApp && matchesSearch
            spacing: 10

            Text {
                Layout.fillWidth: true
                text: "Enterprise Wi-Fi, VPNs and more in " + page.appName
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.textSecondary
            }

            SettingButton {
                text: "Open"
                onClicked: {
                    SettingsService.windowOpen = false;
                    NetworkService.openApp();
                }
            }
        }
    }

    SettingsSection {
        key: "saved"
        title: "SAVED NETWORKS"
        subtitle: NetworkService.savedWifi.length > 1 ? "joined in this order" : ""

        NoteRow {
            visible: matchesSearch && NetworkService.savedWifi.length === 0
            text: "No saved Wi-Fi networks. Join one from the Wi-Fi menu in the top bar."
            keywords: "saved known networks remembered forget password priority"
        }

        Repeater {
            model: NetworkService.savedWifi

            NetworkConnectionRow {
                required property var modelData
                required property int index
                uuid: modelData.uuid
                title: modelData.name
                status: modelData.isActive ? "Connected" + (NetworkService.wifiAddress ? " · " + NetworkService.wifiAddress : "")
                                           : (modelData.autoconnect ? "Saved" : "Saved · joins only when chosen")
                iconName: "wifi"
                isWifi: true
                isActive: modelData.isActive
                autoconnect: modelData.autoconnect
                canConnect: NetworkService.isWifiEnabled
                movable: NetworkService.savedWifi.length > 1
                canMoveUp: index > 0
                canMoveDown: index < NetworkService.savedWifi.length - 1
                showDivider: index < NetworkService.savedWifi.length - 1
                onMoved: delta => NetworkService.moveWifi(index, delta)
            }
        }
    }

    SettingsSection {
        id: hiddenSection
        key: "hidden"
        title: "HIDDEN NETWORK"

        property bool open: false
        property string ssid: ""
        property string password: ""
        property bool secured: true
        // The name last asked to join, for its result
        property string joining: ""

        readonly property bool isJoining: hiddenSection.joining !== "" && NetworkService.connectingSsid === hiddenSection.joining
        readonly property bool failed: hiddenSection.joining !== "" && NetworkService.failedSsid === hiddenSection.joining

        function join() {
            let name = hiddenSection.ssid.trim();
            if (name === "" || (hiddenSection.secured && hiddenSection.password === "")) return;
            hiddenSection.joining = name;
            NetworkService.connectTo(name, hiddenSection.secured ? hiddenSection.password : "", true);
            hiddenSection.password = "";
        }

        // Closes the form once the network is joined
        Connections {
            target: NetworkService
            function onConnectingSsidChanged() {
                let name = hiddenSection.joining;
                if (name !== "" && NetworkService.connectingSsid === "" && NetworkService.failedSsid !== name) {
                    hiddenSection.open = false;
                    hiddenSection.ssid = "";
                    hiddenSection.joining = "";
                }
            }
        }

        RowLayout {
            readonly property bool matchesSearch: SettingsSearch.matches("Join a hidden network", "", "ssid not broadcast invisible add network manually")
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            visible: matchesSearch
            spacing: 10

            Text {
                Layout.fillWidth: true
                text: "Join a network that doesn't show its name"
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.textSecondary
            }

            SettingButton {
                text: hiddenSection.open ? "Cancel" : "Join…"
                busy: !NetworkService.isWifiEnabled
                onClicked: {
                    hiddenSection.open = !hiddenSection.open;
                    hiddenSection.joining = "";
                    hiddenSection.password = "";
                    if (hiddenSection.open) ssidInput.forceActiveFocus();
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 12
            visible: hiddenSection.open && NetworkService.isWifiEnabled
            spacing: 8

            component Box: Rectangle {
                default property alias input: holder.data
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                radius: Theme.corner(8)
                color: Theme.overlay(0.05)
                border.width: 1
                border.color: Theme.overlay(0.08)

                Item {
                    id: holder
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                }
            }

            component FieldLabel: Text {
                Layout.preferredWidth: 80
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.textSecondary
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                FieldLabel { text: "Name" }

                Box {
                    border.color: ssidInput.activeFocus ? Theme.accentTint(0.6) : Theme.overlay(0.08)

                    TextInput {
                        id: ssidInput
                        anchors.fill: parent
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.textPrimary
                        selectionColor: Theme.accentTint(0.4)
                        selectedTextColor: Theme.textPrimary
                        clip: true
                        selectByMouse: true
                        text: hiddenSection.ssid
                        onTextEdited: hiddenSection.ssid = text
                        onAccepted: hiddenSection.secured ? passwordInput.forceActiveFocus() : hiddenSection.join()
                    }
                }
            }

            SettingOptionRow {
                title: "Needs a password"
                description: "WPA, WPA2 or WPA3 Personal"
                checked: hiddenSection.secured
                onToggled: hiddenSection.secured = !hiddenSection.secured
            }

            RowLayout {
                Layout.fillWidth: true
                visible: hiddenSection.secured
                spacing: 10

                FieldLabel { text: "Password" }

                Box {
                    border.color: passwordInput.activeFocus ? Theme.accentTint(0.6) : Theme.overlay(0.08)

                    TextInput {
                        id: passwordInput
                        anchors.fill: parent
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.textPrimary
                        selectionColor: Theme.accentTint(0.4)
                        selectedTextColor: Theme.textPrimary
                        clip: true
                        echoMode: TextInput.Password
                        text: hiddenSection.password
                        onTextEdited: hiddenSection.password = text
                        onAccepted: hiddenSection.join()
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: hiddenSection.isJoining ? "Joining " + hiddenSection.joining + "…"
                        : (hiddenSection.failed ? "Couldn't join " + hiddenSection.joining + ". Check the name and password." : "")
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    color: hiddenSection.failed ? Theme.accentOrange : Theme.textSecondary
                }

                SettingButton {
                    text: "Join"
                    busy: hiddenSection.isJoining || hiddenSection.ssid.trim() === "" || (hiddenSection.secured && hiddenSection.password === "")
                    onClicked: hiddenSection.join()
                }
            }
        }
    }

    SettingsSection {
        key: "wired"
        title: "WIRED"
        visible: NetworkService.wiredDevices.length > 0 && (!SettingsSearch.active || hasMatches)

        Repeater {
            model: NetworkService.wiredDevices

            NetworkConnectionRow {
                id: wiredRow
                required property var modelData
                required property int index
                // The saved connection the device uses, else the first saved wired one
                readonly property var connection: NetworkService.connections.find(c => c.device === modelData.device)
                    || NetworkService.connections.find(c => c.type === "802-3-ethernet" && c.device === "")
                    || null
                uuid: connection ? connection.uuid : ""
                title: modelData.device + (connection ? " · " + connection.name : "")
                status: NetworkConnections.wiredStatus(modelData)
                iconName: "desktop"
                isWifi: false
                isActive: modelData.state === "connected"
                autoconnect: connection ? connection.autoconnect : true
                canConnect: modelData.state !== "unavailable"
                showDivider: index < NetworkService.wiredDevices.length - 1
            }
        }
    }
}
