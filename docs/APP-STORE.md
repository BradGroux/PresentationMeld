# Mac App Store release plan

Target availability on the Mac App Store by **January 1, 2027**, as a **free** download, subject to App Review. The Homebrew build uses Developer ID and Apple notarization. The store build uses App Store distribution signing, App Sandbox, and an App Store Connect submission. [Apple’s macOS distribution overview](https://developer.apple.com/macos/distribution/)

```mermaid
flowchart LR
    MVP["PresentationMeld MVP"] --> Local["Sandboxed store build"]
    Local --> QA["Test file access and session restore"]
    QA --> Connect["Upload to App Store Connect"]
    Connect --> Beta["Run the TestFlight beta"]
    Beta --> Review["Submit for App Review"]
    Review -->|Approved| Release["Release free by January 1, 2027"]
```

1. Set up the store archive in Xcode under the Digital Meld developer team. Confirm whether to register the current bundle ID, `org.presentationmeld.app`, before the first upload. Use the calendar version for the public version and a monotonically increasing build number. [Apple distribution setup](https://developer.apple.com/documentation/xcode/preparing-your-app-for-distribution)
2. Enable App Sandbox. Use user-selected read-only access for local HTML and asset folders. Implement and test security-scoped bookmarks for the playlist, asset scope, and last deck so all three can reopen after relaunch. Keep the bundled Getting Started deck available on a clean launch.
3. Test the signed, sandboxed build on a clean macOS user account. Open a deck with shared assets, switch decks from the playlist, restart the app, and confirm file access, slide position, transcript, and window restoration. Check the compact cue, manual timer, and two-display workflow separately.
4. Prepare the listing with a description, current macOS screenshots, review notes, a support URL, and a privacy policy. Answer the privacy questions from the final sandboxed build and test how user-supplied decks handle remote assets before making data-use claims. [App Store Connect app privacy reference](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)
5. Upload the distribution build to App Store Connect and run an internal TestFlight beta. Have testers open the built-in tutorial, reopen a local deck after relaunch, and check annotation placement on mixed-display setups where available. If inviting external testers, submit the first build for TestFlight beta review. [Apple TestFlight guide](https://developer.apple.com/testflight/)
6. Fix beta blockers, set the App Store price to free, and submit the release candidate ahead of January 1. Choose manual release so approval and launch can happen on different dates. [App Store Connect release options](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option/)
