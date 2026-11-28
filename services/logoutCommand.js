.pragma library

// The command the Log Out button runs (PowerService.logout). Each desktop ends its own
// session: Plasma through ksmserver, so apps are asked to save, niri with its quit action.
// Elsewhere logind ends the session. tests/tst_logoutCommand.qml runs it.

// sessionId: $XDG_SESSION_ID, user: $USER. Returns the command as a list.
function logoutCommand(compositor, sessionId, user) {
    if (compositor === "kde") return ["qdbus-qt6", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown.logout"];
    if (compositor === "niri") return ["niri", "msg", "action", "quit", "--skip-confirmation"];
    if (sessionId) return ["loginctl", "terminate-session", sessionId];
    return ["loginctl", "terminate-user", user || ""];
}
