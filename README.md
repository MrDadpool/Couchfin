<div align="center">
  <img alt="Couchfin" src="./Resources/CouchfinBranding/couchfin-logo.svg" width="128">

  <h1>Couchfin</h1>
  <img alt="iOS 27+" src="https://img.shields.io/badge/iOS-27+-F1A43C"/>
  <img alt="macOS 27+" src="https://img.shields.io/badge/macOS-27+-F1A43C"/>
  <img alt="tvOS on hold" src="https://img.shields.io/badge/tvOS-on%20hold-lightgrey"/>
  <a href="LICENSE.md"><img alt="License: MPL 2.0" src="https://img.shields.io/badge/license-MPL--2.0-161719"/></a>
</div>

<p align="center">
  <b>Couchfin</b> is a video player for iPhone, iPad and Mac. It plays from Jellyfin and Emby servers, WebDAV shares and files on your device.
</p>

Couchfin is a fork of [Swiftfin](https://github.com/jellyfin/Swiftfin). It is not affiliated with or endorsed by the Jellyfin project.

## Features

**Sources**

- Jellyfin and Emby servers, with several addresses per server and automatic switching between them (for example home and VPN)
- WebDAV network shares: browse folders and stream, with resume and watched state
- Files on your device: add files or whole folders and play them without signing in to a server
- Sidecar subtitles for device files and shares (`Movie.en.srt`, `Movie.eng.forced.srt`, `Movie.English.SDH.ass` and similar)

**Downloads (iPhone and iPad)**

- Download movies, episodes or seasons, as the original file or a smaller transcoded version
- Automatic download of next episodes
- Offline mode, with watch progress sent to the server when it is reachable again

**Playback**

- MPV and AVPlayer engines. See [Media Playback](Documentation/players.md) for formats and differences
- Audio picked by your Jellyfin preferred language, then your device languages
- Volume boost and a quality picker
- Lock screen, Control Center and AirPods controls
- Next-episode autoplay, including for device files

**Tracking (iPhone and Mac)**

- Lists for shows you are watching, want to watch, completed or dropped
- Season and episode progress, upcoming air dates and a notification when an episode airs
- Show data from [TVmaze](https://www.tvmaze.com)

**Design**

- Layouts for iPhone Duo, including half-folded playback with an optional reflection
- Theme presets and accent colors

## Platform status

| Platform | Minimum | Status |
| --- | --- | --- |
| iPhone and iPad | iOS 27 | Main platform |
| Mac | macOS 27 | Native app, in development |
| Apple TV | tvOS 26.1 | On hold. Does not build right now: the video player library has no tvOS version yet |

## Download

There is no public download yet. To try Couchfin, build it from source.

## Build from source

You need a Mac with Xcode 27.1 or later and [Homebrew](https://brew.sh).

1. Clone the repo and install the tools:

   ```sh
   git clone https://github.com/MrDadpool/Couchfin.git
   cd Couchfin
   brew bundle
   ```

2. To run on a real device, create `XcodeConfig/DevelopmentTeam.xcconfig` with your own team ID and bundle ID. Git ignores this file.

   ```
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   PRODUCT_BUNDLE_IDENTIFIER = com.example.couchfin
   ```

3. Open `Couchfin.xcodeproj` and trust the Swift macros if Xcode asks.
4. Pick the `Couchfin` scheme (iPhone and iPad) or `Couchfin macOS`, then run.

## Documentation

- [Media Playback](Documentation/players.md): player engines and supported formats
- [Library Support](Documentation/libraries.md): supported library types
- [Common Issues](Documentation/common_issues.md): troubleshooting
- [Video player source](Documentation/couchfin-player-source.md): rebuild and relink the player library

## Help

Report Couchfin bugs in [this repo's issues](https://github.com/MrDadpool/Couchfin/issues), not to Swiftfin or Jellyfin.

## Credits and license

Couchfin is built on [Swiftfin](https://github.com/jellyfin/Swiftfin) by Jellyfin & Jellyfin Contributors. Most of the app is their work.

- Couchfin and Swiftfin are licensed under the [Mozilla Public License 2.0](LICENSE.md). See [NOTICE.md](NOTICE.md).
- The video player library (mpv, FFmpeg and others) is licensed under LGPL-3.0. Its source is at [DadMadeAnApp/MPVUI](https://github.com/DadMadeAnApp/MPVUI/tree/0.11.0-lgpl.1).
- Show data from TVmaze is licensed under [CC BY-SA](https://www.tvmaze.com/api#licensing).
