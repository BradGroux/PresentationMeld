import AppKit

struct Preferences {
    var resolution: Resolution
    var borderless: Bool
    var hideSlideControls: Bool
    var reopenFile: Bool
    var presenterNotes = true
    var notesOnOtherDisplay = true
    var playlist = true
    var slideDisplay = ""
    var notesDisplay = ""
    var playlistDisplay = ""

    static func load(from defaults: UserDefaults) -> Preferences {
        defaults.register(defaults: [
            "canvasWidth": Resolution.standard.width, "canvasHeight": Resolution.standard.height,
            "borderless": true, "hideSlideControls": true, "reopenFile": true,
            "presenterNotes": true, "notesOnOtherDisplay": true, "playlistEnabled": true, "cameraCueEnabled": true
        ])
        let resolution = Resolution(width: defaults.integer(forKey: "canvasWidth"),
                                    height: defaults.integer(forKey: "canvasHeight"))
        return Preferences(resolution: resolution.isValid ? resolution : .standard,
                           borderless: defaults.bool(forKey: "borderless"),
                           hideSlideControls: defaults.bool(forKey: "hideSlideControls"),
                           reopenFile: defaults.bool(forKey: "reopenFile"),
                           presenterNotes: defaults.object(forKey: "presenterWindowEnabled") as? Bool ??
                               (defaults.bool(forKey: "presenterNotes") || defaults.bool(forKey: "cameraCueEnabled")),
                           notesOnOtherDisplay: defaults.bool(forKey: "notesOnOtherDisplay"),
                           playlist: defaults.bool(forKey: "playlistEnabled"),
                           slideDisplay: defaults.string(forKey: "slideDisplay") ?? "",
                           notesDisplay: defaults.string(forKey: "presenterDisplay") ??
                               (defaults.string(forKey: "notesDisplay").flatMap { $0.isEmpty ? nil : $0 } ??
                               defaults.string(forKey: "cameraCueDisplay") ?? ""),
                           playlistDisplay: defaults.string(forKey: "playlistDisplay") ?? "")
    }

    func save(to defaults: UserDefaults) {
        defaults.set(resolution.width, forKey: "canvasWidth")
        defaults.set(resolution.height, forKey: "canvasHeight")
        defaults.set(borderless, forKey: "borderless")
        defaults.set(hideSlideControls, forKey: "hideSlideControls")
        defaults.set(reopenFile, forKey: "reopenFile")
        defaults.set(presenterNotes, forKey: "presenterWindowEnabled")
        defaults.set(notesOnOtherDisplay, forKey: "notesOnOtherDisplay")
        defaults.set(playlist, forKey: "playlistEnabled")
        defaults.set(slideDisplay, forKey: "slideDisplay")
        defaults.set(notesDisplay, forKey: "presenterDisplay")
        defaults.set(playlistDisplay, forKey: "playlistDisplay")
    }
}

final class SettingsController: NSWindowController {
    private let presets = NSPopUpButton()
    private let width = NSTextField()
    private let height = NSTextField()
    private let borderless = NSSwitch()
    private let hideControls = NSSwitch()
    private let reopen = NSSwitch()
    private let notes = NSSwitch()
    private let otherDisplay = NSSwitch()
    private let playlist = NSSwitch()
    private let slideDisplay = NSPopUpButton()
    private let notesDisplay = NSPopUpButton()
    private let playlistDisplay = NSPopUpButton()
    private let message = NSTextField(labelWithString: " ")
    private let onApply: (Preferences) -> Void

    init(onApply: @escaping (Preferences) -> Void) {
        self.onApply = onApply
        let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 478, height: 568),
                                styleMask: [.titled, .closable], backing: .buffered, defer: false)
        settings.title = "PresentationMeld Settings"
        WindowStyle.apply(to: settings)
        settings.isReleasedWhenClosed = false
        super.init(window: settings)
        setupForm(in: settings)
        settings.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(onApply:)") }

    func show(_ preferences: Preferences) {
        if window?.isVisible != true { update(preferences) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func update(_ preferences: Preferences) {
        width.stringValue = String(preferences.resolution.width)
        height.stringValue = String(preferences.resolution.height)
        presets.selectItem(at: Resolution.presets.firstIndex(of: preferences.resolution) ?? Resolution.presets.count)
        borderless.state = preferences.borderless ? .on : .off
        hideControls.state = preferences.hideSlideControls ? .on : .off
        reopen.state = preferences.reopenFile ? .on : .off
        notes.state = preferences.presenterNotes ? .on : .off
        otherDisplay.state = preferences.notesOnOtherDisplay ? .on : .off
        playlist.state = preferences.playlist ? .on : .off
        populate(slideDisplay, selection: preferences.slideDisplay)
        populate(notesDisplay, selection: preferences.notesDisplay)
        populate(playlistDisplay, selection: preferences.playlistDisplay)
        updateFeatureControls()
        message.stringValue = " "
    }

    private func setupForm(in settings: NSWindow) {
        let heading = NSTextField(labelWithString: "Presentation resolution")
        heading.font = .systemFont(ofSize: 15, weight: .semibold)
        presets.addItems(withTitles: Resolution.presets.map(\.label) + ["Custom"])
        presets.target = self
        presets.action = #selector(selectPreset)

        let dimensions = NSStackView(views: [presets, width, NSTextField(labelWithString: "×"), height])
        dimensions.spacing = 8
        for (field, placeholder) in [(width, "Width"), (height, "Height")] {
            field.placeholderString = placeholder
            field.setAccessibilityLabel(placeholder + " in pixels")
            field.widthAnchor.constraint(equalToConstant: 65).isActive = true
            field.target = self
            field.action = #selector(apply)
            NotificationCenter.default.addObserver(self, selector: #selector(dimensionsChanged),
                                                   name: NSControl.textDidChangeNotification, object: field)
        }
        let help = NSTextField(wrappingLabelWithString: "Dragging the window changes its on-screen size. The page keeps the layout resolution you choose here.")
        help.textColor = .secondaryLabelColor
        message.textColor = .systemRed
        message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let apply = WindowStyle.button("Apply", symbol: "checkmark", primary: true,
                                       target: self, action: #selector(apply))
        apply.keyEquivalent = "\r"
        let actions = NSStackView(views: [message, apply])
        actions.distribution = .fill
        message.setContentHuggingPriority(.defaultLow, for: .horizontal)
        apply.setContentHuggingPriority(.required, for: .horizontal)

        let canvas = section([heading, dimensions, help])
        help.widthAnchor.constraint(equalTo: canvas.widthAnchor).isActive = true
        let canvasCard = WindowCard(canvas)

        let switchRows = [
            ("Use a borderless window", borderless),
            ("Hide presentation controls", hideControls),
            ("Reopen the last HTML file on launch", reopen),
            ("Enable presenter window", notes),
            ("Prefer another display for full transcript", otherDisplay),
            ("Enable presentation playlist", playlist)
        ].map { text, control in
            control.setAccessibilityLabel(text)
            let label = NSTextField(labelWithString: text)
            let row = NSView()
            label.translatesAutoresizingMaskIntoConstraints = false
            control.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(label)
            row.addSubview(control)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                label.trailingAnchor.constraint(lessThanOrEqualTo: control.leadingAnchor, constant: -12),
                control.topAnchor.constraint(equalTo: row.topAnchor),
                control.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                control.trailingAnchor.constraint(equalTo: row.trailingAnchor)
            ])
            return row
        }
        let optionsHeading = NSTextField(labelWithString: "Window and session")
        optionsHeading.font = .systemFont(ofSize: 15, weight: .semibold)
        let options = section([optionsHeading] + switchRows)
        for row in switchRows { row.widthAnchor.constraint(equalTo: options.widthAnchor).isActive = true }
        let optionsCard = WindowCard(options)

        let displayHeading = NSTextField(labelWithString: "Opening display")
        displayHeading.font = .systemFont(ofSize: 15, weight: .semibold)
        let displayGrid = NSGridView(views: [
            [NSTextField(labelWithString: "Slides"), slideDisplay],
            [NSTextField(labelWithString: "Presenter"), notesDisplay],
            [NSTextField(labelWithString: "Playlist"), playlistDisplay]
        ])
        displayGrid.columnSpacing = 12
        displayGrid.rowSpacing = 5
        noteAccessoryLabels()
        let displayCard = WindowCard(section([displayHeading, displayGrid]))
        let form = section([canvasCard, optionsCard, displayCard, actions])
        form.spacing = 12
        form.translatesAutoresizingMaskIntoConstraints = false
        guard let content = settings.contentView else { return }
        content.addSubview(form)
        NSLayoutConstraint.activate([
            form.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            form.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            form.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            form.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -16),
        ])
        for item in [canvasCard, optionsCard, displayCard, actions] {
            item.widthAnchor.constraint(equalTo: form.widthAnchor).isActive = true
        }
    }

    private func section(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        return stack
    }

    private func noteAccessoryLabels() {
        for (menu, label) in [(slideDisplay, "Opening display for slides"), (notesDisplay, "Opening display for presenter"),
                              (playlistDisplay, "Opening display for playlist")] {
            menu.setAccessibilityLabel(label)
        }
        notes.target = self
        notes.action = #selector(updateFeatureControls)
        playlist.target = self
        playlist.action = #selector(updateFeatureControls)
    }

    private func populate(_ menu: NSPopUpButton, selection: String) {
        menu.removeAllItems()
        menu.menu?.addItem(NSMenuItem(title: "Automatic", action: nil, keyEquivalent: ""))
        menu.lastItem?.representedObject = ""
        for (index, display) in NSScreen.screens.enumerated() {
            menu.addItem(withTitle: "\(display.localizedName) (\(index + 1))")
            menu.lastItem?.representedObject = display.presentationDisplayID
        }
        if !menu.itemArray.contains(where: { $0.representedObject as? String == selection }) {
            menu.addItem(withTitle: "Unavailable display")
            menu.lastItem?.representedObject = selection
        }
        menu.select(menu.itemArray.first { $0.representedObject as? String == selection })
    }

    @objc private func updateFeatureControls() {
        otherDisplay.isEnabled = notes.state == .on
        notesDisplay.isEnabled = notes.state == .on
        playlistDisplay.isEnabled = playlist.state == .on
    }

    @objc private func selectPreset() {
        let index = presets.indexOfSelectedItem
        guard Resolution.presets.indices.contains(index) else {
            window?.makeFirstResponder(width)
            return
        }
        width.stringValue = String(Resolution.presets[index].width)
        height.stringValue = String(Resolution.presets[index].height)
        message.stringValue = " "
    }

    @objc private func dimensionsChanged() {
        let typed = Resolution(width: width.integerValue, height: height.integerValue)
        presets.selectItem(at: Resolution.presets.firstIndex(of: typed) ?? Resolution.presets.count)
        message.stringValue = " "
    }

    @objc private func apply() {
        guard let w = Int(width.stringValue.trimmingCharacters(in: .whitespaces)),
              let h = Int(height.stringValue.trimmingCharacters(in: .whitespaces)),
              Resolution.limits.contains(w), Resolution.limits.contains(h) else {
            message.stringValue = "Enter a width and height from 160 to 8192."
            return
        }
        onApply(Preferences(resolution: Resolution(width: w, height: h), borderless: borderless.state == .on,
                            hideSlideControls: hideControls.state == .on, reopenFile: reopen.state == .on,
                            presenterNotes: notes.state == .on, notesOnOtherDisplay: otherDisplay.state == .on,
                            playlist: playlist.state == .on,
                            slideDisplay: slideDisplay.selectedItem?.representedObject as? String ?? "",
                            notesDisplay: notesDisplay.selectedItem?.representedObject as? String ?? "",
                            playlistDisplay: playlistDisplay.selectedItem?.representedObject as? String ?? ""))
        close()
    }
}
