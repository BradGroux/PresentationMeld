# PresentationMeld

**A borderless macOS presenter for HTML slide decks built by AI agents.** PresentationMeld opens local HTML, CSS, and JavaScript with WebKit. Keep slides in a clean recording window and move the presenter window and playlist wherever you work.

![The first slide of the built-in Getting Started deck in the borderless presentation window](docs/screenshots/getting-started.png)

## Install

PresentationMeld requires macOS 14 or later. The signed and notarized build supports Apple silicon and Intel Macs. Download the ZIP or install through the shared BradGroux tap. [GitHub Releases](https://github.com/BradGroux/PresentationMeld/releases/latest) · [Homebrew tap](https://github.com/BradGroux/homebrew-tap)

```sh
brew tap bradgroux/tap
brew install --cask bradgroux/tap/presentationmeld
```

If Homebrew asks you to trust the cask, run `brew trust --cask bradgroux/tap/presentationmeld` and retry the installation.

The original `bradgroux/presentationmeld` tap is archived. If you installed from it, follow the migration steps to receive updates from `bradgroux/tap`. [Switch to the shared tap](docs/RELEASING.md#switch-to-the-shared-tap)

### Build from source

Install the Apple Command Line Tools if needed with `xcode-select --install`, then run this from the checkout.

```sh
./script/build_and_run.sh
```

Open `dist/PresentationMeld.app` from Finder to launch it again. Codex users can also use the project’s **Run** action.

The [release guide](docs/RELEASING.md) covers local tap development, signing, and notarization.

## Get started

1. On first launch, PresentationMeld opens the built-in **Getting Started** deck. Use **←** and **→** to work through it. Use **Help → Getting Started** to revisit it anytime. You can also open the [same HTML deck](examples/slide-deck.html) in a regular browser.
2. Press **⌘O** and choose your deck’s local HTML entry point. If it loads shared files from outside its own folder, use **File → Choose Asset Folder** and choose the smallest parent containing the deck and its assets.
3. Press **⌘,** to set the intended slide resolution. Choose a matching aspect ratio for the deck. Drag an edge or corner to resize the window, or press **⌘⇧M** to fit it to the desktop.
4. Open **View → Show Full Transcript** or **Show Compact Cue** if the deck has narration. Use **View → Show Playlist** to add and arrange several decks. Assign their opening displays in **Settings**.
5. For recording, turn on **Hide presentation controls** and select the slide window in your recorder. Use the recorder to set the video’s output size and frame rate. See the [recording walkthrough](docs/WORKFLOWS.md#record-a-deck).

The final three slides let you practice with the annotation toolbar, reopen a session and restore saved ink, and rehearse a two-display recording. Press **End** to jump to the rehearsal.

## The three windows

```mermaid
flowchart LR
    Decks["Local HTML decks"] --> Queue["Playlist window"]
    Queue -->|Open a deck| Slides["Slide window"]
    Decks -->|Open one file| Slides
    Slides -->|Active slide transcript| Notes["Presenter window"]
    Slides -->|Select this window| Recorder["Recording app"]
```

### Slides

Use borderless mode for a clean window. Maximize fits the largest window of the chosen aspect ratio inside the current display’s usable area. **Actual Pixels** uses the display’s backing scale and fits the window to the available area when the requested size is too large.

The resolution setting controls the page layout in CSS pixels. Dragging or maximizing the window scales the layout. A recorder can use different output dimensions from the deck or display.

### Presenter window

Press **⌘⇧N** for the full transcript or **⌘⇧C** for a one-line cue. Both modes follow the active slide in the same window. Use the chevron or **⌘⌥C** to switch modes in place. **N** opens the full transcript when the current slide has one. Left and Right Arrow still navigate slides while the presenter window has focus.

Drag the handle at the left of the header to move the window, including between displays. Drag the bottom-right corner to resize it. Compact mode has an adjustable width and stays one line high. Use **View → Move Cue to Camera** to put the compact window back below the notch, or below the menu bar on a display without one.

Click **Start** when you're ready to time the presentation. The timer keeps running across slide changes, deck changes, and mode switches. **Stop** freezes the elapsed time. The next **Start** begins a new timer at zero.

![The presenter window switches between a one-line cue and the full transcript while showing the slide number and timer controls](docs/screenshots/presenter-modes.gif)

Still images of the [compact cue](docs/screenshots/camera-cue.png) and [full transcript](docs/screenshots/transcript.png) are also available.

Capture only the slide window to keep both presenter modes out of the recording. A full-display capture can include the presenter window if it’s visible on that display.

### Live slide annotation

Press **⌘⇧A** to start drawing and open the floating annotation toolbar, or use **View → Show Annotation Toolbar** to show it in cursor mode. Click a tool to start drawing. Click **Cursor** or press **Escape** to interact with the slide again. The four swatches start as white, red, green, and blue. To replace one, select it and click the palette icon, then pick a preset or **Custom Color…**. Your swatches are saved between launches. Drag the handle to move the bar or the bottom-right grip to resize it.

The toolbar follows [dm-annotate](https://github.com/BradGroux/dm-annotate) with a single-row horizontal layout and a two-column vertical layout. Switch layouts on the bar or under **Annotate → Toolbar Layout**. Use **Annotate → Toolbar Size** for Small, Standard, or Large. The app remembers the layout, size, and position.

![Single-row horizontal annotation toolbar with drawing tools and ink controls](docs/screenshots/annotation-toolbar.png)

See the [two-column vertical toolbar](docs/screenshots/annotation-toolbar-vertical.png).

The **Annotate a slide** exercise in Getting Started highlights Ellipse, Text, and Select and gives you room to try each tool.

![The annotation exercise with an illustrated toolbar, instructions, and a practice area](docs/screenshots/getting-started-annotate.png)

Click a finished mark to select it, then drag it to move it or press **Delete** to remove it. Use **Select** to grab and drag a mark in one motion. Drag a shape or text box's handle to resize it. With the **Text** tool, click on the slide and type in place. **Return** commits the text, **⇧Return** starts a new line, and **Escape** cancels editing. Double-click placed text to edit it again.

The **Annotate** menu offers undo, redo, clear, hide, and whiteboard or blackboard backgrounds. The laser pointer disappears when you release the mouse.

![An arrow and rectangle drawn over the built-in window-sizing slide](docs/screenshots/annotation.png)

Marks follow the slide as you resize and appear in recordings of the slide window. The floating toolbar stays outside that capture and remembers its position. Each recognized slide has its own marks and undo history while the deck is open. Use **Annotate → Save Annotations** before switching decks or quitting, and reopen the JSON file with the same deck to restore its marks. From the same menu you can export a flattened slide PNG or a transparent ink-only PNG at the selected layout resolution.

### Playlist

Use **View → Show Playlist** or **⌘⇧L**. **Add Files** queues local HTML decks and **Add Current** queues the open deck. To reorder, drag the rows or use the up and down buttons. Open the selected file or step through the queue manually. The slide window switches decks while the playlist and transcript stay in place. Decks that write their slide position into the URL can resume at that position.

![Playlist window with the built-in tutorial queued and buttons for adding, reordering, and opening decks](docs/screenshots/playlist.png)

## Settings and saved sessions

Open **PresentationMeld → Settings** or press **⌘,**. Use the switches to turn features on or off, then click **Apply**.

| Setting | What it controls |
| --- | --- |
| Presentation resolution | Choose a preset from 720p to 4K, or custom width and height from 160 to 8192 CSS pixels. |
| Use a borderless window | Hide the slide window’s title bar and buttons. |
| Hide presentation controls | Hide controls marked with `data-presentation-control` and recognized controls in supported slide layouts. |
| Reopen the last HTML file on launch | Reopen the last deck and its saved slide URL. When a deck is unavailable or reopening is disabled, the app opens Getting Started. |
| Enable presenter window | Make the compact cue and full transcript available. |
| Prefer another display for full transcript | Use another connected display for the initial full-transcript placement when the presenter display is set to Automatic. |
| Enable presentation playlist | Make the queue and its commands available. The queue stays saved when disabled. |
| Opening display | Choose a monitor for the slides, presenter, and playlist. Dragging a window overrides where it opens next time. |

The app remembers your settings, deck order, window placement, presenter mode, and which auxiliary windows were open. It also remembers the annotation toolbar's layout, size, position, and swatches. When a saved display is unavailable, the app places the window on an available display. Close an auxiliary window individually to keep it hidden on the next launch.

Annotation marks belong to the open deck. Use **Annotate → Save Annotations…** before switching decks or quitting. After reopening the same deck, use **Annotate → Open Annotations…** to restore the marks. See [Reopen a session](docs/WORKFLOWS.md#reopen-a-session).

![Settings showing layout resolution, feature toggles, and opening-display selectors](docs/screenshots/settings.png)

## Keyboard and pointer controls

| Action | Shortcut or gesture |
| --- | --- |
| Open HTML file | **⌘O** |
| Settings | **⌘,** |
| Previous or next slide | **← / →**, if the deck supports them |
| Previous or next queued deck | **⌘⌥P / ⌘⌥N** |
| Show full transcript or hide presenter | **⌘⇧N** |
| Show or hide playlist | **⌘⇧L** |
| Show compact cue or hide presenter | **⌘⇧C** |
| Expand or collapse presenter | **⌘⌥C** |
| Start or stop drawing on slides | **⌘⇧A**, or **Escape** to stop |
| Undo or redo an annotation | **⌘⌥Z / ⌘⌥⇧Z** |
| Return focus to slides | **⌘⇧P** |
| Maximize or restore | **⌘⇧M**, or the green window button when framed |
| Actual Pixels | **⌘0** |
| Toggle the slide window frame | **⌘⇧K** |
| Move a borderless slide window | Hold **⌥** and drag inside it |
| Resize a window | Drag an edge or the bottom-right corner |

## Build decks with an AI agent

Give your agent [AGENTS.md](AGENTS.md) for the deck-building workflow and the [HTML authoring reference](docs/AUTHORING-SLIDES.md) for the markup. The [Getting Started deck source](examples/slide-deck.html) is a working example with system fonts, keyboard navigation, URL-based slide positions, per-slide transcripts, and animations that respect reduced-motion settings.

To attach narration, add a hidden `data-presentation-notes` element inside each slide and mark the active slide as described in [Add a transcript to each slide](docs/AUTHORING-SLIDES.md#add-a-transcript-to-each-slide). Then use **View → Show Full Transcript** while testing.

## Roadmap

Each milestone includes a documentation audit. Before marking it complete, check the README, `AGENTS.md`, relevant guides, and the built-in Getting Started deck against the behavior that shipped. Update affected examples, screenshots, and diagrams, and verify changed instructions in the app. See [the contributor checklist](CONTRIBUTING.md#audit-documentation-for-roadmap-milestones).

### Mac App Store launch · January 1, 2027

Run a TestFlight beta, resolve release blockers, and target availability as a free macOS app by January 1, subject to App Review. [Mac App Store release plan](docs/APP-STORE.md)

### Annotation and window reliability

- **Priority · Mixed-display scaling.** Move a marked-up slide between Retina and non-Retina displays, then resize it and export it as a PNG. Verify that ink stays aligned with the slide in both the window and the exported image.
- **Protect unsaved annotations.** Offer **Save**, **Discard**, or **Cancel** before switching decks or quitting with unsaved ink.
- **Annotation toolbar layout.** Fix icons drifting toward the top of their buttons during resizing. Check that icons stay centered and that swatches and menus stay visible and clickable, down to the minimum size in both orientations and at every preset.
- **Toolbar recovery after display disconnects.** When the display holding the toolbar disconnects, move it onto an available display and preserve its layout and size.
- **Annotation recording behavior.** Test slide-window captures while typing, selecting, and resizing marks. Verify that the floating toolbar stays out of the recording and decide whether selection handles and the text caret should appear.

### Accessibility, appearance, and presentation controls

- **Keyboard and VoiceOver.** Verify that users can switch annotation tools and colors, exit inline text editing, and return focus to the slide using only the keyboard. Check that VoiceOver announces control names and the selected tool and color.
- **App appearance.** Add **System**, **Light**, and **Dark** settings for PresentationMeld’s controls and auxiliary windows. System updates when the macOS appearance changes. Light and Dark give users a fixed appearance.
- **Programmable shortcuts and Stream Deck.** Let users assign shortcuts to start or stop drawing, select individual annotation tools, choose any of the four saved color slots, undo or redo, and show or hide ink. Flag conflicting bindings and keep shortcuts out of the way while typing on a slide. Test a physical Stream Deck with the app focused and evaluate optional global bindings for use while the recorder has focus.
  - **Direct actions for macros.** Offer separate Start Drawing, Stop Drawing, Show Ink, and Hide Ink actions alongside toggles. Repeating a direct action keeps the requested state.
  - **Presentation controls.** Support previous and next slide, previous and next playlist deck, and Return Focus to Slides. Include these actions when testing optional global bindings with the recorder focused.
  - **Live button feedback.** After testing shortcuts on physical hardware, evaluate a dedicated Stream Deck integration that shows the selected tool, selected color, and ink visibility.

### CLI for agents and CI

- **Open and verify decks.** Ship a Homebrew-installable `presentationmeld` command. Use `open` to launch a deck at a specified resolution with an optional asset folder, and `verify` to check loading, keyboard navigation, hidden controls, and layout with JSON output and meaningful exit codes.
- **Automate recording.** Add `record` for silent, slide-window-only MP4 capture. The agent specifies resolution, frame rate, and output path. Return the recording path, duration, and errors as JSON.
  - **Deck-authored recording timing.** Give slides and reveals stable IDs in a machine-readable recording plan that links the transcript, hold durations, and annotation cues. Authors can set a hold for the initial slide view, each reveal, and the final step. Use an explicit recording default for missing durations, or report the slide and step that need timing. Keep keyboard navigation manual during live presentations.
  - **First version · Deck readiness.** Start each hold when the deck signals that the current view, including its assets and animations, is ready. Report the slide and reveal ID if readiness times out.
  - **First version · Scripted annotation cues.** Schedule arrows, highlights, text callouts, and clearing marks alongside transcript timing. Anchor marks to named deck elements where possible, with normalized slide coordinates for freehand marks. Specify when each mark appears and when it clears.
  - **First version · Recording preflight.** Report unknown slide and reveal IDs, missing annotation targets, cues outside their step’s hold, and narration timing that runs past a transition. Return structured JSON with the IDs and timing details agents need to correct the plan.
- **Recording review artifacts.** Write a timestamped log of slide transitions, reveals, and annotation cues alongside the MP4. Offer an optional contact sheet for checking skipped reveals, clipped callouts, and unexpected pauses.
- **Partial retakes.** Record an individual slide, a section, or a range by stable ID so agents can review a revised segment independently.
- **Narration tracks.** Let the agent supply an audio track for the recording.

## Troubleshooting and contributing

- **An image or font is missing.** Open **File → Choose Asset Folder** and choose a common parent for the deck and its shared files. Check that the deck’s relative paths work offline.
- **The transcript is empty.** Enable the presenter window in Settings. Verify that the active slide has transcript text inside its `data-presentation-notes` element.
- **A window is on the wrong display.** Use **Settings → Opening display** to move it, or drag it to the intended display. For the slides in borderless mode, hold **⌥** while dragging.
- **The recording has extra controls or windows.** Check the deck’s control markers and select the slide window as the capture source. Make a short test clip at the intended output size.

**PresentationMeld → About PresentationMeld** shows the version and links to X, GitHub, YouTube, LinkedIn, Digital Meld, and Buy Me a Coffee.

See [CONTRIBUTING.md](CONTRIBUTING.md) for architecture, checks, and screenshot updates. PresentationMeld uses the [MIT License](LICENSE). See the [asset credits](docs/ASSETS.md) for icons and profile marks.
