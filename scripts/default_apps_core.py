"""Default applications for kinds of files and links, as mimeapps.list holds them.

The pure part of scripts/default_apps.py, tested by tests/test_default_apps_core.py:
the kinds the settings page offers, which installed apps can open each one, which app
is the default (the XDG MIME Applications spec), and the edit of a mimeapps.list that
makes an app the default. Nothing here reads or writes files.
"""

# The kinds on the Default apps page. The first type of each is the one that decides
# which apps are offered and which is shown as the default; choosing an app sets it for
# every type in the list that the app says it opens.
CATEGORIES = [
    {"id": "browser", "title": "Web browser",
     "types": ["x-scheme-handler/http", "x-scheme-handler/https", "text/html", "application/xhtml+xml"]},
    {"id": "mail", "title": "Email",
     "types": ["x-scheme-handler/mailto"]},
    {"id": "files", "title": "File manager",
     "types": ["inode/directory"]},
    {"id": "text", "title": "Text editor",
     "types": ["text/plain", "text/markdown", "application/json", "application/x-shellscript", "text/x-python"]},
    {"id": "images", "title": "Images",
     "types": ["image/png", "image/jpeg", "image/gif", "image/webp", "image/bmp", "image/tiff",
               "image/svg+xml", "image/avif", "image/heif"]},
    {"id": "video", "title": "Videos",
     "types": ["video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo", "video/mpeg"]},
    {"id": "audio", "title": "Music",
     "types": ["audio/mpeg", "audio/flac", "audio/ogg", "audio/x-vorbis+ogg", "audio/opus", "audio/x-wav",
               "audio/mp4"]},
    {"id": "pdf", "title": "PDF documents",
     "types": ["application/pdf"]},
    {"id": "archive", "title": "Archives",
     "types": ["application/zip", "application/x-tar", "application/x-compressed-tar", "application/gzip",
               "application/x-xz-compressed-tar", "application/x-7z-compressed", "application/vnd.rar"]},
]

DEFAULTS = "Default Applications"
ADDED = "Added Associations"
REMOVED = "Removed Associations"


def category(category_id):
    for c in CATEGORIES:
        if c["id"] == category_id:
            return c
    return None


def split_list(value):
    return [v.strip() for v in value.split(";") if v.strip()]


def app_from_entry(desktop_id, fields, on_path):
    """An app that opens files, from a parsed desktop entry, or None.

    `on_path(name)` says whether a TryExec program is installed."""
    if fields.get("Type") != "Application" or fields.get("Hidden", "").lower() == "true":
        return None
    types = split_list(fields.get("MimeType", ""))
    name = fields.get("Name", "").strip()
    if not types or not name or not fields.get("Exec", "").strip():
        return None
    try_exec = fields.get("TryExec", "").strip()
    if try_exec and not on_path(try_exec):
        return None
    return {"id": desktop_id, "name": name, "icon": fields.get("Icon", "").strip(), "types": types}


def parse_groups(text):
    """{group: {key: [desktop ids]}} for a mimeapps.list; later duplicate keys win."""
    groups = {}
    current = None
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            current = groups.setdefault(line[1:-1].strip(), {})
            continue
        if current is None or "=" not in line:
            continue
        key, value = line.split("=", 1)
        current[key.strip()] = split_list(value)
    return groups


def config_list_names(desktops):
    """File names to look for in each folder, in order: per-desktop ones first."""
    return ["%s-mimeapps.list" % d.lower() for d in desktops if d] + ["mimeapps.list"]


def resolve_default(mime, lists, installed):
    """The desktop id that opens `mime`, or "" when no list names an installed one.

    `lists` are the parsed mimeapps.list files in the spec's order, most important
    first. The first Default Applications entry that is installed and not removed by a
    more important file wins; failing that, the first added association."""
    removed = set()
    for groups in lists:
        for app in groups.get(DEFAULTS, {}).get(mime, []):
            if app in installed and app not in removed:
                return app
        removed.update(groups.get(REMOVED, {}).get(mime, []))
    removed = set()
    for groups in lists:
        for app in groups.get(ADDED, {}).get(mime, []):
            if app in installed and app not in removed:
                return app
        removed.update(groups.get(REMOVED, {}).get(mime, []))
    return ""


def candidates(mime, apps):
    """Installed apps that say they open `mime`, sorted by name."""
    found = [a for a in apps.values() if mime in a["types"]]
    return sorted(found, key=lambda a: (a["name"].lower(), a["id"]))


def describe(apps, lists):
    """Every category, with its apps and the current default, for the page."""
    out = []
    for c in CATEGORIES:
        primary = c["types"][0]
        current = resolve_default(primary, lists, apps)
        offered = candidates(primary, apps)
        out.append({
            "id": c["id"],
            "title": c["title"],
            "current": current,
            # The default can be an app that does not list the type itself
            "currentName": apps[current]["name"] if current else "",
            "currentIcon": apps[current]["icon"] if current else "",
            "apps": [{"id": a["id"], "name": a["name"], "icon": a["icon"]} for a in offered],
        })
    return out


def types_to_set(category_id, app):
    """The types a choice of `app` for the category sets: the first always, the rest
    only where the app says it opens them."""
    c = category(category_id)
    if c is None:
        return []
    return [t for i, t in enumerate(c["types"]) if i == 0 or t in app["types"]]


def set_defaults(text, types, desktop_id):
    """The mimeapps.list `text` with `desktop_id` as the default for each type.

    Only the lines for those types change: an existing key is rewritten in place,
    putting the app first, and a missing one is added at the end of the Default
    Applications group, which is created when there is none. Comments, other keys and
    the order of lines stay as they were. The app is also taken out of the types'
    Removed Associations, which would otherwise hide it."""
    lines = text.splitlines()
    pending = list(types)
    group = None
    group_end = None  # index after the last line of Default Applications
    out = []
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            group = stripped[1:-1].strip()
            out.append(line)
            if group == DEFAULTS:
                group_end = len(out)
            continue
        if group in (DEFAULTS, REMOVED) and "=" in stripped and not stripped.startswith("#"):
            key, value = stripped.split("=", 1)
            key = key.strip()
            if key in types:
                rest = [v for v in split_list(value) if v != desktop_id]
                if group == DEFAULTS:
                    if key in pending:
                        pending.remove(key)
                        out.append("%s=%s;" % (key, ";".join([desktop_id] + rest)))
                        group_end = len(out)
                    continue  # a repeated key is dropped, so it cannot win over the one set
                if rest:
                    out.append("%s=%s;" % (key, ";".join(rest)))
                continue
        out.append(line)
        if group == DEFAULTS and stripped:
            group_end = len(out)
    added = ["%s=%s;" % (t, desktop_id) for t in pending]
    if added:
        if group_end is None:
            if out and out[-1].strip():
                out.append("")
            out.append("[%s]" % DEFAULTS)
            out.extend(added)
        else:
            out[group_end:group_end] = added
    return "\n".join(out) + "\n"
