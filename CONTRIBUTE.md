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
| CPU and GPU | Compare displayed CPU core IDs with the recorded sample. Verify the separate GPU count and device load, the history cursor, and **Float CPU & GPU**. The floating window continues to show live readings as the inspector is scrubbed. |
| Network | Exercise Wi-Fi and Ethernet separately and together if you have both. Compare the default route label with macOS and check that the rate columns stay aligned as units change. |
| Disk Space | Open the pane and verify it leaves the filesystem alone until you click **Scan**. Confirm the scanner can cancel and retains the last completed ranking. |
| Wishes | Add a suggestion in one pane, switch panes, relaunch, then remove it. Check that an old recipe without a pane still opens in Overview. |
| Presentation | Check light and dark appearance, theme consistency, tabular values, and keyboard interaction. |
| Website | Test the header installer link, view selector, all four themes, full-size previews, and mobile layout. |

## Package a local preview

In the full Git checkout, run:

```sh
./scripts/build-site
open .build/site/index.html
```

The script packages the current Git commit and writes the landing page, DMG, and app source ZIP to `.build/site/`. The DMG contains an ad hoc–signed app. Test the package you intend to distribute by mounting it, checking the app version, and opening it on a supported Mac. See the README for installer details.

For a bug report, include the Mac model or chip, macOS version, GaugeMage version, pane or window, and steps to reproduce. Share relevant readings with process names, device names, and paths redacted as needed. Keep changes focused so the behavior and test evidence are easy to review.
