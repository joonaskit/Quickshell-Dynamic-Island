"""Tests for scripts/check_deps.py with a fake system, and for deps.json itself. Run with ./test.sh."""
import json
import os
import socket
import sys
import tempfile
import unittest
from unittest import mock

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import check_deps  # noqa: E402


class FakeProbe:
    def __init__(self, commands=(), modules=(), session="wayland", names=None, units=(), sockets=(), desktop="kde",
                 qml_modules=()):
        self.commands = set(commands)
        self.qml_modules = set(qml_modules)
        self.current_desktop = desktop
        self.modules = set(modules)
        self.session = session
        self.names = names or {}
        self.units = set(units)
        self.sockets = set(sockets)

    def has_command(self, name):
        return name in self.commands

    def has_module(self, name):
        return name in self.modules

    def has_qml_module(self, name):
        return name in self.qml_modules

    def session_type(self):
        return self.session

    def desktop(self):
        return self.current_desktop

    def bus_names(self, bus):
        return set(self.names.get(bus, ()))

    def has_unit(self, unit, bus):
        return (bus, unit) in self.units

    def has_socket(self, name):
        return name in self.sockets


def dep(check, severity="optional", packages=None, dep_id="x", desktops=None):
    entry = {"id": dep_id, "name": dep_id, "severity": severity, "check": check,
             "features": ["a feature"], "packages": packages or {}}
    if desktops:
        entry["desktops"] = desktops
    return entry


class DetectDesktopTest(unittest.TestCase):
    def test_kde(self):
        self.assertEqual(check_deps.detect_desktop({"XDG_CURRENT_DESKTOP": "KDE"}), "kde")

    def test_niri_socket_wins_over_plasma(self):
        env = {"XDG_CURRENT_DESKTOP": "KDE", "NIRI_SOCKET": "/run/user/1000/niri.sock"}
        self.assertEqual(check_deps.detect_desktop(env), "niri")

    def test_other(self):
        self.assertEqual(check_deps.detect_desktop({"XDG_CURRENT_DESKTOP": "GNOME"}), "other")
        self.assertEqual(check_deps.detect_desktop({}), "other")

    def test_override(self):
        env = {"ISLAND_COMPOSITOR": "KDE", "NIRI_SOCKET": "/x"}
        self.assertEqual(check_deps.detect_desktop(env), "kde")
        self.assertEqual(check_deps.detect_desktop({"ISLAND_COMPOSITOR": "bogus", "NIRI_SOCKET": "/x"}), "niri")


class DesktopsTest(unittest.TestCase):
    def manifest(self):
        return {"dependencies": [
            dep({"type": "command", "anyOf": ["quickshell"]}, "required", {"fedora": "quickshell"}, "quickshell"),
            dep({"type": "dbus", "name": "org.kde.KWin"}, "required", {"fedora": "kwin"}, "kwin", ["kde"]),
            dep({"type": "command", "anyOf": ["niri"]}, "recommended", {"fedora": "niri"}, "niri", ["niri"]),
        ]}

    def test_entries_for_another_desktop_are_not_needed(self):
        report = check_deps.evaluate(self.manifest(), FakeProbe(commands=["quickshell"], desktop="niri"), "fedora")
        self.assertEqual(report["desktop"], "niri")
        self.assertEqual([r["status"] for r in report["dependencies"]], ["found", "not-needed", "missing"])
        # A required entry for KDE does not fail the check under niri, nor is it installed
        self.assertTrue(report["ok"])
        self.assertEqual(report["installCommand"], "sudo dnf install niri")

    def test_entries_for_this_desktop_are_checked(self):
        report = check_deps.evaluate(self.manifest(), FakeProbe(commands=["quickshell"], desktop="kde"), "fedora")
        self.assertEqual([r["status"] for r in report["dependencies"]], ["found", "missing", "not-needed"])
        self.assertFalse(report["ok"])

    def test_other_desktops_need_neither(self):
        report = check_deps.evaluate(self.manifest(), FakeProbe(commands=["quickshell"], desktop="other"), "fedora")
        self.assertEqual([r["status"] for r in report["dependencies"]], ["found", "not-needed", "not-needed"])

    def test_table_lists_what_was_not_checked(self):
        report = check_deps.evaluate(self.manifest(), FakeProbe(commands=["quickshell", "niri"], desktop="niri"), "fedora")
        table = check_deps.format_table(report)
        self.assertIn("Not checked on niri: kwin", table)
        self.assertIn("Everything was found.", table)
        self.assertNotIn("missing", table)


class CheckStatusTest(unittest.TestCase):
    def test_any_of_needs_one_command(self):
        check = {"type": "command", "anyOf": ["kdialog", "zenity"]}
        self.assertEqual(check_deps.check_status(check, FakeProbe(commands=["zenity"])), "found")
        self.assertEqual(check_deps.check_status(check, FakeProbe()), "missing")

    def test_all_of_needs_every_command(self):
        check = {"type": "command", "allOf": ["wl-paste", "wl-copy"]}
        self.assertEqual(check_deps.check_status(check, FakeProbe(commands=["wl-paste", "wl-copy"])), "found")
        self.assertEqual(check_deps.check_status(check, FakeProbe(commands=["wl-paste"])), "missing")

    def test_python_module(self):
        check = {"type": "python", "module": "dbus"}
        self.assertEqual(check_deps.check_status(check, FakeProbe(modules=["dbus"])), "found")
        self.assertEqual(check_deps.check_status(check, FakeProbe()), "missing")

    def test_qml_module(self):
        check = {"type": "qml", "module": "Qt5Compat.GraphicalEffects"}
        self.assertEqual(check_deps.check_status(check, FakeProbe(qml_modules=["Qt5Compat.GraphicalEffects"])), "found")
        self.assertEqual(check_deps.check_status(check, FakeProbe()), "missing")

    def test_session(self):
        check = {"type": "session", "value": "wayland"}
        self.assertEqual(check_deps.check_status(check, FakeProbe(session="wayland")), "found")
        self.assertEqual(check_deps.check_status(check, FakeProbe(session="x11")), "missing")

    def test_dbus_name_on_the_bus(self):
        check = {"type": "dbus", "bus": "system", "name": "org.freedesktop.UPower", "units": ["upower.service"]}
        probe = FakeProbe(names={"system": ["org.freedesktop.UPower"]})
        self.assertEqual(check_deps.check_status(check, probe), "found")

    def test_dbus_name_on_the_wrong_bus_is_not_found(self):
        check = {"type": "dbus", "bus": "system", "name": "org.freedesktop.UPower"}
        probe = FakeProbe(names={"user": ["org.freedesktop.UPower"]})
        self.assertEqual(check_deps.check_status(check, probe), "missing")

    def test_dbus_installed_unit_is_not_running(self):
        check = {"type": "dbus", "bus": "system", "name": "org.freedesktop.UPower", "units": ["upower.service"]}
        probe = FakeProbe(units=[("system", "upower.service")])
        self.assertEqual(check_deps.check_status(check, probe), "not-running")

    def test_dbus_installed_command_is_not_running(self):
        check = {"type": "dbus", "bus": "user", "name": "org.kde.kdeconnect", "commands": ["kdeconnectd"]}
        self.assertEqual(check_deps.check_status(check, FakeProbe(commands=["kdeconnectd"])), "not-running")
        self.assertEqual(check_deps.check_status(check, FakeProbe()), "missing")

    def test_socket_listening(self):
        check = {"type": "socket", "name": "pipewire-0", "commands": ["pipewire"]}
        self.assertEqual(check_deps.check_status(check, FakeProbe(sockets=["pipewire-0"])), "found")

    def test_socket_installed_command_is_not_running(self):
        check = {"type": "socket", "name": "pipewire-0", "commands": ["pipewire"]}
        self.assertEqual(check_deps.check_status(check, FakeProbe(commands=["pipewire"])), "not-running")
        self.assertEqual(check_deps.check_status(check, FakeProbe()), "missing")

    def test_unknown_type_is_an_error(self):
        with self.assertRaises(ValueError):
            check_deps.check_status({"type": "magic"}, FakeProbe())


class ProbeSocketTest(unittest.TestCase):
    def setUp(self):
        runtime_dir = tempfile.TemporaryDirectory()
        self.addCleanup(runtime_dir.cleanup)
        self.path = os.path.join(runtime_dir.name, "pipewire-0")
        env = mock.patch.dict(os.environ, {"XDG_RUNTIME_DIR": runtime_dir.name})
        env.start()
        self.addCleanup(env.stop)

    def bind(self):
        sock = socket.socket(socket.AF_UNIX)
        self.addCleanup(sock.close)
        sock.bind(self.path)
        return sock

    def test_listening(self):
        self.bind().listen()
        self.assertTrue(check_deps.Probe().has_socket("pipewire-0"))

    def test_no_file(self):
        self.assertFalse(check_deps.Probe().has_socket("pipewire-0"))

    def test_file_with_nothing_listening(self):
        self.bind()
        self.assertFalse(check_deps.Probe().has_socket("pipewire-0"))


class ProbeQmlModuleTest(unittest.TestCase):
    def test_qmldir_in_an_import_path(self):
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "Qt5Compat", "GraphicalEffects"))
            open(os.path.join(root, "Qt5Compat", "GraphicalEffects", "qmldir"), "w").close()
            with mock.patch.object(check_deps, "qml_import_dirs", return_value=[root]):
                probe = check_deps.Probe()
                self.assertTrue(probe.has_qml_module("Qt5Compat.GraphicalEffects"))
                self.assertFalse(probe.has_qml_module("Qt5Compat.Other"))

    def test_import_path_variables_come_first(self):
        dirs = check_deps.qml_import_dirs({"QML_IMPORT_PATH": "/a:/b", "QML2_IMPORT_PATH": "/c"})
        self.assertEqual(dirs[:3], ["/a", "/b", "/c"])
        self.assertIn("/usr/lib/qt6/qml", dirs)


class DetectDistroTest(unittest.TestCase):
    def test_by_id(self):
        self.assertEqual(check_deps.detect_distro('NAME="Fedora Linux"\nID=fedora\n'), "fedora")
        self.assertEqual(check_deps.detect_distro("ID=arch\n"), "arch")
        self.assertEqual(check_deps.detect_distro('ID="opensuse-tumbleweed"\nID_LIKE="opensuse suse"\n'), "opensuse")

    def test_by_id_like(self):
        self.assertEqual(check_deps.detect_distro("ID=ubuntu\nID_LIKE=debian\n"), "debian")
        self.assertEqual(check_deps.detect_distro("ID=cachyos\nID_LIKE=arch\n"), "arch")
        self.assertEqual(check_deps.detect_distro('ID=nobara\nID_LIKE="rhel centos fedora"\n'), "fedora")

    def test_unknown(self):
        self.assertEqual(check_deps.detect_distro("ID=nixos\n"), "")
        self.assertEqual(check_deps.detect_distro(""), "")


class EvaluateTest(unittest.TestCase):
    def manifest(self):
        return {"dependencies": [
            dep({"type": "command", "anyOf": ["quickshell"]}, "required", {"fedora": "quickshell"}, "quickshell"),
            dep({"type": "command", "anyOf": ["busctl"]}, "recommended", {"fedora": "systemd"}, "busctl"),
            dep({"type": "command", "anyOf": ["loginctl"]}, "recommended", {"fedora": "systemd"}, "loginctl"),
            dep({"type": "command", "anyOf": ["nmcli"]}, "optional", {"arch": "networkmanager"}, "nmcli"),
        ]}

    def test_all_found(self):
        probe = FakeProbe(commands=["quickshell", "busctl", "loginctl", "nmcli"])
        report = check_deps.evaluate(self.manifest(), probe, "fedora")
        self.assertTrue(report["ok"])
        self.assertEqual(report["installCommand"], "")
        self.assertEqual([r["status"] for r in report["dependencies"]], ["found"] * 4)

    def test_only_a_required_one_fails_the_check(self):
        report = check_deps.evaluate(self.manifest(), FakeProbe(commands=["quickshell"]), "fedora")
        self.assertTrue(report["ok"])
        report = check_deps.evaluate(self.manifest(), FakeProbe(commands=["busctl"]), "fedora")
        self.assertFalse(report["ok"])

    def test_install_command_lists_each_package_once(self):
        report = check_deps.evaluate(self.manifest(), FakeProbe(), "fedora")
        self.assertEqual(report["installCommand"], "sudo dnf install quickshell systemd")

    def test_no_install_command_without_a_known_distro(self):
        report = check_deps.evaluate(self.manifest(), FakeProbe(), "")
        self.assertEqual(report["installCommand"], "")
        self.assertEqual(report["dependencies"][0]["package"], "")

    def test_services_that_are_not_running_are_not_installed_again(self):
        manifest = {"dependencies": [dep({"type": "dbus", "bus": "system", "name": "a.b", "units": ["a.service"]},
                                         "optional", {"fedora": "a"})]}
        report = check_deps.evaluate(manifest, FakeProbe(units=[("system", "a.service")]), "fedora")
        self.assertEqual(report["dependencies"][0]["status"], "not-running")
        self.assertEqual(report["installCommand"], "")

    def test_unknown_severity_is_an_error(self):
        with self.assertRaises(ValueError):
            check_deps.evaluate({"dependencies": [dep({"type": "command", "anyOf": ["a"]}, "vital")]}, FakeProbe(), "")

    def test_table_names_what_is_affected(self):
        table = check_deps.format_table(check_deps.evaluate(self.manifest(), FakeProbe(), "fedora"))
        self.assertIn("affects: a feature", table)
        self.assertIn("1 of them required", table)
        self.assertIn("sudo dnf install quickshell systemd", table)


class ManifestTest(unittest.TestCase):
    """deps.json must be something the check can evaluate on any system."""

    def setUp(self):
        with open(os.path.join(ROOT, "deps.json")) as f:
            self.manifest = json.load(f)

    def test_evaluates_on_an_empty_system(self):
        for desktop in ("kde", "niri", "other"):
            report = check_deps.evaluate(self.manifest, FakeProbe(session="", desktop=desktop), "fedora")
            self.assertFalse(report["ok"], desktop)
            for r in report["dependencies"]:
                expected = "missing" if not r["desktops"] or desktop in r["desktops"] else "not-needed"
                self.assertEqual(r["status"], expected, (desktop, r["id"]))

    def test_desktops_are_known(self):
        for d in self.manifest["dependencies"]:
            self.assertLessEqual(set(d.get("desktops", [])), {"kde", "niri", "other"}, d["id"])
            self.assertNotEqual(d.get("desktops"), [], d["id"])

    def test_ids_are_unique_and_entries_complete(self):
        ids = [d["id"] for d in self.manifest["dependencies"]]
        self.assertEqual(len(ids), len(set(ids)))
        for d in self.manifest["dependencies"]:
            self.assertTrue(d["name"] and d["features"], d["id"])
            self.assertLessEqual(set(d["packages"]), set(self.manifest["distros"]), d["id"])

    def test_distros_have_an_install_command(self):
        self.assertEqual(set(self.manifest["distros"]), set(check_deps.INSTALL_COMMANDS))


if __name__ == "__main__":
    unittest.main()
