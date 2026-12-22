# Model Studio research archive

The Mac app no longer runs optimization campaigns, edits weights or accepts agent proposals. This directory keeps the historical source, fixtures, evidence and tests together. It sits outside the Swift package targets and both app bundles. The [test inventory](RetirementInventory.md) tracks mixed files.

- [Runtime and selection](../../Docs/Engineering.md) describes the code in use today.
- [Research notes](Docs/Studio5.md) describe the last optimization experiments.
- [Original engineering map](Docs/Engineering.md) records the old architecture.

Paths and commands inside the historical files refer to their original checkout. This is reference material, not a standalone build. The two provider safety suites still run in CI without loading models.

The archive contains no user library. Never remove the Studio35 application support directory or Keychain items to retire research. Existing chats, voice preferences, model imports, legacy deployments and saved profiles depend on those identities.
