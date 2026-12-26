Run `./validate` for the Qt 6 unit tests, QML lint, shell checks, and manifest
validation, including lint of the assembled runtime fixture.
`tst_wallpaper_backdrop.qml` checks the opaque fallback, transparent images,
aspect-ratio cropping, and blur toggling. `./tests/check-wallpaper-runtime`
checks current-wallpaper symlink replacement, special characters in paths,
inactive cleanup, missing targets, and recovery using temporary files only.
The theme runtime check also exercises every settings page at desktop and narrow
widths, focus traversal and wrapping, disabled hot-corner controls, conditional
Motion controls, and scrolling focused controls into view. It then drags over a
workspace strip with two displays: drops on a display tile, a workspace, and +,
a cancelled drag, a held drag that switches the strip to the other display, and
that display being unplugged. Run
`./tests/check-theme-runtime /tmp/expose-settings` to save rendered page captures.
It runs once per catalog in `i18n/`, with Omarchy's language pinned through
`OMARCHY_LANGUAGE_FILE`, so the layout checks see each language's labels. Each
run also swaps in a stand-in catalog that wraps every key in «», and fails on
visible text on any settings page, the hide-bottom-text dialog, or a window card
that does not come from the catalogs.
`./tests/check-translations` checks the catalogs without a display: each is named
for an Omarchy language and holds strings or plural forms; every key the code
asks for is in `en.json` and every key there is asked for; option labels match
`SettingsSchema.js`; and a translation has no unknown keys and keeps every `%1`.
`./tests/check-themed-icons-runtime` draws a temporary themed icon, redraws it in
place as Omarchy does on a theme switch, and checks that the icon on screen
changes. It also checks that a link to the user's own icon, unknown names, and
an Omarchy without drawn icons are left to the icon theme.
`tests/check-gestures.lua` runs `omarchy-gestures.lua` and
`trackpad-gestures.lua` in a model of Hyprland's gesture table, phase by phase
as the `trackpad-gestures` helper does, after the installed Omarchy's default
gestures and without them. It checks that with nothing chosen Exposé takes
nothing, so a default of its own waits behind a gesture of Omarchy's; that a
chosen gesture takes the place of Omarchy's on its fingers and only that one,
that Omarchy's gestures run as Omarchy defines them wherever they are placed;
and that undoing the choice puts back what Omarchy's own file defines, never a
gesture the config had already removed. The swipe between workspaces rests
while Exposé is open, and so does Omarchy's own once asked to, which then also
ignores a swipe libinput cancels, as three-finger drag does. A gesture of the
user's in the way is reported as taken and left alone, and the line older
setups have in `input.lua` only leaves a note for the next run. Exposé's
swipes and pinches fire whether or not it is open, and a probe leaves nothing
behind. `tst_gestures.qml` checks that every gesture has a setting, maps pinch
and spread to Hyprland's names, what each cell of the settings grid shows
beside Omarchy's defaults, and that the old `input.lua` line becomes settings
once.
`./tests/check-blur-lock` checks the blur helper with a temporary runtime directory
and fake `hyprctl`: planted symlinks and invalid lock paths cannot damage files or
change compositor settings, and concurrent sessions serialize through restoration.
`./tests/check-settings-runtime` additionally runs Quickshell with a
temporary config and the installed Omarchy host's actual `PluginShellApi`,
`applyShellConfig`, `persistShellConfig`, and `updateEntryInline` implementations.
It creates no windows and does not access the live user's shell.json. Pass a shell
source directory as its argument to check another host version.

`./tests/check-hot-corner-runtime` extracts the actual inline `HotCornerTarget`
into an offscreen Qt Quick test. It checks immediate activation, one-shot dwell,
exit/disable cancellation, and transitions through the overlapping strips in both
directions. It runs as part of `./validate`.

`tests/check-keyboard-release.lua` runs the Lua that focuses a chosen window in a
model of Hyprland's layers and timers. It checks that the focus waits until the
overview on every display has let go of the keyboard, gives up waiting on a
display that never does, and is cancelled when the overview opens again. It runs
as part of `./validate`.

`./tests/check-special-rehide-runtime` likewise extracts `open()`,
`startDismiss()`, and the code that keeps a hidden special workspace hidden, and
feeds it simulated Hyprland events. It checks that the workspace is hidden again
only when focus returns to the window that had it, on its own display and in
time, and not after a reopening or a choice. It runs as part of `./validate`.

`./tests/check-pointer-runtime` extracts `restPointer()`, `notePointerOver()`
and `notePointer()` and slides a card under a still pointer with Qt's own hover
delivery. It checks that a card hovers only once the pointer moves over it, not
when it slides under a pointer that last moved elsewhere or slides back after
leaving, that leaving the card the pointer rested on does not hover it, that
the first move after resting again counts, and that a report from another
display counts as a move. It runs as part of `./validate`.

`./tests/check-gesture-runtime` does the same for the gestures that follow the
fingers: it extracts the functions, animation, and timers that open and close the
overview from `Overview.qml` and stubs only what surrounds them. It lifts the
fingers before the surface or its blur is ready, cancels a closing gesture, and
has an open request, a mode switch, or a dismissal take over before a late lift.
It fails if the extracted code uses a name `tests/runtime/gestures.qml` lacks.

`tst_screen_layout.qml` covers outermost-display selection with mixed logical
sizes, negative coordinates, stacked displays, layout changes, and removal.

`./tests/live/check-ipc` drives the running shell over IPC after the working tree
is installed into the plugin directory and the shell restarted. It needs at least
two windows, opens and closes the overview, and never sends keys, activates a
window, or changes a setting.

For live multi-display checks, use a second physical or headless Hyprland output:

- Open on either display: both backdrops should blur/dim, with only one grid.
- Cross to the other display: search, Escape, and settings keyboard controls must
  still reach the grid. A backdrop click must dismiss without reaching an app.
- In **Each display** mode, use arrows to select a card on another display, then
  use Space, Enter, and Shift+Q on that card. Try starting on an empty display.
- Toggle **Hot corner → All displays** and change corner positions; check that
  only the eligible displays activate Exposé, including after rearranging them.
- Add a display while open, then remove the grid's display: the grid should move
  to a remaining display and every other display should retain its backdrop.

The runtime check covers saved settings, 203 rapid edits, nested animation
settings, preservation of unknown fields and other entries, atomic file watching,
and external edits/deletions. Unit tests deterministically exercise delayed
snapshots, startup reads, no-op writes, rejection, and malformed configuration.

## Settings contract checked against source

- [Omarchy at 31bd80d](https://github.com/omacom/omarchy/blob/31bd80daa4613ffdee995ac27467fce5a2990806/shell/shell.qml):
  the asynchronous panel loader injects the scoped API after component creation;
  `updateEntryInline` replaces the complete matching entry; `false` also means
  unchanged; persistence updates host memory before the asynchronous disk write.
- [PluginShellApi](https://github.com/omacom/omarchy/blob/31bd80daa4613ffdee995ac27467fce5a2990806/shell/services/PluginShellApi.qml):
  no readable settings property. The host restricts `mutateShellConfig` to bar
  capabilities, so it cannot patch an overlay's settings.
- [Quickshell 0.3.1 FileView](https://github.com/quickshell-mirror/quickshell/blob/v0.3.1/src/io/fileview.cpp):
  reads and writes complete asynchronously, `reload()` can reuse an existing read,
  and `loaded` is emitted before that read job is cleared. Reloads and subsequent
  writes therefore run after the callback, via `Qt.callLater`.
- [Omadock at d2d355c](https://github.com/thepathless/omadock/blob/d2d355c58d229ab82d9e9bcf116a620a3c736617/Dock.qml):
  uses FileView for its own files. Exposé borrows the watched read pattern, but
  leaves shared shell.json writes with the host.

The store permits one unconfirmed replacement at a time, with newer edits kept
locally until disk acknowledgement. An unconfirmed write gets a fresh read after
two seconds; if it still differs, local edits are discarded and disk settings
are restored with a warning. This is not a disk-success acknowledgement from the
host, which the current API does not provide.
