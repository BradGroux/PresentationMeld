# Use PresentationMeld and build decks for it

Use this guide when you open, rehearse, or author an HTML presentation for PresentationMeld. If you need a starting point, use the [Getting Started HTML deck](examples/slide-deck.html) and the [authoring reference](docs/AUTHORING-SLIDES.md).

## Open and rehearse a deck

1. Find the deck’s HTML entry point and intended canvas size. Open it in PresentationMeld with **⌘O**. If assets live outside the HTML file’s folder, use **File → Choose Asset Folder** and select the narrowest shared parent that contains the entry point and its assets.
2. Open **Settings** with **⌘,**. Set the deck’s intended layout resolution. Use 1920 × 1080 for a standard 16:9 deck unless its source specifies a different canvas. Enable **Hide presentation controls** for a clean view. Turn it off when rehearsing with on-page controls.
3. Use **⌘⇧K** to toggle the window frame and **⌘⇧M** to maximize or restore without entering a fullscreen Space. Drag the window edge or bottom-right corner to resize. To move a borderless window, hold **⌥** and drag inside it. Use **⌘0** for **Actual Pixels**. Window resizing changes the on-screen scale while the selected page layout resolution stays fixed. The display can limit the window’s physical size.
4. Check that Left and Right Arrow navigate slides and reveals while controls are hidden. If **Reopen the last HTML file on launch** is enabled, confirm that the entry point and assets reopen. Restoring a particular slide is the deck’s responsibility.
5. If the deck offers presenter notes, use **⌘⇧N** for the full transcript or **⌘⇧C** for the compact cue. In an SSTB lesson deck, **N** also opens the full transcript. Confirm both modes follow slide changes. Use **⌘⌥C** to switch modes in place, and click **Start** to begin the timer. With two displays, check that the presenter window can move to the display without the slides. Select only the slide window when recording.
6. For multiple decks, use **View → Show Playlist** or **⌘⇧L**, add the HTML files, and drag the rows or use the arrow buttons to set their order. Use **⌘⌥P / ⌘⌥N** to move between decks. Settings let you enable each tool and choose its display. Window positions, sizes, and the visibility of the transcript and playlist are remembered across relaunches.
7. Use **⌘⇧A** to open the annotation toolbar. Pick a swatch and draw a shape. Use **Text** to type on the slide and **Return** to place it. Use **Select** to move a mark, drag a shape or text box handle to resize it, or press **Delete** to remove it. Press **Escape** to return to slide interaction and check that your marks reappear after leaving and returning to the slide. **Help → Getting Started** includes an annotation practice slide with a toolbar diagram.
8. To resume work after switching decks or quitting, use **Annotate → Save Annotations…**. Reopen the same HTML deck and choose **Annotate → Open Annotations…** to load the JSON. Window placement, toolbar settings, and the playlist are remembered automatically. Enable **Reopen the last HTML file on launch** if you want the app to reopen the deck on launch.
9. For a two-display rehearsal, put the transcript and playlist on the second display. Select the slide window in the recorder and make a short clip while advancing and drawing. Play it back and check that the slide and ink are visible and that the transcript, playlist, and annotation toolbar stay private.

## Build or adapt an HTML deck

- Provide an HTML entry point that opens directly in WebKit. Keep CSS, JavaScript, fonts, and media local where practical, and use relative paths. Document the entry point, the intended resolution and aspect ratio, and any separate asset folder. Use `YYYY.MM.DD` for deck versions.
- Include a viewport meta tag. Use readable typography and safe margins. For a fixed-position composition, scale the entire canvas proportionally as a unit. Check 1920 × 1080, 1280 × 720, and a custom aspect ratio. Use intentional letterboxing when matching the custom aspect ratio would distort the artwork.
- Put `data-presentation-control` on optional navigation, progress bars, or presenter tools. Keep slide content and teaching activities outside those elements so they stay visible in a clean view.
- For private notes, place a hidden `[data-presentation-notes]` element inside each slide. Mark the active slide with `[data-presentation-slide][aria-current="true"]` and update that attribute when navigation changes. Write the first line as a short cue. Verify the compact cue and full transcript leave the slide canvas clean.
- Give each slide a stable, unique HTML ID. Keep IDs attached to their slides when reordering the deck so saved annotations still match. Use stable URL fragments for reopening the exact slide.
- Make the deck playable without on-screen controls. Handle arrow keys and any reveal sequence without intercepting macOS shortcuts or keystrokes in editable or focused interactive elements. Keep the active slide through resize and frame changes.
- Give each slide a meaningful heading and each informative visual an accessible text alternative. Keep interactive elements keyboard-accessible and respect reduced-motion preferences where the deck animates content.

## Verify before handing off

- Open the entry point in PresentationMeld and check the complete deck, including shared assets and interactive states. Verify that the title, body, examples, and footer remain readable and inside the canvas.
- Toggle **Hide presentation controls** and verify both views. Advance and go back with the controls hidden. Resize, maximize, restore, and toggle the frame on the same slide to confirm that the deck holds its place and keeps its proportions.
- Test with the intended settings and at least one alternate preset. Verify custom dimensions if the deck supports them. Check a relaunch when the handoff depends on reopening the last file.
- Hand off the entry point, resolution, asset folder if applicable, and the checks you performed. In a PresentationMeld source checkout, the [optional verification command](docs/AUTHORING-SLIDES.md#check-a-deck-from-the-source-checkout) supplements desktop rehearsal.
