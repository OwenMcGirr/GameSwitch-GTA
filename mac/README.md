# GameSwitch learning project

This source snapshot contains the native Apple silicon Mac app and the Galaxy S26 F1 switch app. The [Windows receiver](../windows) runs on the gaming PC. You can run the simulated tests without a receiver, phone, camera or game.

## Source map

- `Sources/main.swift` coordinates the Mac UI, camera, switch and menus.
- `Sources/Camera.swift` and `Controls.swift` handle Vision landmarks, calibration and turn recognition.
- `Sources/Scan.swift` and `ActionPanel.swift` define the scanner and its UI.
- `Sources/Server.swift`, `USB.swift` and `Config.swift` handle GS1, the USB bridge and local configuration.
- `Android/` contains the Java activity, manifest and APK build script. `Tests/` contains the Swift checks and Python integration harness.

## Build on a Mac

Use Apple silicon, macOS 14 or newer, Xcode Command Line Tools with Swift, JDK 17, Android SDK platform 36, Build Tools 36.0.0 and platform-tools. Run these commands from the `mac` directory in zsh, replacing the two example paths.

```sh
export JAVA_HOME="/path/to/jdk-17/Contents/Home"
export ANDROID_HOME="/path/to/android-sdk"
export PATH="$ANDROID_HOME/platform-tools:$PATH"
chmod +x build.sh Android/build.sh
./build.sh
```

The build produces `build/GameSwitch.app` and `build/android/GameSwitchF1.apk`. Run `./Android/build.sh` for the APK alone. The Mac app is ad hoc signed. The Android script creates a local development key under `~/.android` if missing. Use an absolute `GS_DEBUG_KEYSTORE` to choose another debug key location. No key is included. Keep the same key for upgrades. This learning build uses a separate Mac preferences domain. It retains the Android package name `app.gameswitch.f1` and skips installation if already present.

## Test without hardware

Run from the `mac` directory with Python 3.9 or newer. These tests use synthetic samples and local sockets on ports 53766 and 53768. They do not start a camera, invoke adb or send inputs to the Windows PC.

```sh
mkdir -p build
swiftc Sources/Config.swift Sources/Controls.swift Sources/Server.swift Sources/Scan.swift Tests/main.swift -o build/tests
build/tests
python3 Tests/usb.py
```

## Configure and launch

Both IPv4 addresses default to loopback. Automatic phone setup is off until configured. To connect a real receiver, replace the example values below with the two Tailscale IPv4 addresses. The Mac listens on the selected interface at TCP 43766 and accepts only the configured PC address. The PC initiates the connection. Keep the service on a trusted private network. GS1 has no built-in authentication or encryption.

```sh
export GS_MAC_IP="MAC_TAILSCALE_IPV4"
export GS_PC_IP="PC_TAILSCALE_IPV4"
adb devices -l
export GS_PHONE_MODEL="MODEL_FROM_ADB"
export GS_ADB="$(command -v adb)"
./build/GameSwitch.app/Contents/MacOS/GameSwitch
```

Use the exact text following `model:` from the authorized USB device, excluding the prefix. Do not use the serial number. Connect the phone with a data cable and approve USB debugging for your own Mac if prompted. The app selects a single matching USB transport, sets up `localabstract:gameswitch.f1.v1` to Mac loopback TCP 43768, installs the bundled APK if absent and opens it. Keep GameSwitch F1 in front. You can omit both phone variables for local Mac F1 only. Launch the executable from the configured shell so the variables are inherited. Avoid running another copy on the same ports.

## Trust and privacy

Use devices you trust. The local USB bridge has no app authentication. Other processes on the Mac can connect to loopback port 43768, and other apps on the phone can reach the forwarded Android socket. Either could imitate switch presses. USB debugging authorization can persist after unplugging. When finished, stop the camera, quit GameSwitch, disconnect the cable and disable USB debugging or revoke debugging authorizations if appropriate.

## How to play

The phone sends a released or pressed byte on edges and every 55 ms. Disconnect or 220 ms silence pauses output with GS1 idle. Release the switch and reconnect, or tap local F1 to resume without the phone. Face forward to rearm steering. The Android app requests no permissions.

The app opens the system default video camera. Check the preview before calibration, especially with several cameras attached. For a Mac keyboard, use Fn+F1 or enable "Use F1, F2, etc. keys as standard function keys" in Keyboard settings. The phone switch sends F1 directly.

Keep the GameSwitch window active. Tap F1 to start the camera. Allow camera access if prompted.

1. Tap F1 and move naturally at rest for about 1.2 seconds.
2. Tap F1, then sweep comfortably to the right and back during the next 2.2 seconds. No hold is needed. Use an ordinary turn with room to turn a little further. Never strain.
3. Relax back toward your usual position. Play begins automatically. Brief tracking gaps pause sampling. If the turn is unclear, tap F1 to retry as prompted.

The Mac saves only the numeric center, signed turn range and typical variation in local preferences. On later starts, relax to reuse them or tap F1 during the two-second saved setup prompt to recalibrate. The Recalibrate button also starts a fresh setup. A failed retry leaves the previous saved values intact.

- Tap and release F1 to start. Hold while moving to steer left. Turn your face right to steer right.
- One 110% turn for 100 ms sends C to stop or brake and open actions. The PC confirms which panel to show. Relax back to rearm. The sensitivity slider affects ordinary steering only.
- Release any held switch. Tap F1 once on the green highlight to select. Enter or exit a vehicle through the panel. Each action gets 400 ms and three passes without selection cancel the panel.
- In Walk, the panel scans Walk forward, Run, Fight, Weapons, Enter vehicle, Drive mode and Cancel. Run sends one S command. The PC continues to report Walk while running.
- Fight sends one B command. Release the selection switch, then tap F1 to attack, hold for left or turn your face right for right. A 110% turn stops and opens Walk actions. Walk scans last 8.4 seconds and Drive scans last 6 seconds.
- Tap Weapons, release F1, then make a fresh tap to equip a category. The [weapon menu](../README.md#choosing-a-weapon) lasts 12 seconds. Selection returns to Walk without firing.
- If tracking drops after the stop gesture, the menu continues on neutral heartbeats. Only Cancel works while the lock icons are visible. Relax back into view until the locks disappear, then make a fresh F1 press. Blocked presses are discarded. Focus loss, camera shutdown and USB or PC disconnection still end the menu.
- When stopped, hold F1 for two seconds to switch Walk / Drive. Windows handles timing and reports the mode shown on the Mac.
- Switching windows pauses output. Stop camera ends capture.

## Protocol

The Mac sends ASCII lines `GS1 <bits> <event>\n` about every 60 ms and on edges. Idle is 4. Active neutral is 0, F1 adds 1 and right steering adds 2. The event is normally a dash. C requests stop and scan. The receiver replies with one status line per frame, including Walk, Drive, Reverse, Fight, Scan Walk, Scan Weapons or Scan Drive. During scanning the Mac sends neutral heartbeats. Walk action codes are F, S, B, W, V, M, X. W requests Scan Weapons. The submenu sends 6, 8, 7, 3, 9, 4, 5, 2, 1 or X. Drive codes are R, F, V, M, X. X cancels. See the integration tests for a simulated receiver.
