# Couchfin branding

These three SVGs are the masters for every Couchfin icon and logo. The mark combines a cinema seat with a negative-space play symbol. Amber is the brand accent; charcoal keeps the silhouette legible at small sizes.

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

- `Couchfin/Resources/AppIcons/AppIcon-couchfin.icon` (Icon Composer bundle; background gradient set in the script)
- `Shared/Couchfin/CouchfinBranding.xcassets/couchfin-logo.imageset/couchfin-logo.svg`
- tvOS `App Icon & Top Shelf Image.brandassets` PNGs at their existing sizes

Open `AppIcon-couchfin.icon` in Icon Composer to tune Liquid Glass layers when tuning platform rendering.

## Launch artwork

`Shared/Couchfin/CouchfinBranding.xcassets/couchfin-cinema.imageset/cinema.png` is original decorative artwork generated with the built-in image generation tool on 2026-12-04. It is not a catalog of playable titles. No text is baked into the image; live SwiftUI labels and controls stay accessible.

Prompt: Create a polished cinematic editorial montage used as the full-bleed welcome artwork for Couchfin, a personal movie library app. Portrait 1024x1536 composition. Three adjacent overlapping cinema frames with slight angles: burnt-orange desert canyon and solitary traveler; dominant lone astronaut looking toward an eclipsed planet above dark mountains; rain-soaked midnight city with warm amber marquee reflections and a distant silhouette. Photographic film stills, tactile grain, charcoal shadows, warm gold highlights, restrained cool slate. Images fill the top 80 percent and fall into nearly black shadow at bottom for live title overlay. Subjects visible in center crop. No text, logos, titles, UI, watermarks, or rounded outside corners.
