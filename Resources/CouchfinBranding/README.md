# Couchfin branding

These three SVGs are the masters for every Couchfin icon and logo. They are placeholders until final artwork is ready.

| File | Used for |
| --- | --- |
| `couchfin-glyph.svg` | iOS app icon glyph, tvOS icon front layer, Top Shelf centre mark |
| `couchfin-background.svg` | tvOS icon back layer, Top Shelf background |
| `couchfin-logo.svg` | In-app logo (About, Settings, user select, tvOS sign-in) and iOS launch image |

Each SVG needs a `viewBox`. The glyph should be square with a transparent background.

## Regenerate

```sh
brew install librsvg   # once
python3 Tools/Couchfin/render_branding.py
```

The script writes:

- `Swiftfin/Resources/AppIcons/AppIcon-couchfin.icon` (Icon Composer bundle; background gradient set in the script)
- `Shared/Couchfin/CouchfinBranding.xcassets/couchfin-logo.imageset/couchfin-logo.svg`
- tvOS `App Icon & Top Shelf Image.brandassets` PNGs at their existing sizes

Open `AppIcon-couchfin.icon` in Icon Composer to tune Liquid Glass layers after replacing the glyph.
