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
- Apple Music on the clock widget's second page: artwork, track, progress (tap to seek) and
  playback buttons. It comes to the front while music plays and steps back once playback stops.
- A web page widget showing any address you set, with logins kept between launches.
- Photo and video widgets (as many as you like): a photo, GIF or video filling the card on an
  endless loop, muted and paused while the Edge is off. Tap to pause or resume.
- A sleep widget: keeps the Mac and its displays awake for 1, 4, 8 or 24 hours (like
  `caffeinate -d`), and swiping up on it then tapping puts the Mac to sleep.
- A weather widget: current weather, the next hours and the coming days for a place you pick in
  Settings → Dashboard → Weather, in °C or °F. Behind it is the sky there as it is now: falling rain or
  snow, drifting clouds, fog, lightning, and the sun or moon for the time of day. No account or API key
  is needed.
- A Discord widget: shows when you're on a call with no setup.
  Linked to your own Discord application, it also shows the channel, who is in it and speaking,
  and controls Discord's mute, deafen and leave.
- Mac notifications on the Edge (optional): when a notification banner appears, the dashboard
  blurs and shows it large for about two seconds.
- Widgets in 1×1, 2×1, 1×2 and 2×2 sizes, several dashboard pages, widgets with their own pages,
  and a layout editor in Settings.
- 80 dashboard themes in eight families of ten (Essentials, Nature, Sky, Space, Technology,
  Futuristic, Materials and Abstract), 12 of them light. Each has its own background, widget and
  terminal colors and widget borders. Transparency is adjustable per theme and per widget, and 39 of
  the themes have a moving background.
- Any theme can stand on the sky as it is now over a place you choose, in place of its own background:
  it follows the sun, the moon and the weather through the day.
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

## Usage

The menu bar menu shows the Edge and touch status, switches between dashboard mode and regular
display mode, applies color presets and opens Settings.

- Moving a finger scrolls. Holding briefly and then moving drags. Holding still right-clicks.
- Swipe sideways on the dashboard to change pages. Widgets with dots at the bottom have their own
  pages; swipe on the widget or tap a dot.
- Settings → Dashboard → Widget layout: drag tiles to reorder them, click a tile to change its
  size, move it to another page or remove it. "Empty space" tiles can be used for gaps.
- Web page widget: set the address and zoom in Settings → Dashboard → Web page widget. "Open"
  shows the same page in a window on the main display, for signing in with a keyboard; the widget
  shares its cookies. Links that leave the page show a home button on the widget.
- Photo and video widgets: click the tile in the widget layout, then "Choose file…". The file is
  copied into `~/Library/Application Support/EdgeCompanion/Media`, so the original can be moved or
  deleted. Fill crops to the card; Fit shows the whole picture.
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

### Themes

Settings → Color → Dashboard theme changes the whole dashboard at once: background image or color,
card color, transparency, border and corners, text, the color of every reading, figures and the
terminal's colors. Pick a family, then one of its ten themes. It applies immediately and doesn't need
the Edge to be connected. Midnight (Essentials) is the default. Light themes also switch the web page
widget and notifications to their light appearance; a program in the terminal that assumes a dark
background needs its own light color scheme there.

Every theme frames the widgets in its own way: thin lines in Essentials, leaf-shaped corners, ice and
snow in Nature and Sky, instrument bezels, circuit pads and screws in Technology, neon and cut corners
in Futuristic, bevels, rivets, gold inlays and stitching in Materials. Frames never change a widget's
size.

The Transparency slider below the themes goes from solid to clear and is remembered for each theme;
Default returns to the theme's own value. To change one widget only, click it in the widget layout in
Settings → Dashboard; that value stays in every theme until you choose Same as theme. A card made
clearer than the theme's own puts a soft halo behind its text. The terminal stays solid until you change
the transparency, and a web page or the weather widget's sky covers its whole card.

The themes marked ▶ have a moving background instead of a still image: drifting clouds and mist, rain,
snow, a turning galaxy, signals on a circuit board, a grid rushing by. Moving backgrounds in the same place
turns them all off. They stand still with macOS's Reduce Motion or Low Power Mode on, behind a page filled
by a web page or a solid terminal, and while the dashboard is hidden or the Edge is asleep; on battery alone
they keep moving. They are drawn 15 to 30 times a second, depending on how fast they move. On an M4 the
drawing took 0.5–3.5% of one CPU core in a test window and, depending on the theme, 0.3–7% of the GPU
off screen. macOS's own work of putting them on the panel comes on top and isn't in these figures.

Settings → Color → Weather and time of day background puts the sky over a place behind the dashboard, in
every theme, in place of the theme's background. Dawn, daylight, dusk and night follow the sun there, with
the moon in its phase and the stars; clouds, rain, snow, fog and lightning follow the weather. The light
is updated every minute and the weather every 15 minutes, and new weather comes in over a few seconds. The
place is the one set for the weather widget, unless you choose another. Until the first forecast arrives,
or without internet, the sky is clear or keeps the last weather, and still follows the time. Cards, text
and colors stay the theme's, but the cards let more through than usual, as far as text stays readable; the
Transparency slider still has the last word. Behind light themes a day is as bright as outside, behind
dark ones it is held back. It moves and stands still by the same rules as the themes' moving backgrounds,
at 10 to 30 frames a second, and goes on following time and weather while it stands still.

The sky behind the weather widget looks the same in every theme. It moves and stands still by the same
rules, at 10 to 30 frames a second. Sky background in Settings → Dashboard → Weather turns it off, and the
widget stands on the theme's card again.

| Family | Themes (☀︎ = light, ▶ = moving) |
|---|---|
| Essentials | Midnight, Graphite, Daylight ☀︎, Slate, Navy, Onyx, Espresso, Burgundy, Porcelain ☀︎, Linen ☀︎ |
| Nature | Aurora ▶, Forest ▶, Ember, Ocean ▶, Glacier ☀︎, Canyon, Autumn ▶, Meadow ☀︎, Lagoon ▶, Lavender |
| Sky | Dawn, Azure ☀︎ ▶, Overcast ☀︎, Golden Hour, Dusk, Moonlight ▶, Starlight ▶, Storm ▶, Rain ▶, Snowfall ▶ |
| Space | Nebula ▶, Galaxy ▶, Eclipse ▶, Lunar, Mars, Saturn, Orbit ▶, Supernova ▶, Solar ▶, Deep Space |
| Technology | Circuit ▶, Blueprint, Oscilloscope ▶, Amber Terminal ▶, Data Center ▶, Fiber ▶, Silicon, Radar ▶, Network ▶, Binary ▶ |
| Futuristic | Synthwave ▶, Neon City ▶, Hologram ▶, Hyperspace ▶, Reactor ▶, Quantum ▶, Lattice ▶, Wireframe, Chrome ▶, Plasma ▶ |
| Materials | Marble ☀︎, Nero, Walnut, Birch ☀︎, Steel, Copper, Carbon Fiber, Velvet, Concrete, Malachite |
| Abstract | Silk ▶, Prism ▶, Mosaic, Papercut ☀︎, Bauhaus, Ink Wash ☀︎ ▶, Bloom ▶, Zen ☀︎, Origami, Halftone ▶ |

### Color

Settings → Color also writes the panel's RGB gains (VCP 0x16, 0x18 and 0x1A, under the User 1 preset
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
  for a place sends what you typed. While the widget or the weather background is on screen, the chosen
  place's coordinates are sent every 15 minutes. The Mac's own location is never read.
- Apple Music is read through its own notifications and AppleScript; macOS asks once for
  Automation permission.
- Connecting Claude Code rewrites `~/.claude/settings.json` after saving a timestamped backup next
  to it. Disconnect removes the entry.
- Without the Codex CLI, the newest Codex session log is read for its `rate_limits` record only.
- Settings are stored in user defaults and logs in `~/Library/Logs/EdgeCompanion`.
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

The theme families are in `Sources/EdgeCore/ThemeCatalog.swift`. Most themes are a short recipe of key
colors, from which `ThemeRecipe.swift` derives the rest; the tests check that text and colors have
enough contrast, also over the images. `ThemeFrames.swift` describes each theme's frame, and
`CardChrome.swift` draws it. The images (`Resources/Themes`) are drawn by the code in
`scripts/theme-backgrounds`. Widgets take every color from `Theme`, so they follow the selected theme.
The moving backgrounds are Metal shaders in `Resources/Themes/Live.metal`, one function per theme.
`LiveScene.swift` says which themes have one and compiles them when first needed, so building the app
doesn't take Xcode. The tests draw every scene at several moments and check the text over it.
The weather widget's sky is in `Weather.metal`, and `WeatherScene.swift` turns the weather, the sun's
height and the moon's phase at the place into what it draws. The sky behind the whole dashboard is in
`Sky.metal` and `SkyBackdrop.swift`, which also decides how clear each theme's cards are over it.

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
