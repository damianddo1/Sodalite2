<p align="center">
  <img src="Sodalite/Assets.xcassets/Logo.imageset/logo.png" alt="Nexus" width="140">
</p>

<h1 align="center">Nexus</h1>

<p align="center">
  A <a href="https://jellyfin.org">Jellyfin</a> player for Apple TV, iPhone and iPad.<br>
  <b>Nexus is a modified version of <a href="https://github.com/superuser404notfound/Sodalite">Sodalite</a>.</b>
</p>

## What it is

Nexus plays the movies and shows on your own Jellyfin server. It comes with no content, so you need a server to use it. If you also run [Seerr](https://github.com/seerr-team/seerr), you can request missing titles from inside the app.

Nexus is built on Sodalite by Vincent Herbst and plays video with [AetherEngine](https://github.com/superuser404notfound/AetherEngine) by the same developer. Most of what the app can do comes from those two projects. Nexus is a separate project: Sodalite's developer doesn't make or support it, so please don't send questions or bug reports about Nexus there.

## What Nexus adds

**Apple TV, iPhone and iPad**

- A new look for Home, Library, title pages, Search and Settings. The artwork sets the light on the page.
- Requests from title pages and from the menu you get by holding a card.
- A season's coming episodes, each with its date and the days left.
- An option to play foreign titles in their original language instead of a dub.
- All accent colors and backgrounds open to everyone. There are no in-app purchases.

**Apple TV**

- A new player with a slim playback bar, its own menus and a next episode screen.
- 10-second skips that start the moment you press.
- Moving through a movie by circling your thumb around the remote's ring, with a sensitivity setting.

**iPhone and iPad**

- Their own Home, Discover, Library, Search, title pages, Settings and player, made for touch.
- Layouts for a folding iPhone, open and closed.
- Picture in picture, and bars for volume and brightness in the player.

**iPad**

- Its own sizes for every page, upright, sideways and in windows of any size.
- Keyboard shortcuts for the player, the tabs and Search, and pointer effects on buttons and cards.

**With a discovery service**

Nexus can also show recommendation rows, Help Me Pick, a Watchlist, and Letterboxd and Metacritic scores. These come from a separate service on your home server, which isn't part of this repository. Without it they stay hidden, and Discover shows Seerr's catalog instead.

## What comes from Sodalite

- Direct play of most video formats, with HDR10, HDR10+, Dolby Vision, HLG and Dolby Atmos
- Subtitles in all common formats, drawn on the device
- Several servers and profiles, and parental controls with a PIN
- Live TV, recordings and music
- Offline downloads on iPhone and iPad

[Sodalite's README](https://github.com/superuser404notfound/Sodalite#readme) describes these in detail. Some things differ here: iCloud Sync and Trakt are turned off in Nexus, and some newer texts are only in English.

## What you need

| | |
| --- | --- |
| Apple TV | tvOS 26 or later |
| iPhone | iOS 26 or later |
| iPad | iPadOS 26 or later |
| Jellyfin server | 10.9 or later recommended |
| Seerr (optional) | 2.0 or later |

The project also builds for Mac. That version still mostly uses Sodalite's layout.

## Build it

You need a Mac with Xcode 27 and an Apple Account added to Xcode.

1. Clone this repository and open its folder in Terminal.

2. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen):

   ```bash
   brew install xcodegen
   ```

3. Create the file `SupportingFiles/Signing.local.xcconfig` with your own team ID. Git ignores this file.

   ```
   DEVELOPMENT_TEAM = <your team ID>
   ```

4. Choose your own app ID. Replace `com.damianddo.nexus` with it everywhere in `project.yml`, `SupportingFiles`, `Sodalite` and `SodaliteTopShelf`. The app group and the keychain group contain it too, so all of them have to match.

5. Generate the project and open it:

   ```bash
   Scripts/generate-project.sh
   ```

   ```bash
   open Sodalite.xcodeproj
   ```

6. Pick the scheme `Sodalite-tvOS` (Apple TV) or `Sodalite-iOS` (iPhone and iPad) and your device, then run. Xcode downloads the packages by itself.

Good to know:

- The project, its folders and its schemes are still called Sodalite. Only the app itself is called Nexus.
- `project.yml` is the source of the Xcode project. Change settings there and run `Scripts/generate-project.sh` again.
- Nexus uses a modified copy of AetherEngine 7.75.0 with two playback fixes: one for files that store their sound far from the picture, and one for jumps when a video is decoded in software. `project.yml` names the copy and the exact version.

## Privacy

Nexus has no ads, analytics or tracking. It talks to the servers you enter. It can also contact TMDB for artwork and YouTube for trailers on iPhone, iPad and Mac. The [privacy policy](PRIVACY.md) lists what it stores and sends.

## Credits

- **[Sodalite](https://github.com/superuser404notfound/Sodalite)** by Vincent Herbst: the app Nexus is based on
- **[AetherEngine](https://github.com/superuser404notfound/AetherEngine)** by Vincent Herbst: the video engine
- [Jellyfin](https://github.com/jellyfin/jellyfin) and [Seerr](https://github.com/seerr-team/seerr): the servers Nexus works with
- FFmpeg and the other components listed in the app under Settings → About → Open Source Licenses

This product uses the TMDB API but is not endorsed or certified by TMDB. Nexus isn't affiliated with Jellyfin, Seerr, Trakt, Letterboxd or Metacritic.

## License

Nexus is under the same license as Sodalite: the [GNU General Public License, version 3, with an Apple Store / DRM exception](LICENSE). Sodalite is copyright © 2026 Vincent Herbst. Nexus has been modified from it since December 2026; the commit history shows every change. You may use, study, change and share Nexus, but if you distribute a changed version, you must share its source code under the same license.

AetherEngine is under the LGPL-3.0 with the same exception.
