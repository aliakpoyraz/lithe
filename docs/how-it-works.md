# How Lithe works

Engineering notes behind the features in the [README](../README.md): what macOS
offers, where it falls short, and what Lithe does about it.

- [The private mode list](#the-private-mode-list)
- [HiDPI through a virtual display](#hidpi-through-a-virtual-display)
- [The pixel-grid check](#the-pixel-grid-check)
- [The cable signal readout](#the-cable-signal-readout)
- [Turning off the built-in display](#turning-off-the-built-in-display)
- [Brightness beyond the panel](#brightness-beyond-the-panel)
- [Keeping the good microphone](#keeping-the-good-microphone)
- [Smooth scrolling](#smooth-scrolling)
- [The trackpad's edges](#the-trackpads-edges)
- [Dock position](#dock-position)
- [Awake with the lid closed](#awake-with-the-lid-closed)
- [Opening blocked sites](#opening-blocked-sites)
- [Upkeep safety](#upkeep-safety)
- [Diagnostics](#diagnostics)
- [Profiles](#profiles)
- [Architecture](#architecture)
- [Development](#development)
- [Not included](#not-included)

---

## The private mode list

`CGDisplayCopyAllDisplayModes` only returns modes carrying IOKit's "safe" flag.
SkyLight, the window server, keeps a longer list, and the modes it withholds on a
clamshell MacBook are the ones worth having.

Measured on a MacBook Pro driving an MSI MAG 274QF with the lid closed:

```
CoreGraphics :  139 modes — largest HiDPI is 1280 × 720 (2560 × 1440 px)
SkyLight     :  304 modes — including 2560 × 1440 HiDPI (5120 × 2880 px) at 180 Hz
```

That missing mode is the entire problem. Lithe finds it in SkyLight's list and
applies it with `CGSConfigureDisplayMode`, staged inside a normal
`CGDisplayConfiguration` transaction so it is atomic and follows the same
persistence rules as any other mode change.

These modes lack the "safe" flag, so selecting one arms a 15-second
**"Does the picture look right?"** countdown in its own window. Say nothing and the
previous mode comes back.

## HiDPI through a virtual display

Some monitors never get a HiDPI mode at all, in either list. For those, Lithe
creates a virtual display with `CGVirtualDisplay` whose modes are 2×, and mirrors
the physical monitor to it: macOS renders at double resolution for the virtual
screen and scales it down onto the real one.

- It is a per-display switch with a choice of visible size. If the mode list
  already has the HiDPI mode you want, Lithe says so and offers nothing.
- Turning it on arms the same 15-second confirm-or-revert countdown.
- A confirmed setup is stored by display layout and rebuilt at launch. Hold
  <kbd>⇧</kbd> while Lithe starts to skip it. After a macOS update it asks again.
- Mirroring is session-only: the virtual display goes away when Lithe quits or the
  monitor is unplugged.
- When the window server rejects the mirror (error 1010), Lithe retries step by step
  rather than giving up.
- `CGVirtualDisplay` is weak-linked; where it is missing, the feature is simply absent.

## The pixel-grid check

A HiDPI switch keeps the logical desktop size and only changes the backing store.
Which combination you land on decides how sharp the result is:

| Logical | Backing store | On a 2560 × 1440 panel | Label |
|---|---|---|---|
| 2560 × 1440 | 2560 × 1440 | 1:1 | **pixel for pixel** |
| 2560 × 1440 | 5120 × 2880 | exact 2× downscale | **clean 2×** |
| 1920 × 1080 | 3840 × 2160 | 1.5× fractional downscale | **scaled · soft** |

The third row is easy to select by accident and is the usual reason "HiDPI looks
blurry". Lithe labels every mode and offers a one-click jump to the sharpest option
when you are on a fractional one. It also says when the active mode is one macOS
synthesized rather than one the monitor advertises.

## The cable signal readout

The row is deliberately read-only:

```
Cable signal
10-bit YCbCr 4:2:2 · 10-bit framebuffer
```

`YCbCr 4:2:2` halves horizontal colour resolution: text edges soften and can fringe.
On the machine Lithe was developed against, the link runs 8-bit YCbCr 4:4:4 with the
lid open and 10-bit YCbCr 4:2:2 with it closed, at the same resolution and refresh
rate. Lithe warns when it sees 4:2:2.

**There is no supported way to change this.** It was checked properly:

- No display mode advertises anything but 8 bits per channel, so the mode is not the lever.
- HDR is off (EDR reports 1.0), so it is not HDR forcing a 10-bit framebuffer.
- Lowering the refresh rate to 165, 144 or 120 Hz does not change the format, so it
  is not link bandwidth.
- SkyLight exports `SLSGetDisplayPixelEncodingOfLength` and
  `SLSCopyDisplayModePixelEncoding`: getters only. There is no setter.
- DDC/CI has no standard VCP code for link pixel encoding.

So Lithe reports the value instead of pretending to control it. What actually helps
is the monitor's own menu (DisplayPort version, input colour format), a different
cable, or a different port.

## Turning off the built-in display

With the lid open, the built-in panel can be switched off so the external monitor is
the only screen. SkyLight's `SLSConfigureDisplayEnabled` is resolved with `dlsym`
and applied inside a `CGBeginDisplayConfiguration` transaction scoped to the app,
under the [watchdog](#architecture).

The guard rails matter more than the call:

- The last lit display is never turned off. Lithe checks the window server's own
  list immediately before the call.
- If no other display remains online, the reconfiguration callback turns the
  built-in one straight back on.
- It is turned back on at quit and on `SIGTERM` / `SIGINT`.
- Before turning it off, Lithe writes a state file; after a crash, the next launch
  reads it and turns the display back on.

The same call takes an external monitor out of use while its cable stays in. It is
offered only while another display is lit, and everything above applies to it too. A
monitor that does not come back needs its cable pulled and plugged in again, or Lithe
quit; the page says so when it happens.

## Rotation and arrangement

macOS has no public call for rotation. Lithe resolves SkyLight's
`SLSSetDisplayRotation`, which takes degrees, and offers it only on displays that
report they can turn. A new rotation goes back after 15 seconds unless you keep it.

macOS sometimes wakes with the displays in the wrong places. With **Keep displays
where they are** on, Lithe remembers where each display sits, per set of connected
displays. When positions change right after a wake or a replug it puts them back; when
they change at any other time somebody moved them, and the new places are the ones it
remembers. The deciding half is a tested model (`ArrangementWatch`).

## Inputs, speakers and the keyboard's keys

A monitor that answers DDC/CI for its input (VCP `0x60`) gets an input switcher. The
codes are standard on paper only: USB-C has none, and several makers number their ports
their own way. So the list can be edited, and the page shows the code the monitor
reports at that moment. Lithe says where it is going before it sends the command,
because nothing it draws can be seen afterwards. A profile can carry an input; it is
used only when you apply the profile yourself, never by the automatic apply.

macOS cannot set the volume of most HDMI and DisplayPort monitors. When the sound goes
to such a monitor and it answers for volume (VCP `0x62`), Lithe's slider and the volume
keys set the monitor itself.

With the keys turned on, an event tap reads the brightness and volume keys. Whose key it
is gets decided from a snapshot kept outside the tap, since a callback that asked the
window server could freeze every display. Brightness follows the pointer; volume follows
the sound. A key that belongs to the built-in display, to headphones or to the MacBook's
speakers passes through untouched. Shift halves the step, Shift and Option quarter it.

## Brightness beyond the panel

Every display gets one slider, and Lithe talks to whoever owns its light:

| Display | Route |
|---|---|
| The MacBook's own panel, Apple displays | The system brightness (what the brightness keys move) |
| External monitor | The monitor's own backlight over DDC/CI (`IOAVService`) |
| A display that answers neither | The picture is darkened, and the slider says so |

The arithmetic for all three lives in one tested model (`BrightnessScale`).

### Below zero

The left third of the slider is hatched. Once the backlight is at its lowest, the
knob enters that zone and the picture itself is darkened.

- **There is a floor.** The picture never goes under the lowest visibility you pick
  (40%, 30% or 20%), so you cannot reach a black you cannot drag back from.
- **It comes back by itself and leaves by itself.** Dimming is restored after sleep
  and display changes. If Lithe quits or crashes the screen returns to normal. Raise
  the backlight with the brightness keys and the dimming lifts too.
- **Two methods.** The default is a black, click-through dimming window above
  everything: it works on every display and stays out of screenshots and screen
  sharing, and the pointer stays bright. The other scales the display's colour table
  and dims the pointer too, but not every panel honours it: the MacBook's own XDR
  display accepts the table, reads it back, and looks exactly the same.

### Above 100%

On a display with EDR headroom the slider extends to 150%, a mirror of the zone
below zero. macOS only opens that headroom while something on screen is HDR
content, so Lithe gives it some: a single extended-range pixel in the bottom-left
corner. While the headroom is open, the display's transfer table
(`CGSetDisplayTransferByTable`) is scaled by the multiplier, rewritten on every tick,
and the original table is put back when the boost ends.

- The multiplier is capped by the headroom the display reports at that moment; if
  the headroom does not open within 10 seconds, Lithe gives up.
- On battery under 20%, or when the Mac reports thermal pressure, it falls back to 100%.
- The boost is never written to disk, and
  <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd> lifts it.

The first attempt used a full-screen Metal layer composited with a multiply filter.
On a 14" XDR panel it painted the whole screen white: the window server does not
blend one window's layer filter with the windows underneath it.

### Through the day

The schedule sets a level at sunrise, at sunset and at times you choose, each spread
over ten minutes. Sunrise and sunset are calculated on the Mac from a city you pick from
a list; the time zone suggests the first one, and no location permission is involved.

It writes only when the day itself moves on. A level you set by hand silences it for
that display until the next day's first change; after midnight that is the coming
morning's. The Mac's own brightness keys count as by hand too, unless macOS's automatic
brightness is on: it moves the same light, and nothing tells the two apart. The page
suggests leaving one of the two on. After a wake the level is sent again once the monitor
has had five seconds to listen.

### A monitor that does not answer

DDC is a slow bus and docks drop messages, so a reading is tried three times. A monitor
that has answered before and is silent now keeps its real slider, and the note under it
says so. One that never answered gets picture dimming, with **Try anyway** for monitors
that obey without replying.

## Keeping the good microphone

When Bluetooth headphones connect, macOS moves the input to their microphone, which
forces the headset profile and drops playback to call quality. Lithe reverts only
the automatic switch, the one that happens within 3 seconds of the device arriving.
A choice you make yourself, in Lithe or in System Settings, is kept for as long as
that device stays connected. With no preferred microphone set, the lock does nothing.
The decision logic is a tested model (`MicLockPolicy`).

## Smooth scrolling

Off by default. Reading the scroll wheel means an event tap, and an event tap needs a
permission. macOS has named it three times: Accessibility, then Device Control and Data
Access in macOS 27, then System & App Protection Override in 27.3, where access can also
be given to chosen apps only. That is not enough for a wheel that has to work everywhere,
and Lithe says so instead of looking switched on. When the permission is taken back the
taps are removed at once: one left behind can hold up the input of the whole Mac.

It replaces a detent's single jump with the same distance spread over the next
frames, played back on the display's own vertical sync. Four details make it feel
right: a floor under how far one detent travels, a two-stage filter rather than a
single decay, the gesture's own event reposted to the process under the pointer, and
no scroll phases (they make apps add a second layer of inertia on top).

Trackpads and the Magic Mouse pass straight through. They already scroll in pixels,
and re-animating them would fight the driver's own inertia.

The same tap reverses the wheel, vertically or horizontally, before smoothing, so the
mouse and the trackpad can scroll in different directions. Mouse buttons run on a
separate session tap on its own thread: the callback only reads the event and queues
the action, and a mapped button's press, drag and release are swallowed as one unit.

## The trackpad's edges

Off by default. macOS tells an app about touches in its own windows only, so the finger's
place comes from MultitouchSupport, the private framework the system's own gestures are
built on. It needs no permission and no event tap, and with nobody touching the trackpad
no code runs.

An edge is also where pointing runs out of room, where a thumb rests and where a palm
lands. A slide therefore has to come down within 10 mm of the edge, with one finger, and
set off along it within 0.7 seconds. In a corner, which belongs to two edges, the
direction decides. A second finger ends it, and nothing starts while the button is down or
within half a second of a key press.

- **The pointer** is put back where it was on every movement. Letting go of the mouse with
  `CGAssociateMouseAndMouseCursorPosition` would be the obvious way, but it does nothing
  for an app in the background.
- **The tick** comes from the trackpad's own actuator. AppKit's haptic feedback only works
  for the app in front.
- **Rewind and fast-forward** go to an exact second. Most players do not know the "skip"
  command but all of them can be told where to go, and for that the present position is
  read through `osascript`, once per slide. Nothing about what is playing is read, only the
  numbers.
- **Browser tabs** are changed with the browser's own shortcut, sent to it alone. That is
  the one part that needs a permission.

## Dock position

macOS moves the Dock to whichever display the pointer presses against at the Dock
edge. With a laptop under an external monitor, that edge is the laptop's bottom,
exactly where the pointer lands when pushed down, and turning off "Displays have
separate Spaces" no longer stops it.

| Mode | What it does |
|---|---|
| **Off** | macOS's own behaviour |
| **Main display** | Pointer moves in a 10-point band along other displays' Dock edge never reach the Dock, so it stays on the main display |
| **On edge touch** | Touch the Dock edge of any display to bring the Dock there, no push needed |

Lithe never moves the pointer in any mode. Stretches of an edge that another display
continues past (the monitor's bottom above a laptop) count as doorways and are left
alone.

It works through a session-level event tap that only ever drops events. A first
attempt tapped at the HID level and warped the pointer back from the callback; the
warp waited on the window server while the window server waited on the tap, and
every display froze.

## Awake with the lid closed

macOS sleeps a closed MacBook unless it is on power with an external display.
Lithe's keep-awake can override that, on battery too, with
`pmset -a disablesleep 1`, entered through macOS's own administrator prompt.

The same prompt starts a small root watchdog, so turning it off never needs a second
password. The watchdog sets `disablesleep 0` again when:

- Lithe leaves a release file (on quit, `SIGTERM` or `SIGINT`),
- the Lithe process disappears (crash, force quit), or
- the battery falls below your threshold (10% by default), with a notification.

After a crash or restart, the next launch reads its state record and `pmset -g`, and
reverts only the setting Lithe itself turned on. While it is active the menu bar icon
carries a badge, and settings warn about heat in a closed bag. The rules and the
watchdog script are a tested model (`LidAwakePolicy`); the tests run the watchdog
against a fake `pmset`.

## Opening blocked sites

Some networks block sites by reading the server name (SNI) in the TLS handshake.
Lithe runs a local HTTP proxy and, only for the domains you list, writes that first
packet differently: byte chunks, a cut through the server name, TLS record
fragmentation, or a random cut. The bytes the server receives are identical.

- Everything you did not list passes through untouched, so the proxy can stay on and
  payment pages are unaffected.
- Rules turn it on by app, network or time of day.
- Rules can ask for DNS-over-HTTPS (Cloudflare and Google, addressed by IP), so the
  answer for a blocked name does not come from the resolver that is lying about it.
  If both fail, the system resolver is used.
- **Test** tries each address directly, then through Lithe, and reports what happened
  in one sentence.
- The engine is Lithe's own Swift code, with no bundled binary and no child process.
- The system proxy is restored when Lithe quits.

Sites blocked by IP address cannot be opened by any fragmentation; that needs a VPN.
If a site still fails, switch the method from **Standard** to **Alternative 1**
(random cut) or **Alternative 2** (TLS record fragmentation).

## Upkeep safety

- **Nothing is deleted.** Everything goes to the Trash (`FileManager.trashItem`), so
  Finder's *Put Back* undoes it.
- **One gate** (`Safety.swift`) decides what may be touched, and its tests exercise it.
- **Disk analysis** counts like `du`: allocated blocks, hard links once, symlinks not
  followed. A home folder of 1.01 million files and 180 GB takes about 13 seconds.
- **Uninstalling** matches leftovers by bundle ID, never by name.
- **Repairs**, each for one real symptom:

  | Job | When | Admin |
  |---|---|---|
  | Flush the DNS cache | A site moved servers but your Mac still goes to the old one | ✓ |
  | Repair the Open With list | Removed apps still in the menu, wrong file icons | |
  | Reset Quick Look | Space-bar preview shows an old version | |
  | Restart Finder and Dock | Stuck windows, icons that won't refresh | |
  | Rebuild the Spotlight index | Search finds nothing (takes hours) | ✓ |

- **Deliberately absent:** `purge` or any "free up RAM" button. macOS already manages
  memory; forcing it empty only makes the next access come from disk.

## Diagnostics

```bash
/Applications/Lithe.app/Contents/MacOS/Lithe --dump
```

Prints every connected display, its active mode, the cable signal, the DDC reading,
which route its brightness takes, and the full mode list with IOKit flags. It calls
out an active mode that is not the panel's native timing.

**Settings → Copy diagnostics** makes a shorter version for a bug report: no user name,
no path, no network name, no serial number, and only the start of a display's identifier.
**Report on GitHub** copies it and opens the form. Nothing is sent by Lithe itself.

```
MAG 274QF
  displayID   3
  uuid        A1B2C3D4-0000-0000-0000-000000000000
  active mode 2560 × 1440 (5120 × 2880 px)       180 Hz   [HiDPI,skylight-only,unverified] id=193
  native mode 2560 × 1440 (2560 × 1440 px)       180 Hz   [native] id=130
  link        10-bit YCbCr 4:2:2
  DDC         brightness 100% (100/100), contrast 75% (75/100)
```

The **Health** page shows the same picture inside the app, each problem with the
button that fixes it.

## Profiles

Stored as plain JSON in Lithe's folder under `~/Library/Application Support`, next
to the DPI rules, so they are easy to read, back up or move to another Mac.

A profile is keyed by **layout**: the sorted set of connected panel UUIDs. This is
the same key macOS uses for its own per-arrangement display settings, which is why
lid-open and lid-closed are two separate records, and why one can be right while the
other is wrong. A profile also holds where each display sits and which way it is turned,
and can carry brightness, the monitor's input, the audio output, the DPI mode and
keep-awake.

Modes are stored by geometry, never by `IODisplayModeID`: the window server
renumbers those after a reconfiguration, so a stored ID goes stale.

## Architecture

```
Lithe/
  App/         LitheApp · AppDelegate
  Core/        ScreenMode · ScreenInfo · CommandCatalog · Watchdog · Diagnostics · Shell
  Services/    ModeService       CoreGraphics enumeration and application
               SkyLightModes     the private mode list
               VirtualDisplayService  HiDPI through a mirrored virtual display
               DetachedDisplays  the built-in panel and monitors on and off
               DisplayRotator · ArrangementService  rotation, and staying in place
               LinkInfo          cable signal and framebuffer readings
               DisplayCenter     state, reconfiguration callback, auto-apply
               BrightnessService one scale per display: system, DDC or dimming
               SystemBrightness · Dimmer · XDRBoost · DDCService
               ScheduleService   brightness through the day
               MonitorService    inputs and speakers over DDC
               MonitorKeyService the keyboard's brightness and volume keys
               EventTap · AccessibilityAccess  the taps and their permission
               HUDService        the answer on screen
               AudioService · AppAudioMixer · MicLockService · HeadsetService
               ScrollService · MouseButtonService · DockLockService · WindowService
               TrackpadReader · TrackpadEdgeService  fingers along the trackpad's edges
               KeyboardLight · MediaControl · BrowserTabs  what an edge can change
               CaffeineService · LidAwakeService · PresentationMode · PowerTimer
               DiskService · NetworkTools · SystemTweaks · HealthService
               ProfileStore · AppSettings · HotkeyService · LaunchAtLogin
               SettingsTransfer · IssueReport · Launch
  Views/       the panel · the window · the command palette, one view per page
  Bridging/    IOAVService and CGS declarations

Packages/
  LitheUI      design language, strings, and the pure, tested models:
               BrightnessScale · PanelLayout · MicLockPolicy · MouseRules
               LidAwakePolicy · VirtualHiDPI · HeadsetMatching · CarryOver
               BrightnessSchedule · SunTimes · MonitorKey · MonitorInput
               ArrangementWatch · AccessPane · SettingsArchive
               EdgeSlide · EdgeTour · PlaybackPosition · TabKeys
  UpkeepKit    disk scan, cleaning, uninstalling, repairs
  NetworkKit   the DPI engine, as its own module
    Core/      Supervisor · Engine · SystemProxyController
    Proxy/     ProxyServer · ProxySession · UpstreamSocket · Fragmenter
               TLSClientHello · DoHResolver
    Watchers/  AppWatcher · NetworkWatcher · ScheduleWatcher
    Facade     `Bypass`, the only surface the app target may touch
```

There are three surfaces, and each thing lives in exactly one of them: the **panel**
for daily switches, the **window** for work you sit down to do, the **command
palette** for reaching anything by name.

Decision logic that can be wrong in interesting ways (the brightness scale, the mic
lock, mouse rules, the lid-awake watchdog, the panel layout) lives as pure models in
`LitheUI`, away from the system calls, so it can be tested without hardware.

The network engine is its own module with a single facade, so the proxy can be
reasoned about, and tested, without the rest of the app.

Every window server call goes through `Watchdog`.
`CGCompleteDisplayConfiguration` can block indefinitely during a reconfiguration,
which is exactly when Lithe is doing its work, and the menu bar must not freeze.

### Private API notes

- `CGSConfigureDisplayMode`'s first parameter is a `CGDisplayConfigRef` from
  `CGBeginDisplayConfiguration`, **not** a CGS connection ID. Passing a connection ID
  segfaults inside SkyLight, which dereferences it as the config object.
- `CGSGetDisplayModeDescriptionOfLength` expects a 212-byte (`0xD4`) struct. Offsets:
  mode number `0x00`, flags `0x04`, width `0x08`, height `0x0C`, depth `0x10`,
  refresh rate `0xBE` (`uint16`), density `0xD0` (`float`).
- SkyLight exists only inside the dyld shared cache, so `SLS*` symbols cannot be
  linked. They are resolved with `dlopen` + `dlsym` and degrade to "unavailable" if
  missing.
- `DCPAVServiceProxy` carries nothing about the monitor behind it. The display and its
  endpoint share only the output's name (`dispext0`): the display's comes from
  `IODisplayLocation` in `CoreDisplay_DisplayCreateInfoDictionary`, the endpoint's from
  its own registry path.
- `DisplayServicesAmbientLightCompensationEnabled` says whether automatic brightness is on.
- `SLSSetDisplayRotation` takes a display ID and whole degrees, and returns 0 when it
  took. `CGDisplayRotation` reads the result back.
- `MTRegisterContactFrameCallback` hands over an array of 96-byte records, one per finger:
  identifier at `0x10`, phase at `0x14` (3 and 4 are on the glass), position from 0 to 1 at
  `0x20` and `0x24`. `MTDeviceGetSensorSurfaceDimensions` gives hundredths of a millimetre.
- A `ScrollView` inside a `MenuBarExtra` window resolves to zero ideal height and
  silently swallows its content.

## Development

```bash
./build.sh            # Release build → dist/
./build.sh Debug

./scripts/check-design.sh   # do the views keep to the design scale

for p in Packages/*/; do (cd "$p" && swift test); done
```

The package tests run offline and cover the models (brightness, mic lock, mouse,
lid-awake, panel layout), the upkeep safety gates, and the proxy, fragmenting and DoH.

- The Xcode project is generated from `project.yml` by **xcodegen**; the version
  number lives only there (`MARKETING_VERSION`, and `CURRENT_PROJECT_VERSION`, the
  build number Sparkle compares).
- Strings live in `tr.lproj` and `en.lproj`; every key must exist in both.
- The visual language is a handful of rules at the top of `LitheDesign.swift`: colour
  says state rather than subject, spacing and type come from one scale, each kind of
  choice has one control. `scripts/check-design.sh` catches a view that steps outside
  the scale and runs in CI before the build.
- CI (`.github/workflows/ci.yml`) builds and runs the offline tests on every push.
- Local builds are signed ad hoc, and macOS ties the event tap permission to the
  signature, so every rebuild loses it until it is granted again. They also run
  without the hardened runtime, whose library validation would refuse the ad-hoc
  Sparkle.framework, and they never update themselves.

### Releasing

```bash
./release.sh 1.3.0
```

Bump both versions in `project.yml` first. The script signs (Sparkle's helpers
included), notarizes, staples and zips the app into `dist/`, and writes
`dist/appcast.xml` with the zip's EdDSA signature. It needs, once, a **Developer ID
Application** certificate, a notarization credential stored with
`xcrun notarytool store-credentials`, and a Sparkle key made with `generate_keys
--account lithe`; the steps are at the top of `release.sh`. It packs with `ditto`
rather than `zip`, which breaks the signature.

Upload the zip, its `.sha256` and `appcast.xml` to the GitHub release. Installed
copies read `releases/latest/download/appcast.xml` once a day; an optional
`release-notes/<version>.html` is what their update window shows.

## Not included

Virtual displays as extra screens (Lithe only uses one to reach HiDPI), colour
temperature, ICC profile switching, notch hiding, forcing the cable's colour format,
root-only DPI techniques (fake TTL, desync), and "free up RAM" style fake speed-ups.
