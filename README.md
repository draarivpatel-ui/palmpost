# Palmpost

![A drawn trackpad and the display of the app: the finger slides along the edges, taps a button and draws a tick](docs/film.gif)

**Hold right Command and your Mac's trackpad becomes a control pad.** Slide the right edge for volume, the left edge for brightness, the bottom edge to ask your player to skip. Tap a button in the top row. Draw a shape in the middle and it does what you chose. Let go, and it is a normal trackpad again.

Free, open source, native Swift. No account, no internet, no tracking.

> **This is a beta that no real finger has tried yet.** All gestures were tested with made up touches. If you try it, the page **Check my trackpad** in the app tells you in two minutes which gestures your trackpad recognizes, and [your result helps](../../issues/new/choose).

## Install

1. Download the DMG from the [latest release](../../releases/latest). It needs macOS 14 or later, on Apple silicon or Intel.
2. Open it and drag Palmpost into Applications.
3. Apple has not checked this app, because that needs a paid membership. macOS will stop you once: [INSTALL.md](INSTALL.md) shows the way past it.

## What it does

| Place | At the start | You can choose |
|---|---|---|
| Right edge | Volume | Volume, brightness, skip, arrow keys or nothing |
| Left edge | Brightness | the same |
| Bottom edge | Ask the player to skip back or forward | the same |
| Top row | Back, Play, Next, Mute, Mission Control | Up to six buttons: media, an app, a shortcut, a key press, display off |
| Middle | Circle, tick, zigzag, roof | Any shape you teach by drawing it three times |

- **A tap in the middle stays a click, and two fingers stay the Mac's own.** A finger or thumb that only rests on the trackpad does not disturb.
- **When two shapes are close, it asks which one you drew.** The answer "Neither" is always there.
- **A pad for each app.** One for films, one for writing. Three ready made ones are in it, and you can share a pad as a file that people can read. Before you add a pad from somebody else, you see exactly the pad that will be added: everything it does, how each shape is drawn, and the true names of the apps and keys.
- **Swap the edges, pick another key, change the speed.** Light and dark, VoiceOver and reduced motion are supported.

![Settings](docs/pictures/settings-pads-light.png)

## It always gives the trackpad back

The key does not switch the pad on. It *lends* the trackpad to the app for at most half a second, and the loan is renewed by seeing the key down again and again. When the renewals stop, for whatever reason, the trackpad is yours. It also ends at once when you type a shortcut, when another app comes to the front, when the Mac sleeps, when the trackpad data looks wrong, and after 12 seconds without a moving finger. After a lock or a change of the user it stays off until you are back. Then press the key again.

What you asked for belongs to that one hold and that one app. Everything is checked once more in the moment it is done, and dropped if it does not fit any more. So when a button brings another app to the front, the hold is over: let go and press the key again for the next thing.

If macOS does not answer a request, for example to change the volume, that does not hold up the trackpad. There are two ways to keep the click of a tap away from the app below:

- **With Accessibility, and when macOS starts the event filter,** the app filters pointer events. If the app hangs, its permission to touch them runs out by itself after half a second without a look at the key.
- **Without Accessibility, and also with it when macOS does not start the filter,** a small invisible window sits under the pointer. It is only there while a finger is on an edge or a button, for a moment after, and the whole time you use the pad in the guided check. If the app hangs while the window is up, a watchdog ends the app after about two seconds, and the window goes with it.

These rules have the most tests in this project, among them 2,000 random runs with lost, late and shuffled input.

## Permissions

| | Without any permission | With Accessibility |
|---|---|---|
| Volume, brightness | yes | yes |
| Open apps, run shortcuts, display off | yes | yes |
| Play, next, back, skip | sent as a media command that Apple does not document. Your version of macOS may ignore it | play, next and back act like the keys on a keyboard, skip is sent as without |
| The pointer while you use the pad | is put back | stands still, when macOS starts the event filter |
| A tap in the middle | is a click with the hold key, so a Command click at the start | is a plain click, when macOS starts the event filter |
| Press keys, arrow keys | no | yes |

Palmpost never asks by itself. The question of macOS appears only when you click **Ask macOS for Accessibility** in the settings.

## Privacy

It never connects to the internet, and the app contains no code for that. It reads the trackpad while the key is down and usually for 15 seconds after. It asks macOS whether the hold key, another modifier key or the left mouse button is down, how many keys were pressed, and which app is in front. So it learns that you type, not what you type.

There is one exception, and you start it: when you choose **Press keys** for a button, the app reads the next keys you press in its own window and saves them. These keys and the shapes you draw to teach the app are saved with your pads, and they are part of a pad you export.

With Accessibility it also handles pointer moves, clicks and scrolling, but only while the key is down and for a moment after. Your pads are one file on your Mac: `~/Library/Application Support/Palmpost/pads.json`.

## What was tested and what was not

| | |
|---|---|
| Tested with made up touches | Edges, buttons, shapes, two fingers, resting thumb, palm, two trackpads, lost key and lost frames, pads per app, saving, sharing |
| Tested on a real Mac (M5, macOS 27.3) | The trackpad is found and its reader starts, reading volume and brightness, the app starts, a hung or killed app leaves nothing behind when it works without Accessibility, about 0.1 % of one core while waiting |
| Not tried yet | Real fingers, setting the volume and brightness on a real Mac, media commands, holding the pointer still, sleep, lock and user switch on a real Mac, Intel, Magic Trackpad, macOS 14 and 15. On macOS 26 only the automatic tests ran |

## Known limits

- **It uses parts of macOS that Apple does not document**: MultitouchSupport to read the trackpad, DisplayServices for the brightness and MediaRemote for media. The app looks for them while it runs and tells you when one is missing. It cannot tell when Apple changes how one of them works inside. After such an update of macOS the app may read wrong data or crash until there is a new version. This is also why it cannot be in the App Store.
- If you click another mouse while you tap a button on the pad, the click of that tap may also reach the app underneath.
- Many external displays have no brightness that apps can change.
- When macOS is slow to change the volume or the brightness, the last step of a slide may arrive late. While you hold the key, that step still comes, however long it takes. After you let go of the key, Palmpost starts no step whose movement is more than 0.3 seconds old.
- When macOS is slow to tell the volume or the brightness and you put the finger back on the same edge right after a quick flick, that flick may be added to your next slide.
- A flick so quick that the trackpad only reports its start and its end may change nothing. Slide a little longer.
- If the trackpad sends nothing for a moment in the middle of a slide and then only the lift, the way in between may still count.
- If you type a letter and press the hold key within a tenth of a second, the app takes it for a shortcut and stays off. Let go and press the key again.
- A pad that presses keys may end its hold after the first press, because macOS may count that press like one of yours. This was not tried on a real Mac. If it happens, press the hold key again for the next one.
- "Neither" is not allowed as a name for a shape. Only the first test versions allowed it. If you have saved such a shape, the question "Which one did you draw?" may show that word twice. The real way out is the one with the cross. Teach the shape again under another name.
- Skip is only a request. The player decides how far it goes and whether it listens at all, and macOS does not tell Palmpost. For players that ignore it, choose arrow keys for the edge.
- **Check my trackpad** tests whether your gestures are recognized. It does not test what the actions do on your Mac.
- After an update macOS may forget the Accessibility permission, because the app has no paid signature. Remove it from the list and add it again.

## Other apps like this

[Macropad](https://github.com/irfanabdulhameed/Macropad) (open source, MIT) and [trackpad-edge-volume](https://github.com/Kyle-j-bush/trackpad-edge-volume) do something similar, and there are paid apps too. Palmpost was written on its own and uses no code from them.

## Build it yourself

You need Xcode with Swift 6.3 or later (`swift --version` tells you). It was built with Swift 6.3 and 6.4. The command line tools alone are enough for `swift run`, but not for the tests and not for the package.

```sh
swift test                    # all tests, with stand-ins for everything on the Mac
swift run Palmpost          # the app in rehearsal: it shows everything and changes nothing
tools/package.sh              # the real app, DMG and zip in dist/
```

A plain build looks at the real key and the real trackpad, but everything that would change something is a stand-in, so it can never change your Mac by accident. [CONTRIBUTING.md](CONTRIBUTING.md) explains how the parts fit together.

## License

MIT, see [LICENSE](LICENSE). The lettering of the name and the numbers is drawn by [tools/make_font.py](tools/make_font.py) and has the same license.

AI coding tools wrote most of the code.
