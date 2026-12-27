# Exposé for Omarchy

macOS-style Exposé and Mission Control for Omarchy: one key, a hot corner, or a trackpad swipe shows every open window as a live preview. Type to search, press Space to Quick Look, press Enter to launch. Hot corners work the way they do on a Mac, with All windows, App windows, and Desktop actions.

[![Exposé demo](https://github.com/kristofferR/omarchy-expose/releases/download/v5.5.0/demo.webp)](https://github.com/kristofferR/omarchy-expose/releases/download/v5.5.0/demo.mp4)

```sh
omarchy plugin add https://github.com/kristofferR/omarchy-expose.git --enable
```

Or find it as **Exposé** in the [Omarchy plugin marketplace](https://plugins.omarchy.org/plugin.html?id=expose.window-overview). See [Install](#install) for keys and gestures.

## Highlights

- **Live previews.** Cards are real screencopy views, so videos keep playing and terminals keep scrolling. Behind the grid, the Omarchy desktop stays live too in every style but Glide, which rests on the wallpaper. On a slower computer, turn them off to show a still of each window instead, which uses fewer resources.
- **Quick Look.** Space enlarges any preview and restores it again. Shift+Space does it in slow motion, like the classic macOS Easter egg.
- **Search.** Just start typing to filter windows by title or application.
- **Workspace scope.** Press Tab to switch between every window and windows on the current workspace, and pick which of the two the overview opens with. Each display uses its own active workspace in the current-workspace scope. Workspaces are numbered 1-10 on every monitor, as in the bar, and windows minimized to the dock show as **Minimized**, in the current-workspace scope too when minimized from that workspace; picking one brings it back to the current workspace.
- **Workspace strip.** Thumbnails of the display's workspaces sit above the windows; turn it off in settings if you prefer. Click one or press 1-9 and 0 to switch, drag a window onto one to move it there, and add an empty one with **+**. With several displays, a row of display tiles above the strip reaches the other displays' workspaces too.
- **Multi-monitor layouts.** Every display blurs and dims. All displays puts every window in one grid on the opening display; This display limits that grid to its own windows; Each display opens a separate grid of its own windows on every display.
- **Built for Omarchy.** Runs inside Omarchy Shell, follows the active theme and language, and adds no packages, services, or daemons.
- **Hot corners, the macOS way.** Give each screen corner its own action, as in macOS **Desktop & Dock → Hot Corners**: **All windows** (Mission Control), **App windows** (Application Windows: just the focused app's windows, minimized ones included), or **Desktop** (Show Desktop). Uses the outermost display by default, with an option for all displays.
- **Trackpad gestures.** Swipe up with four fingers for every window, as Mission Control does on a Mac. Swipes and pinches on three or four fingers can each run any hot corner action, and Omarchy's own gestures stay until you choose something else in their place.

Everything is tunable from the built-in Settings panel and over IPC, and changes apply instantly.

## Requirements

- Omarchy Quattro with the native shell plugin system
- `jq`

The underlying Quickshell, Hyprland, Bash, and coreutils support ships with Omarchy, so no separate compositor setup is needed.

## Install

```sh
omarchy plugin add https://github.com/kristofferR/omarchy-expose.git --enable
```

That's it: the top-left hot corner and a four-finger swipe up work right away, and so does a four-finger swipe down for App windows once you choose it over Omarchy's own (fullscreen). Choose an action for each corner and gesture under **Settings → Corners & gestures**, or see [Hot corners](#hot-corners) and [Trackpad gestures](#trackpad-gestures). Optionally, bind keys in `~/.config/hypr/bindings.lua`, then run `hyprctl reload`:

```lua
o.bind("SUPER + E", "Exposé", hl.dsp.event("expose.window-overview:toggle"))
-- macOS-style: Ctrl+Up, Ctrl+Down, and F11 there
o.bind("SUPER + CTRL + UP", "Exposé: all windows", "omarchy-shell expose toggle")
o.bind("SUPER + CTRL + DOWN", "Exposé: app windows", "omarchy-shell expose toggleApplication")
o.bind("SUPER + F11", "Show desktop", "omarchy-shell expose toggleDesktop")
-- One app's windows, focused or not; separate several app ids with commas
o.bind("SUPER + CTRL + G", "Exposé: Files windows", "omarchy-shell expose toggleApp org.gnome.Nautilus")
```

Any unused chord works. Avoid modifier-only bindings such as standalone Super; Hyprland cannot reliably distinguish them from the start of normal Super shortcuts.


A swipe between workspaces still switches the workspace behind an open Exposé. To have it rest while Exposé is open, see [Workspace swipes](#workspace-swipes). Other gestures, media keys, and compositor shortcuts keep working while Exposé is open.

Earlier versions set this up from a line in `~/.config/hypr/input.lua` that loads `workspace-gesture.lua`. That line still loads but no longer sets anything up, and can be deleted. The first time Exposé sees it, it turns on **Pause Omarchy's workspace swipe** for you, which is what the plain line did. Fingers and a speed that line asked for are not carried over: choose **Workspaces** in the grid instead, since on four fingers it takes the place of a gesture of Omarchy's.

### Update

```sh
omarchy plugin update expose.window-overview --yes
```

### Remove

Delete the Exposé lines from `~/.config/hypr/bindings.lua`, and from `~/.config/hypr/input.lua` if an earlier version had you add one, then:

```sh
omarchy plugin remove expose.window-overview --yes
hyprctl reload
```

Removal leaves nothing behind: Exposé keeps no files outside its plugin directory and its entry in `~/.config/omarchy/shell.json`.

## Controls

| Key | Action |
| --- | --- |
| Arrow keys | Move selection between windows, including across displays in Each display mode |
| Any character | Search by title or application |
| Space | Quick Look the hovered or selected preview (enlarge or restore) |
| Shift+Space | Quick Look in slow motion |
| Tab | Toggle all windows or the current workspace |
| 1-9, 0 | With the workspace strip on and no filter typed: switch to that workspace of the display the strip shows |
| Shift+Q | Close the selected window |
| Enter | Activate the selected window |
| Escape | Restore an enlarged preview; press again to close |

Clicking a card activates it; middle-clicking closes it, as does its ✕ button when that setting is on.

Cards are laid out in reading order, and that order follows the desktop: displays from left to right, then workspaces by number, then each workspace's windows from left to right and top to bottom, with special workspaces and minimized windows last. Drag a card onto another to move the window to that place; the windows in between shift over, and an accent bar marks where it will land. The order you drag into is kept across openings until Omarchy Shell restarts, and windows opened since then join the end. Turning off **Reorder by dragging** returns to the desktop's order.

With the workspace strip on, dragging a card onto a workspace thumbnail, or onto **+** for a new workspace, moves the window there and keeps Exposé open; Escape or dropping anywhere else cancels. With more than one display, a row of display tiles sits above the strip. Click a tile to see that display's workspaces. Drop a card on a tile to move the window to that display's active workspace, or hold it there until the display's workspaces appear and drop it on one of them. Activation moves the pointer to the chosen window by default; this is a setting, not a change to Hyprland's global cursor behavior.

Every display gets the same background blur and dim. With **All displays**, one grid on the opening display shows every window. With **This display**, that grid shows only windows already on that display. With **Each display**, every display shows a grid of its own windows. Keyboard input and Settings stay on the opening display, while arrow keys select windows across displays. Cards on every display can also be clicked. Search applies to all grids, and the current-workspace scope uses each display's active workspace. Clicking empty space dismisses Exposé without clicking through to the desktop.

## Hot corners

Each corner runs one action, chosen independently, as on macOS:

| Action | macOS name | What it does |
| --- | --- | --- |
| All windows | Mission Control | Opens Exposé with every window |
| App windows | Application Windows | Opens Exposé with the focused app's windows only, minimized ones included. The search field names the app |
| Desktop | Show Desktop | Moves windows aside to show the desktop, on floating workspaces |
| Notifications | Notification Center | Shows Omarchy's notification history |
| Apps | Launchpad | Opens Omarchy's app grid |
| Screensaver | Start Screen Saver | Starts Omarchy's screensaver |
| Lock screen | Lock Screen | Locks the session |
| Command | – | Runs a shell command you type for that corner |
| Off | – | Nothing |

They behave like their macOS counterparts:

- A corner, or its key, opens its mode and closes it again. With Exposé open in the other mode, it switches in place: App windows to All windows and back.
- App windows matches windows by app id, never by title, so a window titled after another app does not join its group. With no window to take an app from, it shows all windows.
- For a chosen app's windows instead of the focused app's, give a Command corner `omarchy-shell expose openApp org.gnome.Nautilus`, with several app ids separated by commas. `hyprctl clients` lists each window's app id as its class.
- Desktop is a temporary peek. Triggering it again brings the windows back, and so does anything that needs a window: opening or focusing one, picking one in Exposé or the dock, or switching workspace. Windows return to their own workspace in their own place. Triggering Desktop with Exposé open closes Exposé and shows the desktop.
- Desktop minimizes windows with Omarchy's own command, so it works on floating workspaces, where the dock brings windows back. On a tiled workspace it leaves the layout alone and says so once. Pinned, fullscreen, and grouped windows stay put, and a window you minimized yourself is never brought back by it. If Omarchy Shell restarts during a peek, the windows come back.
- Notifications, Apps, Screensaver, Lock screen, and Command close Exposé first if it is open, so what they open is not hidden behind it. A command runs in a login shell (`bash -lc`), so it sees the same PATH as your terminal.
- Every corner shares one latch: after a corner fires, none fires again until the pointer has left it, so resting in a corner never repeats an action.
- With **Ignore fullscreen windows** on, corners rest on a display showing a fullscreen window, such as a video or a game. Maximized windows do not count, and a corner still closes Exposé or Desktop.

Hot corners default to the outermost display: left corners use the leftmost display, and right corners use the rightmost. If displays share that edge, the topmost or bottommost one wins according to the corner. Enable **Corners & gestures → Use on all displays** to use every corner on every display. Avoid giving a corner to Exposé and to another hot-corner plugin at once.

Settings saved by older versions keep working: the one corner chosen there opens all windows until you change any corner.

## Trackpad gestures

Under **Settings → Corners & gestures**, a grid gives swipe up, swipe down, pinch, and spread on three and on four fingers an action each, from the same list as the corners. Four-finger swipe up opens All windows and four-finger swipe down App windows; the rest are off. A gesture starts its action as soon as Hyprland recognizes it, without waiting for your fingers to lift, and works like a corner: the same gesture closes Exposé again. A gesture set to All windows or App windows follows your fingers, as Mission Control does: the windows move as far as you swipe or pinch, and lifting your fingers finishes the animation the way they were going, or goes back if you swiped less than halfway without a flick. With Omarchy's animations off, it opens and closes at once. Turn this off under **Motion → Gestures follow fingers** to have a gesture play the whole animation as soon as it is recognized.

Exposé registers its gestures with Hyprland itself, and again after every `hyprctl reload`, so `input.lua` needs nothing for them.

Upgrading from an older version that did not track its gesture registrations reloads Hyprland's configuration once, then rebuilds the selected gestures. If Hyprland loses a registration confirmation, Exposé also reloads and retries once rather than risking removal of another app's gesture. Recovery reloads do not queue another registration attempt in the shell. Normal settings changes and gestures marked **In use** do not need a reload. A reload reapplies your saved Hyprland configuration, including any changes made outside Exposé.

### Omarchy's default gestures

Omarchy has gestures of its own, and the grid shows them, starred, where Omarchy puts them:

| | Three fingers | Four fingers |
| --- | --- | --- |
| Swipe up | Agent console* | All windows |
| Swipe down | Omarchy menu* | Fullscreen* |
| Swipe left / right | Switch workspace* | Move window* |
| Pinch | Off | Off |
| Spread | Off | Off |

The star marks Omarchy's default place only. Each of them is also an action, without the star, that you can choose on any other gesture: Agent console, Omarchy menu, and Fullscreen on any swipe up, swipe down, pinch, or spread, and Switch workspace and Move window on either swipe left / right. A starred gesture moved elsewhere keeps working as Omarchy defines it, and its own place gets whatever you choose there, Off included. Nothing changes until you choose: App windows is Exposé's default for four-finger swipe down only where Omarchy has no gesture of its own there.

A gesture your own Hyprland config sets shows as **In use** and stays yours. A gesture can only be replaced by its fingers and direction, though, so if your config put one of its own exactly where Omarchy's was, choosing something else in that cell replaces yours. A `hyprctl reload` or the next login restores exactly what your config sets.

### Workspace swipes

**Swipe left / right** has one action, **Workspaces**: Hyprland's swipe between workspaces, which follows your fingers and rests while Exposé is open. On three fingers it takes the place of Omarchy's swipe, which switches workspaces too. On four it takes the place of Omarchy's swipe that moves a window to the next workspace. **Workspace swipe speed** sets how fast workspaces follow your fingers; lower takes a longer swipe.

Hyprland's swipe goes the other way from Omarchy's by default, with fingers moving left bringing in the next workspace as on a Mac, and it skips empty workspaces between the ones in use, though it can open a new one past the last. To swipe as Omarchy does, add `hl.config({ gestures = { workspace_swipe_invert = false, workspace_swipe_use_r = true } })` to `~/.config/hypr/input.lua`.

To keep Omarchy's own swipe between workspaces instead, turn on **Pause Omarchy's workspace swipe**: wherever you put Switch workspace, it then does what Omarchy defines, except while Exposé is open.

**Swipe between workspaces in Exposé** slides horizontally through that display's workspaces (including empty ones added with **+**) without closing Exposé while showing the current workspace. It works with either **Workspaces** or **Switch workspace**, keeps your swipe direction, follows your fingers when **Gestures follow fingers** is on, and switches immediately on release when animations are off. It is on by default once Exposé handles your workspace swipe: when you choose **Workspaces**, move **Switch workspace** to four fingers, or turn on **Pause Omarchy's workspace swipe**. Otherwise turn it on yourself; Exposé then takes over Omarchy's three-finger swipe, and with it any gesture your own config put there.

### Three-finger drag

Three-finger drag (`drag_3fg = 1` under `touchpad` in `input.lua`) shares three fingers between dragging and swiping. With libinput 1.31 or later, fingers that move off quickly, about 5 mm within 80 ms, swipe, and anything slower drags; older libinput reports no three-finger swipes at all. A drag whose fingers are already moving as they land can still set off a three-finger gesture: libinput reports the start of a swipe before it cancels it, and Hyprland runs Omarchy's workspace and menu gestures on a cancelled swipe too.

- With **Pause Omarchy's workspace swipe** on, that swipe ignores a cancelled swipe, so such a drag no longer switches workspace. Omarchy's menu on a drag downward is not Exposé's to change.
- Omarchy suggests turning its default gestures off with three-finger drag (`omarchy_default_gestures = false` in `hyprland.lua`). The grid then has no starred gestures, and four-finger swipe down opens App windows.
- Exposé's own gestures on the fingers you drag with start the same way: one that follows your fingers goes straight back, and any other runs its action, so leave those off.
- Four-finger drag (`drag_3fg = 2`) does all of this to four fingers, Exposé's swipe up among them.

## Settings

Open **Settings** from the footer while the overview is open. It is fully keyboard driven: 1-6 jump to a section, Up/Down move between controls, Left/Right adjust sliders and choices, Space or Enter flip toggles and press buttons, Escape closes. Changes apply immediately. When the panel is wide enough, the foot of the sidebar shows the installed version, with links to star Exposé on GitHub, heart it on the marketplace, or sponsor it. Settings are grouped into **Appearance**, **Windows**, **Window labels**, **Workspaces**, **Corners & gestures**, and **Motion**, with explanatory text beneath the controls:

- Opening animation: Glide (default: windows fly between their places on screen and in the grid, as in Mission Control), Original, Fade, Zoom, or Slide. With Omarchy's animations off (`omarchy toggle animations`), the overview appears and disappears at once
- Animation duration saved per mode, linked for in/out by default or expandable to separate timings
- Slide direction: left (default), right, up, or down. Splitting in/out splits both speed and direction
- Background: Desktop (default) or Wallpaper, with blur (0–20) and dim (0–90). Glide always shows the wallpaper, since its previews are the windows themselves
- Live previews: on (default) or off, which shows a still of each window instead and uses fewer resources on slower computers
- Selection highlight: outline (default) or lift, which raises and lights only the window Enter opens and marks the current one with a dot
- Quick Look position: in-place or centered
- Opens with: all workspaces (default) or the current workspace; Tab still switches either way
- Workspace names: full (default) or slot only, which prints just the trailing slot of names like `<monitor description>:3` that per-monitor workspace plugins produce
- Window footer style: floating, integrated, overlay, or centered
- Special workspaces: on (default) or off, which leaves out windows on the scratchpad and other special workspaces. Windows minimized to the dock are listed either way
- Workspace strip: on (default) or off. Each display shows its own numbered workspaces with live previews of their windows, and a **+** tile that adds an empty workspace to the strip without closing Exposé. With several displays, display tiles above the strip switch it to another display's workspaces. Dragging windows onto the strip can be turned off separately, and each window's app icon can be shown on its preview (off by default). **Always show workspaces** keeps slots 1 to a chosen number (0–10, default 0) in the strip even while empty, as the bar does; dropping a window on an empty one creates it
- Windows to include: All displays (one grid with every window), This display (one grid with that display's windows), or Each display (one grid of local windows per display)
- Bottom text visibility. Hiding it requires confirmation and removes the Settings link
- Hot corners on/off, an action for each corner from a list (All windows, App windows, Desktop, Notifications, Apps, Screensaver, Lock screen, Command, or Off; top left opens all windows by default), a command for each Command corner, All displays (off by default), Ignore fullscreen windows (off by default), and activation delay (0–1000 ms of pointer dwell before it fires; 0 is instant)
- Trackpad gestures: an action from the same list for swipe up, swipe down, pinch, and spread on three and four fingers (four-finger swipe up opens all windows and swipe down the app's windows by default), and a command for each Command gesture
- Swipe left / right on three and four fingers: Workspaces, a swipe between workspaces that rests while Exposé is open, with its speed (25–200 % of Hyprland's). Omarchy's default gestures show with a star in the grid, and each can be chosen on any other gesture
- Swipe between workspaces in Exposé (on by default only where Exposé already handles the swipe): slide horizontally between workspaces without closing Exposé while showing the current workspace, using whichever gesture is set to Workspaces or Switch workspace
- Pause Omarchy's workspace swipe (off by default): Omarchy's own three-finger swipe rests while Exposé is open (unless swiping workspaces in Current scope)
- Move cursor to the activated window on/off
- Gestures follow fingers on (default) or off: a gesture that opens or closes the overview moves the windows with your fingers, or plays the whole animation at once
- Minimize unselected floats (off by default). When you select a tiled window, the floating windows on its workspace are minimized to the dock. Pinned windows and other windows of the selected app stay. It does nothing while the dock is off, since only the dock brings minimized windows back
- Close button: off (default) or on, a ✕ on the window under the pointer that closes it, in its top right (default) or top left corner
- Reorder by dragging: on (default) or off. Off returns the cards to the desktop's order

**Wallpaper** covers the original desktop windows with the current Omarchy
wallpaper on every display, cropped to fill each screen. It follows background
changes while the overview is open, and shows a video wallpaper as the same
still the lock screen uses. Blur and dim apply to the wallpaper; Desktop
keeps the existing translucent backdrop. If the wallpaper is missing or cannot
be loaded, Wallpaper uses a solid theme background instead.

Every reversible setting is also scriptable:

```sh
omarchy-shell expose toggle                      # all windows; also: open, close
omarchy-shell expose toggleApplication           # the focused app's windows; also: openApplication
omarchy-shell expose toggleApp org.gnome.Nautilus,thunar  # those apps' windows, by app id; also: openApp
omarchy-shell expose toggleDesktop               # show the desktop, or bring the windows back
omarchy-shell expose desktop show                # show | hide | toggle | state
omarchy-shell expose settings toggle             # also: open, close
omarchy-shell expose animationStyle glide        # glide | original | fade | zoom | slide
omarchy-shell expose animationDuration glide 420       # linked in/out, 100-800 ms
omarchy-shell expose animationDurationIn glide 420     # separate opening speed
omarchy-shell expose animationDurationOut glide 420    # separate closing speed
omarchy-shell expose slideDirection left         # left | right | up | down, both halves
omarchy-shell expose slideDirectionIn left       # separate opening side, also splits slide timing
omarchy-shell expose slideDirectionOut right     # separate closing side, also splits slide timing
omarchy-shell expose backgroundMode wallpaper    # desktop | wallpaper
omarchy-shell expose backgroundBlur 4            # 0-20
omarchy-shell expose backgroundDim 6             # 0-90
omarchy-shell expose previewPlacement in-place   # in-place | centered
omarchy-shell expose livePreviews on             # on (default) | off: stills, lighter on slower computers
omarchy-shell expose windowFooterStyle floating  # floating | integrated | overlay | centered
omarchy-shell expose selectionStyle outline      # outline | lift
omarchy-shell expose multiMonitorMode mirrored   # mirrored | per-monitor
omarchy-shell expose hotCorner on                # on | off, every corner
omarchy-shell expose hotCornerAction bottom-left app-windows  # corner: off | all-windows | app-windows | desktop | notifications | apps | screensaver | lock-screen | command
omarchy-shell expose hotCornerCommand top-right omarchy-launch-browser  # the command a Command corner runs; "" clears it
omarchy-shell expose hotCorners                  # JSON: every corner's action
omarchy-shell expose hotCornerPosition top-left  # older form: that corner opens all windows, alone
omarchy-shell expose hotCornerAllDisplays off    # off: outermost display (default) | on: every display
omarchy-shell expose hotCornerIgnoreFullscreen off  # on: corners rest over fullscreen windows
omarchy-shell expose gesture 4-pinch apps       # 3- or 4- with up, down, pinch, spread; actions as for corners
omarchy-shell expose gesture 4-side workspaces   # the swipe left and right: workspaces | omarchy-switch-workspace | omarchy-move-window | off
omarchy-shell expose gesture 4-up omarchy-console  # Omarchy's gestures anywhere: omarchy-console | omarchy-menu | omarchy-fullscreen
omarchy-shell expose gestureCommand 3-up "omarchy-launch-browser"  # the command a Command gesture runs; "" clears it
omarchy-shell expose gestures                    # JSON: every gesture's action, whether it is on, free, taken, or failed, and Omarchy's default there
omarchy-shell expose workspaceSwipeSpeed 50      # 25-200 % of Hyprland's swipe speed
omarchy-shell expose swipeWorkspacesInOverview on # on | off: swipe horizontally between workspaces in Current scope
omarchy-shell expose pauseWorkspaceSwipes on     # on | off: Omarchy's three-finger swipe rests while Exposé is open
omarchy-shell expose hotCornerDelay 0            # 0-1000 ms of dwell before it fires
omarchy-shell expose moveCursorToWindow on       # on | off
omarchy-shell expose gestureFollowsFingers on    # on | off
omarchy-shell expose minimizeFloatingOnTiledActivation on # on | off
omarchy-shell expose initialWorkspaceScope all   # all | current
omarchy-shell expose workspaceLabelStyle full    # full | slot
omarchy-shell expose specialWorkspaces on        # on | off
omarchy-shell expose workspaceStrip on           # on | off
omarchy-shell expose workspaceDrag on            # on | off, with the strip on
omarchy-shell expose workspaceStripIcons off     # on | off, with the strip on
omarchy-shell expose workspaceStripMinimum 5     # 0-10, slots always shown in the strip
omarchy-shell expose showFooter on               # on | off
omarchy-shell expose closeButton off             # off | on
omarchy-shell expose closeButtonSide right       # left | right
omarchy-shell expose reorderWindows on           # on | off: off returns to the desktop's order
```

Scripts can also read state and drive an open overview the way its keys do:

```sh
omarchy-shell expose state                       # JSON: opened, mode, app, scope, filter, windows, selection (and address), preview, desktop
omarchy-shell expose get backgroundBlur          # any setting above by its stored name
omarchy-shell expose move right                  # left | right | up | down
omarchy-shell expose filter term                 # answers the number of matching windows
omarchy-shell expose preview                     # toggle Quick Look on the selection
omarchy-shell expose activate                    # open the selected window
```

After hiding the bottom text, you can restore it while Settings remains open. If you close Settings first, run `omarchy-shell expose showFooter on`.

## Translations

Exposé follows the language picked under **Setup → Region → Language**, and switches with it without a restart. It ships in English and Spanish (`es-MX`).

Its text lives in `i18n/`, one flat JSON catalog per Omarchy language code, as listed in `$OMARCHY_PATH/default/i18n/locales.json` (`de.json`, `pt-BR.json`, ...). `en.json` holds every string; to add a language, copy it under the new code and translate the values, keeping each `%1` and `%2`. A string counted by a number, such as `overview.windowCount`, is an object of plural forms (`one`, `few`, `many`, `other`) as the language needs them. A string missing from a catalog shows in English, so a translation can grow a few strings at a time. Option labels are keyed by their setting or option list and value (`option.animationStyle.glide`, `option.cornerAction.desktop`), so the same value can be worded differently in two settings, and `./tests/check-translations` keeps the catalogs in step with the code.

## Security and system changes

Exposé runs unsandboxed inside Omarchy Shell with your user's permissions.

- Its blur helper is plain Bash calling `hyprctl`, `jq`, `flock`, and `timeout`. Window focus goes through Omarchy Shell's own Hyprland connection.
- It reads window, workspace, and monitor state from Quickshell's native Hyprland model, activates or closes the windows you select, and temporarily raises Hyprland's blur while open, restoring the previous value on close.
- Settings writes touch only the plugin's entry in `~/.config/omarchy/shell.json`.
- No network requests of its own: the links at the foot of Settings open in your browser. No privilege escalation, no package installs, no services.

## Troubleshooting

- **No thumbnails:** verify Hyprland exposes toplevel-export support and no screen-capture policy blocks Quickshell. Cards stay usable with fallback labels.
- **Workspace says “—”:** the native Hyprland model has not associated that Wayland toplevel yet. Very short-lived windows can briefly appear this way; restart Omarchy Shell if a normal window remains unassociated.
- **Plugin not listed:** run `omarchy plugin validate .`, then `omarchy-shell shell rescanPlugins`.
- **Shortcut does nothing:** run `hyprctl reload`, check `hyprctl configerrors`, and test `hyprctl dispatch 'hl.dsp.event("expose.window-overview:toggle")'` directly.

## ❤️ Support the project

Enjoying Exposé for Omarchy? A star here and a heart on its [marketplace page](https://plugins.omarchy.org/plugin.html?id=expose.window-overview) help others find it. Sponsoring its development is a lovely way to say thanks and help keep the project growing.

[![Sponsor on GitHub](https://img.shields.io/badge/Sponsor_on_GitHub-%E2%99%A1-ec6cb9?style=for-the-badge)](https://github.com/sponsors/kristofferR)

## Credits

Based on [Bird's Eye](https://github.com/harel/omarchy-birdseye) by Harel Malka.

## License

MIT
