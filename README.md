# Thor Touch Lab

## Use at your own risk

I take no responsibility for how you use this software or for any damage it
causes, including breaking your system or erasing all your data.

Thor Touch Lab is an arm64 AppKit application for checking direct AppKit touchscreen delivery on macOS. It opens one movable window per display and labels each window with its CoreGraphics display ID. Each canvas keeps its own contacts and graphic pose.

## Build and open

On a Mac with the macOS SDK, build into a fresh destination. The script runs the contact, gesture, and HID decoder tests and verifies the ad hoc signature on the new application.

```sh
bash ./build.sh '/tmp/Thor Touch Lab.app'
ditto -c -k --sequesterRsrc --keepParent '/tmp/Thor Touch Lab.app' '/tmp/Thor Touch Lab.zip'
```

Transfer the zip into the guest, extract it as the logged-in user, and open it from the Aqua session.

```sh
mkdir -p "$HOME/Applications"
ditto -x -k '/path/to/Thor Touch Lab.zip' "$HOME/Applications"
open "$HOME/Applications/Thor Touch Lab.app"
```

## Check both displays

1. Touch the canvas on one panel and drag. A numbered circle should stay centered on the contact and keep its number until lift. The active count should go from one to zero when the finger lifts.
2. Put down two fingers at different points. Spread or pinch them while twisting. The graphic should zoom and turn together around the midpoint. Moving both fingers together also moves the graphic. The footer shows the scale and angle.
3. Add a third finger. Its circle should appear without changing the gesture pair. Lift either of the first two fingers and continue with the remaining pair. The graphic should continue from its current pose.
4. Repeat on the other panel. For an independence check, hold one contact in each window. Each should show one active contact and both graphics should keep their poses. Lift all fingers and check that both counts return to zero.

Command-R recenters and resets the graphic in the focused window. The canvas reads direct `NSTouch` identities, phases, and `locationInView:` coordinates. Trackpad gestures and mouse events do not provide contact markers.

## HID diagnostic mode

By default the lab uses an AppKit gesture recognizer that subscribes to direct `NSTouch` delivery. Launch with `--hid` to use the two standard xnu-on-Thor digitizer report streams through IOKit. Each window shows the selected input path, a cumulative event count, and peak simultaneous contacts. The diagnostic path verifies raw report delivery and the app's gesture response independently of WindowServer's direct touch routing.

```sh
open -n "$HOME/Applications/Thor Touch Lab.app" --args --hid
```

In this mode the lab matches the upper `1209:5805` and lower `1209:5806` devices and maps their coordinates into the corresponding AppKit windows. It reads the devices without taking exclusive control. Keep one lab window on each panel and touch inside its canvas to see the markers.

Use `--log` with `--hid` to emit one `THOR_TOUCH_LAB` line on stdout when a panel's active contacts all lift. Each line includes the panel, display ID, report count, peak contacts, final scale, and final angle in degrees. The same log records device open and attachment, the display map, and report counts. An accepted report with `delivery=canvas` reached the window, while `background`, `unmapped`, and `no_window` identify where delivery stopped.

```sh
open -n --stdout "$HOME/thor-touch-lab.log" "$HOME/Applications/Thor Touch Lab.app" --args --hid --log
```

The standalone AppKit input recognizer is in `tools/touch-probe.m`. Build the
app and run its tests with `build.sh`. Keep resulting app bundles and archives
in a local output directory.
