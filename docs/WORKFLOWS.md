# Present and record with PresentationMeld

Open the built-in tutorial with **Help → Getting Started**, or open [its source](../examples/slide-deck.html) from the repository. The tutorial includes a working transcript on every slide. The last three slides cover annotation practice, reopening a session, and rehearsing a recording across two displays.

## Record a deck

1. Open the HTML entry point with **⌘O**. Choose the deck’s asset folder if it references shared files outside the entry point’s folder.
2. In **Settings**, set the intended layout resolution and enable **Use a borderless window** and **Hide presentation controls**. For a typical 16:9 deck, use 1920 × 1080.
3. Open **View → Show Full Transcript** or **Show Compact Cue** to open the presenter window. Open **View → Show Playlist** if needed. Move either window to your operator display, or assign its opening display in Settings.
4. Verify the first slide, a later slide, and any interactive reveals. Confirm that the transcript changes and that the deck’s controls stay out of the capture.
5. In your recording app, select the slide window. Set the output resolution and frame rate there. Make a short clip and check framing, text legibility, and privacy before recording the full session.

Use **View → Move Cue to Camera** for a one-line cue near the camera. Use **⌘⌥C** to switch modes in place and click **Start** when you want to begin timing. For a whole-display recording, hide the presenter window or move it to another display. A capture of only the slide window excludes the presenter window.

```mermaid
flowchart LR
    HTML["HTML entry point"] --> Layout["Choose layout resolution"]
    Layout --> Rehearse["Rehearse slides and transcript"]
    Rehearse --> Capture["Capture the slide window"]
    Capture --> Test["Inspect a short test recording"]
```

### Two-display arrangement

```mermaid
flowchart LR
    subgraph A["Slide display"]
      Slide["Borderless slide window"]
    end
    subgraph B["Operator display"]
      Notes["Presenter window"]
      Queue["Playlist"]
    end
    Queue -->|Selects a deck| Slide
    Slide -->|Updates the transcript| Notes
    Slide -->|Window capture| Video["Recorder"]
```

**Opening display** controls each window separately. Drag a window to change where it appears. PresentationMeld remembers the resulting placement across relaunches when the display is available.

### Rehearse across two displays

1. Put the slide window on the display you intend to present from. Move the transcript, compact cue, and playlist you plan to use to the second display.
2. Select the **slide window** as the source in your recorder. Start a short test, advance a slide to check the transcript, and draw one mark.
3. Play back the clip. Check that the slides, slide transitions, and ink are visible, and that the transcript, playlist, and floating annotation toolbar stay private.

## Reopen a session

- Use **Help → Getting Started** to reopen the bundled tutorial. The **Reopen your session** slide shows what the app remembers.
- With **Reopen the last HTML file on launch** enabled, the app opens the previous file if it is still available. Decks that encode their position in the slide URL can resume there.
- Window placement, playlist order, presenter mode, toolbar layout, and color swatches are remembered automatically. If you reconnect a display, a saved assignment can be used when that display is available.
- Before switching decks or quitting, use **Annotate → Save Annotations…** to save your marks as JSON. Reopen the same deck, then choose **Annotate → Open Annotations…** to load the marks.

## Work with the playlist

Use **Add Files** for multiple local HTML files, or **Add Current** for the open deck. Drag the rows or use the arrows to put them in recording order. **Open** loads the selected deck. **⌘⌥P** and **⌘⌥N** move one deck at a time.

Deck changes reuse the slide window and leave the auxiliary windows open. The transcript follows the newly active slide. Returning to a deck can restore its slide position when its navigation puts the position in the URL.

## Add a transcript to your own deck

Put narration in a hidden `data-presentation-notes` element on each slide. Mark slides with `data-presentation-slide` and set `aria-current="true"` on the active slide. See [the markup example](AUTHORING-SLIDES.md#add-a-transcript-to-each-slide). Test both slide navigation and an open transcript before handing off a deck.

## Draw during a presentation

Try **Annotate a slide** in Getting Started. The mockup highlights Ellipse, Text, and Select, and the practice area leaves space for both a shape and a note.

1. Press **⌘⇧A** to open the floating annotation toolbar and start drawing. Use **View → Show Annotation Toolbar** to set up the toolbar before drawing. Drag the handle to move it or the corner to resize it. Switch between horizontal and vertical on the toolbar or under **Annotate → Toolbar Layout**.
2. Choose a drawing tool to start or resume drawing. Click **Cursor** or press **Escape** to interact with the page again. Completed marks remain visible until you undo, clear, or hide them. Select **Whiteboard** or **Blackboard** in the background controls for a blank surface, and **Slide** to bring the deck back.
3. Click a finished mark, then drag it to move it or press **Delete** to remove it. Shapes and text boxes have a resize handle. Choose **Text** and click on the slide to type in place. Press **Return** to commit or **⇧Return** for a new line. Double-click placed text to edit it again.
4. Capture only the slide window to record the marks with the deck. Use **Export Annotated Slide** for a still image or **Export Annotation Ink** for a transparent PNG. Save the annotation session as JSON if you want to revisit the marks after closing or switching decks.
