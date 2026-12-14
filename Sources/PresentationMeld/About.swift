import AppKit

final class AboutController: NSWindowController {
    private let links = [
        ("X", "X", "https://x.com/BradGroux"),
        ("GitHub", "GitHub", "https://github.com/BradGroux"),
        ("YouTube", "YouTube", "https://www.youtube.com/@BradGroux"),
        ("LinkedIn", "LinkedIn", "https://www.linkedin.com/in/bradgroux"),
        ("Digital Meld", "DigitalMeld", "https://digitalmeld.io/")
    ]

    init() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 414, height: 324),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "About PresentationMeld"
        WindowStyle.apply(to: panel)
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        guard let content = panel.contentView else { return }

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: "PresentationMeld")
        name.font = .systemFont(ofSize: 20, weight: .semibold)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = NSTextField(labelWithString: "Version \(version)")
        build.textColor = .secondaryLabelColor
        let tagline = NSTextField(wrappingLabelWithString:
            Bundle.main.object(forInfoDictionaryKey: "PresentationMeldDescription") as? String ?? "")
        tagline.alignment = .center
        tagline.textColor = .secondaryLabelColor
        let credit = NSTextField(labelWithString: "Created by Brad Groux")
        credit.textColor = .secondaryLabelColor

        let buttons = links.enumerated().map { index, link -> NSButton in
            let image = Bundle.main.url(forResource: link.1, withExtension: "png", subdirectory: "About")
                .flatMap(NSImage.init(contentsOf:)) ?? NSImage(systemSymbolName: link.1, accessibilityDescription: nil)
                ?? NSImage(size: NSSize(width: 19, height: 19))
            image.size = NSSize(width: 19, height: 19)
            image.isTemplate = link.1 == "X" || link.1 == "GitHub"
            let button = WindowStyle.button("", target: self, action: #selector(openLink(_:)))
            button.image = image
            button.imagePosition = .imageOnly
            button.tag = index
            button.toolTip = link.0
            button.setAccessibilityLabel(link.0)
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 42),
                button.heightAnchor.constraint(equalToConstant: 36)
            ])
            return button
        }
        let social = NSStackView(views: buttons)
        social.spacing = 8

        let coffee = WindowStyle.button("☕ Buy me a coffee", primary: true,
                                        accentColor: NSColor(srgbRed: 109 / 255.0, green: 40 / 255.0,
                                                             blue: 217 / 255.0, alpha: 1),
                                        target: self, action: #selector(openCoffee))
        coffee.setAccessibilityLabel("Buy me a coffee")

        let stack = NSStackView(views: [icon, name, tagline, build, credit, social, coffee])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.setCustomSpacing(16, after: credit)
        stack.setCustomSpacing(12, after: social)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            tagline.widthAnchor.constraint(equalToConstant: 334),
            icon.widthAnchor.constraint(equalToConstant: 72),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor)
        ])
        panel.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init()") }

    @objc private func openLink(_ button: NSButton) {
        let link = links[button.tag]
        if let url = URL(string: link.2) { NSWorkspace.shared.open(url) }
    }

    @objc private func openCoffee() {
        if let url = URL(string: "https://buymeacoffee.com/bradgroux") { NSWorkspace.shared.open(url) }
    }
}
