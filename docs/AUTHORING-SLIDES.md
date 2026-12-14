# Authoring slides for PresentationMeld

Start with [the built-in Getting Started deck](../examples/slide-deck.html). Open the file with **⌘O** or run the build with `--file`. A deck needs an HTML entry point and can use ordinary HTML, CSS, JavaScript, and local assets. The app has no deck SDK or build system requirement.

For the agent workflow from opening a deck through handoff, use [AGENTS.md](../AGENTS.md).

## Mark presenter controls

An optional toolbar can be as small as:

```html
<nav data-presentation-control aria-label="Slide navigation">
  <button type="button" id="prev">Previous</button>
  <button type="button" id="next">Next</button>
</nav>
```

## Add a transcript to each slide

Split your narration by slide. Put the text for each slide inside a hidden `data-presentation-notes` element within that slide. For a custom deck, mark each slide with `data-presentation-slide`, and set `aria-current="true"` on the active slide. When navigation changes, remove that value from the previous slide and set it on the new one.

```html
<section id="follow-instructions" data-presentation-slide aria-current="true">
  <h2>A model follows its instructions</h2>
  <aside data-presentation-notes hidden>
    <p>Start with an instruction that leaves room for interpretation. Ask the audience what they would add to make the expected result clearer.</p>
    <p>Then show the revised instruction and compare the two answers.</p>
  </aside>
</section>
```

Open the HTML file in PresentationMeld, check **Settings → Enable presenter window**, then use **View → Show Full Transcript** or **⌘⇧N**. The presenter window follows the active slide. Paragraphs and list items appear as separate blocks of plain text. Keep the transcript element hidden so it stays out of the slide window.

The active-slide markers also help PresentationMeld keep annotations attached to each slide. Give each slide a stable, unique HTML ID and preserve it when changing the deck’s order. PresentationMeld uses the order as a fallback for recognized slides and the page URL for decks without active-slide markup. Save marks separately with **Annotate → Save Annotations…**. To test restoration, use **Open Annotations…** with the same deck and check that ink is still attached to the intended slide.

**View → Show Compact Cue** shows the first line in the same window. Write that line as a short prompt the presenter can read at a glance. Mark each slide with `data-presentation-slide` to show its position and the deck's slide count in both modes.

Try the [Getting Started example](../examples/slide-deck.html) and press **→** with the transcript open. Each slide has a different transcript. If your own transcript is blank, check that the active slide is marked and that its transcript element is inside that slide and contains text. SSTB lesson decks can keep their existing embedded transcripts.

## Verify against the app settings

| App setting or control | What the deck should do |
| --- | --- |
| 720p and 1080p presets | Keep headings, footnotes, and examples visible at both sizes. |
| Custom size | Resize the layout coherently or fit the whole deck proportionally. Test a different aspect ratio to see how it letterboxes. |
| Drag, maximize, restore, and Actual Pixels | Keep the same slide and aspect ratio. The selected page resolution stays fixed when only the window changes size. |
| Borderless on and off | Keep the same artwork and keyboard behavior in both window styles. The operating system adds the frame outside the HTML page. |
| Hide presentation controls | Hide marked toolbar elements. Keep on-slide content and arrow-key navigation. Show the controls again when the setting is off. |
| Reopen last HTML file | Load the file and its local assets after a relaunch. Implement hash or storage-based restoration inside the deck if you need the exact slide to persist. |

## Check a deck from the source checkout

Run the app’s check from a PresentationMeld checkout:

```sh
./script/build_and_run.sh --verify --file "$PWD/examples/slide-deck.html"
```

The report covers page resolution, arrow advance, visibility of marked controls, asset loading, and window geometry. Use the desktop checklist for content, motion, and interactions that the report cannot inspect.
