# Contribute to GaugeMage

Use an Apple Silicon Mac with macOS 14 or later and a Swift 5.10 or newer toolchain. The app builds with Swift Package Manager. For app work, the downloadable source ZIP is sufficient. Site work and release packaging use the full development checkout.

## Build and test

From the source directory:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
./scripts/build-app
open .build/GaugeMage.app
```

Set `DEVELOPER_DIR` when the active developer tools point elsewhere. If an installed copy is already running, quit it before launching a test build with the same bundle identifier. To test with separate gauge files and history, quit the installed copy and start the built binary with a temporary data directory:

```sh
gaugemage_test_data=$(mktemp -d)
GAUGEMAGE_DATA_DIRECTORY="$gaugemage_test_data" .build/GaugeMage.app/Contents/MacOS/GaugeMage
```

The test suite runs offline by default. The live provider test is opt-in through `GAUGEMAGE_TEST_PROVIDER` and requires the selected CLI to be installed and signed in.

## Verify your change

| Area | Smoke check |
| :--- | :--- |
| CPU and GPU | Compare the core lanes with the recorded sample. Verify the GPU track, the shared scrub cursor, and **Float CPU & GPU**. The chip meter continues to show live readings while the main window is scrubbed. |
| Agents | Start a Claude Code or Codex session and make sure that it appears with its folder, CPU, and processes, and that the Power pane shows its watts. |
| Network | Exercise Wi-Fi and Ethernet separately and together if you have both. Compare the default route label with macOS and check that the rate columns stay aligned as units change. |
| Disk Space | Open the pane and verify it leaves the filesystem alone until you click **Scan**. Confirm the scanner can cancel and retains the last completed ranking. |
| Gauges | Add an idea to one pane, switch panes, relaunch, move it, then remove it. Check that an old recipe without a pane still opens from the sidebar. |
| Presentation | Check light and dark appearance, each accent color, tabular values, and keyboard interaction. In a debug build, `GAUGEMAGE_SNAPSHOT=<folder>` renders every pane, a scrubbed CPU pane, the glance panels, and the settings to PNG files without showing a window. Add `GAUGEMAGE_SNAPSHOT_DARK=1` for dark appearance. |
| Updates | Run an older test build with `GAUGEMAGE_UPDATE_FEED` set to a local `update.json` signed with a test key. Make sure that it installs the new version when it quits, that a debug build with `GAUGEMAGE_UPDATE_IDLE=0` restarts into the new version, and that it refuses a download signed with another key. |
| Website | Click each item in the menu bar, open every tab and graph style of its panel, make a wish there, and show it in the menu bar. Move the pointer over the 80.7 hours, open the script, copy the install command, choose each CPU graph, press **Move to Efficiency** and **Move Back**, and scrub the history. Do this at desktop and phone width, and once with Reduce Motion on. |

## Package a local preview

In the full Git checkout, run:

```sh
./scripts/build-site
open .build/site/index.html
```

The script packages the current Git commit and writes the landing page, DMG, and app source ZIP to `.build/site/`. The DMG contains an ad hoc–signed app. Test the package you intend to distribute by mounting it, checking the app version, and opening it on a supported Mac. See the README for installer details.

## Render the film

`film/app.html` draws the windows of GaugeMage with demo data. `film/film.js` moves them into a scene and draws each moment. To make the video, run `node film/render.mjs .build/film/gaugemage-film.mp4`. To see single moments, run `node film/render.mjs --stills <folder> 0 1.8 2.9`. Both need Google Chrome, and the video needs ffmpeg.

## Publish a release

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in Info.plist and the version on the site, commit, and push `main` to the `pages` remote.
2. Run `./scripts/build-site`. Mount `.build/site/GaugeMage.dmg` and check the app version.
3. Run `./scripts/publish-site`. It makes the GitHub release, publishes `.build/site` to `gh-pages`, and waits until gaugemage.app serves the same DMG and `update.json`.
4. To see the number of downloads, run `./scripts/stats`.

`build-site` signs the DMG with the update signing key in your login keychain and writes `update.json`. Installed copies accept an update only with a valid signature from that key, checked against `GaugeMageUpdateKey` in Info.plist. Keep a backup of the key in a password manager. To show it, run `security find-generic-password -s "GaugeMage update signing key" -w`. If you lose the key, installed copies stop updating. A new project makes its key once with `scripts/sign-update --new-key`, then puts the printed public key in Info.plist.

The DMG is signed ad hoc. Developer ID signing and notarization wait for an Apple developer account.

For a bug report, include the Mac model or chip, macOS version, GaugeMage version, pane or window, and steps to reproduce. Share relevant readings with process names, device names, and paths redacted as needed. Keep changes focused so the behavior and test evidence are easy to review.
