import AppKit
import UniformTypeIdentifiers

struct PlaylistEntry: Codable {
    let file: URL
    var assetRoot: URL?

    var title: String {
        let stem = file.deletingPathExtension().lastPathComponent
        if ["slides", "index"].contains(stem.lowercased()) {
            return file.deletingLastPathComponent().lastPathComponent
        }
        return stem
    }
}

final class PlaylistController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private static let rowPasteboardType = NSPasteboard.PasteboardType("org.presentationmeld.playlist-row")
    private let table = NSTableView()
    private let queueStatus = NSTextField(labelWithString: "")
    private let defaults: UserDefaults
    private var entries: [PlaylistEntry] = []
    var hasPlacedWindow = false
    private let current: () -> PlaylistEntry?
    private let open: (PlaylistEntry) -> Void

    init(defaults: UserDefaults, preview: [PlaylistEntry]? = nil, current: @escaping () -> PlaylistEntry?, open: @escaping (PlaylistEntry) -> Void) {
        self.defaults = defaults
        self.current = current
        self.open = open
        if let preview {
            entries = preview
        } else if let data = defaults.data(forKey: "playlist") {
            entries = (try? JSONDecoder().decode([PlaylistEntry].self, from: data)) ?? []
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
                              styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Presentation Playlist"
        WindowStyle.apply(to: window)
        window.collectionBehavior = [.fullScreenNone]
        window.contentMinSize = NSSize(width: 440, height: 220)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        setup(window)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(defaults:current:open:)") }

    func show(on display: NSScreen?) {
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        if !hasPlacedWindow {
            window?.place(on: display)
            hasPlacedWindow = true
        }
        showWindow(nil)
        if let file = current()?.file, let row = index(of: file) { select(row) }
    }

    func canStep(_ direction: Int) -> Bool { destination(direction) != nil }

    func step(_ direction: Int) {
        guard let row = destination(direction) else { return }
        present(row)
    }

    func updateAssetRoot(_ entry: PlaylistEntry) {
        guard let row = index(of: entry.file), entries[row].assetRoot != entry.assetRoot else { return }
        entries[row].assetRoot = entry.assetRoot
        persist()
    }

    private func index(of file: URL) -> Int? {
        entries.firstIndex { $0.file == file }
    }

    private func destination(_ direction: Int) -> Int? {
        let row = current().flatMap { index(of: $0.file) }.map { $0 + direction } ?? (direction > 0 ? 0 : -1)
        return entries.indices.contains(row) ? row : nil
    }

    private func setup(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Deck")))
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 27
        table.backgroundColor = .clear
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.doubleAction = #selector(openSelected)
        table.registerForDraggedTypes([Self.rowPasteboardType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)
        table.draggingDestinationFeedbackStyle = .gap
        table.setAccessibilityLabel("Queued presentations")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        let queueCard = WindowCard(scroll, padding: 6)
        queueStatus.font = .systemFont(ofSize: 13, weight: .medium)
        queueStatus.textColor = .secondaryLabelColor
        updateStatus()

        let up = WindowStyle.button("", symbol: "chevron.up", target: self, action: #selector(moveDeckUp))
        let down = WindowStyle.button("", symbol: "chevron.down", target: self, action: #selector(moveDeckDown))
        let open = WindowStyle.button("Open", symbol: "play.fill", primary: true,
                                      target: self, action: #selector(openSelected))
        let controls = NSStackView(views: [
            WindowStyle.button("Add Files…", symbol: "plus", target: self, action: #selector(addFiles)),
            WindowStyle.button("Add Current", target: self, action: #selector(addCurrent)),
            WindowStyle.button("Remove", target: self, action: #selector(removeSelected)),
            up, down, open
        ])
        controls.spacing = 6
        up.setAccessibilityLabel("Move selected deck up")
        up.toolTip = "Move selected deck up"
        down.setAccessibilityLabel("Move selected deck down")
        down.toolTip = "Move selected deck down"
        let stack = NSStackView(views: [queueStatus, queueCard, controls])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            queueCard.widthAnchor.constraint(equalTo: stack.widthAnchor),
            queueCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 115)
        ])
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard entries.indices.contains(row) else { return nil }
        let item = NSPasteboardItem()
        item.setString(entries[row].file.absoluteString, forType: Self.rowPasteboardType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard dropTarget(info, before: row) != nil else { return [] }
        tableView.setDropRow(row, dropOperation: .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard dropOperation == .above, let (source, destination) = dropTarget(info, before: row) else {
            return false
        }
        moveEntry(from: source, to: destination)
        return true
    }

    private func dropTarget(_ info: NSDraggingInfo, before row: Int) -> (source: Int, destination: Int)? {
        guard (info.draggingSource as? NSTableView) === table, (0...entries.count).contains(row),
              let url = info.draggingPasteboard.string(forType: Self.rowPasteboardType),
              let source = entries.firstIndex(where: { $0.file.absoluteString == url }) else { return nil }
        let destination = row > source ? row - 1 : row
        return source == destination ? nil : (source, destination)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        let label = NSTextField(labelWithString: "\(row + 1).  \(entry.title)")
        label.lineBreakMode = .byTruncatingMiddle
        label.toolTip = entry.file.path
        return label
    }

    @objc private func addFiles() {
        let picker = NSOpenPanel()
        picker.title = "Add HTML Presentations"
        picker.allowedContentTypes = [.html]
        picker.allowsMultipleSelection = true
        picker.directoryURL = current()?.file.deletingLastPathComponent()
        guard picker.runModal() == .OK else { return }
        let knownRoot = current()?.assetRoot
        for url in picker.urls {
            add(PlaylistEntry(file: url.standardizedFileURL, assetRoot: knownRoot))
        }
    }

    @objc private func addCurrent() {
        guard let entry = current() else { return }
        add(entry)
    }

    private func add(_ entry: PlaylistEntry) {
        if let row = index(of: entry.file) {
            select(row)
            return
        }
        entries.append(entry)
        save()
        select(entries.count - 1)
    }

    @objc private func removeSelected() {
        let row = table.selectedRow
        guard entries.indices.contains(row) else { return }
        entries.remove(at: row)
        save()
        if !entries.isEmpty { select(min(row, entries.count - 1)) }
    }

    @objc private func moveDeckUp() { moveSelection(by: -1) }

    @objc private func moveDeckDown() { moveSelection(by: 1) }

    private func moveSelection(by change: Int) {
        let row = table.selectedRow
        let target = row + change
        guard entries.indices.contains(row), entries.indices.contains(target) else { return }
        moveEntry(from: row, to: target)
    }

    private func moveEntry(from source: Int, to target: Int) {
        let entry = entries.remove(at: source)
        entries.insert(entry, at: target)
        save()
        select(target)
    }

    @objc private func openSelected() {
        let row = table.selectedRow
        guard entries.indices.contains(row) else { return }
        present(row)
    }

    private func present(_ row: Int) {
        let entry = entries[row]
        guard FileManager.default.isReadableFile(atPath: entry.file.path) else {
            let alert = NSAlert()
            alert.messageText = "Presentation file is unavailable."
            alert.informativeText = entry.file.lastPathComponent
            alert.runModal()
            return
        }
        select(row)
        open(entry)
    }

    private func select(_ row: Int) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func updateStatus() {
        if entries.isEmpty {
            queueStatus.stringValue = "Add an HTML deck to start the playlist."
        } else if entries.count == 1 {
            queueStatus.stringValue = "1 deck queued"
        } else {
            queueStatus.stringValue = "\(entries.count) decks queued · Drag to reorder"
        }
    }

    private func save() {
        persist()
        table.reloadData()
        updateStatus()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: "playlist") }
    }
}
