<div align="center">

# EdgeCompanion

An all-in-one macOS app for the Corsair XENEON EDGE.

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-555555)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**English** · [한국어](README.ko.md)

<img src="docs/dashboard.png" alt="EdgeCompanion dashboard on a XENEON EDGE: terminal, clock, temperatures, memory, launcher, CPU, Claude Code and Codex usage, audio output and system info" width="100%">

</div>

Corsair's iCUE doesn't support the XENEON EDGE on macOS. Touches land on the wrong display and
the panel settings can't be changed. EdgeCompanion handles both, and can turn the Edge into a
dashboard. It is an unofficial project and not affiliated with Corsair.

## Features

- Touch input mapped to the Edge. Supports tap, double tap, scrolling with momentum, hold then
  drag, and long press for right-click. Touching the dashboard doesn't move the mouse cursor.
- Dashboard widgets: clock, CPU per core, GPU, memory, network and disk, temperatures, power and
  Bluetooth device batteries, Claude Code and Codex usage limits, volume and output device,
  timer (±1 minute), app launcher, system info, and a full-height terminal widget.
- A clock widget in four styles (digital, analog, flip tiles and binary), 12- or 24-hour, with or
  without seconds and the date. It can add up to four world clocks, the week number, day of the
  year, time zone, current weather, sunrise and sunset, and the moon phase, as many as fit its
  size. The analog style has eight dials: classic, minimal, railway, Roman, pilot, diver, sunburst
  and rings. Set in Settings → Dashboard → Clock widget.
- Apple Music on the clock widget's second page: artwork, track, progress (tap to seek) and
  playback buttons. It comes to the front while music plays and steps back once playback stops.
- A calendar widget: what's coming up in the next two weeks and a month with each day's events,
  from the accounts in the Mac's Calendar app (iCloud, Google, Exchange and others). Tap a day for
  its events, tap an event to open Calendar. Calendars can be left out in Settings → Dashboard →
  Calendar widget.
- A Spotify widget: artwork (tap to open Spotify), track, progress (tap to seek), playback
  buttons and volume (a slider you can drag or tap; − / + on a compact 1×1), read from the
  Spotify desktop app. It never launches Spotify on its own.
- A web page widget showing any address you set, with logins kept between launches.
- Photo and video widgets (as many as you like): a photo, GIF or video filling the card on an
  endless loop, muted and paused while the Edge is off. Tap to pause or resume. Or an album or
  folder from Apple Photos, iCloud photos and shared albums included, as a slideshow; tap for the
  next photo.
- A sleep widget: keeps the Mac and its displays awake for 1, 4, 8 or 24 hours (like
  `caffeinate -d`), and swiping up on it then tapping puts the Mac to sleep.
- A weather widget: current weather, the next hours and the coming days for a place you pick in
  Settings → Dashboard → Weather, in °C or °F. No account or API key is needed.
- A Discord widget: shows when you're on a call with no setup.
  Linked to your own Discord application, it also shows the channel, who is in it and speaking,
  and controls Discord's mute, deafen and leave.
- Mac notifications on the Edge (optional): when a notification banner appears, the dashboard
  blurs and shows it large for about two seconds.
- Widgets in 1×1, 2×1, 1×2 and 2×2 sizes, several dashboard pages, widgets with their own pages,
  and a layout editor in Settings.
- Panel white balance over DDC/CI. The values are stored in the panel, so they stay after the
  app quits. The D65 preset corrects the bluish factory white.
- In dashboard mode the mouse pointer can't enter the Edge (hold <kbd>Option</kbd> to let it in),
  the Dock stays off it, and other windows that end up there are moved to the main display.
- The panel is recognized by its serial number; settings are applied again after reconnecting
  or waking from sleep.
- Uses about 1–2% of one CPU core while the dashboard is visible, and stops sampling while the
  Edge is asleep or unplugged.
- English and Korean UI.

## Widgets

<p align="center">
  <img src="docs/widgets.png" alt="Dashboard widgets: clock, temperatures, memory, launcher, CPU, Claude Code and Codex usage, volume, system info, power, network, a looping video, GPU, Discord on a call, the sleep widget and the timer" width="100%">
</p>

## In use

<p align="center">
  <img src="docs/setup.jpg" alt="A XENEON EDGE below a monitor, running the EdgeCompanion dashboard" width="85%">
</p>

## Requirements

- Apple Silicon Mac with macOS 14 or later (tested on macOS 26, MacBook Air M5 15-inch)
- XENEON EDGE connected over USB-C (DisplayPort Alt Mode) for DDC/CI
- Xcode or the Command Line Tools (Swift 6)

## Install

There are no prebuilt releases yet. Build it from source:

```sh
git clone https://github.com/Seol-JY/xeneon-edge-companion.git
cd xeneon-edge-companion
scripts/make-cert.sh            # once: creates a local self-signed code-signing certificate
scripts/build-app.sh --install  # builds, copies to ~/Applications and launches
```

macOS ties privacy permissions to the code signature. With the local certificate they survive
rebuilds; with ad-hoc signing they have to be granted again after every build. To use another
certificate, set `SIGN_ID` or write its name to `.signing-identity`. Set `BUNDLE_ID` to build
under your own bundle identifier.

Permissions requested on first launch:

| Permission | Used for |
|---|---|
| Input Monitoring | Reading the touch controller |
| Accessibility | Touching other apps' windows, the pointer guard, moving windows |
| Automation (Music) | Artwork, position and playback buttons for Apple Music. Asked the first time music plays; without it the track still shows |
| Calendars | The calendar widget's events. Asked when you tap Allow on the widget or in Settings; without it the month still shows |
| Automation (Spotify) | Artwork, position, playback buttons and volume for the Spotify widget. Asked the first time the widget sees Spotify running; without it the track still shows after the next change |
| Photos | Media widgets showing a Photos album. Asked the first time you click "Photos album…" |

## Usage

The menu bar menu shows the Edge and touch status, switches between dashboard mode and regular
display mode, applies color presets and opens Settings.

- Moving a finger scrolls. Holding briefly and then moving drags. Holding still right-clicks.
- Swipe sideways on the dashboard to change pages. Widgets with dots at the bottom have their own
  pages; swipe on the widget or tap a dot.
- Settings → Dashboard → Widget layout: drag tiles to reorder them, click a tile to change its
  size, move it to another page or remove it. "Empty space" tiles can be used for gaps.
- Drag a page's tab above the layout to change the order of the pages. The Edge keeps showing the page
  it is on.
- Web page widget: set the address and zoom in Settings → Dashboard → Web page widget. "Open"
  shows the same page in a window on the main display, for signing in with a keyboard; the widget
  shares its cookies. Links that leave the page show a home button on the widget.
- Photo and video widgets: click the tile in the widget layout, then "Choose file…". The file is
  copied into `~/Library/Application Support/EdgeCompanion/Media`, so the original can be moved or
  deleted. Fill crops to the card; Fit shows the whole picture.
  "Photos album…" picks an album, a folder (all the albums in it) or a shared album instead, with
  how often the photo changes and shuffle. The file the widget had is kept, and "Back to file"
  shows it again. It shows still photos only, and picks up changes to the
  album after about five minutes, when the photo next changes. macOS gives apps only the system photo library: to use another
  `.photoslibrary`, open it in Photos and choose Settings → General → Use as System Photo Library.
  For iCloud photos, turn on iCloud Photos (and Shared Albums) in Photos → Settings → iCloud.
- Discord widget: works as is. To see members, open Settings → Dashboard → Discord → How to link.
  Discord only opens voice data to an application's own testers, so each user creates an
  application on the developer portal, adds `http://localhost` to its OAuth2 redirects, pastes its
  Client ID and Client Secret, and approves the prompt in Discord. Once linked, the second widget
  page shows and changes Discord’s microphone and output devices.
- Terminal widget: add one from the layout editor and move it between pages like other widgets. Its height fills both rows; adjust its width and font in Settings → Dashboard → Terminal. The session stays alive when switching pages.
- Notifications on the Edge: turn on Settings → Dashboard → Notifications. Only banners macOS
  actually shows are picked up, so Focus, apps with banners off and the "Show previews" setting
  all apply as they do on the Mac.
- If tmux is installed, the terminal runs in its own tmux server and keeps running when the app
  restarts. Attach from another terminal with `tmux -L edge attach -t edge`.

### Claude Code and Codex usage

The usage widget shows the 5-hour and weekly limits of both tools. It does not read any login
tokens.

- Claude Code 2.1.80 and later pass rate-limit data to the configured status line command.
  Settings → Dashboard → Usage limits → Connect registers EdgeCompanion as that command. It backs
  up `~/.claude/settings.json` first and won't replace an existing status line. Only the
  percentages and reset times are stored. Claude Code's status line then shows `5h 12% · 7d 30%`.
- For Codex, the app asks the Codex CLI's `app-server` (`account/rateLimits/read`); the CLI makes
  the authenticated request itself. Without the CLI, the last session log is used.

Anthropic's terms don't allow using a Claude subscription's OAuth token in other apps, which is
why the status line is used instead.

### Color

Settings → Color writes the panel's RGB gains (VCP 0x16, 0x18 and 0x1A, under the User 1 preset
set with 0x14). No other VCP codes are written, including input select, power and factory reset,
which could turn off a panel that has no buttons. Brightness is left to tools such as
MonitorControl.

## Privacy and security

- Network requests are made only by features you turn on: the web page widget loads its page,
  and for Apple Music tracks without artwork the track's title and artist are sent to Apple's
  iTunes Search API to find the cover. The Codex CLI makes its own request when the usage widget
  is shown. A linked Discord widget exchanges its token with discord.com and loads avatars from
  Discord's CDN.
- Discord is read over the desktop client's local RPC socket; the Client Secret and tokens are
  kept in the login keychain. Without a link, only Core Audio's list of which apps use the
  microphone is checked.
- Notification banners are read with the Accessibility permission, only as they appear on screen.
  Their contents stay on this Mac.
- The weather widget uses [Open-Meteo](https://open-meteo.com/) (data under CC BY 4.0). Searching
  for a place sends what you typed. While the widget, or a clock showing the weather, is on
  screen, the chosen place's coordinates are sent every 15 minutes. The Mac's own location is
  never read.
- Apple Music is read through its own notifications and AppleScript; macOS asks once for
  Automation permission.
- Calendar events are read through Apple's EventKit, only while the calendar widget is on screen.
  They stay on this Mac and are never changed.
- Spotify is read the same way, through the desktop app's notifications and AppleScript, only
  while it is running. Volume uses Spotify's sound volume (0–100) and never launches the app.
  Covers load from Spotify's image CDN; without Automation the cover is looked up on Spotify's
  public oEmbed page for the track. The Spotify Web API isn't used.
- Connecting Claude Code rewrites `~/.claude/settings.json` after saving a timestamped backup next
  to it. Disconnect removes the entry.
- Without the Codex CLI, the newest Codex session log is read for its `rate_limits` record only.
- Settings are stored in user defaults and logs in `~/Library/Logs/EdgeCompanion`.
- Photos albums are read through Apple's PhotoKit only for widgets you give an album, and nothing
  in the library is changed. macOS downloads photos that are only in iCloud as they come up. Only
  the album's identifier and name are saved.
- The app isn't sandboxed, because SMC sensors, DDC and the touch controller need direct hardware
  access.
- Some features use private macOS APIs (DDC through `IOAVService`, hiding the cursor from the
  background). They are optional, and the app keeps working if they fail.

## FAQ

<details>
<summary><b>Does multi-touch work?</b></summary>

No. The panel firmware enables multi-touch only for Windows and reports a single contact on
macOS, so all gestures use one finger.
</details>

<details>
<summary><b>Touch status says another app is using the controller.</b></summary>

Only one app can open the touch controller at a time. Quit other XENEON EDGE touch drivers.
</details>

<details>
<summary><b>Where are the logs?</b></summary>

In `~/Library/Logs/EdgeCompanion/EdgeCompanion.log`, and in Settings → Diagnostics.
</details>

## Development

```
Sources/EdgeCore        Logic with unit tests: touch reports, gestures, mapping, DDC packets, pointer and grid geometry
Sources/EdgeCompanion   The app: display, color, touch, pointer guard, dashboard, telemetry, usage, settings
Tests/EdgeCoreTests     Unit tests (swift-testing)
scripts/                Build, signing and test scripts
```

```sh
scripts/test.sh                                   # unit tests
```

## Acknowledgements

Parts of the code and approach come from [exelban/stats](https://github.com/exelban/stats),
[vladkens/macmon](https://github.com/vladkens/macmon),
[MonitorControl](https://github.com/MonitorControl/MonitorControl),
[DockAnchor](https://github.com/bwya77/DockAnchor) and
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm). The touch protocol details come from the
community XENEON EDGE driver projects. The terminal font is
[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) with
[Nerd Fonts](https://github.com/ryanoasis/nerd-fonts) icons, and dashboard text is set in
[Pretendard](https://github.com/orioncactus/pretendard). See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Feedback

Bug reports and suggestions are welcome in [Issues](../../issues). Please include your macOS
version and the log from Settings → Diagnostics. If you find the project useful, a star helps
other XENEON EDGE owners find it.

## Disclaimer

This software is provided as is, without warranty of any kind. It writes settings to the display
over DDC/CI, takes over the touch controller, posts input events and uses private macOS APIs. Use
it at your own risk. The authors are not responsible for any damage, data loss, hardware problems
or other issues that result from using it.

## License

[MIT](LICENSE). CORSAIR and XENEON are trademarks of their owner and are used here only to name
the hardware.
