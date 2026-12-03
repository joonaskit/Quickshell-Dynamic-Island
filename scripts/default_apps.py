#!/usr/bin/env python3
"""Read and set default applications for the settings window's Default apps page.

Usage:
  default_apps.py list
  default_apps.py set <category-id> <desktop-id>

Both print JSON: {"path", "categories": [{id, title, current, currentName,
currentIcon, apps: [{id, name, icon}]}]}, plus an "error" string when a change did
not happen. The categories and the rules are in default_apps_core.py.

Defaults follow the XDG MIME Applications spec, so GLib, Qt, KDE and xdg-open apps
all read them. A choice is written to $XDG_CONFIG_HOME/mimeapps.list, and also to a
per-desktop file there (niri-mimeapps.list, ...) that already names a default for the
same type, since that file would win over it.
"""
import json
import os
import shutil
import sys

import default_apps_core as core
from settings_pages import data_dirs, locale_names, parse_entry


def config_home():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")


def desktops():
    return [d for d in os.environ.get("XDG_CURRENT_DESKTOP", "").split(":") if d]


def list_paths():
    """Every mimeapps.list to read, most important first (the spec's order)."""
    names = core.config_list_names(desktops())
    config_dirs = [config_home()] + [d for d in (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":") if d]
    app_dirs = [os.path.join(d, "applications") for d in data_dirs()]
    return [os.path.join(d, n) for d in config_dirs + app_dirs for n in names]


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except (OSError, UnicodeDecodeError):
        return None


def installed_apps():
    """{desktop id: app} for every desktop entry that opens a type; earlier folders win."""
    locales = locale_names()
    apps = {}
    seen = set()
    for base in data_dirs():
        folder = os.path.join(base, "applications")
        for root, _dirs, files in os.walk(folder):
            for file_name in sorted(files):
                if not file_name.endswith(".desktop"):
                    continue
                path = os.path.join(root, file_name)
                desktop_id = os.path.relpath(path, folder).replace(os.sep, "-")
                if desktop_id in seen:
                    continue
                seen.add(desktop_id)
                text = read(path)
                if text is None:
                    continue
                app = core.app_from_entry(desktop_id, parse_entry(text, locales), shutil.which)
                if app:
                    apps[desktop_id] = app
    return apps


def write(path, text):
    """Replaces the file in one step, following a symlink to the real file."""
    path = os.path.realpath(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".island-tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def set_default(category_id, desktop_id, apps):
    """Why the change did not happen, or ""."""
    if core.category(category_id) is None:
        return "Unknown kind of file: %s" % category_id
    app = apps.get(desktop_id)
    if app is None:
        return "%s is not installed" % desktop_id
    types = core.types_to_set(category_id, app)
    main_path = os.path.join(config_home(), "mimeapps.list")
    try:
        # A per-desktop file that already names a default for one of the types wins
        # over mimeapps.list, so it gets the change too
        for name in core.config_list_names(desktops())[:-1]:
            path = os.path.join(config_home(), name)
            text = read(path)
            if text is None:
                continue
            own = core.parse_groups(text).get(core.DEFAULTS, {})
            overlap = [t for t in types if t in own]
            if overlap:
                write(path, core.set_defaults(text, overlap, desktop_id))
        write(main_path, core.set_defaults(read(main_path) or "", types, desktop_id))
    except OSError as e:
        return "Could not save %s: %s" % (main_path, e.strerror or e)
    return ""


def main(argv):
    apps = installed_apps()
    error = ""
    if len(argv) == 3 and argv[0] == "set":
        error = set_default(argv[1], argv[2], apps)
    elif argv != ["list"]:
        print(__doc__, file=sys.stderr)
        return 2
    lists = [core.parse_groups(t) for t in (read(p) for p in list_paths()) if t is not None]
    result = {"path": os.path.join(config_home(), "mimeapps.list"), "categories": core.describe(apps, lists)}
    if error:
        result["error"] = error
    json.dump(result, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
