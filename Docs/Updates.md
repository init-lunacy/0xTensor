# Updates and recovery

[Setup](GettingStarted.md) · [Models](Hub.md) · [Release signing](Distribution.md)

## Update 0xTensor

**4.0 Beta 2 uses manual updates.** [Download the beta DMG](https://github.com/init-lunacy/0xTensor/releases/download/v4.0.0-beta.2/0xTensor.dmg) from the [prerelease](https://github.com/init-lunacy/0xTensor/releases/tag/v4.0.0-beta.2). The app reports version 4.0.0, build 23. Beta 1 is build 22. Check the release page for later builds with the same version number. The in-app checker compares marketing versions and can miss those builds.

Choose **0xTensor → Check for Updates…**, or go to **Settings → About**. The default channel is Stable. Preview includes tagged prereleases. The app only checks GitHub when you ask, unless you turn on checks at launch and once per day. A check sends a release-list request to GitHub without a model, device profile, token or conversation.

A build with a trusted Sparkle public key can install signed releases in place. Background downloads are an additional opt-in. A model transfer, response, import, voice session, engine startup or optimization delays the requested restart. The app update replaces the application bundle. It does not automatically replace downloaded models. A release that lacks a signed feed opens in the browser for review.

For a manual update, quit 0xTensor once it’s idle, open the new disk image and drag the application into Applications. If macOS asks, confirm replacing the app. Reopen it. Keep your Application Support folders and Keychain items in place. See the signing status in the release before opening the download.

## Models and runtime

**Models → Downloads** keeps the current model transfer separate from application updates. Pause and resume reuse complete files and HTTP ranges when supported. Discard removes only that staged transfer. **Library → Test and use** runs a short local prompt before saving a new default. This is a functional test. This check does not establish quality or predict throughput.

**Update or repair** reinstalls the runtime, service and browser tools from the app’s pinned versions. It requires an idle engine and may download roughly 156 MB. Repair verifies the new files before swapping directories on APFS. **Roll back** restores the previous component inventory while retaining changes to model files and data. Rollback needs a valid backup. A previous runtime may require its matching application version. Each managed installation retains one previous inventory. Third-party folders connected for a session stay outside this workflow.

Newer Hub revisions require an explicit selection and download. A changed model gets a new immutable asset identity. Existing experiments keep their original inputs. Optional MLX-LM packs are addressed by the wheel lock digest.

## Maintainer setup

The [release workflow](../.github/workflows/ci.yml) builds an explicitly ad hoc image when the signing identity and Sparkle public key are absent. For Developer ID distribution on a GitHub-hosted macOS runner configure the following repository settings using protected release tags.

| Setting | Storage | Purpose |
| --- | --- | --- |
| `SIGNING_IDENTITY` | Variable | Full Developer ID Application identity |
| `DEVELOPER_ID_P12`, `P12_PASSWORD` | Secrets | Base64 P12 with the signing key, plus its export password |
| `NOTARY_KEY_ID`, `NOTARY_ISSUER`, `NOTARY_KEY_P8` | Secrets | App Store Connect team API key ID, issuer and raw PEM content |
| `SPARKLE_PUBLIC_KEY` | Variable | Base64 Ed25519 public key from Sparkle’s generate_keys |
| `SPARKLE_PRIVATE_KEY` | Secret | Matching exported Sparkle key used to sign release artifacts |

Keep both signing keys backed up outside GitHub. Never store credentials in the source tree. The hosted runner [creates an ephemeral signing keychain](../Build/DMG/ci.zsh) and removes it on exit. The build pins [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0) and signs the [per-release feed](../Build/Updates/feed.zsh) through standard input. Release tags must match the app version. Increase the bundle build number on each release. This workflow publishes a complete image per release. Binary deltas require a separate archive retention policy.

Before enabling automatic distribution, test an actual upgrade between two notarized builds using the same trust keys, with a running reply, a paused model transfer and an existing chat library. Verify a corrupt update fails closed. See [Sparkle publishing](https://sparkle-project.org/documentation/publishing/).
