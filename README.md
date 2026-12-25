<p align="center">
  <a href="https://lithe.aliakpoyraz.com">
    <img src="docs/assets/icon.png" width="128" height="128" alt="Lithe app icon">
  </a>
</p>

<h1 align="center">Lithe</h1>

<p align="center">
  <b>Everything macOS left out, in one menu bar app.</b>
</p>

<p align="center">
  Retina on any monitor. Brightness past 100% and below zero. A real mic mute.<br>
  Keep-awake with the lid closed. Smooth scrolling. A cleaner that never deletes.<br>
  And the sites your network blocks, open again.
</p>

<p align="center">
  <a href="https://github.com/aliakpoyraz/lithe/releases/latest"><img alt="Download for macOS" src="https://img.shields.io/badge/Download_for_macOS-111111?style=for-the-badge&logo=apple&logoColor=white"></a>
  <a href="https://lithe.aliakpoyraz.com"><img alt="Website" src="https://img.shields.io/badge/Website-F2F2F2?style=for-the-badge"></a>
</p>

<p align="center">
  <a href="https://github.com/aliakpoyraz/lithe/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/aliakpoyraz/lithe?style=flat-square&color=111111&label=release"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-111111?style=flat-square&logo=apple">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple_Silicon-111111?style=flat-square">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-111111?style=flat-square"></a>
  <a href="https://github.com/aliakpoyraz/lithe/actions/workflows/ci.yml"><img alt="Build status" src="https://img.shields.io/github/actions/workflow/status/aliakpoyraz/lithe/ci.yml?style=flat-square&label=build"></a>
</p>

<p align="center">
  <sub>Free and open source &nbsp;·&nbsp; No account &nbsp;·&nbsp; No telemetry &nbsp;·&nbsp; English &amp; Türkçe</sub>
</p>

<p align="center">
  <a href="https://lithe.aliakpoyraz.com">Website</a> &nbsp;·&nbsp;
  <a href="#install">Install</a> &nbsp;·&nbsp;
  <a href="docs/how-it-works.md">How it works</a> &nbsp;·&nbsp;
  <a href="CHANGELOG.md">Changelog</a> &nbsp;·&nbsp;
  <a href="README.tr.md">Türkçe</a>
</p>

<br>

<p align="center">
  <img src="docs/assets/screens/hero.gif" width="860" alt="Everything macOS left out, in one menu bar app. Free and open source. macOS 14 or later on Apple Silicon.">
</p>

<br>

## Why Lithe

A Mac set up the way you like usually costs half a dozen menu bar apps. One to get
Retina back on the external monitor, one to dim it at night, one with a coffee cup,
one to fix the scroll wheel, one to clean the disk, one to reach a blocked site.
Six icons, six settings windows, six permission prompts, six update cycles.

Lithe does those jobs in one app: one icon, one window, permissions granted once,
and a panel that holds only the switches you actually touch.

It started with a single bug. Close a MacBook's lid to drive an external monitor
and the desktop stops being Retina: macOS quietly withdraws the HiDPI mode it was
using a second earlier, and System Settings has no way to bring it back. Lithe
finds that mode in the window server's own list and puts it back. Everything else
grew from there.

### Before and after

| Situation | macOS on its own | With Lithe |
|---|---|---|
| Lid closed, external monitor no longer Retina | The mode is gone from the list | Found in the window server's own list and applied |
| A monitor that never offers HiDPI | Blurry or tiny, pick one | Rendered at 2× through a virtual display |
| Monitor still too bright at its lowest | Nothing below the minimum | The picture dims further, down to a floor you set |
| A sunny room on an XDR MacBook | 100% is the ceiling | Up to 150% |
| AirPods connect mid-song | Input jumps to them, music drops to call quality | Input stays on the built-in mic |
| Muting in a meeting | Every app has its own button | <kbd>⌥</kbd><kbd>⌘</kbd><kbd>M</kbd>, system-wide, the device itself |
| The wheel scrolls in jumps | Nothing to change | Smooth, and its own direction |
| Turning the volume down a little | A key, or a trip to the menu bar | One finger along the trackpad's edge |
| The Dock escapes to the laptop screen | No setting for it | Pinned to the main display |
| Lid closed on battery | Sleeps, the export stops | Stays awake until the battery threshold |
| The disk is full | Guess what takes the space | Your home folder measured in seconds, biggest first |
| A site the network blocks | A VPN that slows everything | Opens, only that domain is touched |

<br>

## Features

### Displays

- **Retina back on any monitor.** Lithe reads the window server's private mode
  list, which is longer than the one System Settings shows (304 modes against 139
  on a 27" 1440p monitor), including the HiDPI modes macOS hides when the lid is closed.
- **HiDPI where macOS offers none** *(experimental)*. Monitors that macOS refuses
  to scale are mirrored through a 2× virtual display.
- **Know which mode is sharp.** Every mode is labelled *pixel for pixel*,
  *clean 2×* or *scaled · soft*, with a one-click jump to the sharpest option.
- **See what the cable carries.** Colour format and bit depth, such as
  `10-bit YCbCr 4:2:2`, with a warning when the link has dropped to 4:2:2.
- **Built-in display off, lid open.** Work on the external monitor with the
  MacBook open beside it, its own screen dark.
- **Profiles per desk.** Modes, audio output and DPI saved per set of connected
  displays, applied again when that set reconnects.
- **Change the monitor's input.** HDMI, DisplayPort or USB-C from the panel or with
  <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>I</kbd>, on monitors that answer over
  DDC. The names and codes are yours to edit.
- **Displays stay where you put them.** When sleep or a replug mixes up the
  arrangement, Lithe restores it.
- **Rotate a monitor**, or take it out of use without pulling its cable.
- Refresh rate per mode, and a one-switch jump between high refresh and 60 Hz.

### Brightness

- **One slider per display**, whoever owns the light: the system for built-in and
  Apple displays, DDC/CI for external monitors, picture dimming for the rest.
- **Below zero.** Past the backlight's minimum, the picture itself dims, for the
  monitor whose lowest setting is still too bright at night.
- **Above 100% on XDR.** On panels with HDR headroom, such as the MacBook Pro's
  Liquid Retina XDR, the slider reaches 150% for a sunny room.
- **The keyboard's own keys.** The brightness keys set the external monitor under the
  pointer; the volume keys set its speakers while they are the ones playing.
- **Brightness that follows the day.** A level at sunrise, at sunset and at times you
  choose. You pick the city from a list, so there is no location permission.
- Shortcuts that adjust the display under the pointer, not the one with focus.

### Sound

- **A real mic mute.** The input device itself, system-wide, with a menu bar
  indicator while muted. <kbd>⌥</kbd><kbd>⌘</kbd><kbd>M</kbd>.
- **Keep the good mic.** When AirPods connect, macOS moves the input to them and
  drops your music to call quality. Lithe undoes that automatic switch; a choice
  you make yourself is left alone.
- **One-click headphones.** Paired Bluetooth headphones sit in the panel with
  their battery level. Click to connect and switch the output to them.
- **Per-app volume** and per-device volume memory.

### Mouse and windows

- **Smooth wheel scrolling**, played back on the display's own refresh. Trackpads
  and Magic Mouse are left exactly as they are.
- **Mouse direction, separately.** Reverse the wheel, vertically or horizontally,
  while the trackpad keeps natural scrolling.
- **Mouse buttons.** Middle, back and forward can trigger Back, Forward, Mission
  Control, App Exposé, Launchpad or Show Desktop.
- **The trackpad's edges.** Slide one finger along an edge: brightness on top, volume on
  the left, the keyboard's light on the right, rewind and fast-forward on the bottom. You
  feel every step and the pointer stays put. An edge can also change the track or go along
  the browser's tabs.
- **Window tiling.** Halves, centre and fill, from the keyboard.
- **A Dock that stays put.** Stop it jumping to the laptop screen, or call it to
  any display by touching the edge.
- Hidden Finder and screenshot settings, Dock delay, eject every external disk.

### Power

- **Keep awake** for a while, until you say so, or while chosen apps are running.
- **Even with the lid closed, even on battery.** For the render that has to finish
  in your bag.
- **Presentation mode.** Hides the Dock and desktop icons, dims other displays,
  holds off sleep, and restores all of it when you are done.
- **Timers** to sleep, turn off the display or shut down later.

### Upkeep

- **Disk analysis.** A million files and 180 GB measured in 13 seconds, biggest
  first, counted the way `du` counts.
- **Cleaning.** Caches, logs, build output, crash reports and old installers. Only
  what the system regenerates by itself comes pre-selected.
- **Uninstaller.** Leftovers matched by bundle ID, never by name.
- **Five repairs**, each for one real symptom: DNS cache, the Open With list,
  Quick Look, Finder and Dock, the Spotlight index.
- No "free up RAM" button. macOS already manages memory; emptying it by force only
  makes the next launch slower.

### Network

- **Open sites blocked by DPI.** Some networks block a site by reading its name in
  the first packet of the connection. For the domains you list, and only those,
  Lithe's local proxy splits that packet so the filter misses the name; the server
  still receives identical bytes.
- **Not a VPN.** No remote server, nothing slowed down, and everything you did not
  list passes straight through, so it can stay on all day.
- **Rules** turn it on by app, Wi-Fi network or time of day, and **Test** tells you
  in one sentence whether a site opens and why.
- **DNS switcher** applied to every network service at once.

### Everything in reach

- **Health.** One page that answers "why isn't this working?": a missing permission,
  a link running at 4:2:2, a shortcut another app took. Each row carries the button
  that fixes it.
- **Command palette.** <kbd>⌥</kbd><kbd>⌘</kbd><kbd>K</kbd> from anywhere, then
  type the name of any setting.
- **Your panel, your order.** Add, remove and drag the controls in the menu bar
  panel until it holds exactly what you use.
- **An answer on screen.** What you change from the keyboard shows briefly at the
  bottom of the display.
- **Your setup in one file.** Export settings, shortcuts and profiles, and import them
  on another Mac.
- Designed for Liquid Glass on macOS Tahoe.

<br>

<table>
  <tr>
    <td><img src="docs/assets/screens/brightness.webp" width="420" alt="Brightness past 100%, and below zero. Up to 150% on XDR displays, deeper dimming on any screen."></td>
    <td><img src="docs/assets/screens/mic-mute.webp" width="420" alt="A real mic mute, system-wide. ⌥⌘M mutes the input itself, in every app at once."></td>
  </tr>
  <tr>
    <td><img src="docs/assets/screens/keep-awake.webp" width="420" alt="Awake with the lid closed. Keeps working with the lid closed, even on battery."></td>
    <td><img src="docs/assets/screens/scrolling.webp" width="420" alt="Smooth scrolling on any mouse. A mouse wheel that glides instead of jumping."></td>
  </tr>
  <tr>
    <td><img src="docs/assets/screens/dock.webp" width="420" alt="A Dock that stays put. Stays on the display you pick."></td>
    <td><img src="docs/assets/screens/blocked-sites.webp" width="420" alt="Sites your network blocks, open again. A local proxy that only touches the domains you list."></td>
  </tr>
  <tr>
    <td><img src="docs/assets/screens/presentation.webp" width="420" alt="Presentation mode in one click. Hides the Dock and desktop icons and dims the other displays."></td>
    <td><img src="docs/assets/screens/command-palette.webp" width="420" alt="⌥⌘K finds any setting. Type the name of a setting from anywhere and jump straight to it."></td>
  </tr>
</table>

<br>

## Built to be undone

Lithe reaches into parts of macOS that can leave a Mac in a bad state, so each one
comes with a way back.

- **Display modes** that macOS has not verified roll back after 15 seconds unless
  you choose to keep them. So does a new rotation.
- **Dimming** never goes below a floor you pick, lifts with
  <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd>, and disappears if Lithe quits
  or crashes.
- **XDR brightness** falls back to 100% on low battery or when the Mac runs hot,
  and is never saved to disk.
- **The last lit display** is never turned off. A display that was turned off comes
  back when Lithe quits, and after a crash.
- **Lid-closed keep-awake** is guarded by a small root watchdog that restores
  normal sleep when Lithe goes away or the battery drops under your threshold.
- **Cleaning** moves files to the Trash, never deletes them. Finder's *Put Back*
  undoes it.
- **The system proxy** is restored when Lithe quits.
- **The virtual HiDPI display** can be skipped by holding <kbd>⇧</kbd> at launch.

<br>

## Install

### Homebrew

```bash
brew install --cask aliakpoyraz/tap/lithe
```

### Download

1. Get the latest `Lithe-<version>.zip` from
   [Releases](https://github.com/aliakpoyraz/lithe/releases/latest).
2. Move **Lithe.app** to Applications and open it. Lithe lives in the menu bar;
   click its icon for the panel, or choose **Open Lithe** for the full window.

Every release is signed with Developer ID, notarised by Apple and ships with a
`.sha256` checksum.

### Requirements

- macOS 14 Sonoma or later on an Apple Silicon Mac
- DDC brightness for external monitors: Apple Silicon
- Brightness above 100%: a display with HDR headroom
- Per-app volume: macOS 14.2 or later

### Build from source

```bash
brew install xcodegen
git clone https://github.com/aliakpoyraz/lithe.git
cd lithe
./build.sh          # → dist/Lithe.app
```

Xcode is required; the Command Line Tools alone cannot build an app bundle. See
[How it works](docs/how-it-works.md#development) for tests and releases.

<br>

## Privacy and permissions

Lithe has no account and no analytics. It makes two requests of its own: once a
day it reads the release list on GitHub to see whether there is a new version
(Settings turns this off), and DNS-over-HTTPS to Cloudflare (1.1.1.1) or Google
(8.8.8.8), only for blocked domains whose rule asks for it. Neither sends anything
about your Mac. Updates are checked against an EdDSA signature and the Developer ID
before they are installed.

Permissions are asked for when you first use the feature that needs them, never at launch.

| Permission | Used for |
|---|---|
| **Accessibility** ¹ | Smooth scrolling, mouse buttons and direction, window tiling, Dock position, the keyboard's keys on a monitor, browser tabs from the trackpad's edge |
| **Bluetooth** | Listing and connecting headphones, asked from a button in the Sound page |
| **Audio capture** | The per-app volume mixer |
| **Location** | Reading the Wi-Fi name, only if a network rule uses one |
| **Administrator** | Lid-closed keep-awake and two repairs, through macOS's own password prompt |

¹ macOS 27 calls it **Device Control and Data Access**, and 27.3 **System & App
Protection Override**. Lithe shows the steps for the version you are on.

<br>

## Keyboard shortcuts

System-wide, and changeable under **Settings → Keyboard Shortcuts**.

| Shortcut | Action |
|---|---|
| <kbd>⌥</kbd><kbd>⌘</kbd><kbd>K</kbd> | Command palette |
| <kbd>⌥</kbd><kbd>⌘</kbd><kbd>M</kbd> | Mute or unmute the microphone |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>H</kbd> | Connect or disconnect the last headphones |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>↑</kbd> / <kbd>↓</kbd> | Brightness on the display under the pointer |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd> | Lift extra dimming and XDR boost |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>I</kbd> | The monitor's next input |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>←</kbd> / <kbd>→</kbd> | Tile the window left or right |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↑</kbd> / <kbd>↓</kbd> | Top or bottom half |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd> | Centre |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↩</kbd> | Fill the screen |

<br>

## FAQ

<details>
<summary><b>Is Lithe really free?</b></summary>
<br>

Yes. It is MIT licensed, with no Pro tier, no trial and no account. If it saves you
a few app purchases, a star on GitHub is the best thanks.

</details>

<details>
<summary><b>Why isn't it on the Mac App Store?</b></summary>
<br>

The App Store requires the sandbox, and most of what Lithe does is forbidden inside
it: the window server's private mode list, event taps, the system proxy, DDC,
cleaning across your home folder, administrator scripts.

</details>

<details>
<summary><b>Is the DPI feature a VPN?</b></summary>
<br>

No. Nothing leaves your Mac through a third-party server. Lithe only changes how the
first packet to a listed site is split. Sites blocked by IP address cannot be opened
this way; those need a VPN.

</details>

<details>
<summary><b>The screen stayed too dark.</b></summary>
<br>

Press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd>, or quit Lithe. The picture
never goes below the floor you chose in settings.

</details>

<details>
<summary><b>Text looks soft on my external monitor.</b></summary>
<br>

The Displays page shows both causes. Either the mode is a fractional scale (labelled
*scaled · soft*: pick a *clean 2×* one), or the cable link has dropped to YCbCr
4:2:2, which no software can change; try the monitor's own menu, another cable or
another port. [More on both](docs/how-it-works.md#the-pixel-grid-check).

</details>

<details>
<summary><b>Scrolling or tiling stopped working after an update.</b></summary>
<br>

If you updated macOS, the permission may have a new name and need giving again: from
macOS 27.3 it is **System & App Protection Override**, and access to a few chosen apps
is not enough. The Health page shows the steps for your version.

If you built Lithe yourself, macOS ties the grant to the app's signature. Every release
carries the same one, so the grant survives updates; a build of your own is signed
differently and needs it again. Remove Lithe from that list in **System Settings →
Privacy & Security** and add it back.

</details>

<details>
<summary><b>How do I uninstall it?</b></summary>
<br>

Quit Lithe and move it to the Trash. Lithe puts the system proxy back when it quits,
so nothing is left running. For a clean slate, also delete its folder in
`~/Library/Application Support`.

</details>

<br>

## How it works

Lithe is native Swift and SwiftUI, with no Electron, no bundled binaries and no
helper daemons beyond the watchdog above. The engineering notes live in
[docs/how-it-works.md](docs/how-it-works.md):

- [Why the window server's private mode list](docs/how-it-works.md#the-private-mode-list),
  and the 212-byte struct behind it
- [The pixel-grid check](docs/how-it-works.md#the-pixel-grid-check) and
  [the cable signal readout](docs/how-it-works.md#the-cable-signal-readout)
- [Brightness above 100% and below zero](docs/how-it-works.md#brightness-beyond-the-panel)
- [Smooth scrolling](docs/how-it-works.md#smooth-scrolling),
  [the trackpad's edges](docs/how-it-works.md#the-trackpads-edges) and
  [the Dock lock](docs/how-it-works.md#dock-position)
- [Diagnostics](docs/how-it-works.md#diagnostics), [architecture](docs/how-it-works.md#architecture)
  and [development](docs/how-it-works.md#development)

<br>

## License

[MIT](LICENSE) © 2026 Ali Akpoyraz

<br>

<p align="center">
  <a href="https://lithe.aliakpoyraz.com">
    <img src="docs/assets/icon.png" width="40" height="40" alt="Lithe">
  </a>
  <br>
  <sub><i>lithe</i> (adj.) — light, supple, quick on its feet.</sub>
  <br>
  <sub><a href="https://lithe.aliakpoyraz.com">lithe.aliakpoyraz.com</a></sub>
</p>
