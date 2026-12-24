# Repository guidance

## Installing locally for testing

- Installing means updating the running desktop, not just the files on disk.
  The installed plugin is `~/.config/omarchy/plugins/expose.window-overview`.
- Inspect its Git status before updating. Preserve local changes and save a
  rollback ref before installing a committed test build. When possible, fetch
  the task checkout locally and fast-forward the installed checkout to the
  intended commit. Keep the user's settings in `shell.json` intact.
- Validate the installed directory with `omarchy plugin validate <path>` and
  verify its commit matches the intended build.
- **Restart Omarchy Shell after installing QML changes**, including changes to
  imported files such as `SettingsView.qml`. File watching and
  `omarchy-shell shell rescanPlugins` can leave cached QML running. A successful
  rescan, matching Git HEAD, or successful IPC call does not prove the new UI
  is loaded.
- Close Exposé with `omarchy-shell expose close` before running
  `omarchy restart shell`, so its temporary blur changes are restored. Respect
  the restart command's lock-screen safeguards. Wait for the shell and Exposé
  IPC target to become ready, then open `omarchy-shell expose settings open`.
- **Verify the actual desktop before claiming success.** Capture and inspect
  the running panel, checking a visible feature of the installed change. For
  the settings reorganization, verify all six pages and explanatory text.
  Offscreen test renders are useful validation, but are not installation proof.
  Leave the requested UI open for the user to test. If live verification fails,
  fix the installation or report the remaining blocker explicitly.

## Super-slowmo animation captures

When diagnosing flashes, single-frame glitches, border peeks, or handoff shifts
in Exposé animations, capture the physical display scanout at the monitor's
full refresh rate (e.g. 240 Hz) and inspect individual frames rather than
relying on real-time observation or 60 FPS video.

- Export session variables and dismiss the idle screensaver before recording:
  ```bash
  export HYPRLAND_INSTANCE_SIGNATURE="${HYPRLAND_INSTANCE_SIGNATURE:-$(command ls -t "$XDG_RUNTIME_DIR/hypr" | head -n1)}"
  export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"
  [ -r /etc/omarchy.conf ] && source /etc/omarchy.conf
  export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
  pkill -f '[/]usr/lib/omarchy-screensaver/omarchy-screensaver' || true
  ```
- Prefer `gpu-screen-recorder` (direct KMS scanout via `gsr-kms-server` +
  NVENC) with `-fm vfr -k hevc -q ultra -tune performance -v yes`. Avoid
  `-fm cfr` at full ultrawide resolution (NVENC throttles down to ~10 FPS) and
  avoid unscaled 5120×1440 full-screen capture (caps around ~110 FPS):
  - **Full-monitor 240 FPS:** downscale to half resolution (`-s 2560x720`):
    ```bash
    gpu-screen-recorder -w DP-4 -s 2560x720 -f 240 -fm vfr -k hevc -q ultra \
      -tune performance -v yes -o raw.mp4 >gsr.log 2>&1 &
    pid=$!
    ```
  - **Native 1:1 pixel crop at 240 FPS:** use `-w region -region WxH+X+Y` where
    `W+X` and `H+Y` stay strictly within the monitor's logical bounds
    (`width/scale × height/scale` from `hyprctl -j monitors`; exceeding them
    wraps around). Output is recorded at physical pixel resolution
    (`W*scale × H*scale`).
- Wait ~0.8–1.0 s after launching `gpu-screen-recorder` so KMS init finishes
  before triggering `omarchy-shell expose open` / `close` / `activate`; stop
  cleanly with `kill -INT "$pid" && wait "$pid"`. Check `update fps` in
  `gsr.log` to confirm full-rate capture.
- Fallback for damage-driven Wayland screencopy with exact 90 kHz PTS
  timestamps: `wf-recorder -o DP-4 -c hevc_nvenc -p preset=p1 -p rc=constqp -p qp=18 -f out.mp4`
  (~75–85 FPS at full 5120×1440).
- Inspect every captured frame without dropping or duplicating frames using
  `ffmpeg -fps_mode passthrough` (FFmpeg 7+ removed `-vsync`), and read exact
  display-order presentation timestamps with
  `ffprobe -v error -select_streams v:0 -show_entries frame=best_effort_timestamp_time -of csv=p=0 raw.mp4`.
- Render 20×–24× slow-motion review MP4s with frame index and transition-relative
  milliseconds burned in from each frame's decoded presentation timestamp
  (`setpts=PTS-STARTPTS` + `drawtext` before retiming with `setpts=(N)/12/TB`,
  so B-frames, dropped frames, and variable-rate captures keep accurate
  timestamps; use `scale=...:-2` so height stays even for `yuv420p`):
  ```bash
  S=334 E=442
  ffmpeg -y -i raw.mp4 \
    -vf "select='between(n,${S},${E})',scale=1920:-2,setpts=PTS-STARTPTS,drawtext=text='f%{eif\:n+${S}\:d} | %{eif\:t*1000\:d}ms':x=20:y=16:fontsize=26:fontcolor=yellow:box=1:boxcolor=black@0.75,setpts=(N)/12/TB" \
    -fps_mode cfr -r 12 -c:v libx264 -crf 16 -pix_fmt yuv420p slowmo.mp4
  ```
- Combine per-region RGB/luminance traces across frames with 5× amplified frame
  difference images (`blend=all_mode=difference,lutrgb=r='clip(val*5,0,255)':g='clip(val*5,0,255)':b='clip(val*5,0,255)'`)
  to pinpoint dark dips, double-blends, peeking borders, or handoff shifts to
  the exact frame.

## Pull requests from contributors

- In the PR description, include `AI models used: None` if no AI helped create
  or edit the contribution. Otherwise, list every AI model used to create or
  edit the code, tests, or PR text with its most specific available name and
  version, for example
  `AI models used: GPT-6 Astra, Claude Sonnet 4.5`.
- Routine automated review bots do not need to be listed.
- This requirement applies to contributors other than the repository owner.
  Do not guess a model version; check the tool's model setting before opening
  the PR.
- If the tool exposes a reasoning level or effort setting, include it for each
  listed model in the PR description, for example
  `Reasoning levels: GPT-6 Astra: high`. If the tool does not expose it, say
  `Reasoning levels: Unavailable (not exposed by tool)`. Do not guess. An
  unavailable or missing reasoning level must not block the PR.

## Release workflow

- Treat `manifest.json` as the release source of truth and bump its semantic
  version for every published release.
- Validate with `./validate`. It runs the QML unit tests in `tests/`,
  `qmllint`, the gesture helper check, shell syntax checks for the helper
  scripts, and `omarchy plugin validate .`. The `qmltestrunner` and `qmllint` on PATH are
  Qt 5 builds that silently do nothing useful; the script calls the Qt 6
  binaries in `/usr/lib/qt6/bin` directly.
- The README demo is a GitHub release asset, not a tracked file, so clones stay
  small. Attach replacement media to a release and update the README link.
- Keep `https://github.com/kristofferR/omarchy-expose.git` published in the
  Okomart catalog at `brianblakely/omarchy-plugins`. When adding or changing
  its catalog entry, update `plugins.txt`, regenerate the marker-owned README
  table, validate the catalog, and submit the change through the
  `kristofferR/omarchy-plugins` fork.
- Submit every release for verification on the Omarchy plugin marketplace
  (`omacom/omarchy-plugin-marketplace`, plugins.omarchy.org) once the release
  commit is on `main`. Until then the listing shows "Update unverified". Open
  an issue titled `[Verify]: Exposé <version>` with the `verify-plugin.yml`
  form fields: action "Verify and publish a newer upstream commit", plugin ID
  `expose.window-overview`, repository `https://github.com/kristofferR/omarchy-expose`,
  the full 40-character SHA of the release commit, and the verification
  acknowledgment checked. Copy the body of the previous `[Verify]: Exposé`
  issue. Then check the bot's report: `validated` is ready for maintainer
  approval, and `needs-fixes` must be fixed and the issue edited to rerun.
  The target must stay the repository HEAD until a maintainer approves, so
  push nothing else to `main` while the request is open.
