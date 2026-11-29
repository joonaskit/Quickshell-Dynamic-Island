import "../.."
import QtQuick
import QtQuick.Layouts

// Bluetooth: pairing requests, the adapter, paired devices and pairing new ones, through
// BluetoothService. Nearby devices are looked for while the page is shown. Codes to
// confirm or type come from the shell's pairing agent outside KDE, and KDE's own under KDE.
SettingsCategory {
    id: page

    readonly property bool scanning: page.visible && SettingsService.windowOpen && BluetoothService.isEnabled
    property bool scanRequested: false

    onScanningChanged: page.updateScan()
    Component.onCompleted: page.updateScan()
    Component.onDestruction: if (page.scanRequested) BluetoothService.requestScan(false)

    function updateScan() {
        if (page.scanning === page.scanRequested) return;
        page.scanRequested = page.scanning;
        BluetoothService.requestScan(page.scanning);
    }

    // The other Bluetooth app's name, for the link to it
    readonly property string appName: {
        let cmd = BluetoothService.appCommand[0] || "";
        if (cmd === "kcmshell6") return "KDE System Settings";
        if (cmd === "blueman-manager") return "Blueman";
        if (cmd === "overskride") return "Overskride";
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

    // Requests from the shell's pairing agent, also shown in the island
    SettingsSection {
        key: "pairing"
        title: "PAIRING"
        visible: BluetoothService.pairingRequests.length > 0 && (!SettingsSearch.active || hasMatches)

        Repeater {
            model: BluetoothService.pairingRequests

            BluetoothPairingRow {
                required property var modelData
                required property int index
                request: modelData
                showDivider: index < BluetoothService.pairingRequests.length - 1
            }
        }
    }

    SettingsSection {
        key: "adapter"
        title: "BLUETOOTH"

        SettingToggle {
            title: "Bluetooth"
            description: BluetoothService.isEnabled ? "On, shown to others as " + BluetoothService.adapterName : "Off"
            warning: BluetoothService.isAvailable ? "" : (DepsService.problem(["bluez"]) || "No Bluetooth adapter found")
            keywords: "on off adapter radio bluez wireless"
            iconName: "bluetooth"
            enabled: BluetoothService.isAvailable
            checked: BluetoothService.isEnabled
            onToggled: BluetoothService.togglePower()
        }

        SettingToggle {
            title: "Discoverable"
            description: "Other devices can find this computer for a few minutes"
            keywords: "visible visibility find pair phone"
            iconName: "search"
            enabled: BluetoothService.isEnabled
            checked: BluetoothService.isDiscoverable
            onToggled: val => BluetoothService.setDiscoverable(val)
        }

        RowLayout {
            readonly property bool matchesSearch: SettingsSearch.matches("More Bluetooth settings", page.appName, "advanced blueman overskride")
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            visible: BluetoothService.hasApp && matchesSearch
            spacing: 10

            Text {
                Layout.fillWidth: true
                text: "More settings in " + page.appName
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.textSecondary
            }

            SettingButton {
                text: "Open"
                onClicked: {
                    SettingsService.windowOpen = false;
                    BluetoothService.openApp();
                }
            }
        }
    }

    SettingsSection {
        key: "devices"
        title: "MY DEVICES"

        NoteRow {
            visible: matchesSearch && (!BluetoothService.isEnabled || BluetoothService.pairedDevices.length === 0)
            text: BluetoothService.isEnabled ? "No paired devices yet. Pair one below." : "Turn on Bluetooth to use your devices."
            keywords: "paired devices headphones mouse keyboard"
        }

        Repeater {
            model: BluetoothService.isEnabled ? BluetoothService.pairedDevices : []

            BluetoothDeviceRow {
                required property var modelData
                required property int index
                device: modelData
                paired: true
                showDivider: index < BluetoothService.pairedDevices.length - 1
            }
        }
    }

    SettingsSection {
        key: "nearby"
        title: "OTHER DEVICES"
        subtitle: BluetoothService.isDiscovering ? "Searching…" : ""
        visible: BluetoothService.isEnabled && (!SettingsSearch.active || hasMatches)

        NoteRow {
            text: "Put a device in pairing mode to find it here."
                  + (CompositorService.isKde || BluetoothService.agentActive ? "" : " Devices that ask for a code, such as phones, can't be paired while the pairing helper isn't running (see About, Health).")
            keywords: "pair new device add connect headphones scan search nearby"
        }

        Repeater {
            model: BluetoothService.discoveredDevices

            BluetoothDeviceRow {
                required property var modelData
                required property int index
                device: modelData
                paired: false
                showDivider: index < BluetoothService.discoveredDevices.length - 1
            }
        }
    }
}
