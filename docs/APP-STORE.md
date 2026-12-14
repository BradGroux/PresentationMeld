# Mac App Store release plan

Target a manual release in early January 2027, subject to App Review. The Homebrew build uses Developer ID and Apple notarization. The store build uses App Store distribution signing, App Sandbox, and an App Store Connect submission. [Apple’s macOS distribution overview](https://developer.apple.com/macos/distribution/)

```mermaid
flowchart LR
    MVP["PresentationMeld MVP"] --> Local["Sandboxed store build"]
    Local --> QA["Test file access and session restore"]
    QA --> Connect["Upload to App Store Connect"]
    Connect --> Review["Submit for App Review"]
    Review -->|Approved| Release["Release manually in January"]
```

1. Set up the store archive in Xcode under the Digital Meld developer team. Confirm whether to register the current bundle ID, `org.presentationmeld.app`, before the first upload. Use the calendar version for the public version and a monotonically increasing build number. [Apple distribution setup](https://developer.apple.com/documentation/xcode/preparing-your-app-for-distribution)
2. Enable App Sandbox. Use user-selected read-only access for local HTML and asset folders. Implement and test security-scoped bookmarks for the playlist, asset scope, and last deck so all three can reopen after relaunch. Keep the bundled Getting Started deck available on a clean launch.
3. Test the signed, sandboxed build on a clean macOS user account. Open a deck with shared assets, switch decks from the playlist, restart the app, and confirm file access, slide position, transcript, and window restoration. Check the compact cue, manual timer, and two-display workflow separately.
4. Prepare the listing with a description, current macOS screenshots, review notes, a support URL, and a privacy policy. Answer the privacy questions from the final sandboxed build and test how user-supplied decks handle remote assets before making data-use claims. [App Store Connect app privacy reference](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)
5. Validate and upload the archive. Submit for review ahead of the target window and choose manual release so approval and launch can happen on different dates. [App Store Connect release options](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option/)
