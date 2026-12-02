"""Tests for scripts/default_apps_core.py. Run with ./test.sh."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "scripts"))

import default_apps_core as core  # noqa: E402


def app(desktop_id, name, types):
    return {"id": desktop_id, "name": name, "icon": "", "types": types}


APPS = {
    "firefox.desktop": app("firefox.desktop", "Firefox", ["text/html", "x-scheme-handler/http", "x-scheme-handler/https", "application/pdf"]),
    "chromium.desktop": app("chromium.desktop", "Chromium", ["x-scheme-handler/http", "x-scheme-handler/https"]),
    "vim.desktop": app("vim.desktop", "Vim", ["text/plain"]),
}


class AppFromEntryTests(unittest.TestCase):
    def test_reads_types(self):
        fields = {"Type": "Application", "Name": "Vim", "Exec": "vim %F", "MimeType": "text/plain;text/x-c;", "Icon": "gvim"}
        got = core.app_from_entry("vim.desktop", fields, lambda _: True)
        self.assertEqual(got, {"id": "vim.desktop", "name": "Vim", "icon": "gvim", "types": ["text/plain", "text/x-c"]})

    def test_skips_hidden_typeless_and_missing_tryexec(self):
        base = {"Type": "Application", "Name": "X", "Exec": "x", "MimeType": "text/plain;"}
        self.assertIsNone(core.app_from_entry("x", dict(base, Hidden="true"), lambda _: True))
        self.assertIsNone(core.app_from_entry("x", dict(base, MimeType=""), lambda _: True))
        self.assertIsNone(core.app_from_entry("x", dict(base, TryExec="nope"), lambda _: False))
        self.assertIsNotNone(core.app_from_entry("x", dict(base, TryExec="x"), lambda _: True))


class ResolveTests(unittest.TestCase):
    def test_first_installed_default_wins(self):
        lists = [core.parse_groups("[Default Applications]\nx-scheme-handler/http=gone.desktop;chromium.desktop;\n"),
                 core.parse_groups("[Default Applications]\nx-scheme-handler/http=firefox.desktop\n")]
        self.assertEqual(core.resolve_default("x-scheme-handler/http", lists, APPS), "chromium.desktop")

    def test_more_important_file_wins(self):
        lists = [core.parse_groups("[Default Applications]\ntext/html=chromium.desktop;\n"),
                 core.parse_groups("[Default Applications]\ntext/html=firefox.desktop;\n")]
        self.assertEqual(core.resolve_default("text/html", lists, APPS), "chromium.desktop")

    def test_removed_hides_later_default(self):
        lists = [core.parse_groups("[Removed Associations]\ntext/html=firefox.desktop;\n"),
                 core.parse_groups("[Default Applications]\ntext/html=firefox.desktop;\n")]
        self.assertEqual(core.resolve_default("text/html", lists, APPS), "")

    def test_added_association_is_fallback(self):
        lists = [core.parse_groups("[Added Associations]\ntext/plain=vim.desktop;\n")]
        self.assertEqual(core.resolve_default("text/plain", lists, APPS), "vim.desktop")

    def test_describe(self):
        lists = [core.parse_groups("[Default Applications]\nx-scheme-handler/http=chromium.desktop;\n")]
        browser = core.describe(APPS, lists)[0]
        self.assertEqual(browser["id"], "browser")
        self.assertEqual(browser["current"], "chromium.desktop")
        self.assertEqual(browser["currentName"], "Chromium")
        self.assertEqual([a["name"] for a in browser["apps"]], ["Chromium", "Firefox"])

    def test_config_list_names(self):
        self.assertEqual(core.config_list_names(["niri", "GNOME"]), ["niri-mimeapps.list", "gnome-mimeapps.list", "mimeapps.list"])


class SetDefaultsTests(unittest.TestCase):
    def test_types_to_set_only_declared(self):
        self.assertEqual(core.types_to_set("browser", APPS["chromium.desktop"]), ["x-scheme-handler/http", "x-scheme-handler/https"])
        self.assertEqual(core.types_to_set("browser", APPS["firefox.desktop"]), ["x-scheme-handler/http", "x-scheme-handler/https", "text/html"])
        self.assertEqual(core.types_to_set("nope", APPS["vim.desktop"]), [])

    def test_empty_file(self):
        self.assertEqual(core.set_defaults("", ["text/plain"], "vim.desktop"), "[Default Applications]\ntext/plain=vim.desktop;\n")

    def test_rewrites_in_place_and_keeps_the_rest(self):
        text = ("# mine\n[Added Associations]\ntext/plain=gedit.desktop;\n\n"
                "[Default Applications]\ntext/plain=gedit.desktop;vim.desktop;\nimage/png=eog.desktop\n\n"
                "[Removed Associations]\ntext/plain=vim.desktop;kate.desktop;\n")
        got = core.set_defaults(text, ["text/plain", "text/markdown"], "vim.desktop")
        self.assertEqual(got, ("# mine\n[Added Associations]\ntext/plain=gedit.desktop;\n\n"
                               "[Default Applications]\ntext/plain=vim.desktop;gedit.desktop;\nimage/png=eog.desktop\ntext/markdown=vim.desktop;\n\n"
                               "[Removed Associations]\ntext/plain=kate.desktop;\n"))

    def test_adds_group_when_missing(self):
        got = core.set_defaults("[Added Associations]\na/b=x.desktop;\n", ["text/plain"], "vim.desktop")
        self.assertEqual(got, "[Added Associations]\na/b=x.desktop;\n\n[Default Applications]\ntext/plain=vim.desktop;\n")

    def test_drops_repeated_key_and_empty_removed(self):
        text = "[Default Applications]\ntext/plain=a.desktop\ntext/plain=b.desktop\n[Removed Associations]\ntext/plain=vim.desktop\n"
        got = core.set_defaults(text, ["text/plain"], "vim.desktop")
        self.assertEqual(got, "[Default Applications]\ntext/plain=vim.desktop;a.desktop;\n[Removed Associations]\n")

    def test_result_resolves(self):
        text = core.set_defaults("[Default Applications]\nx-scheme-handler/http=firefox.desktop;\n", ["x-scheme-handler/http"], "chromium.desktop")
        self.assertEqual(core.resolve_default("x-scheme-handler/http", [core.parse_groups(text)], APPS), "chromium.desktop")


if __name__ == "__main__":
    unittest.main()
