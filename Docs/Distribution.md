# Distributing 0xTensor

The distribution format is a portable Apple silicon app in a Retina disk image. Its first window presents the app, a right-pointing arrow, and the real `/Applications` shortcut. The image contains no machine-specific configuration or downloaded models. This working tree is unreleased; the downloadable 4.0 Beta 1 is an older artifact. Follow the checks below for the exact bundle being reviewed.

For [installation](GettingStarted.md#install-the-mac-app), use an Apple silicon Mac running macOS 26 or later. Max Plus and Swift Imprint require 32 GB of unified memory and 48 GB free on APFS. The initial starter download is about 29 GB. The smaller runtime downloads about 156 MB of browser tools and requires about 4 GB of setup space plus the chosen model. Offline exploration skips the model downloads.

## Build a disk image

Use an Apple silicon Mac with full Xcode, Swift 6.2+, the macOS 26 SDK, Python 3.9+ and Apple's command-line signing tools. Run from the repository root:

```sh
python3 -m venv .build/dmg-venv
.build/dmg-venv/bin/python3 -m pip install -r Build/DMG/requirements.txt
zsh Build/dmg.zsh
```

This builds the portable app, validates runtime archive hashes, signs a staging copy, generates artwork, builds the image and mounts it read-only to verify the delivered layout. It never copies an installed or configured application. All staging directories are removed on success or failure; the supplied app is never changed by the image packager.

To package an already-built portable app without compiling it:

```sh
zsh Build/dmg.zsh --app "$PWD/.build/release-portable/0xTensor.app" \
  --output-dir "$PWD/.build/dist"
```

`--skip-build` uses the default portable app. `DMG_PYTHON` can point to another environment containing exactly the pinned dependencies. Packaging uses `dmgbuild` to write Finder metadata directly; no Finder scripting, GUI session, accessibility permission, Homebrew, or interactive layout step is required. macOS disk-image services must be available on the runner.

Outputs in `.build/dist/`:

| File | Purpose |
| --- | --- |
| `0xTensor.dmg` | Compressed, read-only HFS+ distribution image |
| `0xTensor.dmg.sha256` | SHA-256 of the final image, after any stapling |
| `0xTensor.layout.json` | Mounted-image layout and signature verification evidence |
| `0xTensor-layout@2x.png` | Composited design preview; Finder draws the actual icons and labels |
| `0xTensor-signing.txt` | Explicit signing and notarization status |
| `app-notary.json`, `dmg-notary.json` | Apple's submission results, when notarization is requested |

## Artwork and layout

`Build/DMG/Artwork.swift` draws the background at 800 × 520 and 1600 × 1040 pixels. Both representations are combined into one TIFF at the same logical dimensions. It uses native system typography, the shared ten-petal `Resources/Bloom.png` and a pale violet background. Icons and their labels are real Finder objects, never painted into the background. The preview uses the existing app artwork and the system Applications folder icon.

`Build/DMG/settings.py` owns the 800 × 520 Finder window, 112-point icons and their centers: app `(220, 316)`, Applications `(580, 316)`. The arrow and translucent wells in `Artwork.swift` use those same coordinates. Change both together. The volume uses `Resources/Max.icns`; toolbars, sidebar, path bar and status bar stay hidden. The mounted-image verifier checks all these settings, the Applications link, both Retina representations, the visible item set, and the app's deep strict signature.

To iterate on the background without rebuilding the app:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/dmg-module-cache" \
  SWIFT_MODULECACHE_PATH="$PWD/.build/dmg-module-cache" \
  swift Build/DMG/Artwork.swift "$PWD" "$PWD/.build/dmg-artwork"
```

Inspect `.build/dmg-artwork/layout-preview@2x.png`, then package again to run the mounted-image checks. The preview represents the design; verify the actual Finder window on a supported Mac before publishing a changed layout.

## Signing modes

With no signing configuration, builds are **ad hoc signed and not notarized**. The packager reports that status explicitly. A checksum or a successful `codesign --verify` does not imply Gatekeeper acceptance. Existing upstream Sparkle signatures are preserved in this mode.

For Developer ID signing, import your **Developer ID Application** certificate and private key into your own unlocked build keychain, then configure the identity:

```sh
export SIGNING_IDENTITY='Developer ID Application: Your Organization (TEAMID)'
zsh Build/dmg.zsh
```

`Build/DMG/sign.py` signs embedded Mach-O code and nested bundles from the inside out, then signs the outer app with hardened runtime and `Build/MaxPlus.entitlements`. Developer ID signatures receive a secure timestamp. Embedded updater entitlements are preserved. The bundled llama runtime is signed before its exact inventory and SHA-256 manifest (`Resources/Llama.json`) are regenerated; the outer signature then seals that manifest. The image receives a Developer ID signature too. A signing error stops the build; a requested Developer ID build never silently falls back to ad hoc. This mode alone does **not** notarize the release.

For a notarized release, first provision a `notarytool` keychain profile on your own runner using Apple's documented credential setup. Keep credentials in a protected keychain or your CI secrets facility; do not commit certificates, passwords, API keys or provisioning exports. The build consumes only the profile's name:

```sh
export SIGNING_IDENTITY='Developer ID Application: Your Organization (TEAMID)'
export NOTARY_PROFILE='0xTensor-release'
zsh Build/dmg.zsh
```

Setting `NOTARY_PROFILE` explicitly authorizes this script to submit the staged app and image to Apple. The script submits a ZIP of the signed app, waits for `Accepted`, staples and validates the app, and requires Gatekeeper execution assessment to succeed. It then packages and signs the DMG, submits that image, staples and validates it, and requires Gatekeeper's image assessment to succeed. Final checksums are written only afterward. The image includes the stapled app for offline ticket verification. If a submission is rejected, retrieve its detailed report with `xcrun notarytool log SUBMISSION_ID --keychain-profile PROFILE`; fix the identified component and repeat. Bundled third-party runtime archives may require upstream signing fixes if Apple's service rejects their contents; never bypass a failed assessment.

No certificate or notarization credentials ship with this repository. Developer ID, Apple service acceptance and Gatekeeper checks require a real configured identity and profile; the ad hoc verification path does not prove those gates have passed.

## Release checks

The packager validates the actual image before publishing outputs. You can repeat the read-only check:

```sh
hdiutil verify .build/dist/0xTensor.dmg
.build/dmg-venv/bin/python3 Build/DMG/verify.py .build/dist/0xTensor.dmg
(cd .build/dist && shasum -a 256 -c 0xTensor.dmg.sha256)
```

For a notarized release also run `xcrun stapler validate .build/dist/0xTensor.dmg` and `spctl --assess --type open --context context:primary-signature --verbose=4 .build/dist/0xTensor.dmg`. On a separate supported Mac, download the release normally so quarantine is present, mount it, drag the app to Applications, eject, and confirm first launch and the install guide. Do not disable Gatekeeper or remove quarantine to make a release pass.

The updater's signed feed and archive release process is separate from disk-image signing; follow [Updates](Updates.md) when publishing an update.

References: [dmgbuild](https://github.com/dmgbuild/dmgbuild), [Apple notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), and [Apple code-signing guidance](https://developer.apple.com/library/archive/technotes/tn2206/_index.html).

## Runtime-only installation, repair and rollback

The current app pairs its router, policies and browser client with the bundle and leaves the prior installed runtime intact. The following installer repair and rollback operations are a separate, explicit lifecycle; retiring research source does not invoke them.

The bundled installer also supports these explicit operations. The app must stop its engines, chat service and active work before repair or rollback; the installer serializes install operations with `install.lock` but does not manage running application processes.

| Bootstrap invocation | Result |
| --- | --- |
| `Bootstrap.zsh HOME` | Existing full `Local-v1` setup, including models and projections |
| `Bootstrap.zsh HOME core` | Runtime, chat service, math and browser in `Core-v1`; no model, draft or projections |
| `Bootstrap.zsh HOME repair` | Replace managed components in existing `Local-v1` |
| `Bootstrap.zsh HOME repair-core` | Replace managed components in existing `Core-v1` |
| `Bootstrap.zsh HOME rollback` | Restore validated managed components from `Local-v1.rollback` |
| `Bootstrap.zsh HOME rollback-core` | Restore validated managed components from `Core-v1.rollback` |

In this table, `HOME` denotes the app's owned installation directory, supplied as an absolute resolved path. The default layout and its `Downloads` cache remain unchanged. Runtime-only installation and repairs use a separate `CoreDownloads` cache and select only the pinned `browser.whl` and `headless.zip` catalog entries (156,467,894 bytes in this revision). Engines and math tools come from the bundled verified archives. Download preflight reserves 3 GiB for runtime assembly in addition to remaining downloads; allow approximately 4 GB free space before starting. Model-specific memory and disk requirements are separate.

`Components.json` at each installation root records schema 1, file SHA-256 values, permissions and relative runtime symlinks. It owns shipped runtime, tool and service paths. Full installations also manage exactly one calibration file, `work/tune/im4-error.json`, the pinned 44-row sensitivity table. Repair can restore it without downloading model weights. Models, raw projections, other calibration work, `.state` and unknown user files are excluded. APFS is required. Repair builds and smoke-checks fresh components privately, clones the existing installation, overlays only declared managed entries, checks the result, and publishes it with an atomic APFS directory swap. The previous installation becomes `Local-v1.rollback` or `Core-v1.rollback`. Unknown files are preserved; previously declared managed files that no longer ship may be removed.

Legacy installations without a manifest can be repaired. Their backup receives a local integrity snapshot of known managed paths; this snapshot establishes preservation integrity, not upstream authenticity. When an existing manifest detects corruption, repair can replace those components, but the corrupted backup will fail rollback validation.

Rollback verifies the backup, then overlays its managed components onto a clone of the **current** installation before swapping. Model imports and state written after repair therefore survive rollback. The replaced runtime becomes the next rollback backup. Failed staging or verification leaves the active installation unchanged; transaction failures restore the previous installation and prior backup.

Regression checks use disposable `.build/installer-tests/` fixtures, including real APFS swaps:

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Build/Distribution -p test_install.py
```
