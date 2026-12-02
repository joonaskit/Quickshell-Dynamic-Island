import "../.."
import QtQuick
import QtQuick.Layouts

// Default apps: which app opens each kind of file or link, through DefaultAppsService.
// Read again each time the page is shown, so newly installed apps appear.
SettingsCategory {
    id: page

    readonly property bool shown: page.visible && SettingsService.windowOpen
    onShownChanged: if (page.shown) DefaultAppsService.refresh()

    // Other words each kind is found by in the search
    readonly property var keywordsById: ({
        "browser": "web internet links url http firefox chrome",
        "mail": "email e-mail mailto thunderbird",
        "files": "file manager folders directory dolphin nautilus",
        "text": "text editor notes plain markdown code",
        "images": "image viewer photos pictures png jpeg",
        "video": "video player movies mp4 mkv",
        "audio": "music audio player songs mp3 flac",
        "pdf": "pdf document reader viewer",
        "archive": "archive zip tar compressed extract"
    })

    // A line of text in a section, found by the search like a setting row
    component NoteRow: Text {
        property string keywords: ""
        readonly property bool matchesSearch: SettingsSearch.matches(text, "", keywords)
        visible: matchesSearch
        Layout.fillWidth: true
        Layout.leftMargin: 12
        Layout.rightMargin: 12
        Layout.topMargin: 12
        Layout.bottomMargin: 12
        wrapMode: Text.WordWrap
        font.family: Theme.fontFamily
        font.pixelSize: 11
        color: Theme.textSecondary
    }

    SettingsSection {
        key: "defaultApps"
        title: "DEFAULT APPS"
        subtitle: DefaultAppsService.busy ? "Saving…" : ""

        NoteRow {
            visible: matchesSearch && DefaultAppsService.error !== ""
            text: DefaultAppsService.error
            color: Theme.accentOrange
        }

        NoteRow {
            visible: matchesSearch && !DefaultAppsService.loaded
            text: "Looking for installed apps…"
        }

        Repeater {
            model: DefaultAppsService.categories

            DefaultAppRow {
                required property var modelData
                required property int index
                category: modelData
                keywords: "default open with " + (page.keywordsById[modelData.id] || "")
                showDivider: index < DefaultAppsService.categories.length - 1
            }
        }
    }

    SettingsSection {
        key: "defaultAppsAbout"
        title: "ABOUT"

        NoteRow {
            text: "Choices are saved in " + (DefaultAppsService.path || "mimeapps.list")
                  + ", which xdg-open and GTK, Qt and KDE apps read. Only apps that say they open a kind of file are listed."
            keywords: "default apps mimeapps xdg-open mime types"
        }
    }
}
