# Contributing

The most useful thing you can give is a result of **Check my trackpad** from your Mac. Open an issue with the form "Trackpad check".

## How the parts fit together

| Folder | What it is |
|---|---|
| `Sources/PadEngine` | Pure logic: the hold, the zones, slides, taps, shapes, pads and files. No AppKit and no timers. |
| `Sources/PadKit` | Joins the engine to the Mac through protocols. Has a stand-in for each of them. |
| `Sources/PadMac` | The real trackpad, keys, pointer, volume, brightness, media and apps. Tests never link it. |
| `Sources/PadUI` | The display and the settings. |
| `Sources/Palmpost` | The menu bar app, the self test, the pictures and the film. |

## Rules

- **The trackpad always comes back.** A change near `HoldLease`, `CaptureGate`, `PadMachine` or `MacPointer` needs a test that fails without it.
- Tests and plain builds never change the Mac and never show a question of macOS. The code that asks is only compiled with `-DSHIPPING`, which only `tools/package.sh` sets.
- No network code.
- Time comes from the steady clock in `MacKeys.swift`, never from `Date`.

## Try your change

```sh
swift test
swift run Palmpost --self-test        # the whole chain with made up touches
swift run Palmpost --pictures out     # every view as a PNG, light and dark
```
