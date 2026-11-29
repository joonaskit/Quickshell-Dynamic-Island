pragma Singleton
import ".."
import QtQuick
import Quickshell
import Quickshell.Io
import "networkConnections.js" as NetworkConnections

Singleton {
    id: root

    property bool isConnected: false
    property bool isWifi: false
    property bool isWifiEnabled: true
    property string ssid: ""
    property var availableNetworks: []
    property bool isScanning: false
    property string connectingSsid: ""
    // Names of the saved Wi-Fi connections, which NetworkManager names after the SSID
    property var savedSsids: []
    // The network the last connect failed on, until the next connect
    property string failedSsid: ""
    // Password for the connect in progress, written to nmcli's prompt once it starts
    property string pendingPassword: ""

    // nmcli monitor prints a line whenever NetworkManager's state changes (a connection
    // coming up or going down, the Wi-Fi radio switched), so the status is read again
    // only then. A burst of lines is read once
    HelperProcess {
        id: monitorProc
        helperId: "network"
        helperName: "Network monitor"
        command: ["nmcli", "monitor"]

        stdout: SplitParser {
            onRead: function(line) {
                queryDelay.restart();
            }
        }
    }

    Timer {
        id: queryDelay
        interval: 300
        onTriggered: {
            root.queryNetwork();
            if (root.connectionWatchers > 0) root.refreshConnections();
        }
    }

    Component.onCompleted: root.queryNetwork()

    // Query active device status & radio power
    Process {
        id: statusProc
        command: ["sh", "-c", "echo WIFI_RADIO:$(nmcli radio wifi 2>/dev/null); nmcli -t -f TYPE,STATE,CONNECTION dev status 2>/dev/null | grep -E '^(wifi|ethernet):connected' | head -n1"]
        stdout: StdioCollector {
            onTextChanged: {
                if (text.length > 0) {
                    let lines = text.trim().split("\n");
                    let foundActive = false;
                    for (let i = 0; i < lines.length; i++) {
                        let line = lines[i];
                        if (line.startsWith("WIFI_RADIO:")) {
                            root.isWifiEnabled = line.includes("enabled");
                        } else {
                            let parts = line.split(":");
                            if (parts.length >= 3) {
                                foundActive = true;
                                root.isConnected = true;
                                root.isWifi = parts[0] === "wifi";
                                root.ssid = parts[2];
                            }
                        }
                    }
                    if (!foundActive) {
                        root.isConnected = false;
                        root.isWifi = false;
                        root.ssid = "";
                    }
                }
            }
        }
    }

    // Scan nearby Wi-Fi networks (fast, no forced airwave rescan)
    Process {
        id: scanProc
        command: ["sh", "-c", "nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list --rescan no 2>/dev/null"]
        stdout: StdioCollector {
            onTextChanged: {
                if (text.length > 0) {
                    let lines = text.trim().split("\n");
                    let map = {};
                    let list = [];
                    for (let i = 0; i < lines.length; i++) {
                        let line = lines[i];
                        let parts = line.split(":");
                        if (parts.length >= 4) {
                            let inUse = parts[0] === "*";
                            let name = parts[1].trim();
                            let sig = parseInt(parts[2]) || 0;
                            let sec = parts[3].trim();
                            if (name.length > 0) {
                                if (!map[name] || inUse || sig > map[name].signal) {
                                    map[name] = {
                                        inUse: inUse,
                                        ssid: name,
                                        signal: sig,
                                        security: sec,
                                        isSecure: sec.length > 0 && !sec.includes("--")
                                    };
                                }
                            }
                        }
                    }
                    for (let key in map) {
                        list.push(map[key]);
                    }
                    list.sort(function(a, b) {
                        if (a.inUse) return -1;
                        if (b.inUse) return 1;
                        return b.signal - a.signal;
                    });
                    root.availableNetworks = list;
                }
                root.isScanning = false;
            }
        }
    }

    // Process to toggle Wi-Fi radio on/off
    Process {
        id: toggleRadioProc
        onExited: {
            root.queryNetwork();
            if (root.isWifiEnabled) {
                root.scanWifi();
            }
        }
    }

    // Saved Wi-Fi connections. nmcli -t escapes a colon in a name as "\:"; the type is last.
    Process {
        id: savedProc
        command: ["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                let names = [];
                text.trim().split("\n").forEach(line => {
                    let cut = line.lastIndexOf(":");
                    if (cut > 0 && line.slice(cut + 1) === "802-11-wireless")
                        names.push(line.slice(0, cut).replace(/\\:/g, ":").replace(/\\\\/g, "\\"));
                });
                root.savedSsids = names;
            }
        }
    }

    // Process to connect to an SSID. With a password, nmcli --ask prompts for it on stdin,
    // so it never shows in the process list.
    Process {
        id: connectProc
        stdinEnabled: true
        onStarted: {
            if (root.pendingPassword !== "") {
                connectProc.write(root.pendingPassword + "\n");
                root.pendingPassword = "";
            }
        }
        onExited: function(exitCode) {
            root.pendingPassword = "";
            if (exitCode !== 0) root.failedSsid = root.connectingSsid;
            root.connectingSsid = "";
            root.queryNetwork();
            root.scanWifi();
        }
    }

    // Another network settings app, linked from the settings page for what it does not
    // cover (enterprise Wi-Fi, VPNs): KDE's module under KDE, else nm-connection-editor
    // when it is found. Empty when there is none.
    property var appCommand: CompositorService.isKde ? ["kcmshell6", "kcm_networkmanagement"] : []
    readonly property bool hasApp: root.appCommand.length > 0

    Process {
        running: !CompositorService.isKde
        command: ["sh", "-c", "command -v nm-connection-editor"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "") root.appCommand = ["nm-connection-editor"];
            }
        }
    }

    // ---- Saved connections and devices, for the Network settings page ----

    // Pages showing them. While there is one, they are read again on every change
    // nmcli monitor reports.
    property int connectionWatchers: 0
    // Every saved connection (NetworkConnections.parseConnections)
    property var connections: []
    readonly property var savedWifi: NetworkConnections.wifiConnections(root.connections)
    // Every network device (NetworkConnections.parseDevices)
    property var devices: []
    readonly property var wiredDevices: root.devices.filter(d => d.type === "ethernet")
    readonly property string wifiAddress: {
        let d = root.devices.find(d => d.type === "wifi" && d.state === "connected");
        return d ? d.address : "";
    }
    // IP settings by connection uuid (NetworkConnections.parseIpSettings), read when asked for
    property var ipSettings: ({})
    // Saved Wi-Fi passwords by uuid, read only when asked to show one and dropped when hidden
    property var passwords: ({})
    // The last failed change by uuid, as nmcli reported it
    property var errors: ({})
    // uuids with a change in progress
    property var busy: ({})

    function requestConnections(on) {
        root.connectionWatchers = Math.max(0, root.connectionWatchers + (on ? 1 : -1));
        if (on) root.refreshConnections();
    }

    function refreshConnections() {
        if (!connectionsProc.running) connectionsProc.running = true;
        if (!devicesProc.running) devicesProc.running = true;
    }

    Process {
        id: connectionsProc
        command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,DEVICE,AUTOCONNECT,AUTOCONNECT-PRIORITY,ACTIVE", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: root.connections = NetworkConnections.parseConnections(text)
        }
    }

    Process {
        id: devicesProc
        command: ["nmcli", "-t", "-f", "GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS", "device", "show"]
        stdout: StdioCollector {
            onStreamFinished: root.devices = NetworkConnections.parseDevices(text)
        }
    }

    // Reads requests one at a time: { uuid, kind: "ip" | "password" }
    property var readQueue: []

    function queueRead(uuid, kind) {
        root.readQueue = root.readQueue.concat([{ "uuid": uuid, "kind": kind }]);
        root.nextRead();
    }

    function nextRead() {
        if (readProc.running || root.readQueue.length === 0) return;
        let req = root.readQueue[0];
        root.readQueue = root.readQueue.slice(1);
        readProc.request = req;
        readProc.command = req.kind === "password"
            ? ["nmcli", "-s", "-e", "no", "-g", "802-11-wireless-security.psk", "connection", "show", "uuid", req.uuid]
            : ["nmcli", "-t", "-f", "ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns,ipv6.method,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS",
               "connection", "show", "uuid", req.uuid];
        readProc.running = true;
    }

    Process {
        id: readProc
        property var request: null
        stdout: StdioCollector {
            onStreamFinished: {
                let req = readProc.request;
                if (!req) return;
                if (req.kind === "password") {
                    let p = Object.assign({}, root.passwords);
                    p[req.uuid] = text.replace(/\n$/, "");
                    root.passwords = p;
                } else {
                    let m = Object.assign({}, root.ipSettings);
                    m[req.uuid] = NetworkConnections.parseIpSettings(text);
                    root.ipSettings = m;
                }
            }
        }
        onExited: Qt.callLater(root.nextRead)
    }

    function loadIpSettings(uuid) {
        root.queueRead(uuid, "ip");
    }

    function showPassword(uuid) {
        root.queueRead(uuid, "password");
    }

    function hidePassword(uuid) {
        if (root.passwords[uuid] === undefined) return;
        let p = Object.assign({}, root.passwords);
        delete p[uuid];
        root.passwords = p;
    }

    // Changes, run one at a time: { uuid, steps: [args, ...] }. A failed step stops the
    // rest and its message is kept in `errors`.
    property var actionQueue: []

    function queueAction(uuid, steps) {
        root.setIn("busy", uuid, true);
        root.setIn("errors", uuid, undefined);
        root.actionQueue = root.actionQueue.concat([{ "uuid": uuid, "steps": steps }]);
        root.nextAction();
    }

    function nextAction() {
        if (actionProc.running || root.actionQueue.length === 0) return;
        let action = root.actionQueue[0];
        root.actionQueue = root.actionQueue.slice(1);
        actionProc.action = action;
        actionProc.command = NetworkConnections.stepsCommand(action.steps);
        actionProc.running = true;
    }

    Process {
        id: actionProc
        property var action: null
        stdout: StdioCollector {
            onStreamFinished: {
                let action = actionProc.action;
                if (!action) return;
                let result = NetworkConnections.parseStepsResult(text);
                root.setIn("busy", action.uuid, undefined);
                if (!result.ok) root.setIn("errors", action.uuid, result.message);
                root.refreshConnections();
                if (root.ipSettings[action.uuid] !== undefined) root.loadIpSettings(action.uuid);
            }
        }
        onExited: Qt.callLater(root.nextAction)
    }

    // Sets or (with undefined) removes a key in one of the maps above, so bindings update
    function setIn(mapName, key, value) {
        let m = Object.assign({}, root[mapName]);
        if (value === undefined) delete m[key];
        else m[key] = value;
        root[mapName] = m;
    }

    function activate(uuid) {
        root.queueAction(uuid, [["nmcli", "connection", "up", "uuid", uuid]]);
    }

    function deactivate(uuid) {
        root.queueAction(uuid, [["nmcli", "connection", "down", "uuid", uuid]]);
    }

    function forget(uuid) {
        root.hidePassword(uuid);
        root.queueAction(uuid, [["nmcli", "connection", "delete", "uuid", uuid]]);
    }

    function setAutoconnect(uuid, on) {
        root.queueAction(uuid, [["nmcli", "connection", "modify", "uuid", uuid, "connection.autoconnect", on ? "yes" : "no"]]);
    }

    // Moves a saved Wi-Fi network up (-1) or down (1) in the order it is joined in
    function moveWifi(index, delta) {
        let changes = NetworkConnections.movePriorities(root.savedWifi, index, delta);
        if (changes.length === 0) return;
        root.queueAction(root.savedWifi[index].uuid, changes.map(c =>
            ["nmcli", "connection", "modify", "uuid", c.uuid, "connection.autoconnect-priority", String(c.priority)]));
    }

    // Saves IP settings (see NetworkConnections.ipModifyArgs) and, for a connection in use,
    // activates it again so they apply. Returns an error message, or "" when it was started.
    function applyIpSettings(uuid, settings, isActive) {
        let r = NetworkConnections.ipModifyArgs(uuid, settings);
        if (r.error) return r.error;
        let steps = [r.args];
        if (isActive) steps.push(["nmcli", "connection", "up", "uuid", uuid]);
        root.queueAction(uuid, steps);
        return "";
    }

    function queryNetwork() {
        if (!statusProc.running) {
            statusProc.running = true;
        }
    }

    function scanWifi() {
        if (!savedProc.running) savedProc.running = true;
        if (!scanProc.running && root.isWifiEnabled) {
            root.isScanning = true;
            scanProc.running = true;
        }
    }

    function toggleWifi() {
        let next = root.isWifiEnabled ? "off" : "on";
        root.isWifiEnabled = !root.isWifiEnabled;
        toggleRadioProc.command = ["nmcli", "radio", "wifi", next];
        toggleRadioProc.running = true;
    }

    function isSaved(targetSsid) {
        return root.savedSsids.indexOf(targetSsid) >= 0;
    }

    // Connects to a network, with `password` for one that is not saved yet. `hidden` joins
    // a network that does not broadcast its name.
    function connectTo(targetSsid, password, hidden) {
        if (connectProc.running) return;
        root.connectingSsid = targetSsid;
        root.failedSsid = "";
        root.pendingPassword = password || "";
        let cmd = password ? ["nmcli", "--ask", "dev", "wifi", "connect", targetSsid] : ["nmcli", "dev", "wifi", "connect", targetSsid];
        if (hidden) cmd.push("hidden", "yes");
        connectProc.command = cmd;
        connectProc.running = true;
    }

    // The settings window's Network tab, at a section by its key if given
    function openSettings(section) {
        SettingsService.requestOpenSettings("Network", section || "");
    }

    function openApp() {
        if (root.hasApp) Quickshell.execDetached(root.appCommand);
    }
}
