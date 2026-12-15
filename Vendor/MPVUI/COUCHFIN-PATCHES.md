# Couchfin patches to MPVUI

Vendored from https://github.com/LePips/MPVUI at 0.11.0 (07a68c789fc33c33f1a1d8e8d090467594b7e859).
Only `Sources/`, `Package.swift`, `LICENSE` and `README.md` are copied. The mpv binary
(`Libmpv.xcframework`) is downloaded by URL and checksum from Couchfin's LGPL build:
https://github.com/DadMadeAnApp/MPVUI/releases (branch `lgpl`; no GPL parts, FFmpeg LGPL 2.1, Apple TLS).
Keep the binary target named `Libmpv-LGPL` when updating.

When updating MPVUI, copy the new release over this folder and re-apply:

1. `Package.swift`: remove both `.testTarget` entries (the `Tests/` folder is not vendored).
2. `Package.swift`: add the `_MPVUIMirroring` target (path `Sources/_MPVUIMirroring`, public headers
   `include`, links AVFoundation), add it to the `MPVUI` target's dependencies, and add
   `"_MPVUIMirroring"` to that target's `exclude` list.
3. Keep `Sources/_MPVUIMirroring/` (Couchfin's own files, not in upstream).
4. `Sources/Player/MPVPlayer.swift`: `import _MPVUIMirroring`; in `sampleBufferDisplayLayer`, create a
   `MPVMirroringDisplayLayer` instead of an `AVSampleBufferDisplayLayer`; add public
   `setVideoMirror(_:)` just above `sampleBufferOSDLayer`.

Why: the iPhone Duo tabletop reflection shows a mirrored copy of the video below the fold. It must
stay frame-locked with the picture. mpv (`vo=avfoundation`) sends frames through the display layer's
`sampleBufferRenderer`; `MPVMirroringDisplayLayer` returns a proxy renderer that passes every frame,
flush and timebase on to a second layer too. Copying the video layer itself (replicator layers)
blanks the original on device, and sampled stills (an earlier patch, removed) lagged behind.
