<p align="center">
  <img src="docs/header.png" alt="Scarlett Volume: Mac volume keys for the Focusrite Scarlett 4th Gen" width="800">
</p>

# Scarlett Volume

**Use your Mac's volume keys to control a Focusrite Scarlett 4th Gen interface.**
They set the interface's own hardware output level, the same level as the
Output knob on the front panel.

Normally the volume keys do nothing while a Scarlett is your sound output,
because macOS has no way to change its level. Scarlett Volume is a small
menu-bar app that catches the keys and sends the new level to the interface
over USB.

[**Download the latest version**](../../releases/latest) ·
[**Website**](https://heyjones.com/scarlett-volume/) · macOS 14 or later ·
Apple Silicon and Intel · Free and open source

<p align="center">
  <img src="docs/demo.gif" alt="Pressing volume up steps the Scarlett's level up on the on-screen dial" width="420">
</p>

## What it does

<p align="center">
  <img src="docs/overlay.png" alt="The on-screen volume indicator in dark and light mode" width="248">
</p>

- **Volume keys:** volume up and down change the Scarlett's output level in 16
  steps of 4 dB, like the macOS volume steps. Hold **Shift+Option** for 64 fine
  steps of 1 dB.
- **Mute:** the mute key turns the Scarlett's own mute on and off, the same as
  the **Mute** button on the front panel. Stepping down to the bottom also
  mutes, and pressing volume up unmutes, as on any Mac.
- **Headphones:** hold **Control** for Headphones 1 or **Command** for
  Headphones 2 while you press the volume or mute keys (see [Keys](#keys)).
- **Dim:** **Control+Command+Mute** turns the Scarlett's own Dim on and off, to
  lower the monitors for a moment. It's in the menu too.
- **On-screen indicator:** a dial drawn like the Scarlett's Output knob. Its
  light fades as it reaches the current level, just like the ring on the
  interface. It also shows which model is connected, and a **1** or **2** inside
  the knob when you're changing that headphone output. When an output is muted,
  its arc disappears and the knob fades.
- **Menu-bar dial:** the same dial in the menu bar, so you can see the main
  output's level at a glance. A slash crosses the knob while the main output is
  muted.

  <img src="docs/menubar.png" alt="The menu-bar dial at off, 25%, 50%, 100% and muted" width="348">

- **Volume sliders:** click the dial in the menu bar for sliders that set the
  main output and each headphone output to any level in 1 dB steps, between the
  key steps. Moving a slider unmutes that output, and dragging the main slider
  to the bottom mutes it.
- **Front panel still works:** the app and the Output knob set the same level,
  so use whichever is closer.
- **Only takes over when needed:** the keys control the Scarlett only while it's
  your sound output. Switch to headphones, AirPods or another output, and they
  work normally.
- **Update check:** the app tells you when a new version is out (see
  [Updates](#updates)).
- **Open at Login,** from the menu.

You don't need Focusrite Control 2 for any of this.

### Keys

| Hold                | Volume up / down | Mute key             |
|---------------------|------------------|----------------------|
| Nothing             | Main output      | Mute the main output |
| **Control**         | Headphones 1     | Mute Headphones 1    |
| **Command**         | Headphones 2     | Mute Headphones 2    |
| **Control+Command** | –                | Dim on or off        |

Add **Shift+Option** to any of the volume keys for 1 dB steps.

## Compatibility

| Interface               | Status                      |
|-------------------------|-----------------------------|
| Scarlett 18i20 4th Gen  | Works (tested)              |
| Scarlett 18i16 4th Gen  | Should work, not yet tested |
| Scarlett 16i16 4th Gen  | Should work, not yet tested |

Other Scarlett models aren't supported:

- The **Solo, 2i2 and 4i4 4th Gen** use a different control protocol.
- **Earlier generations** (1st to 3rd Gen) use a different protocol too, and
  many of their monitor knobs are analogue, so software can't change them.

The headphone and Dim controls have only been tested on the 18i20. On the other
two they appear if the interface reports those settings.

If an unsupported Scarlett is your sound output, Scarlett Volume still catches
the volume keys but can only show "not found", so quit it while you use that
interface.

If you try an 18i16 or 16i16, please
[send a model report](../../issues/new?template=model-report.yml) and say how it went.

**Requirements:** macOS 14 (Sonoma) or later, on an Apple Silicon or Intel Mac.

## Install

1. Download **Scarlett-Volume.dmg** from the
   [latest release](../../releases/latest).
2. Open it and drag **Scarlett Volume** into **Applications**.
3. Open Scarlett Volume from Applications, and click **Open** if macOS asks
   whether you're sure. The app is signed and notarized by Apple.
4. Allow **Accessibility** access when asked: open **System Settings → Privacy &
   Security → Accessibility** and switch on **Scarlett Volume**. If it isn't in
   the list, click **+** and choose it from Applications. The app needs this to
   catch the volume keys, and it starts working a couple of seconds later.
   Until then, its menu shows **Grant Accessibility Access…**, which opens that
   page.
5. The dial appears in your menu bar. Choose **Open at Login** from its menu so
   it starts with your Mac.

Make sure the Scarlett is your sound output (in the menu bar's Sound menu, or
**System Settings → Sound**), then press a volume key.

## Updates

Scarlett Volume checks GitHub for a new version once a day. When there is one,
its menu shows **Update Available**. You can also choose **Check for Updates…**
at any time, or turn off **Check for Updates Automatically**.

The check only asks GitHub which version is the latest. It sends nothing about
you or your Mac, and it never downloads or installs anything by itself.

See the [changelog](CHANGELOG.md) for what's new in each version.

To update:

1. Quit Scarlett Volume from its menu.
2. Download the new **Scarlett-Volume.dmg** and drag the app into Applications,
   replacing the old one.
3. Open it. Your Accessibility permission carries over, because every release
   is signed with the same certificate. The exception is updating from 1.0.0,
   which used a different one: you need to allow Accessibility again, once.

If the volume keys don't work or ever stop working after an update, open **Privacy & Security
→ Accessibility**, remove **Scarlett Volume** with **−**, and add it again.

## Good to know

- **Focusrite Control 2:** quit it when you want to use the volume keys. While
  it's open, it keeps the Scarlett's control connection to itself, and
  pressing a key shows "Focusrite Control 2 is open". Scarlett Volume only holds
  that connection for 3 seconds after a key press, a slider change or opening
  its menu. If Focusrite Control 2 can't find the interface when you open it,
  wait a moment and try again.
- **The Sound menu slider:** the slider in macOS's own Sound menu and Control
  Center still can't change the Scarlett. Use the keys or this app's slider.
- **Muted headphones:** the front panel has no mute button for the headphones, so
  if you mute them with the keys, unmute them with the keys or the menu slider.
  Turning them all the way down doesn't mute them.
- **Very quiet levels:** the keys and slider cover the top 64 dB. If you've
  turned a front-panel knob below that, the next volume-up press jumps to
  -60 dB (-63 dB with **Shift+Option**).
- **If your Mac is struggling:** the app gets out of the way. If macOS reports
  it slow to handle key presses twice in a minute (for example when memory runs
  out), it stops catching the keys and shows **Volume Keys Paused: Resume** in
  its menu, so your keyboard and mouse are never held up.

## Privacy

Scarlett Volume:

- talks only to your Scarlett over USB, and to GitHub for the daily update check;
- doesn't collect or send any data;
- doesn't log your keystrokes. It only looks at the volume and mute keys, and
  only while a Scarlett is your sound output.

macOS lists the app under **Accessibility** because catching keys system-wide
needs that permission.

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/heyjones/scarlett-volume.git
cd scarlett-volume
./build.sh
open "build/Scarlett Volume.app"
```

`build.sh` builds a universal app (Apple Silicon + Intel). Options:

| Command / variable          | What it does                                                  |
|-----------------------------|---------------------------------------------------------------|
| `./build.sh release`        | Also makes `Scarlett-Volume.dmg` and `.zip` in `build/`       |
| `VERSION=1.2.0`             | Sets the app's version (default `1.0.0`)                      |
| `CODESIGN_IDENTITY="…"`     | Signs with your certificate (name or SHA-1) instead of ad hoc |
| `CODESIGN_KEYCHAIN=…`       | Keychain holding that certificate, if not in the search list  |
| `NOTARY_PROFILE=…`          | Notarizes a `release` build, using this `notarytool` profile  |
| `DIAGNOSTICS=1`             | Includes the stress-test mode (see [Diagnostics](#diagnostics)) |

With the default ad-hoc signing, macOS treats every rebuild as a new app, so
you have to allow Accessibility again each time. Signing with a certificate,
for example your own Apple Development certificate, keeps the permission across
rebuilds:

```bash
CODESIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./build.sh
```

### Releasing

Push a version tag to publish a release:

```bash
git tag v1.2.0
git push origin v1.2.0
```

The [release workflow](.github/workflows/release.yml) builds the app with that
version and attaches the `.dmg` and `.zip` to a new GitHub release. Installed
copies then find it through their update check.

Releases are signed with a Developer ID Application certificate and notarized
by Apple, using these repository secrets:

| Secret                  | Value                                                       |
|-------------------------|-------------------------------------------------------------|
| `SIGNING_CERT_P12`      | The certificate and its private key (`.p12`), base64-encoded |
| `SIGNING_CERT_PASSWORD` | The password of that `.p12` file                            |
| `NOTARY_APPLE_ID`       | The Apple Account email of a member of the developer team   |
| `NOTARY_PASSWORD`       | An [app-specific password](https://support.apple.com/102654) for that account |

Staying on the same developer team is what lets Accessibility permission carry
over between versions. Without the certificate secrets (in a fork, for example)
releases are signed ad hoc, and the first launch needs **Open Anyway** in
**System Settings → Privacy & Security**.

The certificate expires on January 22, 2028. Before then, create a new one on
the same team and replace both `SIGNING_CERT_*` secrets. Changing the Apple
Account's password revokes its app-specific passwords, so `NOTARY_PASSWORD`
then needs replacing too. Apple usually notarizes within minutes, but a team's
first submissions can take hours.

To check signing and notarization without publishing, run the workflow by hand
from the Actions tab and download the result from the run's artifacts.

## How it works

The 16i16, 18i16 and 18i20 4th Gen have a USB interface of their own called
"Focusrite Control", which macOS doesn't use. Focusrite Control 2 uses it to
change the interface's settings, through the Focusrite Control Protocol (FCP).
Scarlett Volume speaks the same protocol through IOKit:

1. It runs the protocol's start-up handshake.
2. It reads the map of settings the interface publishes about itself, to find
   the main and headphone volume and mute settings and Dim. Nothing is
   hard-coded, so this keeps working after firmware updates.
3. For each key press it reads the current level (the knob may have moved),
   writes the new one, and tells the interface to apply it. A slider move writes
   its level directly. A change takes about 15 ms. Changes are kept 50 ms
   apart, because the interface can lose one that comes within about 20 ms of
   another.

The volume keys are caught with a macOS event tap. Event taps sit in the path
of all keyboard and mouse input, so a slow one can freeze the whole Mac. This
one:

- is only switched on while a Scarlett is your sound output;
- runs on its own high-priority thread, never the app's main thread;
- does almost no work per event;
- switches itself off if macOS reports it as slow twice within a minute.

### Code

| File | What's in it |
|------|--------------|
| [`fcp.c`](Sources/fcp.c) | USB transport and protocol commands |
| [`Scarlett.swift`](Sources/Scarlett.swift) | Device map, volume steps, mute and Dim for each output |
| [`KeyInterceptor.swift`](Sources/KeyInterceptor.swift) | The volume-key event tap |
| [`Dial.swift`](Sources/Dial.swift) | The dial drawing, shared by the menu bar and the overlay |
| [`VolumeHUD.swift`](Sources/VolumeHUD.swift) | The on-screen indicator |
| [`VolumeMenuView.swift`](Sources/VolumeMenuView.swift) | The menu's volume sliders |
| [`UpdateChecker.swift`](Sources/UpdateChecker.swift) | The GitHub update check |
| [`App.swift`](Sources/App.swift) | The menu bar and wiring |
| [`Trace.swift`](Sources/Trace.swift) | The optional timing trace (see [Diagnostics](#diagnostics)) |

[`tools/`](tools) has command-line helpers for experimenting with the protocol
(they default to the 18i20). `tools/make-artwork.sh` redraws the app icon and the
header above with the app's own dial code, so they always match the app.

### Diagnostics

```bash
# Write a timing trace of every intercepted key and USB command
open --env SCARLETT_TRACE=/tmp/scarlett-trace.log "build/Scarlett Volume.app"

# Stress test (needs a DIAGNOSTICS=1 build): blocks the app's main thread
# 5 s out of every 10. Mouse and keyboard must stay smooth throughout.
open --env SCARLETT_STRESS=1 --env SCARLETT_TRACE=/tmp/scarlett-trace.log "build/Scarlett Volume.app"
```

## Credits

The protocol details come from the Linux FCP driver and
[fcp-support](https://github.com/geoffreybennett/fcp-support) by Geoffrey D.
Bennett, who reverse-engineered the protocol.

## License

[GPL-3.0-or-later](LICENSE).

Not affiliated with or endorsed by Focusrite. Focusrite and Scarlett are
trademarks of Focusrite Audio Engineering Ltd. Use at your own risk.
