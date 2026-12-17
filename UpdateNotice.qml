import QtQuick
import Quickshell
import Quickshell.Io

// One notice on the first launch with this component. After a fresh install it
// points to the Settings link at the bottom of the overview. After an update
// from before 6.0 it says the workspace strip, now on by default, is new and
// can be turned off. An update fast-forwards the plugin's git checkout, which
// leaves ORIG_HEAD behind, while a fresh clone has none. Stored settings also
// mark an earlier install.
Item {
    id: root

    required property string pluginDir
    // The overview's translations; English is used until it is set.
    property var strings: null

    function tr(key, english) {
        return root.strings ? root.strings.t(key, english) : english;
    }
    // The plugin's settings entry, once read from shell.json.
    property var entry: null
    property bool settingsReady: false

    readonly property string markerPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state"))
        + "/omarchy-expose/strip-notice"
    property bool done: false
    // null until each file has been looked for.
    property var marked: null
    property var updated: null

    function hasStoredSettings(entry) {
        for (var key in entry || {})
            if (key !== "id")
                return true;
        return false;
    }

    function decide() {
        if (root.done || !root.settingsReady || root.marked === null || root.updated === null)
            return;
        root.done = true;
        if (root.marked)
            return;
        var upgrade = root.updated || root.hasStoredSettings(root.entry);
        Quickshell.execDetached(["omarchy-notification-send", "--app-name", "Exposé",
            upgrade
                ? root.tr("updateNotice.title", "Exposé now shows your workspaces")
                : root.tr("welcomeNotice.title", "Exposé is ready"),
            upgrade
                ? root.tr("updateNotice.body", "The new workspace strip sits above your windows. Click to turn it off in Exposé settings.")
                : root.tr("welcomeNotice.body", "Its settings are at the bottom of the Exposé window, next to the keyboard hints. Click to open them now."),
            "--exec", "omarchy-shell", "expose", "settings", "open"]);
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && : > \"$1\"", "sh", root.markerPath]);
    }

    onSettingsReadyChanged: root.decide()

    FileView {
        path: root.markerPath
        printErrors: false
        onLoaded: { root.marked = true; root.decide(); }
        onLoadFailed: { root.marked = false; root.decide(); }
    }

    FileView {
        path: root.pluginDir + "/.git/ORIG_HEAD"
        printErrors: false
        onLoaded: { root.updated = true; root.decide(); }
        onLoadFailed: { root.updated = false; root.decide(); }
    }
}
