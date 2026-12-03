pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Default applications for kinds of files and links (web browser, images, ...), read
// from and written to mimeapps.list by scripts/default_apps.py. Read when the settings
// page is shown, since nothing signals a change to the installed apps.
Singleton {
    id: root

    // [{ id, title, current, currentName, currentIcon, apps: [{ id, name, icon }] }]
    property var categories: []
    // Why the last change was refused; empty when it worked
    property string error: ""
    // The file a choice is written to
    property string path: ""
    property bool loaded: false
    readonly property bool busy: proc.running

    property var queue: []

    function refresh() {
        run(["list"]);
    }

    function setDefault(categoryId, desktopId) {
        run(["set", categoryId, desktopId]);
    }

    function run(args) {
        if (proc.running) {
            // Changes must not overlap, and a pending list is redundant
            if (args[0] === "list" && queue.length > 0) return;
            queue.push(args);
            return;
        }
        proc.command = ["python3", Quickshell.shellDir + "/scripts/default_apps.py"].concat(args);
        proc.running = true;
    }

    function apply(text) {
        let data;
        try {
            data = JSON.parse(text);
        } catch (e) {
            error = "Could not read the default apps";
            return;
        }
        path = data.path || "";
        error = data.error || "";
        categories = data.categories || [];
        loaded = true;
    }

    Process {
        id: proc

        stdout: StdioCollector {
            onStreamFinished: {
                root.apply(text);
                if (root.queue.length > 0) root.run(root.queue.shift());
            }
        }
    }
}
