# Contributing to 0xTensor

Start with the [code map](Docs/Engineering.md#start-here) and [setup guide](Docs/GettingStarted.md). The native app, simulator and command-line tools share optimizer sources. A change to a search rule can affect all three.

## Run the checks

On macOS 26 with Swift 6.2 or later and the macOS 26 SDK, run these commands from the project root. Swift Package Manager can fetch missing dependencies at the revisions in [Package.resolved](Package.resolved).

```sh
python3 -B Build/Distribution/test_install.py
python3 -B Build/test_llama_portable.py
python3 -B Build/test_mlx_provider.py
swift test --disable-automatic-resolution -j 5
zsh Benchmarks/build.zsh
.build/OptimizerBench research check < Docs/Auto/Studio35/Proposal.json
```

The checkout includes the recorded fixtures used by the default tests. Optional tests require separate inputs or services. Set `MAXPLUS_HUB_LIVE_TEST=1` to include a public catalog query and a tiny verified download. See [build 15 verification](Docs/Build15.md) for the expected coverage. The [full installation checks](Docs/Engineering.md#building-locally) need additional runtime trees and the preserved 3.4 reference.

To verify the recorded 3.5 analysis independently, use Python 3 from the project root.

```sh
python3 -B Benchmarks/verify35.py Docs/Auto/Studio35 | cmp - Docs/Auto/Studio35/Analysis.json
```

A successful comparison exits silently. To generate new measurements, follow the [replication instructions](Docs/Auto/Studio35/Report.md#reproduce).

## Where changes belong

- **First launch** — [Setup](Sources/MaxPlus/Setup) owns selection and progress. [Distribution](Build/Distribution) owns dependency pins, downloads and assembly. Test resume, verification failures and existing installations before changing the catalog. Build a clean disk image with `zsh Build/dmg.zsh`.
- **Interface** — Start in [ModelStudio](Sources/MaxPlus/Studio/ModelStudio.swift) for navigation and [Workbench](Sources/MaxPlus/Workbench) for individual workflows. Check light and dark appearance, keyboard navigation and reduced motion. Use sample data for screenshots.
- **Search behavior** — Keep decisions replayable from a saved campaign. Preserve older revisions, proposal identities and tie breaks. Keep protected answers out of candidate selection.
- **New controls** — Check capability admission, translation to the running engine and the returned measurements. Include a supported case and a rejected one.
- **Agent tools** — Keep [tool discovery](Benchmarks/Optimizer/ResearchAPI.swift), [proposal validation](Sources/MaxPlus/Optimizer/ResearchProposal.swift) and the [guide](Docs/AgentGuide.md) consistent. A submitted proposal must remain inert until local review.

## Before submitting

Describe the user-visible change, how you checked it and which tests need local assets. Include a reason for any changed benchmark expectation. Label synthetic results and live measurements separately. Keep original evidence available when comparing revisions.

Review the staged files for private paths, chats, credentials, deployment-specific bundles, model weights and raw calibration inputs. Use the [security guide](SECURITY.md) for sensitive reports.

## Releases

The [Mac workflow](.github/workflows/ci.yml) runs the Swift suite on pull requests and pushes to main. Documentation-only changes skip the Mac runner. A version tag such as `v3.5.0` runs the suite and [packages the public build](Build/dmg.zsh) on one Apple silicon runner. The tag job publishes a new release automatically. For a prerelease created from an already tested portable image, publish the exact image and its checksum against the tested commit. If that prerelease already exists, the tag job verifies its download and leaves the assets intact. Update the bundle version in [metadata.py](Build/metadata.py) and review the [release notes](Build/Release.md) before tagging.

Run `zsh Build/dmg.zsh` locally to test packaging. The builder verifies the app signature, exercises the bundled optimizer on 96 simulations and verifies the disk image and checksum. Never distribute a configured build. It records a local installation path.
