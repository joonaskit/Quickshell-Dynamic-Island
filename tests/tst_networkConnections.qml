import QtQuick
import QtTest
import "../services/networkConnections.js" as NC

TestCase {
    name: "NetworkConnections"

    function test_splitTerse() {
        compare(NC.splitTerse("a:b:c"), ["a", "b", "c"]);
        compare(NC.splitTerse("My\\:Net:uuid"), ["My:Net", "uuid"]);
        compare(NC.splitTerse("back\\\\slash:x"), ["back\\slash", "x"]);
        compare(NC.splitTerse("a::"), ["a", "", ""]);
    }

    function test_parseConnections() {
        let list = NC.parseConnections("Home:u1:802-11-wireless:wlan0:yes:5:yes\nCafe\\:2:u2:802-11-wireless::no:0:no\n\nbad:line\n");
        compare(list.length, 2);
        compare(list[0], { "name": "Home", "uuid": "u1", "type": "802-11-wireless", "device": "wlan0", "autoconnect": true, "priority": 5, "isActive": true });
        compare(list[1].name, "Cafe:2");
        compare(list[1].autoconnect, false);
        compare(list[1].isActive, false);
    }

    function test_wifiConnectionsOrder() {
        let list = NC.wifiConnections([
            { "name": "B", "type": "802-11-wireless", "priority": 0 },
            { "name": "Wired", "type": "802-3-ethernet", "priority": 9 },
            { "name": "A", "type": "802-11-wireless", "priority": 0 },
            { "name": "C", "type": "802-11-wireless", "priority": 3 }
        ]);
        compare(list.map(c => c.name), ["C", "A", "B"]);
    }

    function test_parseFields() {
        let f = NC.parseFields("ipv4.method:auto\nIP4.ADDRESS[1]:10.0.0.2/24\nIP4.ADDRESS[2]:10.0.0.3/24\nIP6.ADDRESS[1]:fe80::1/64\n");
        compare(f["ipv4.method"], "auto");
        compare(f["IP4.ADDRESS"], ["10.0.0.2/24", "10.0.0.3/24"]);
        compare(f["IP6.ADDRESS"], ["fe80::1/64"]);
    }

    function test_parseDevices() {
        let text = "GENERAL.DEVICE:wlan0\nGENERAL.TYPE:wifi\nGENERAL.STATE:100 (connected)\nGENERAL.CONNECTION:Home\nIP4.ADDRESS[1]:192.168.1.5/24\n\n"
                 + "GENERAL.DEVICE:enp3s0\nGENERAL.TYPE:ethernet\nGENERAL.STATE:20 (unavailable)\nGENERAL.CONNECTION:\n";
        let d = NC.parseDevices(text);
        compare(d.length, 2);
        compare(d[0], { "device": "wlan0", "type": "wifi", "state": "connected", "connection": "Home", "address": "192.168.1.5" });
        compare(d[1].state, "unavailable");
        compare(d[1].address, "");
    }

    function test_wiredStatus() {
        compare(NC.wiredStatus({ "state": "connected", "address": "10.0.0.2" }), "Connected · 10.0.0.2");
        compare(NC.wiredStatus({ "state": "unavailable", "address": "" }), "Cable unplugged");
        compare(NC.wiredStatus({ "state": "connecting (getting IP configuration)", "address": "" }), "Connecting…");
        compare(NC.wiredStatus({ "state": "disconnected", "address": "" }), "Not connected");
    }

    function test_parseIpSettings() {
        let s = NC.parseIpSettings("ipv4.method:manual\nipv4.addresses:192.168.1.20/24, 192.168.1.21/24\nipv4.gateway:192.168.1.1\n"
            + "ipv4.dns:1.1.1.1,9.9.9.9\nipv4.ignore-auto-dns:yes\nipv6.method:disabled\nIP4.ADDRESS[1]:192.168.1.20/24\nIP4.GATEWAY:192.168.1.1\nIP4.DNS[1]:1.1.1.1\n");
        compare(s.ipv4Manual, true);
        compare(s.address, "192.168.1.20/24");
        compare(s.gateway, "192.168.1.1");
        compare(s.dnsCustom, true);
        compare(s.dns, "1.1.1.1 9.9.9.9");
        compare(s.ipv6Enabled, false);
        compare(s.current.address, "192.168.1.20/24");
        compare(s.current.dns, "1.1.1.1");

        let auto = NC.parseIpSettings("ipv4.method:auto\nipv4.addresses:\nipv4.gateway:\nipv4.dns:\nipv4.ignore-auto-dns:no\nipv6.method:auto\n");
        compare(auto.ipv4Manual, false);
        compare(auto.address, "");
        compare(auto.dnsCustom, false);
        compare(auto.ipv6Enabled, true);
        compare(auto.current.address, "");
    }

    function test_addressValidation() {
        verify(NC.isIPv4("10.0.0.1"));
        verify(!NC.isIPv4("10.0.0.256"));
        verify(!NC.isIPv4("10.0.0"));
        verify(!NC.isIPv4("a.b.c.d"));
        compare(NC.normalizeAddress("192.168.1.5"), "192.168.1.5/24");
        compare(NC.normalizeAddress(" 10.0.0.2/8 "), "10.0.0.2/8");
        compare(NC.normalizeAddress("10.0.0.2/33"), "");
        compare(NC.normalizeAddress("10.0.0.2/x"), "");
        compare(NC.normalizeAddress("host"), "");
        compare(NC.parseDns("1.1.1.1, 9.9.9.9"), ["1.1.1.1", "9.9.9.9"]);
        compare(NC.parseDns("1.1.1.1 nope"), null);
        compare(NC.parseDns(""), []);
    }

    function test_ipModifyArgsAuto() {
        let r = NC.ipModifyArgs("u1", { "ipv4Manual": false, "dnsCustom": false, "ipv6Enabled": true });
        compare(r.args, ["nmcli", "connection", "modify", "uuid", "u1", "ipv4.method", "auto", "ipv4.addresses", "", "ipv4.gateway", "",
                         "ipv4.dns", "", "ipv4.ignore-auto-dns", "no", "ipv6.method", "auto"]);
    }

    function test_ipModifyArgsManual() {
        let r = NC.ipModifyArgs("u1", { "ipv4Manual": true, "address": "192.168.1.20", "gateway": "192.168.1.1",
                                        "dnsCustom": true, "dns": "1.1.1.1,9.9.9.9", "ipv6Enabled": false });
        compare(r.args, ["nmcli", "connection", "modify", "uuid", "u1", "ipv4.method", "manual", "ipv4.addresses", "192.168.1.20/24",
                         "ipv4.gateway", "192.168.1.1", "ipv4.dns", "1.1.1.1 9.9.9.9", "ipv4.ignore-auto-dns", "yes", "ipv6.method", "disabled"]);
    }

    function test_ipModifyArgsErrors() {
        verify(NC.ipModifyArgs("u", { "ipv4Manual": true, "address": "nope" }).error);
        verify(NC.ipModifyArgs("u", { "ipv4Manual": true, "address": "10.0.0.2", "gateway": "x" }).error);
        verify(NC.ipModifyArgs("u", { "ipv4Manual": false, "dnsCustom": true, "dns": "" }).error);
        verify(NC.ipModifyArgs("u", { "ipv4Manual": false, "dnsCustom": true, "dns": "1.1.1.1 bad" }).error);
    }

    function test_movePriorities() {
        let list = [{ "uuid": "a", "priority": 0 }, { "uuid": "b", "priority": 0 }, { "uuid": "c", "priority": 0 }];
        compare(NC.movePriorities(list, 2, -1), [{ "uuid": "a", "priority": 3 }, { "uuid": "c", "priority": 2 }, { "uuid": "b", "priority": 1 }]);
        let set = [{ "uuid": "a", "priority": 3 }, { "uuid": "b", "priority": 2 }, { "uuid": "c", "priority": 1 }];
        compare(NC.movePriorities(set, 0, 1), [{ "uuid": "b", "priority": 3 }, { "uuid": "a", "priority": 2 }]);
        compare(NC.movePriorities(set, 0, -1), []);
        compare(NC.movePriorities(set, 2, 1), []);
    }

    function test_stepsCommand() {
        let cmd = NC.stepsCommand([["nmcli", "a b"], ["nmcli", "c"]]);
        compare(cmd.slice(0, 2), ["sh", "-c"]);
        compare(cmd[2], 'out=$("${1}" "${2}" 2>&1) || { echo "EXIT:1"; echo "$out"; exit 0; }; '
                      + 'out=$("${3}" "${4}" 2>&1) || { echo "EXIT:1"; echo "$out"; exit 0; }; echo "EXIT:0"');
        compare(cmd.slice(3), ["sh", "nmcli", "a b", "nmcli", "c"]);
    }

    function test_parseStepsResult() {
        compare(NC.parseStepsResult("EXIT:0\n"), { "ok": true, "message": "" });
        compare(NC.parseStepsResult("EXIT:1\nError: Connection activation failed.\n"), { "ok": false, "message": "Connection activation failed." });
        compare(NC.parseStepsResult("EXIT:1\n"), { "ok": false, "message": "The change failed" });
        compare(NC.parseStepsResult(""), { "ok": false, "message": "The change failed" });
    }
}
