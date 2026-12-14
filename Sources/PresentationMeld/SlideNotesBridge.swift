import WebKit

struct SlideNotes {
    let title: String
    let text: String
    let number: Int?
    let count: Int?
}

final class SlideNotesBridge: NSObject, WKScriptMessageHandler {
    static let channel = "presentationMeldNotes"
    var enabled = true
    var document: URL?
    var onUpdate: ((SlideNotes?) -> Void)?
    var onOpen: (() -> Void)?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard enabled, message.frameInfo.isMainFrame,
              let source = message.frameInfo.request.url, source.isFileURL,
              source.standardizedFileURL.path == document?.path,
              let content = message.body as? [String: String] else { return }
        let title = content["title"] ?? ""
        let notes = content["notes"] ?? ""
        let number = content["number"].flatMap(Int.init)
        let count = content["count"].flatMap(Int.init)
        onUpdate?(title.isEmpty && notes.isEmpty && number == nil ? nil :
            SlideNotes(title: title, text: notes, number: number, count: count))
        if content["open"] == "true" { onOpen?() }
    }

    func install(in browser: WKWebView) {
        browser.evaluateJavaScript(#"""
            (() => {
                window.presentationMeldNotes?.disconnect();
                delete window.presentationMeldNotes;
                if (!\#(enabled)) return;
                let last = '';
                const read = () => {
                    const selector = '[data-presentation-notes], .spoken-text';
                    const slide = document.querySelector('[data-presentation-slide][aria-current="true"]') ??
                        document.querySelector('.slide.active, .reveal .slides section.present:not(:has(section.present))');
                    const source = slide?.querySelector(selector) ??
                        (!document.querySelector('.slide, [data-presentation-slide], .reveal .slides') ?
                            document.querySelector(selector) : null);
                    const blocks = source ? Array.from(source.querySelectorAll('p, li')) : [];
                    const notes = (blocks.length ? blocks.map(p => p.textContent.trim()).join('\n\n') :
                        source?.textContent.trim() ?? '').slice(0, 50000);
                    const title = (slide?.dataset.title ??
                        slide?.querySelector('h1, h2, h3')?.textContent.trim() ?? document.title).slice(0, 500);
                    const deck = slide?.matches('[data-presentation-slide]') ? '[data-presentation-slide]' :
                        slide?.matches('.reveal .slides section') ? '.reveal .slides section:not(:has(section))' : '.slide';
                    const slides = Array.from(document.querySelectorAll(deck));
                    const index = slides.indexOf(slide);
                    return {title, notes, number: index < 0 ? '' : String(index + 1),
                        count: index < 0 ? '' : String(slides.length)};
                };
                const send = (open = false) => {
                    const notes = read();
                    const snapshot = JSON.stringify(notes);
                    if (!open && last === snapshot) return;
                    last = snapshot;
                    window.webkit.messageHandlers.\#(Self.channel).postMessage({...notes, open: String(open)});
                };
                const refresh = () => send();
                const keys = event => {
                    if (event.key.toLowerCase() !== 'n' || event.repeat || event.metaKey || event.altKey ||
                        event.shiftKey || event.ctrlKey || event.isComposing ||
                        event.target.closest?.('input, textarea, select, [contenteditable]') || !read().notes) return;
                    event.preventDefault();
                    event.stopImmediatePropagation();
                    send(true);
                };
                const observer = new MutationObserver(records => {
                    if (records.some(({target}) => target.matches?.('[data-presentation-slide], .slide, .reveal .slides section') ||
                        target.closest?.('[data-presentation-notes], .spoken-text'))) refresh();
                });
                observer.observe(document.body, {subtree: true, childList: true, attributes: true,
                    attributeFilter: ['class', 'aria-current', 'hidden']});
                addEventListener('hashchange', refresh);
                document.addEventListener('keydown', keys, true);
                window.presentationMeldNotes = {refresh, disconnect() {
                    observer.disconnect();
                    removeEventListener('hashchange', refresh);
                    document.removeEventListener('keydown', keys, true);
                }};
                send();
            })()
            """#, completionHandler: nil)
    }
}
