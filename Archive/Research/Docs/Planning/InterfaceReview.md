# Precision Bloom · Interface review

**Historical review.** The alternative layouts were declined. Use the [current visual contract](../../../../Docs/ImplementationPlan.md#4-visual-contract-and-native-polish) for future work. The original native captures are the reference.

[Research findings](ResearchFindings.md) · [Existing visual tests](../../../../Benchmarks/Interface/README.md) · [Mac specimens](../../../../Benchmarks/Interface/Reference)

**Design decision.** Keep the native identity. Make the small recurring actions predictable. Reserve the textured Bloom for entry and continuity, the silhouette for identification and the dot matrix for work in progress. Let the answer dominate as soon as it exists. This is a design review. The proposals below have not shipped.

## Evidence and limits

The review compared archived native specimens across several builds against the development tree. These include [search](../../../../Benchmarks/Interface/Reference/Search.png), [reading](../../../../Benchmarks/Interface/Reference/Reading.png), [appearance](../../../../Benchmarks/Interface/Reference/Settings.png), [device verification](../../../../Docs/Media/pair-mac.png) and [iPhone setup](../../../../Docs/Media/pair-start.png). Older artwork and copy can differ from current source. No native app, microphone, real pairing session or model was started. A still cannot establish animation quality.

Fresh browser renders used the local client and packaged Markdown assets in isolated headless Brave. Simulated responses exercised an empty chat, a deep research draft and a reply at 320, 390, 960 and 1200 CSS pixels wide, plus the desktop memory dialog. No horizontal document overflow was observed there. This does not establish compatibility with Safari, an on-screen keyboard, real streaming or a live service.

## Start from the decision

| Human need | Presentation | Smallest useful check |
| --- | --- | --- |
| Where am I? | Preserve a title axis, selection edge and one named device. | Cover the logo. Can someone still identify the current chat, model and device? |
| What can I do? | Use a button for an action, a picker for one choice, a switch for a durable grant and a readout for observed state. | Can the person predict the effect, timing and scope without trying it? |
| What changed? | Keep unaffected content at the same coordinates. Animate the changed part once. | Switch rapidly between short and long titles. The next hit target should remain under the pointer. |
| Can I trust this number? | Distinguish a forecast, downloaded size, current reading and previous test. Show units and provenance beside the number. | Compare a running model over estimated budget with an untested file. Which facts are measured? |
| What leaves my device? | Name the actual processor and destination at capture or search time. | Make the Mac unavailable. An earlier grant cannot imply a live route. |
| What if it fails? | Leave the unfinished object visible and give one relevant recovery. | Interrupt a reply after typing the next draft. Recover each separately, with no duplicate send. |

## What to change first

1. **Keep the eye still.** In [ChatRow](../../../../Sources/MaxPlus/Conversations/Sidebar.swift#L242-L295), selection can increase line limits and optional icons change title alignment. Keep the line budget constant per mode and reserve glyph space. Preserve full text via accessible labels and focused detail. Let larger text reflow. In [PreferencesWindow](../../../../Sources/MaxPlus/Preferences/PreferencesWindow.swift#L34), the detail already uses an identity transition. Check the entry modifier and rapid replacement before adding another animation. The historical ghosting complaint remains unverified on the current build.
2. **Tell the truth about resources.** [BudgetGauge](../../../../Sources/MaxPlus/Models/LocalModelCard.swift#L3-L20) caps the fill at one. In the saved Build 6 example, two estimates show identical full bars. Max Plus is ready with an estimated 31.59 GB against a 23.62 GB budget. That is not a live pressure measurement. Keep the active row, display estimated overage as text, and put measured peaks and test dates in details. Distinguish declared vision from verified media input. Keep the last successful choice during a test and display a failure to restore explicitly.
3. **Bring browser identity forward.** [The web stylesheet](../../../../Service/app/chat.html#L187-L206) overlays an earlier theme. Consolidate the final styles before adding variations. Remove stale Swift copy from [search descriptions](../../../../Service/app/controls.js#L4-L10). Describe the actual provider and outbound data. Keep per-browser storage explicit. Match the native controls by role and order. At 320 px the idle placeholder wrapped after a reply and the composer measured 120 px tall. A short placeholder gives that line back to the conversation. Move attachment rules to the attachment control.
4. **Keep continuation distinct.** [Phone library](../../../../iPhone/LibraryView.swift) and [Mac draft handoff](../../../../Sources/MaxPlus/Continuity/PhoneHandoffBar.swift) should show the origin, age, object and action in the same order. Use “Continue here” for a chat and “Review draft” for unsent text. Suppress private content when locked. Once the app is open, keep the connection state separate from engine readiness.
5. **Show one outcome per event.** Give [voice](../../../../Sources/MaxPlus/Voice/LiveSession.swift#L198-L211) a stage-specific recovery before decorating its errors. Keep confirmed words beside the composer. Give [the menu](../../../../Sources/MaxPlus/Components/QuickMenu.swift) one operation and an engine detail link. In [Live Activities](../../../../iPhone/Activity/VoiceWidget.swift), preserve the device silhouette independent of color. When stale, remove the active indication. Opening a failed transfer notification should return to the exact object in Downloads.

## Measured visual checks

These ratios use the sRGB token values on opaque backgrounds. They do not cover system colors, transparency, font rendering or all appearances. The [W3C guidance for ordinary text](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) uses 4.5 to 1. Check the result before rounding.

| Foreground on background | Approximate contrast | Consequence |
| --- | ---: | --- |
| Web muted #727272 on rail #F6F6F3 | 4.44 | The 12 px Recents label misses the target. Darken the rail label. |
| Same muted text on web canvas #FEFEFD | 4.77 | A canvas-only check would have missed this. |
| Native muted #646568 on light rail #F7F7F8 | 5.44 | A better starting pair for the web rail. |
| Native muted #A0A1A8 on dark rail #151617 | 7.04 | Check selected and hover fills separately. |

The [web editor](../../../../Service/app/chat.html#L137) removes its outline, while [the mode picker](../../../../Service/app/controls.css#L27) exposes a focus treatment. Give keyboard focus a visible edge around the editor without changing its dimensions. Test tabbing through attachment, mode, effort, input, send and memory controls in their actual navigation order. Verify focus returns to the opener after a dialog.

## Keep the system small

- Keep [InterfaceTheme](../../../../Sources/MaxPlus/Components/InterfaceTheme.swift), [PhoneStyle](../../../../iPhone/PhoneStyle.swift) and CSS as platform owners. Compare a small sample of equivalent states. No new token compiler, font or component library. Retain native sizing and preserve user choices.
- Use [InterfaceMotion](../../../../Sources/MaxPlus/Components/InterfaceMotion.swift) for touch, reveal, movement and completion. Preserve the existing [editor anchor](../../../../Sources/MaxPlus/Chat/ChatMotion.swift). Avoid an independent clock per row. Stop activity on completion, cancellation, lock, invisibility or reduced motion. Test interrupted transitions in addition to stills.
- Pair a normal specimen with its hardest neighbor. Try mixed writing directions, large text, high contrast, a long model identifier, a missing attachment, a disappearing device, a duplicate draft and a failed rollback. Reuse the current gallery. Use synthetic data and compare the same build, scale and locale before accepting a new baseline.
- In the next peer review, compare the same task at the same width, capture the quiet and failure states, then identify the specific method worth borrowing. A source-only finding establishes behavior. A visual claim requires a rendered example. Keep the source, version and limitations next to the recommendation.

Useful precedents include [Linear’s attention to navigation hierarchy](https://linear.app/now/how-we-redesigned-the-linear-ui), [Geist type roles](https://vercel.com/geist/typography), [Geist border ownership](https://vercel.com/geist/colors) and [Cloudflare’s theme work](https://blog.cloudflare.com/dark-mode/). The [earlier peer review](ResearchFindings.md#interaction-fixtures) covers model inspectors, pairing stages and settings behavior.
