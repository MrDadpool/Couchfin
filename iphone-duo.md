# iPhone Duo: default design and build rules

Every iOS app supports iPhone Duo by default. Apply these from the first screen, not as a retrofit.
Sources (fetched 2026-10-21):
- HIG: https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo
- Docs: https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo
- Prepare: https://developer.apple.com/iphone-duo/prepare/
Re-verify against those pages if this file is older than about 3 months.

## The device
- Two displays. Outer (closed): wider and shorter than other iPhones, compact width. Inner (open): regular width.
- Center hinge. Poses: closed, fully open, partially folded like a book, on a surface, standing on edge. Inner display supports Split View multitasking.
- Outer camera sits in a corner, always visible, aligned with side controls. Expands into the Dynamic Island for Live Activities.
- Outer display, and inner display in landscape: toolbars, tab bars, nav controls, status bar, and Dynamic Island sit **vertically on the side**. Inner display in portrait keeps normal horizontal bars.

## SDK
- iOS 26 SDK or earlier: app runs letterboxed in the center when open.
- iOS 27 SDK: fills most of the inner display, avoids the status bar on the right edge.
- **iOS 27.1 SDK or later: target this.** Full display, bars go vertical below the status bar. Before shipping a 27.1 build, confirm content adapts to vertical bars.

## Layout rules
- [ ] Build to resize. Size classes, layout margins, safe area insets. No fixed widths, no display-specific dependencies.
- [ ] Size from the view, window, or scene, never the screen. No `UIScreen.main` (use `view.bounds` / `window.bounds`; SwiftUI `GeometryReader` or `onGeometryChange`).
- [ ] Re-read size on every change. Size-dependent layout in `layoutSubviews` / `viewDidLayoutSubviews`; size-change work in `viewWillTransition(to:with:)`. A fold resizes the app mid-session.
- [ ] Scale from `traitCollection.displayScale` / `@Environment(\.displayScale)`.
- [ ] Windows from `UIWindow(windowScene:)`, never `UIWindow(frame: UIScreen.main.bounds)`. Do not store a `UIScreen`; use `view.window?.windowScene?.screen`.
- [ ] No layout from orientation: drop `UIDevice.current.orientation`, `statusBarOrientation`, `interfaceOrientation` (incl. `effectiveGeometry.interfaceOrientation`). Compare width vs height of available space instead: `view.bounds` in a view controller, `superview.bounds` in a view, `GeometryReader` size in SwiftUI.
- [ ] No layout from idiom: no `userInterfaceIdiom == .phone/.pad` branches. Regular width is not "iPad"; iPhone is not always compact.
- [ ] No hard-coded device sizes (`bounds.height == 844` etc.).
- [ ] Full-bleed media (`.scaleAspectFill`, `.aspectRatio(contentMode: .fill)`): pick fill vs fit from size class or aspect ratio, or set a focal point.
- [ ] UIKit: Auto Layout, automatic trait tracking for `horizontalSizeClass` / `verticalSizeClass`.
- [ ] Same functionality and state on both displays and every pose. Optionally show one extra hierarchy level on the inner display (list + detail side by side, like Mail).
- [ ] Do not redesign per pose. Let the existing layout expand. Favor small adjustments over rearrangement when folding.

## Containers (prefer system ones)
- [ ] Navigation: `NavigationStack` / `NavigationSplitView` / `TabView` (UIKit: navigation controller, `UISplitViewController`). Split views collapse to one pane on the outer display and adapt to the fold automatically.
- [ ] Two-pane content inside a screen: `ArrangementView` (UIKit `UIArrangementViewController`).
  - `.split`: side by side when wider than tall, stacked when taller. Replaces HStack/VStack pairs. Limit axes with `.split.axes(.horizontal)`.
  - `.overlay`: primary over secondary; when partially folded they take each side. Replaces ZStack pairs.
  - Keep navigation containers **outside** arrangement views.
- [ ] Grids: even column count so content divides at the fold.
- [ ] Custom views: keep important content out of reserved regions (outer camera, inner camera when active, folding region) with `ReservedRegion` (UIKit `UIView.ReservedRegion`). Alerts, menus, sheets move for the fold automatically.

## Bars and toolbars (vertical side bars)
- [ ] Use container-provided bars: SwiftUI `.toolbar(content:)` on a `NavigationStack`/`NavigationSplitView`; UIKit items on a view controller inside a navigation controller. Custom `UIToolbar` / `UINavigationBar` / `UITabBar` will not go vertical.
- [ ] Do not override default bar placement.
- [ ] Order: top of the vertical axis = primary nav (Back/Close), then prominent action (Done). Done: `topBarPinnedTrailing` (UIKit `pinnedTrailingGroup`). Custom Back/Close: `ToolbarItem(placement: .cancellationAction)` (UIKit `leadingItemGroups`).
- [ ] Use semantic `ToolbarItemPlacement` and `ToolbarItemGroup` (UIKit `UIBarButtonItemGroup`). No manual fixed spacing.
- [ ] Every non-text item has **both a title and an SF Symbol** (`Label`). Title-only or custom-view items never go vertical. Keep text-only buttons to a minimum.
- [ ] Overflow priority: `visibilityPriority(_:)` (UIKit `visibilityPriority`). Items overflow bottom to top by default. Keep frequent actions and badged items visible longest.
- [ ] Own overflow menu? Move it into the system one: `ToolbarOverflowMenu` (UIKit `additionalOverflowItems`). Ellipsis symbol only for overflow.
- [ ] Tight space: navigation-focused screens keep the tab bar (default); task-focused screens minimize the tab bar to keep toolbar actions: `ToolbarVerticalCompressionBehavior` (UIKit `UIVerticalBarCompressionBehavior`).
- [ ] Opt items out of vertical layouts with `axisBehavior(_:)` when needed.
- [ ] Controls that belong to a non-trailing pane stay with that pane.
- [ ] Content is asymmetric: rely on safe areas so side bars (including the opposite edge in Split View) never cover content.
- [ ] Custom views that must know: `toolbarVerticalEdge` environment value (UIKit `verticalBarEdge` trait).
- [ ] Hero/background image extends under the vertical bar: `backgroundExtensionEffect()` (UIKit `UIBackgroundExtensionView`).
- [ ] Immersive non-scrolling screens may span full width if nothing hits the Dynamic Island or status bar.
- [ ] Sheets: outer display bars go vertical by default; disable with `toolbarVerticalBehavior(_:)` (UIKit `preferredVerticalBarBehavior`). Inner display: placement via `presentationPlacement(_:)` (UIKit `preferredPlacement`); trailing placement = vertical bar. Inspectors stay horizontal.

## Games
- [ ] Playable in every pose. Orientation lock allowed, but fill the screen. Prefer changing aspect ratio over letterbox/pillarbox; if unavoidable, fill padding with artwork. Keep text and control sizes consistent.

## Test
1. Run Apple's `app-resizability` skill (installed for Claude Code and Codex from `~/.local/share/xcode-skills`; in Xcode 27.1+ ask "get my app ready for iPhone Duo"). It covers UIScreen/orientation/idiom/safe-area/scene-lifecycle code and Info.plist checks. It misses `onGeometryChange`, `viewWillTransition`, stored `UIScreen`, hard-coded device sizes, full-bleed media, "regular width = iPad" logic, and all bar/container/test rules; walk this file too.
2. iPhone Duo simulator in Xcode 27.1 (best test). Also Device Hub resizable simulator and iPhone Mirroring on macOS 27 resized to extremes.
3. Check every view, sheet, popover: closed, open, partially folded, rotated in each pose. Look for controls in the fold, awkward sheets, bars that did not go vertical.

## App Store
- [ ] Upload iPhone Duo screenshots in ASC (product page gets an "optimized for iPhone Duo" badge). **Required from April 2027 for any app built with the iOS 27.1 SDK or later.** Sizes (https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/, verified 2026-10-21): outer display 1398 x 2034 or 2034 x 1398; inner display 2007 x 2853 or 2853 x 2007.
- [ ] Capture from the iPhone Duo simulator: `xcrun simctl io <UDID> screenshot` defaults to the outer display (1398 x 2034 closed). For the inner display pass `--display` (list with `simctl io <UDID> enumerate`) and confirm the PNG is 2007 x 2853 / 2853 x 2007 before upload.
- [ ] Preview assets with the ASC preview tool for iPhone Duo.
- [ ] Optional: featuring nomination, mark "optimized for iPhone Duo" in Helpful Details.
