<p align="center">
  <img src="docs/header.png" alt="Scarlett Volume: Mac volume keys for the Focusrite Scarlett 4th Gen" width="800">
</p>

# Scarlett Volume

Make your Mac's keyboard volume keys control a **Focusrite Scarlett 4th Gen**
interface's hardware monitor level. That's the same level the front-panel dial
sets.

macOS can't change the Scarlett's volume on its own: the volume keys and the
menu-bar slider do nothing while the Scarlett is your output. This small
menu-bar app catches the volume keys and sends the new level straight to the
interface over USB.

## Features

- **Volume up/down** in 16 steps of 4 dB, like the macOS slider.
  **Shift+Option** + volume gives 64 fine steps of 1 dB.
- **Mute** toggles the interface's hardware mute, the same as the front-panel mute.
  Like macOS, stepping down to the bottom mutes, and volume up unmutes.
- A **volume slider** in the menu for any level in 1 dB steps, between the
  key steps. Dragging to the bottom mutes.
- A menu-bar dial that shows the current level at a glance, and an on-screen
  volume indicator.
- The keys are only taken over while a Scarlett is your sound output. With any
  other output they work normally.
- The physical dial keeps working. Both set the same level.
- Works on its own: Focusrite Control 2 isn't needed.
- **Open at Login** option.

## Supported devices

| Interface               | Status                     |
|-------------------------|----------------------------|
| Scarlett 18i20 4th Gen  | Tested                     |
| Scarlett 18i16 4th Gen  | Should work, not yet tested |
| Scarlett 16i16 4th Gen  | Should work, not yet tested |

The smaller 4th Gen models (Solo, 2i2, 4i4) and older generations use a
different protocol and aren't supported. If you try an untested model, please
open an issue and say how it went.

Requires macOS 14 (Sonoma) or later, on Apple Silicon or Intel.

## Install

1. Download `Scarlett-Volume.zip` from the
   [latest release](../../releases/latest) and unzip it.
2. Move **Scarlett Volume.app** to your **Applications** folder.
3. Open it. The app isn't notarized by Apple, so macOS will block it the first
   time:
   - Click **Done** on the warning.
   - Go to **System Settings → Privacy & Security**, scroll down, and click
     **Open Anyway** next to "Scarlett Volume".
4. When asked, allow the app under **System Settings → Privacy & Security →
   Accessibility**. That permission is what lets it catch the volume keys.
   If it isn't listed, click **+** and choose the app.
5. A dial icon appears in the menu bar. Turn on **Open at Login** there if you
   want it to start automatically.

### Focusrite Control 2

You don't need Focusrite Control 2. If you do use it, **quit it when you want
the volume keys to work**. While it's open, it keeps the interface's control
channel to itself, and the app shows "Focusrite Control 2 is open" when you
press a key.

The app only holds the control channel for 3 seconds after a key press. If
Focusrite Control 2 can't find the interface when it starts, wait a few seconds
and open it again.

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/heyjones/scarlett-volume.git
cd scarlett-volume
./build.sh
open "build/Scarlett Volume.app"
```

`build.sh` builds a universal (Apple Silicon + Intel) app and signs it ad hoc.
To sign with your own certificate, set `CODESIGN_IDENTITY`:

```bash
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh
```

Each rebuild with ad-hoc signing looks like a new app to macOS. Remove the old
entry from the Accessibility list and allow the new one.

## How it works

The 16i16, 18i16 and 18i20 4th Gen have a vendor-specific USB interface named
"Focusrite Control", which macOS leaves unclaimed. Focusrite Control 2 uses it
to change the interface's settings, through the Focusrite Control Protocol
(FCP).

This app opens that interface with IOKit and speaks the same protocol:

1. It runs the protocol's init handshake.
2. It reads the map of settings the device publishes about itself, to find the
   addresses of `masterVolume` and `muteSwitch`. These aren't hard-coded, so
   they stay correct across firmware updates.
3. On each key press, it reads the current level (the dial may have moved),
   writes the new level, and sends a notify so the device applies it.

The interface is released after 3 idle seconds. macOS only lets one app hold it
at a time, which is why the app and Focusrite Control 2 can't control the
interface at the same moment.

The code is in [`Sources/`](Sources):

- [`fcp.c`](Sources/fcp.c): the USB transport and protocol commands.
- [`Scarlett.swift`](Sources/Scarlett.swift): the device map and volume logic.
- [`App.swift`](Sources/App.swift): the menu bar and key capture.

[`tools/`](tools) has small command-line helpers for experimenting (they default
to the 18i20), and `make-artwork.swift`, which draws the app icon and the header
above: `swift tools/make-artwork.swift`.

## Diagnostics

Two environment variables help investigate input latency:

```bash
# Write a timing trace of every intercepted event and USB command
open --env SCARLETT_TRACE=/tmp/scarlett-trace.log "build/Scarlett Volume.app"

# Stress test (needs a DIAGNOSTICS=1 ./build.sh build): block the app's main
# thread 5 s out of every 10. Mouse and keyboard must stay smooth; only the
# indicator may lag.
open --env SCARLETT_STRESS=1 --env SCARLETT_TRACE=/tmp/scarlett-trace.log "build/Scarlett Volume.app"
```

To keep the Accessibility permission across rebuilds, sign with a stable
certificate, for example your own Apple Development certificate:
`CODESIGN_IDENTITY="Apple Development: …" ./build.sh`.

## Known issues
- **Volume keys pause if the Mac is very slow.** The app intercepts the keys
  with an event tap. macOS input waits on every event tap, so a slow one can
  freeze the keyboard and mouse. To make sure that can't happen, the tap runs on
  its own high-priority thread, does almost no work, and is only switched on
  while a Scarlett is the selected output. If macOS still reports it
  as too slow twice in a minute (for example when memory is exhausted), the app
  stops intercepting and shows **Volume Keys Paused: Resume** in its menu.
- The macOS menu-bar and Control Center volume sliders still can't control the
  Scarlett. Only the keys can.
- The volume keys don't work while Focusrite Control 2 is open.
  See [Focusrite Control 2](#focusrite-control-2).

## Credits

The protocol details come from the Linux FCP driver and
[fcp-support](https://github.com/geoffreybennett/fcp-support) by Geoffrey D.
Bennett, who reverse-engineered the protocol.

## License

[GPL-3.0-or-later](LICENSE).

Not affiliated with or endorsed by Focusrite. Focusrite and Scarlett are
trademarks of Focusrite Audio Engineering Ltd. Use at your own risk.
