# Contributing to PresentationMeld

PresentationMeld uses Swift, AppKit, and WebKit. The Swift package has one executable and uses system frameworks. There are no third-party runtime dependencies. For using PresentationMeld or building HTML decks, see [AGENTS.md](AGENTS.md).

## Code map

| Area | File |
| --- | --- |
| App lifecycle, document loading, menus, verification | `Sources/PresentationMeld/main.swift` |
| Window scaling, frame styles, maximize, resize grip | `Sources/PresentationMeld/PresentationWindow.swift` |
| Resolution choices, validation, persisted preferences | `Sources/PresentationMeld/Settings.swift` |
| Light and dark palette for auxiliary windows | `Sources/PresentationMeld/WindowStyle.swift` |
| Display discovery and window placement | `Sources/PresentationMeld/Displays.swift` |
| Window geometry and visibility restoration | `Sources/PresentationMeld/WindowSession.swift` |
| Presenter window and the local-deck notes bridge | `Sources/PresentationMeld/PresenterWindow.swift` and `SlideNotesBridge.swift` |
| In-window slide annotation, history, and PNG export | `Sources/PresentationMeld/AnnotationCanvas.swift`, `SlideAnnotations.swift`, and `AnnotationExport.swift` |
| Floating annotation controls | `Sources/PresentationMeld/AnnotationToolbar.swift` |
| Ordered HTML deck queue | `Sources/PresentationMeld/Playlist.swift` |
| About window, profile links, and Buy Me a Coffee | `Sources/PresentationMeld/About.swift` |
| Bundled Getting Started deck | `examples/slide-deck.html` |
| App icon and profile icons | `Resources/` |
| Build, launch, package, and icon generation | `script/` |
| Cask template and release instructions | `packaging/` and `docs/RELEASING.md` |

The app sets WebKit’s zoom from the selected resolution and the view’s size. The window and browser keep the same aspect ratio. Window geometry is in macOS points, page layout is in CSS pixels, and the display has its own backing pixels. Keep those coordinate systems distinct.

A local document’s asset scope defaults to its containing directory. A user can select a common ancestor to include shared assets. Keep that scope as narrow as the document permits. The optional slide-control stylesheet targets explicitly marked elements and recognized slide layouts. It does not depend on the deck title or publisher.

## App development conventions

- Keep the presentation window usable alongside other desktop windows. Apply appearance and window settings without reloading the current deck.
- Keep test decks generic and self-contained. Private slides, personal paths, and fixtures from other checkouts belong outside the app repository.
- Use `./script/build_and_run.sh --build` to stage the app without launching it. Build and release artifacts live in ignored directories.
- Follow the [release guide](docs/RELEASING.md) for the app’s calendar version, cask checksum, and signing workflow. Keep signing credentials out of source and logs.

## Verify a change

```sh
./script/build_and_run.sh --verify
./script/package_release.sh --local
```

The app’s verifier opens the bundled Getting Started deck by default and writes `dist/verification.txt`. It checks the standard viewport, custom resolution, resize geometry, and maximize/restore. For a specific presentation, add `--file path/to/slides.html --asset-root path/to/project`. A presentation run also reports keyboard advance, marked-control visibility, and image loading.

For a window or settings change, also verify in a desktop session.

1. In borderless mode, drag the bottom-right corner and check that the page scales with the window.
2. Maximize and restore twice, starting in borderless mode and then in the framed window.
3. Enter a custom size in Settings, apply it, then relaunch and check that it persists.
4. Switch to another app and back. The presentation should remain on the same desktop and retain its slide.
5. Open About and check that it shows the app icon, calendar version, five profile icons, and a Buy Me a Coffee button. Check the controls’ accessible names and destinations.
6. Open the presenter window for a deck with notes. Switch between the compact cue and full transcript, and check that both follow the slide and that Left and Right work with the presenter window focused. Verify the timer starts only on **Start** and keeps running when you switch modes. Close or disable the presenter window and check that the slides stay open.
7. Add two decks, reorder them by dragging and with the arrow buttons, and switch between them with the playlist and transcript open. Verify that both windows keep their positions and that hidden controls stay hidden on the new deck. For a deck with slide positions in its URL, advance, switch away, and return to the same slide. Disable and re-enable the playlist to confirm the queue is retained.
8. Move and resize all three windows, quit with the transcript and playlist showing, and relaunch. Compare positions, sizes, and View toggles. On a Mac with two displays, repeat with the slide and notes windows on different displays.

## Audit documentation for roadmap milestones

- Compare the milestone’s shipped behavior with the README, `AGENTS.md`, relevant guides, and the built-in Getting Started deck. Update affected settings, shortcuts, workflows, and examples.
- Refresh screenshots and diagrams when the interface or workflow changes. For CLI milestones, run the documented commands and check their output and exit codes.
- Verify changed instructions in the running app and check links. Complete the audit before marking the roadmap milestone done.

## Update the icon

Edit `Resources/AppIcon.svg`. Install `librsvg` with Homebrew if needed, then run `./script/render_icon.sh` to regenerate the bundle icon and PNG preview. Check readability at Dock and Finder sizes.

## Refresh the documentation screenshots

Run `./script/capture_docs.sh` on a Mac with a desktop session. It uses a temporary copy of the app and the built-in Getting Started deck. It captures the opening slide, the annotation exercise, an annotated slide, both annotation toolbar layouts, both presenter modes, the playlist, and Settings. It also checks scaled swatches, toolbar padding, and the shared eraser and palette row. The temporary bundle has a separate identifier and leaves your regular app session and playlist alone. Inspect the PNGs under `docs/screenshots/` before committing them. When changing either presenter mode, also update `presenter-modes.gif` from the compact and expanded captures. Align the top edges and give the transcript enough time to read.
