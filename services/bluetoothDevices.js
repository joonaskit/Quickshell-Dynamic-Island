.pragma library

// Bluetooth devices as the Bluetooth popup and the Bluetooth settings page list them.
// Takes plain objects shaped like a Quickshell BluetoothDevice ({ address, name,
// deviceName, icon, paired, connected, pairing, trusted, blocked, state, batteryAvailable,
// battery }) and is kept free of Quickshell types so it can be tested with qmltestrunner
// (see tests/).

// BluetoothDeviceState.Connecting
var STATE_CONNECTING = 3;

// An icon name for a device, from the icon BlueZ reports for its class ("audio-headset",
// "phone", ...), else guessed from its name
function iconFor(name, bluezIcon) {
    let icon = bluezIcon || "";
    if (icon.startsWith("audio-head") || icon === "audio-card") return "headphones";
    if (icon === "phone") return "phone";
    if (icon === "input-gaming") return "gamepad";
    if (icon === "computer") return "desktop";
    let n = (name || "").toLowerCase();
    if (n.includes("wh-") || n.includes("head") || n.includes("buds") || n.includes("ear") || n.includes("airpod")) return "headphones";
    return "bluetooth";
}

// The name to show: the alias, else the device's own name, else its address
function displayName(d) {
    return d.name || d.deviceName || d.address;
}

// One device as a plain row. `battery` is 0 to 1, or -1 when the device does not report it.
function entry(d) {
    let name = displayName(d);
    return {
        "mac": d.address,
        "name": name,
        "icon": iconFor(name, d.icon),
        "isConnected": !!d.connected,
        "isConnecting": d.state === STATE_CONNECTING,
        "isPairing": !!d.pairing,
        "isTrusted": !!d.trusted,
        "isBlocked": !!d.blocked,
        "battery": d.batteryAvailable ? d.battery : -1
    };
}

// Paired devices, connected ones first, then by name
function pairedList(devices) {
    let list = (devices || []).filter(d => d && d.paired).map(entry);
    return list.sort((a, b) => {
        if (a.isConnected !== b.isConnected) return a.isConnected ? -1 : 1;
        return a.name.localeCompare(b.name);
    });
}

// Devices found nearby that are not paired, by name. Ones that only report an address
// are left out: there are often many of them (beacons, other people's phones) and
// nothing tells them apart.
function discoveredList(devices) {
    let list = (devices || []).filter(d => d && !d.paired && (d.name || d.deviceName) && !isAddressLike(displayName(d))).map(entry);
    return list.sort((a, b) => a.name.localeCompare(b.name));
}

// BlueZ names a device with no name after its address, with dashes ("AA-BB-CC-DD-EE-FF")
function isAddressLike(name) {
    return /^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$/.test(name);
}

// The status line under a device's name on the settings page
function statusText(d) {
    if (d.isPairing) return "Pairing…";
    if (d.isConnecting) return "Connecting…";
    let parts = [];
    if (d.isBlocked) parts.push("Blocked");
    else parts.push(d.isConnected ? "Connected" : "Not connected");
    if (d.battery >= 0) parts.push(Math.round(d.battery * 100) + "% battery");
    return parts.join(" · ");
}
