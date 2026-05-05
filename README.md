# Shelfish

A native macOS menu-bar utility — your temporary digital shelf for the
files, snippets, links, hex codes, and screenshots you're juggling between
apps. Designed for the moments when you're in fullscreen and just need
somewhere to *put* something for thirty seconds.

![Platform: macOS 15+](https://img.shields.io/badge/platform-macOS%2015%2B-blue) ![Swift 6](https://img.shields.io/badge/swift-6-orange)

## What makes it interesting

The defining gesture: **start dragging something, hover the cursor over the
crab in the menu bar — and the shelf pops open underneath, before you've
released the mouse**. Drop directly into it. Most stash apps require a click
first; this one anticipates you.

## Features

- **Drag-hover-to-open** — the menu bar icon is itself a drag target; the
  popover appears the instant a drag enters its bounds, so you never have
  to click first.
- **Universal drop target** — files of any type (PDFs, images, audio,
  video, text), folders, plain & rich text, web URLs, hex color codes
  (auto-detected), and screenshots from clipboard.
- **Drag back out anywhere** — Finder, Mail, Safari, Photoshop, Pages,
  Slack, Discord, WhatsApp, Claude, Notion, etc. (NSItemProvider advertises
  both `public.file-url` and the file's specific UTI for maximum
  compatibility.)
- **Drag-to-reorder** — just drag tiles around inside the shelf; release
  on another tile to slot in.
- **Pin items** — right-click → Pin. Pinned items survive `Shelf Life`
  auto-cleanup and "until I quit" mode.
- **Global hotkey: ⌘ ⌃ V** — open the shelf from anywhere, even when the
  menu bar is hidden in fullscreen. (Needs Accessibility permission for
  the from-anywhere case; works inside Shelfish without it.)
- **Quick Look** — single-click to select, press **Space** to preview.
- **Auto-cleanup** — Settings → Shelf Life: Never / Until I quit / 1h /
  8h / 24h / 1 week.
- **Native** — SwiftUI + AppKit, SwiftData, no Electron, no web tech.

## Install

### Download the DMG

1. Grab the latest `Shelfish.dmg` from the
   [Releases](https://github.com/Teamingzooper/shelfish/releases) page.
2. Open the DMG and drag `Shelfish.app` to `/Applications`.
3. **First launch**: right-click `Shelfish.app` → **Open** (because the
   build is unsigned — macOS Gatekeeper would otherwise refuse).
4. Optional but recommended: System Settings → Privacy & Security →
   Accessibility → enable Shelfish (so the **⌘⌃V** global hotkey works).
5. Optional: System Settings → General → Login Items → add Shelfish to
   "Open at Login".

### Build from source

Requires Xcode 16+ (Swift 6) and macOS 15+.

```bash
git clone https://github.com/Teamingzooper/shelfish.git
cd shelfish
swift run                  # quick development run
# or open Package.swift in Xcode for a real .app build (⌘R)
```

There's also a build script for producing a packaged DMG:

```bash
./scripts/make-dmg.sh      # produces dist/Shelfish.dmg
```

## Architecture

```
ShelfishApp                 @main, NSApplicationDelegateAdaptor
└── AppDelegate             lifecycle, hides app from Dock, boots SwiftData
    ├── StatusBarController owns NSStatusItem + NSPopover + global hotkey
    │   └── DragSensitiveStatusView   ★ the heart of the trigger
    │       │  registerForDraggedTypes(...)
    │       │  draggingEntered → opens popover
    │       │  performDragOperation → fallback import (always returns true)
    │       └── CrabIcon              draws the white template image
    └── ShelfLifeManager    timer-driven auto-cleanup (skips pinned items)

ShelfViewModel              writes: add / remove / clearAll / clearUnpinned
                                    reorder / togglePin / purgeOlderThan
ItemImporter                NSPasteboard + [NSItemProvider] → StashedItems
                            (multi-tier UTI fallback: fileURL → specific →
                             public.data → in-place reference)
StashedItem                 SwiftData @Model with `position` + `isPinned`

ShelfView (SwiftUI)         the popover's content
└── ItemTile                per-item thumbnail, hover scale, pin badge,
                            per-tile reorder drop target, drag-out via
                            NSItemProvider with multiple representations
PreferencesView             Settings scene

ShelfFiles                  ~/Library/Application Support/Shelfish/
                              ├── Shelfish.store
                              └── Temp/
```

## How the drag-hover trigger works

The whole feature lives in [`DragSensitiveStatusView`](Sources/Shelfish/DragSensitiveStatusView.swift).
The view:

1. Is set as `statusItem.view` (rather than the modern `statusItem.button`)
   because only the raw NSView gives us `NSDraggingDestination` callbacks.
2. Calls `registerForDraggedTypes(...)` for files, URLs, text, RTF, images,
   and `NSColor`.
3. Implements `draggingEntered(_:)` — at that exact moment it tells the
   `StatusBarController` to open the popover, and returns `.copy` so the
   cursor shows the drop badge.
4. Implements `draggingExited(_:)` but **deliberately does not close** the
   popover, because the user is most likely moving the cursor down into the
   popover to drop.
5. Always returns `true` from `performDragOperation` so the file never
   "flies back" even if the import fails — the importer falls back to an
   in-place reference rather than rejecting the drop.

The popover sets `animates = false` so the drag-flow into it is seamless,
and uses `.semitransient` behavior so dragging *out* doesn't dismiss it
mid-flight.

## Auto-cleanup ("Shelf Life")

`ShelfLifeManager` runs on a timer (every 5 minutes) and purges items past
their shelf life. **Pinned items are always exempt.** Settable in Settings:

- Keep forever
- Until I quit Shelfish (clears unpinned on launch)
- 1 hour / 8 hours / 24 hours / 1 week

## Tech stack

- Swift 6, strict concurrency
- SwiftUI for the popover content
- AppKit for the status item, custom drag-target NSView, NSPopover, and
  NSEvent monitors
- SwiftData for metadata persistence
- Quick Look (`QLPreviewPanel` via SwiftUI's `quickLookPreview`)
- macOS 15 (Sequoia) minimum

## License

MIT
