# Couchfin video player: source, rebuild and relink

Couchfin plays video with libmpv. It is shipped as a separate dynamic framework,
`Libmpv.framework`, inside the app. It is built from mpv, FFmpeg and the libraries listed in
the app under About → Open Source Licenses.

## License

The player library as a whole is licensed under the GNU Lesser General Public License,
version 3 (LGPL-3.0):

- mpv and FFmpeg are LGPL-2.1-or-later. Couchfin's build turns off every GPL part of both
  (mpv `-Dgpl=false`, FFmpeg without `--enable-gpl` or `--enable-version3`).
- The AVFoundation video and audio output patches (from MPVKit at
  `b8b922ec74b84ac3a496e29e226a3a3e91491045`, by Plezy and Alex Kim) and the MoltenVK patch
  for mpv (cxfksword, mpvkit) are LGPL-3.0. With them, the combined library is LGPL-3.0.
- The other libraries keep their own licenses (ISC, MIT, BSD, Zlib, Apache-2.0, FTL,
  LGPL-2.1, MPL-1.1). Each one is listed with its full license text in the app.

The rest of Couchfin is licensed under the Mozilla Public License 2.0 (see `LICENSE.md`).

## Source code

- Player library build (recipe, patches, pinned source revisions):
  https://github.com/DadMadeAnApp/MPVUI, tag `0.11.0-lgpl.1` (branch `lgpl`).
  `Build/Inputs.lock.json` lists every source revision and patch with its checksum.
- Built framework used by this version of Couchfin:
  https://github.com/DadMadeAnApp/MPVUI/releases/tag/0.11.0-lgpl.1
- Couchfin (the application that uses the library): https://github.com/MrDadpool/Couchfin

## Rebuild the player library

On a Mac with Xcode and Homebrew. The clone path must not contain spaces.

```sh
git clone https://github.com/DadMadeAnApp/MPVUI.git ~/Developer/MPVUI-build
cd ~/Developer/MPVUI-build
git checkout 0.11.0-lgpl.1
brew bundle
set -o pipefail
just setup
just build -- --slices ios,isimulator,macos --arch arm64
```

Make your changes to the sources or patches before `just build`. The result is
`Libmpv.xcframework` (see the build output for its path).

## Relink Couchfin with your library

1. Clone Couchfin and open `Couchfin.xcodeproj` in Xcode.
2. In `Vendor/MPVUI/Package.swift`, replace the remote `Libmpv-LGPL` binary target with a
   local one that points at your build:

   ```swift
   .binaryTarget(name: "Libmpv-LGPL", path: "Libmpv.xcframework"),
   ```

   and copy your `Libmpv.xcframework` into `Vendor/MPVUI/`.
3. Keep the library's public interface (`libmpv` client API, `Libmpv` module name) the same as the
   original, so Couchfin builds against it unchanged.
4. Choose your own team and bundle identifier under Signing & Capabilities, then build and run
   on your device.
