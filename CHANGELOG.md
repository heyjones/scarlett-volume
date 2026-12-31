# Changelog

What changed in each version of Scarlett Volume, newest first. Versions follow
[Semantic Versioning](https://semver.org).

## [1.1.1] - 2026-12-30

### Fixed

- With an unsupported Scarlett as the sound output (such as a 2i2, or a 3rd Gen
  model), the volume keys now work normally instead of showing "not found".

## [1.1.0] - 2026-12-24

### Added

- **Headphone volume:** hold **Control** for Headphones 1 or **Command** for
  Headphones 2 with the volume and mute keys. The menu has a slider for each.
- **Dim:** turn the interface's own Dim on or off with **Control+Command+Mute**,
  or from the menu.

These have been tested on the 18i20 only.

### Changed

- The on-screen dial shows a **1** or **2** when you change that headphone
  output, and fades when an output is muted.
- The app and its disk image are now signed with an Apple Developer ID and
  notarized by Apple, so macOS no longer blocks the first launch and **Open
  Anyway** isn't needed.

### Fixed

- Changes that follow each other very quickly are now spaced out, because the
  interface could lose one of them.

### Updating from 1.0.0

- The signing certificate changed, so you need to allow Accessibility again,
  once: open **System Settings → Privacy & Security → Accessibility**, remove
  **Scarlett Volume** with **−**, and add it again.

## [1.0.0] - 2026-12-17

First release.

### Added

- Mac volume and mute keys control the hardware output level of a Focusrite
  Scarlett 4th Gen interface. Tested on the 18i20; the 18i16 and 16i16 should
  work too.
- Fine 1 dB steps with **Shift+Option**.
- An on-screen dial, a matching menu-bar dial, and a volume slider in the menu.
- A daily check for new versions, and **Open at Login**.
- A universal app for Apple Silicon and Intel Macs, on macOS 14 or later.

[1.1.1]: https://github.com/heyjones/scarlett-volume/releases/tag/v1.1.1
[1.1.0]: https://github.com/heyjones/scarlett-volume/releases/tag/v1.1.0
[1.0.0]: https://github.com/heyjones/scarlett-volume/releases/tag/v1.0.0
