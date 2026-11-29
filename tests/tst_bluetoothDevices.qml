import QtQuick
import QtTest
import "../services/bluetoothDevices.js" as BluetoothDevices

TestCase {
    name: "BluetoothDevices"

    function dev(address, name, paired, connected) {
        return { "address": address, "name": name, "deviceName": "", "paired": paired, "connected": connected };
    }

    function test_onlyPairedDevices() {
        let list = BluetoothDevices.pairedList([dev("A", "Mouse", true, false), dev("B", "Phone", false, false)]);
        compare(list.map(d => d.mac), ["A"]);
    }

    function test_connectedFirstThenByName() {
        let list = BluetoothDevices.pairedList([
            dev("A", "Zebra", true, false),
            dev("B", "Keyboard", true, true),
            dev("C", "Apple", true, false)
        ]);
        compare(list.map(d => d.name), ["Keyboard", "Apple", "Zebra"]);
        compare(list.map(d => d.isConnected), [true, false, false]);
    }

    function test_nameFallsBack() {
        compare(BluetoothDevices.pairedList([{ "address": "A", "name": "", "deviceName": "WH-1000XM4", "paired": true }])[0].name, "WH-1000XM4");
        compare(BluetoothDevices.pairedList([{ "address": "AA:BB", "paired": true }])[0].name, "AA:BB");
    }

    function test_noDevices() {
        compare(BluetoothDevices.pairedList([]), []);
        compare(BluetoothDevices.pairedList(null), []);
    }

    function test_iconAndBattery() {
        let list = BluetoothDevices.pairedList([
            { "address": "A", "name": "Galaxy Buds", "paired": true, "batteryAvailable": true, "battery": 0.6 },
            { "address": "B", "name": "Keyboard", "paired": true }
        ]);
        compare(list.map(d => d.icon), ["headphones", "bluetooth"]);
        compare(list.map(d => d.battery), [0.6, -1]);
    }

    function test_iconFromBluez() {
        compare(BluetoothDevices.iconFor("Pixel 8", "phone"), "phone");
        compare(BluetoothDevices.iconFor("Speaker", "audio-headset"), "headphones");
        compare(BluetoothDevices.iconFor("Speaker", "audio-card"), "headphones");
        compare(BluetoothDevices.iconFor("Pad", "input-gaming"), "gamepad");
        compare(BluetoothDevices.iconFor("Laptop", "computer"), "desktop");
        compare(BluetoothDevices.iconFor("Galaxy Buds", ""), "headphones");
        compare(BluetoothDevices.iconFor("MX Keys", "input-keyboard"), "bluetooth");
    }

    function test_entryState() {
        let d = BluetoothDevices.pairedList([
            { "address": "A", "name": "Mouse", "paired": true, "trusted": true, "blocked": false, "pairing": false, "state": 3 }
        ])[0];
        compare(d.isConnecting, true);
        compare(d.isTrusted, true);
        compare(d.isBlocked, false);
        compare(d.isPairing, false);
    }

    function test_discoveredOnlyUnpairedWithNames() {
        let list = BluetoothDevices.discoveredList([
            { "address": "A", "name": "Zed Speaker", "paired": false },
            { "address": "B", "name": "Mouse", "paired": true },
            { "address": "C", "name": "", "deviceName": "", "paired": false },
            { "address": "AA:BB:CC:DD:EE:FF", "name": "AA-BB-CC-DD-EE-FF", "paired": false },
            { "address": "D", "name": "", "deviceName": "Headphones", "paired": false }
        ]);
        compare(list.map(d => d.mac), ["D", "A"]);
        compare(BluetoothDevices.discoveredList(null), []);
    }

    function test_statusText() {
        let base = { "isPairing": false, "isConnecting": false, "isBlocked": false, "isConnected": false, "battery": -1 };
        compare(BluetoothDevices.statusText(base), "Not connected");
        compare(BluetoothDevices.statusText(Object.assign({}, base, { "isConnected": true, "battery": 0.8 })), "Connected · 80% battery");
        compare(BluetoothDevices.statusText(Object.assign({}, base, { "isBlocked": true })), "Blocked");
        compare(BluetoothDevices.statusText(Object.assign({}, base, { "isConnecting": true })), "Connecting…");
        compare(BluetoothDevices.statusText(Object.assign({}, base, { "isPairing": true, "isConnecting": true })), "Pairing…");
    }
}
