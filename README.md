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

* **Walk** — Walk forward, Run, Fight, Enter vehicle, Drive mode, Cancel
* **Drive** — Reverse, Forward, Exit vehicle, Walk mode, Cancel

Run holds W and Shift. Fight holds aim with whatever is equipped. Tap to attack once, hold for 450 ms to turn left, turn your head to aim right, or go to 110% to return to the menu.

## What we learned

* Asking someone to keep perfectly still made calibration harder. Sampling a relaxed position and a comfortable turn worked better.
* At 130% I had to turn far enough to risk losing face tracking. We brought the threshold down to 110%.
* Losing sight of my face used to close the very menu I was trying to open. Now the scanner keeps going, movement stays off and I can cancel. When tracking returns I make a fresh selection.
* A wired phone can still lose its connection when another app comes to the front. Keep GameSwitch F1 visible.

## Follow one input

The Galaxy S26 sends switch presses over USB to the Mac Studio. The Mac reads the Studio Display camera, runs the scanner and sends short messages over a private Tailscale connection. Windows translates them into keyboard and mouse input.

For example, the Mac sends `GS1 0 S` when I select Run. [The receiver](windows/receiver.js) checks the message. [Travel](windows/travel.js) checks that the Walk menu is open and returns a key mask of 17. [The Windows helper](windows/GtaInput.cs) reads that as W (1) plus Left Shift (16). The next stop clears both keys.

## Build the three parts

Start with the [Mac and Android guide](mac/README.md) for the camera app, the [F1 phone switch](mac/Android/SwitchActivity.java), USB setup and calibration. Then start the Windows receiver below. The [wire protocol](mac/README.md#protocol) connects the two sides.

## Windows setup

Use Windows x64 with Node.js 24 and the .NET Framework 4 C# compiler. In PowerShell, replace the two example addresses with your own Tailscale IPv4 addresses. Use the same pair on the Mac. Keep the connection on a trusted private network.

```powershell
node windows/build.js
./windows/GtaInput.exe --test
$env:GS_MAC_IP = "100.64.0.10"
$env:GS_PC_IP = "100.64.0.11"
node windows/mac.js
```

The receiver connects to TCP port 43766 on the Mac. It starts in Walk. Add `--drive` to start in Drive. Only run one receiver at a time.

**Story Mode only.** The helper checks whether GTA V Enhanced is in the foreground. It cannot detect Online or a pause menu. Stop the receiver before changing sessions. Escape stops the active helper. No game files, saves or game assets are included.
