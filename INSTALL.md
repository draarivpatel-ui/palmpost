# Installing Palmpost

Palmpost is free, but it is not checked ("notarized") by Apple. That needs a paid Apple membership. So the first time you open it, your Mac stops you and asks you to be sure. You do this once for each version.

Only download it from the release page of this project. If you like, compare the file with `SHA256SUMS` on the same page:

```sh
shasum -a 256 ~/Downloads/Palmpost-0.1.0.dmg
```

## Put it in Applications

Open the DMG, drag **Palmpost** onto **Applications**, and eject the disk.

## Open it the first time

**macOS 15 or later**

1. Double-click Palmpost in Applications. macOS says it cannot check the app. Click **Done**, not Move to Trash.
2. Open **System Settings**, then **Privacy & Security**, and scroll down to **Security**.
3. Next to the line about Palmpost click **Open Anyway** (some versions say **Open**) and confirm with your password.

The button is there for about an hour after step 1. If it is missing, do step 1 again.

**macOS 14**

Hold Control, click Palmpost in Applications, choose **Open**, and click **Open** again.

If macOS says that the app "is damaged", do not force it. Delete it and download it again.

## Then

A small signpost appears in the menu bar, and the page **Check my trackpad** opens. Hold **right Command**: a drawing of your trackpad appears at the bottom of the screen. The page then goes through every gesture with you and shows which ones your trackpad recognizes. While you use the pad for this check, nothing on your Mac changes: no action runs, and clicks and scrolling are kept away too. After the last step, or when you close the window, the pad works for real.

## Accessibility, if you want it

It works without. With it the pointer stands still while you use the pad, a tap in the middle is a plain click, and buttons can press keys. If macOS does not let the app filter pointer events, it goes on as without the permission. In the settings open **General**, click **Ask macOS for Accessibility**, and switch Palmpost on in the list that macOS shows.

After an update the switch may look on but do nothing, because each version is signed anew. Remove Palmpost from the list with the minus button and add it again.

## Remove it

Quit it from the menu bar and move the app to the Trash. Your pads are in `~/Library/Application Support/Palmpost`. Delete that folder too if you do not want to keep them. If you switched on Open at login, switch it off first.
