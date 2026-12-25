# Changelog

The format is [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions
follow [SemVer](https://semver.org).

## [1.3.0]

### Added
- **Trackpad edges:** one finger along an edge of the trackpad changes a level, with a
  tick felt at every step and the pointer held where it is. Brightness on the top edge,
  volume on the left, the keyboard's light on the right, rewind and fast-forward on the
  bottom. Off until you turn it on in Desktop, and it needs no permission. If an edge is
  set off by accident, it can be limited to while fn is held.
- **Each edge can be given another job,** or none: the previous and next track, or the tabs
  of the browser in front. Only the tabs need a permission.
- **A look at the edges after updating:** a window shows once what each one does and lets
  you try it. Desktop opens it again.

## [1.2.0]

### Added
- **Monitor keys:** the keyboard's brightness keys set the external monitor under the
  pointer, and the volume keys set the monitor's speakers while they are the ones
  playing. Off until you turn it on in Displays; it needs a permission.
- **Input switching:** HDMI, DisplayPort and USB-C from the panel, the command palette
  or with ⌃⌥⌘I, on monitors that answer over DDC. Names, codes and which inputs are
  offered can be edited. A profile can carry an input.
- **Brightness through the day:** a level at sunrise, at sunset and at chosen times,
  each spread over ten minutes. The city comes from a list, with no location permission.
  A change by hand silences the schedule until the next day.
- **Arrangement:** Lithe can put the displays back when sleep or a replug mixes up their
  positions. Profiles remember positions and rotation too.
- **Rotation** from the Displays page, going back after 15 seconds unless you keep it.
- **Taking a monitor out of use** without pulling its cable.
- **An answer on screen** for what is changed from the keyboard: brightness, volume,
  input and the microphone.
- **Panel:** a line that says what is running by itself and until when, the profiles of
  the connected displays as buttons, and the other displays' levels and the inputs under
  the brightness slider.
- **Welcome window** on the first launch: choose what you got Lithe for and the panel is
  set up for it. Nobody who already uses Lithe sees it.
- **Move your settings:** preferences, shortcuts, panel, profiles and DPI sites in one
  file. What an import replaces is kept.
- **Report a problem:** the diagnostics are copied, the GitHub form opens, and nothing is
  sent by itself.
- Reduce Transparency, Increase Contrast and Reduce Motion are respected throughout.

### Fixed
- On macOS 27 the permission Lithe asks for has a new name, and from 27.3 it can be given
  to chosen apps only, which left scrolling and shortcuts dead while Lithe looked switched
  on. Lithe now reads what was really given and shows the steps for the running version.
- When the permission is taken back, the event taps are removed at once instead of
  holding up the mouse and keyboard.
- With more than one external monitor, Lithe could not tell which DDC channel belonged to
  which and darkened the picture instead of setting the brightness. Each monitor is now
  matched by the output it is plugged into.
- A monitor that misses one DDC reply no longer loses its real brightness slider. One that
  never answers can be tried anyway.
- The volume slider sets monitors whose volume macOS cannot change, and is dimmed where
  nothing can.
- Notifications are asked for after sleep has been turned off with the lid closed, not on
  top of the password dialog.

## [1.0.1]

### Added
- **Updates:** Lithe finds and installs new versions itself (Sparkle). It reads the
  release list on GitHub once a day and sends nothing about the Mac. A new version shows
  as a line in the panel and a small arrow in the menu bar; the download is checked
  against an EdDSA signature and the Developer ID before it is installed. Settings turns
  it off.
- **Sound details in the panel:** a click on the volume slider opens them, a drag still
  sets the volume. Outputs, and each playing app's level, meter and mute. Right-click an
  app to choose which speakers it plays through.

### Fixed
- Lithe crashed when per-app audio routing could not be set up (the same memory was
  released twice).
- If Lithe crashed or was force quit, the DPI proxy setting pointed at a dead port and the
  internet stayed cut off until the next launch. A separate watchdog process now turns the
  proxy off and clears the environment variables within a second.
- System sounds and command line players showed up as rows in the app mixer; the main
  volume slider already sets them.
- Lithe's own internal audio device ("Lithe Mixer") showed up in output lists.
- Local (ad-hoc) builds are made without the hardened runtime, so that they do not crash
  at launch with Sparkle.

## [1.0.0]

The first release. Signed with Developer ID and notarised by Apple; macOS 14 Sonoma or
later on an Apple Silicon Mac (arm64 only).

### Added
- **Displays:** HiDPI modes from the window server's own list (including the Retina mode
  that disappears when the lid closes), 2× through a virtual display on monitors that
  offer no HiDPI (experimental), a sharpness label on every mode, the cable's colour
  format and bit depth, mode changes that go back after 15 seconds unless kept, turning
  off the built-in display with the lid open, profiles per set of connected displays.
- **Brightness:** one slider per display (system, DDC/CI or picture dimming), dimming
  below the backlight's minimum, up to 150% on XDR displays, shortcuts for the display
  under the pointer.
- **Sound:** a real system-wide microphone mute (⌥⌘M), the input staying put when AirPods
  connect, one-click connection to paired headphones, per-app volume, a remembered level
  per device.
- **Mouse and windows:** smooth wheel scrolling, a mouse direction separate from the
  trackpad, actions for mouse buttons, window tiling from the keyboard, a Dock that stays
  on the main display, hidden Finder and screenshot settings, ejecting external disks.
- **Power:** keep awake (with the lid closed and on battery too), presentation mode,
  sleep and shutdown timers.
- **Upkeep:** disk analysis, cleaning that deletes nothing, uninstalling by bundle ID,
  five repairs.
- **Network:** a local proxy for sites blocked by DPI (touches only the listed domains),
  rules by app, Wi-Fi and time, a site test, DNS choice. The chosen DPI mode is kept. When
  DPI is off and the environment variable option is on, the port forwards directly while
  Lithe is open, so terminals started with DPI on do not hit connection errors.
- Health page, command palette (⌥⌘K), a menu bar panel you can edit.
