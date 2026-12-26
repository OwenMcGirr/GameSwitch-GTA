# GameSwitch GTA

“I want to play games again.”

That was the whole brief. By Christmas Day 2026, six Heinekens into the story, I was driving a truck through Los Santos with one switch and a turn of my head.

My switch sits on the left side of my head. Pressing it to steer left feels natural. I can turn my head right, too. The tricky question was how to stop without giving up either direction. The answer we landed on was **a little farther right**.

This is a learning project for GTA V Enhanced Story Mode, inspired by [my original GameSwitch](https://github.com/OwenMcGirr/GameSwitch). It runs independently of Switchify.

## Try it without the hardware

Install Node.js 24 and run these from the repository root. No game, camera, phone or npm install required.

```sh
node windows/demo.js
node --test windows/travel.test.js
```

The demo feeds a short drive into the real [controller](windows/travel.js) and prints the output without touching the keyboard. Try changing the final selection from R to F. Then read [the tests](windows/travel.test.js) to see what happens if tracking drops while a switch is held.

## How I play

| Input | Result |
| --- | --- |
| Tap F1 from stopped | Start walking or driving |
| Hold F1 while moving | Steer left |
| Turn right | Steer right |
| Turn to 110% of my calibrated right turn | Stop, apply the handbrake in Drive and open the menu |
| Tap F1 on a highlighted row | Choose that action |
| Hold F1 for two seconds while stopped outside the menu | Change between Walk and Drive |

The highlight advances every 400 ms for three passes. Entering or leaving a vehicle and changing mode are separate choices.

* **Walk** — Walk forward, Run, Fight, Weapons, Enter vehicle, Drive mode, Cancel
* **Drive** — Reverse, Forward, Exit vehicle, Walk mode, Cancel

Run holds W and Shift. Fight holds aim with whatever is equipped. Tap to attack once, hold for 450 ms to turn left, turn your head to aim right, or go to 110% to return to the menu.

**The handbrake stays on.** In Drive, Cancel and scan timeout keep Space held until you start moving, select a vehicle or mode change, or input stops. Check the mode before leaving a car. If Drive is still selected on foot, GTA will interpret Space as an on-foot action.

## Choosing a weapon

In Walk, turn to 110%, relax, then tap F1 on **Weapons**. Release the switch. Tap again when the category you want turns green. The scanner makes three passes at 400 ms per row. Cancel or wait 12 seconds to leave without changing your weapon.

| Category in scan order | GTA number key |
| --- | --- |
| Pistol | 6 |
| Assault rifle | 8 |
| SMG | 7 |
| Shotgun | 3 |
| Sniper rifle | 9 |
| Heavy | 4 |
| Special | 5 |
| Melee | 2 |
| Unarmed | 1 |

The menu uses the [default PC weapon shortcuts](https://www.gta.cz/eng/gta5/article/gta-v-keyboard-controls/). GTA decides which owned weapon in the category to equip. The scanner cannot read inventory or confirm a change. Check the game if a category is empty or your keys are remapped.

You stay stopped in Walk. To use the equipped weapon, open the menu again and select Fight. Only a separate short tap attacks. Drive has no weapon menu.

## What we learned

* Asking someone to keep perfectly still made calibration harder. Sampling a relaxed position and a comfortable turn worked better.
* At 130% I had to turn far enough to risk losing face tracking. We brought the threshold down to 110%.
* Losing sight of my face used to close the very menu I was trying to open. Now the scanner keeps going, movement stays off and I can cancel. When tracking returns I make a fresh selection.
* A wired phone can still lose its connection when another app comes to the front. Keep GameSwitch F1 visible.

## Follow one input

The Galaxy S26 sends switch presses over USB to the Mac Studio. The Mac uses the system default camera (the Studio Display camera in my setup), runs the scanner and sends short messages over a private Tailscale connection. Windows translates them into keyboard and mouse input.

For example, the Mac sends `GS1 0 S` when I select Run. [The receiver](windows/receiver.js) checks the message. [Travel](windows/travel.js) checks that the Walk menu is open and returns a key mask of 17. [The Windows helper](windows/GtaInput.cs) reads that as W (1) plus Left Shift (16). The next stop clears both keys.

## Build the three parts

Start with the [Mac and Android guide](mac/README.md) for the camera app, the [F1 phone switch](mac/Android/SwitchActivity.java), USB setup and calibration. Then start the Windows receiver below. The [wire protocol](mac/README.md#protocol) connects the two sides.

## Windows setup

Run GTA and the receiver as a normal user. An elevated GTA window can block simulated input. Use Windows x64 with Node.js 24 and the .NET Framework 4 C# compiler. In PowerShell, replace the two example addresses with your own Tailscale IPv4 addresses. Use the same pair on the Mac. Keep the connection on a trusted private network.

```powershell
node windows/build.js
./windows/GtaInput.exe --test
$env:GS_MAC_IP = "100.64.0.10"
$env:GS_PC_IP = "100.64.0.11"
node windows/mac.js
```

The dry run prints paired lines such as `test 17 True` and `test 17 False` and exits with code 0. It sends no real inputs. After building, run `node --test windows/*.test.js` for the controller, receiver and native checks.

The receiver connects to TCP port 43766 on the Mac. It starts in Walk. Add `--drive` to start in Drive. Only run one receiver at a time.

**Story Mode only.** The helper checks whether GTA V Enhanced is in the foreground. It cannot detect Online or a pause menu. Stop the receiver before changing sessions. No game files, saves or game assets are included.

## Stopping and recovery

* Press Escape while the helper is active to release controls. This also opens the GTA pause menu during play. A helper error or heartbeat timeout also stops input. After a stop, the Mac shows Disconnected. To resume, close the receiver with Ctrl+C, return to gameplay and run `node windows/mac.js` again. Neither a neutral frame nor a network reconnect can clear the stop.
* If the receiver reports port 43767 in use, close the other receiver first. For a Mac connection error, check both private addresses and TCP 43766. The receiver retries automatically. A missing helper requires rebuilding from the repository root.
* If the helper crashes, the receiver attempts to release the keys and mouse buttons it saw go down. If both processes die or Windows blocks recovery, tap and release the affected controls manually. The possible inputs are W, A, S, D, left Shift, Space, F, the number keys 1 through 9 and the two mouse buttons.

## License

[MIT](LICENSE) Copyright (c) 2026 Owen McGirr. Keep the copyright and permission notice with copies or substantial portions of the software.
