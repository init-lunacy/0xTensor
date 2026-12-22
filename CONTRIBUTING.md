# Contributing to 0xTensor

Start with the [code map](Docs/Engineering.md#start-here), [implementation plan](Docs/ImplementationPlan.md) and [setup guide](Docs/GettingStarted.md). This working tree retires research from the shipping app; older experiments and their tools are retained in the [research archive](Archive/Research/README.md).

## Run the checks

On macOS 26 with Swift 6.2 or later and the macOS 26 SDK, run these commands from the project root. Swift Package Manager can fetch missing dependencies at the revisions in [Package.resolved](Package.resolved).

```sh
python3 -B Build/Distribution/test_install.py
python3 -B Build/test_llama_portable.py
python3 -B Build/test_mlx_provider.py
python3 -B Build/test_mlx_prefix.py
swift test --disable-automatic-resolution -j 5
```

The checkout includes fixtures for the default tests. Optional checks require separate runtime trees, model assets or services. `MAXPLUS_HUB_LIVE_TEST=1` enables a public catalog query and verified download; keep it opt-in. The [implementation plan](Docs/ImplementationPlan.md) records proof requirements and remaining limits. Historical benchmark results do not establish current app behavior.

## Where changes belong

- **First launch and downloads** — [Setup](Sources/MaxPlus/Setup) owns onboarding. [ModelCatalog](Sources/MaxPlus/Models/ModelCatalog.swift) owns inventory, transfers and switch presentation. [Distribution](Build/Distribution) owns dependency pins and assembly. Test cancellation, verification failures and existing installations.
- **Model switching** — [Workspace](Sources/MaxPlus/Application/Workspace.swift) owns admission and restoration. [VerifiedSelectionSwitch](Sources/MaxPlus/Engine/VerifiedSelectionSwitch.swift) owns the durable transaction; Engine owns processes. Preserve phone authority checks immediately before effects and commit.
- **Interface** — Start in [Home](Sources/MaxPlus/Application/Home.swift), [Models](Sources/MaxPlus/Models) and the existing shared components. Preserve the approved visual baseline, keyboard navigation, light and dark appearance, and reduced motion. Use isolated sample data for screenshots.
- **Voice and data** — Keep call lifetime in Voice and encrypted library behavior in Conversations. Preserve stored paths, encoded identities and Keychain access. A source move must not migrate or delete user data.
- **Runtime compatibility** — The current app pairs its router with the client while keeping the prior runtime intact. Keep launcher ownership and rollback checks at the engine boundary. An unverified candidate must not become the public selection.

## Before submitting

Describe the user-visible change, how you checked it and which tests need local assets. Explain changed expectations and keep original evidence available. Distinguish fixture checks from live measurements and physical-device tests.

Review the staged files for private paths, chats, credentials, deployment-specific bundles, model weights and raw calibration inputs. Use the [security guide](SECURITY.md) for sensitive reports.

## Releases

The [Mac workflow](.github/workflows/ci.yml) runs the Swift suite on pull requests and pushes to main. Documentation-only changes skip the Mac runner. A version tag such as `v3.5.0` runs the suite and [packages the public build](Build/dmg.zsh) on one Apple silicon runner. The tag job publishes a new release automatically. For a prerelease created from an already tested portable image, publish the exact image and its checksum against the tested commit. If that prerelease already exists, the tag job verifies its download and leaves the assets intact. Update the bundle version in [metadata.py](Build/metadata.py) and review the [release notes](Build/Release.md) before tagging.

Run `zsh Build/dmg.zsh` locally to test packaging. Review the builder’s signature, resource and disk-image checks for the exact artifact. Never distribute a configured build. It records a local installation path.
