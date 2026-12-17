# Building a release and Homebrew tap

## Version format

`VERSION` is the single source of truth. Use `YYYY.MM.DD` with zero-padded month and day. The app bundle, archive, and cask use the same date. Public Git tags use a `v` prefix, for example `v2026.12.14`. Keep published archives immutable so existing cask checksums stay valid.

## Local packaging and installation

Run the smoke check and package the app.

```sh
./script/build_and_run.sh --verify
./script/package_release.sh --local
```

The second command builds an ad-hoc signed app, writes a versioned zip and SHA-256 under `dist/local-release/`, and creates a local Git tap under `dist/homebrew-presentationmeld-local/`. The cask URL points to the archive on the machine that produced it. The package records its supported architecture from the built binary.

```sh
brew tap presentationmeld/local "$PWD/dist/homebrew-presentationmeld-local"
brew install --cask presentationmeld/local/presentationmeld
```

The qualified cask name keeps trust scoped to this local package. If you rebuild the same local date, refresh the local tap with `brew update`. Trust the updated cask with `brew trust --cask presentationmeld/local/presentationmeld`, then refresh its cached archive with `brew fetch --cask --force presentationmeld/local/presentationmeld` before reinstalling. Use a new version for the next public release.

## Public package

The public build uses optimized Apple silicon and Intel binaries in the same app. A **Developer ID Application** certificate signs the bundle with a secure timestamp and hardened runtime. A local `notarytool` Keychain profile authorizes submission to Apple. [Apple notarization workflow](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

Set up the Keychain profile interactively. Use a Developer Apple Account and an app-specific password. [Apple app-specific password instructions](https://support.apple.com/en-us/102654)

```sh
xcrun notarytool store-credentials PresentationMeld --team-id RLBHD62MPW
```

To sign a candidate for separate notarization, run the following. The script writes the archive and its checksum under `dist/signed/`.

```sh
PRESENTATIONMELD_SIGNING_IDENTITY="Developer ID Application: Digital Meld, Inc. (RLBHD62MPW)" \
./script/package_release.sh --signed
```

To build, sign, submit, staple, and generate the public cask in one step, run the following with the correct release date in `VERSION`.

```sh
PRESENTATIONMELD_REPO=BradGroux/PresentationMeld \
PRESENTATIONMELD_SIGNING_IDENTITY="Developer ID Application: Digital Meld, Inc. (RLBHD62MPW)" \
PRESENTATIONMELD_NOTARY_PROFILE=PresentationMeld \
./script/package_release.sh --release
```

If Apple has already accepted the exact archive from `--signed`, set `PRESENTATIONMELD_REPO` and run `./script/package_release.sh --staple`. This checks the saved archive's SHA-256, staples and validates the ticket, assesses the app with Gatekeeper, and generates the same public package and cask as `--release` without rebuilding.

```mermaid
flowchart LR
    Build["Build a universal app"] --> Signature["Sign with Developer ID"]
    Signature --> Apple["Submit ZIP for Apple notarization"]
    Apple -->|Accepted| Package["Staple ticket, verify, and zip"]
    Package --> GitHub["Publish GitHub release asset"]
    GitHub --> Brew["Publish Homebrew cask with asset checksum"]
```

Publish the zip and checksum from `dist/release/` under the matching tag. Copy the generated `dist/homebrew-presentationmeld/Casks/presentationmeld.rb` into `Casks/` in the shared BradGroux Homebrew tap. Its URL and SHA-256 must match the published archive. Verify a fetch and installation on a supported Mac. [Shared Homebrew tap](https://github.com/BradGroux/homebrew-tap)

```sh
brew tap bradgroux/tap
brew install --cask bradgroux/tap/presentationmeld
```

Compare the fetched archive hash with the cask, then launch the installed app and verify its About version. A local tap test verifies package assembly and installation. Test the signed, notarized public archive separately to verify Gatekeeper behavior.

The [Mac App Store release plan](APP-STORE.md) covers the sandboxed store build and App Review.

## Switch to the shared tap

The original `bradgroux/presentationmeld` tap is archived at version `2026.12.16`. If you installed from that tap, reinstall from the shared tap to receive future upgrades. If prompted, trust `bradgroux/tap/presentationmeld` before retrying the reinstall. [Archived tap](https://github.com/BradGroux/homebrew-presentationmeld)

```sh
brew tap bradgroux/tap
brew reinstall --cask bradgroux/tap/presentationmeld
brew untap bradgroux/presentationmeld
```
