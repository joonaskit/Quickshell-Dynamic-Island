import QtQuick
import QtTest
import "../services/logoutCommand.js" as LogoutCommand

TestCase {
    name: "LogoutCommand"

    function test_kde_asks_ksmserver() {
        compare(LogoutCommand.logoutCommand("kde", "3", "me"), ["qdbus-qt6", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logout"]);
    }

    function test_niri_quits_without_its_dialog() {
        compare(LogoutCommand.logoutCommand("niri", "3", "me"), ["niri", "msg", "action", "quit", "--skip-confirmation"]);
    }

    function test_other_desktops_end_the_logind_session() {
        compare(LogoutCommand.logoutCommand("other", "3", "me"), ["loginctl", "terminate-session", "3"]);
    }

    function test_without_a_session_id_the_user_is_logged_out() {
        compare(LogoutCommand.logoutCommand("other", "", "me"), ["loginctl", "terminate-user", "me"]);
    }
}
