.pragma library

// NetworkManager connections and devices as the Network settings page shows them: nmcli's
// terse output parsed into plain objects, and the nmcli arguments the page's changes
// need. Kept free of Quickshell types so it can be tested with qmltestrunner (see tests/).

// Splits a line of `nmcli -t` output into its fields. nmcli escapes a colon in a value
// as "\:" and a backslash as "\\".
function splitTerse(line) {
    let fields = [];
    let cur = "";
    for (let i = 0; i < line.length; i++) {
        let c = line[i];
        if (c === "\\" && i + 1 < line.length) {
            cur += line[++i];
        } else if (c === ":") {
            fields.push(cur);
            cur = "";
        } else {
            cur += c;
        }
    }
    fields.push(cur);
    return fields;
}

// Saved connections from
// `nmcli -t -f NAME,UUID,TYPE,DEVICE,AUTOCONNECT,AUTOCONNECT-PRIORITY,ACTIVE connection show`,
// as { name, uuid, type, device, autoconnect, priority, isActive }
function parseConnections(text) {
    let list = [];
    (text || "").split("\n").forEach(line => {
        if (line.trim() === "") return;
        let f = splitTerse(line);
        if (f.length < 7) return;
        list.push({
            "name": f[0],
            "uuid": f[1],
            "type": f[2],
            "device": f[3],
            "autoconnect": f[4] === "yes",
            "priority": parseInt(f[5]) || 0,
            "isActive": f[6] === "yes"
        });
    });
    return list;
}

// Saved Wi-Fi connections in the order NetworkManager prefers them: by priority, then by
// name. The page reorders them by changing priorities.
function wifiConnections(connections) {
    return (connections || []).filter(c => c.type === "802-11-wireless").sort((a, b) => {
        if (a.priority !== b.priority) return b.priority - a.priority;
        return a.name.localeCompare(b.name);
    });
}

// `key:value` lines, as `nmcli -t -f ... connection show <uuid>` and `device show` print
// them, as an object. Keys numbered like "IP4.ADDRESS[1]" are gathered into an array under
// "IP4.ADDRESS". The value is everything after the first colon (these are not escaped).
function parseFields(text) {
    let out = {};
    (text || "").split("\n").forEach(line => {
        let cut = line.indexOf(":");
        if (cut <= 0) return;
        let key = line.slice(0, cut);
        let value = line.slice(cut + 1);
        let m = key.match(/^(.*)\[\d+\]$/);
        if (m) {
            if (!Array.isArray(out[m[1]])) out[m[1]] = [];
            out[m[1]].push(value);
        } else {
            out[key] = value;
        }
    });
    return out;
}

// Devices from `nmcli -t -f GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS device show`,
// one block per device, as { device, type, state, connection, address }. `state` is the
// word in brackets ("connected", "unavailable", ...), `address` the first IPv4 address
// without its prefix.
function parseDevices(text) {
    return (text || "").split(/\n\s*\n/).map(block => parseFields(block)).filter(f => f["GENERAL.DEVICE"]).map(f => {
        let stateMatch = (f["GENERAL.STATE"] || "").match(/\((.*)\)/);
        let addresses = f["IP4.ADDRESS"] || [];
        return {
            "device": f["GENERAL.DEVICE"],
            "type": f["GENERAL.TYPE"] || "",
            "state": stateMatch ? stateMatch[1] : (f["GENERAL.STATE"] || ""),
            "connection": f["GENERAL.CONNECTION"] || "",
            "address": addresses.length > 0 ? addresses[0].split("/")[0] : ""
        };
    });
}

// A wired device's state in words
function wiredStatus(d) {
    if (d.state === "connected") return "Connected" + (d.address ? " · " + d.address : "");
    if (d.state === "unavailable") return "Cable unplugged";
    if (d.state.startsWith("connecting")) return "Connecting…";
    return "Not connected";
}

// A connection's IP settings, from
// `nmcli -t -f ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns,ipv6.method,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS connection show <uuid>`
// as { ipv4Manual, address, gateway, dnsCustom, dns, ipv6Enabled, current: { address, gateway, dns } }.
// `address` is the first manual address with its prefix, `dns` a space-separated list.
function parseIpSettings(text) {
    let f = parseFields(text);
    let split = s => (s || "").split(",").map(x => x.trim()).filter(x => x !== "");
    let currentAddresses = f["IP4.ADDRESS"] || [];
    return {
        "ipv4Manual": f["ipv4.method"] === "manual",
        "address": split(f["ipv4.addresses"])[0] || "",
        "gateway": f["ipv4.gateway"] || "",
        "dnsCustom": f["ipv4.ignore-auto-dns"] === "yes",
        "dns": split(f["ipv4.dns"]).join(" "),
        "ipv6Enabled": f["ipv6.method"] !== "disabled" && f["ipv6.method"] !== "ignore",
        "current": {
            "address": currentAddresses[0] || "",
            "gateway": f["IP4.GATEWAY"] || "",
            "dns": (f["IP4.DNS"] || []).join(" ")
        }
    };
}

function isIPv4(s) {
    let parts = (s || "").split(".");
    return parts.length === 4 && parts.every(p => /^\d{1,3}$/.test(p) && parseInt(p) <= 255);
}

// An address with a prefix ("192.168.1.5/24"). A bare address gets /24.
function normalizeAddress(s) {
    let t = (s || "").trim();
    let parts = t.split("/");
    if (parts.length > 2 || !isIPv4(parts[0])) return "";
    if (parts.length === 1) return parts[0] + "/24";
    if (!/^\d{1,2}$/.test(parts[1]) || parseInt(parts[1]) > 32) return "";
    return parts[0] + "/" + parseInt(parts[1]);
}

// DNS servers typed with spaces or commas between them, as a list, or null when one is
// not an IPv4 address
function parseDns(s) {
    let list = (s || "").split(/[\s,]+/).filter(x => x !== "");
    return list.every(isIPv4) ? list : null;
}

// The `nmcli connection modify` arguments for IP settings as the page edits them
// ({ ipv4Manual, address, gateway, dnsCustom, dns, ipv6Enabled }), as
// { args } or { error } when a field is not valid
function ipModifyArgs(uuid, s) {
    let args = ["nmcli", "connection", "modify", "uuid", uuid];
    if (s.ipv4Manual) {
        let address = normalizeAddress(s.address);
        if (address === "") return { "error": "Enter an address such as 192.168.1.20/24" };
        let gateway = (s.gateway || "").trim();
        if (gateway !== "" && !isIPv4(gateway)) return { "error": "The gateway is not an IPv4 address" };
        args.push("ipv4.method", "manual", "ipv4.addresses", address, "ipv4.gateway", gateway);
    } else {
        args.push("ipv4.method", "auto", "ipv4.addresses", "", "ipv4.gateway", "");
    }
    if (s.dnsCustom) {
        let dns = parseDns(s.dns);
        if (!dns || dns.length === 0) return { "error": "Enter DNS servers such as 1.1.1.1 9.9.9.9" };
        args.push("ipv4.dns", dns.join(" "), "ipv4.ignore-auto-dns", "yes");
    } else {
        args.push("ipv4.dns", "", "ipv4.ignore-auto-dns", "no");
    }
    args.push("ipv6.method", s.ipv6Enabled ? "auto" : "disabled");
    return { "args": args };
}

// New priorities after moving the connection at `index` by `delta` (-1 up, 1 down) in a
// list ordered as wifiConnections orders it: the list gets priorities from its length
// down to 1. Returns only the { uuid, priority } that change, or [] when it cannot move.
function movePriorities(list, index, delta) {
    let target = index + delta;
    if (index < 0 || index >= list.length || target < 0 || target >= list.length) return [];
    let order = list.slice();
    let moved = order.splice(index, 1)[0];
    order.splice(target, 0, moved);
    let changes = [];
    order.forEach((c, i) => {
        let priority = order.length - i;
        if (c.priority !== priority) changes.push({ "uuid": c.uuid, "priority": priority });
    });
    return changes;
}

// One command that runs commands in order, stopping at the first that fails. It prints
// "EXIT:0", or "EXIT:1" and the failed command's output, so the result and the message
// arrive together on stdout. The commands' words are passed as arguments, never quoted
// into the script.
function stepsCommand(steps) {
    let args = [];
    let parts = steps.map(step => {
        let words = step.map((_, j) => '"${' + (args.length + j + 1) + '}"').join(" ");
        args = args.concat(step);
        return 'out=$(' + words + ' 2>&1) || { echo "EXIT:1"; echo "$out"; exit 0; }';
    });
    return ["sh", "-c", parts.join("; ") + '; echo "EXIT:0"', "sh"].concat(args);
}

// The result stepsCommand printed, as { ok, message }
function parseStepsResult(text) {
    let lines = (text || "").split("\n");
    if (lines[0] === "EXIT:0") return { "ok": true, "message": "" };
    let message = lines.slice(1).join(" ").replace(/^Error: /, "").trim();
    return { "ok": false, "message": message || "The change failed" };
}
