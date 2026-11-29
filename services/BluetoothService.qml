pragma Singleton
// Quickshell.Bluetooth's qmldir does not declare its dependency on Quickshell, so qmllint
// cannot resolve its types (BluetoothAdapter, UntypedObjectModel)
// qmllint disable unresolved-type
import ".."
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import "bluetoothDevices.js" as BluetoothDevices

Singleton {
    id: root

    // BlueZ reports power and device changes as they happen, so nothing is polled
    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property bool isAvailable: root.adapter !== null
    readonly property bool isEnabled: root.adapter ? root.adapter.enabled : false
    readonly property string adapterName: root.adapter ? root.adapter.name : ""
    readonly property bool isDiscoverable: root.adapter ? root.adapter.discoverable : false
    readonly property bool isDiscovering: root.adapter ? root.adapter.discovering : false
    readonly property var pairedDevices: BluetoothDevices.pairedList(Bluetooth.devices.values)
    readonly property var discoveredDevices: BluetoothDevices.discoveredList(Bluetooth.devices.values)
    readonly property var connectedDevices: root.pairedDevices.filter(d => d.isConnected)
    readonly property bool isConnected: root.connectedDevices.length > 0
    readonly property string connectingMac: {
        let d = root.pairedDevices.find(d => d.isConnecting);
        return d ? d.mac : "";
    }

    // Another Bluetooth app, linked from the settings page for what it does not cover:
    // KDE's module under KDE, else the first of blueman-manager or overskride found.
    // Empty when there is none.
    property var appCommand: CompositorService.isKde ? ["kcmshell6", "kcm_bluetooth"] : []
    readonly property bool hasApp: root.appCommand.length > 0

    Process {
        running: !CompositorService.isKde
        command: ["sh", "-c", "for c in \"$@\"; do command -v \"${c%% *}\" >/dev/null 2>&1 && { echo \"$c\"; exit 0; }; done", "sh", "blueman-manager", "overskride"]
        stdout: StdioCollector {
            onStreamFinished: {
                let found = text.trim();
                if (found !== "") root.appCommand = found.split(" ");
            }
        }
    }

    // Settings pages that want nearby devices listed. Discovery runs while there is one
    // and Bluetooth is on, and stops when the last one goes, unless another app started it.
    property int scanRequests: 0
    property bool startedDiscovery: false

    function requestScan(on) {
        root.scanRequests = Math.max(0, root.scanRequests + (on ? 1 : -1));
    }

    function applyDiscovery() {
        if (!root.adapter || !root.adapter.enabled) {
            root.startedDiscovery = false;
            return;
        }
        let want = root.scanRequests > 0;
        if (want && !root.adapter.discovering) {
            root.adapter.discovering = true;
            root.startedDiscovery = true;
        } else if (!want && root.startedDiscovery) {
            root.adapter.discovering = false;
            root.startedDiscovery = false;
        }
    }

    onScanRequestsChanged: root.applyDiscovery()
    onIsEnabledChanged: root.applyDiscovery()

    // Devices paired from the settings page, connected once BlueZ reports them paired
    property var connectAfterPair: []

    onPairedDevicesChanged: {
        if (root.connectAfterPair.length === 0) return;
        let waiting = [];
        for (let mac of root.connectAfterPair) {
            let d = root.device(mac);
            if (d && d.paired) {
                d.trusted = true;
                d.connect();
            } else if (d) {
                waiting.push(mac);
            }
        }
        root.connectAfterPair = waiting;
    }

    function device(mac) {
        return Bluetooth.devices.values.find(d => d.address === mac) || null;
    }

    function togglePower() {
        if (root.adapter) root.adapter.enabled = !root.adapter.enabled;
    }

    function setDiscoverable(on) {
        if (root.adapter) root.adapter.discoverable = on;
    }

    function toggleConnection(mac, isCurrentlyConnected) {
        let d = root.device(mac);
        if (!d) return;
        if (isCurrentlyConnected) d.disconnect();
        else d.connect();
    }

    // Pairs a nearby device, then trusts and connects it
    function pair(mac) {
        let d = root.device(mac);
        if (!d) return;
        if (root.connectAfterPair.indexOf(mac) < 0) root.connectAfterPair = root.connectAfterPair.concat([mac]);
        d.pair();
    }

    function cancelPair(mac) {
        let d = root.device(mac);
        root.connectAfterPair = root.connectAfterPair.filter(m => m !== mac);
        if (d) d.cancelPair();
    }

    function setTrusted(mac, on) {
        let d = root.device(mac);
        if (d) d.trusted = on;
    }

    function setBlocked(mac, on) {
        let d = root.device(mac);
        if (d) d.blocked = on;
    }

    // Removes the pairing; the device has to be paired again to connect
    function forget(mac) {
        let d = root.device(mac);
        if (d) d.forget();
    }

    // ---- Pairing agent ----
    // Outside KDE, scripts/bluetooth_agent.py answers BlueZ's pairing requests (codes to
    // confirm or type), shows each as an island activity and reports it here, so the
    // settings tab can answer it too. Under KDE, KDE's own agent does this.

    // "active" (BlueZ's agent), "waiting" (BlueZ is not running) or "" when not running
    property string agentState: ""
    readonly property bool agentActive: root.agentState === "active"
    // Requests waiting for an answer or showing a code: { id, kind, mac, name, code }
    property var pairingRequests: []
    // Why the last typed answer was refused, by request id
    property var pairingErrors: ({})

    // Whether the island shows activities; if not, a request opens the settings tab instead
    readonly property bool activitiesShown: ActivityService.bridgeRunning
        && (SettingsService.showActivitiesInPill || SettingsService.isWidgetEnabled("activities"))

    onAgentStateChanged: HelperService.setStatus("btagent", { note: root.agentState === "waiting" ? "Waiting for BlueZ" : "" })

    function handleAgentLine(line) {
        let t = line.trim();
        if (t.length === 0) return;
        try {
            let data = JSON.parse(t);
            if (data.type === "status") {
                root.agentState = data.state;
            } else if (data.type === "request") {
                root.pairingRequests = root.pairingRequests.filter(r => r.id !== data.id).concat([data]);
                if (!root.activitiesShown) root.openSettings("pairing");
            } else if (data.type === "done") {
                root.pairingRequests = root.pairingRequests.filter(r => r.id !== data.id);
                root.setPairingError(data.id, undefined);
            } else if (data.type === "error") {
                root.setPairingError(data.id, data.message);
            } else if (data.type === "open") {
                root.openSettings("pairing");
            }
        } catch (e) {
            console.warn("[BluetoothService] Error parsing agent output:", e);
        }
    }

    function setPairingError(id, message) {
        let m = Object.assign({}, root.pairingErrors);
        if (message === undefined) delete m[id];
        else m[id] = message;
        root.pairingErrors = m;
    }

    // Answers a request: yes, with the PIN or code for one that asks for it typed
    function acceptPairing(id, value) {
        root.setPairingError(id, undefined);
        root.sendAgent({ "cmd": "accept", "id": id, "value": value === undefined ? null : String(value) });
    }

    function rejectPairing(id) {
        root.sendAgent({ "cmd": "reject", "id": id });
    }

    function sendAgent(command) {
        if (agentProc.running) agentProc.write(JSON.stringify(command) + "\n");
    }

    HelperProcess {
        id: agentProc
        helperId: "btagent"
        helperName: "Bluetooth pairing"
        restartDelay: 2000
        wanted: !CompositorService.isKde && !DepsService.noneUsable(["python-dbus"]) && !DepsService.noneUsable(["python-gobject"])
        command: ["python3", "-u", Quickshell.shellDir + "/scripts/bluetooth_agent.py"]
        stdinEnabled: true

        onRunningChanged: {
            if (running) return;
            root.agentState = "";
            root.pairingRequests = [];
            root.pairingErrors = {};
        }

        stdout: SplitParser {
            onRead: function(line) { root.handleAgentLine(line); }
        }

        stderr: SplitParser {
            onRead: function(line) { console.warn("[BluetoothService]", line); }
        }
    }

    // The settings window's Bluetooth tab, at a section by its key if given
    function openSettings(section) {
        SettingsService.requestOpenSettings("Bluetooth", section || "");
    }

    function openApp() {
        if (root.hasApp) Quickshell.execDetached(root.appCommand);
    }
}
