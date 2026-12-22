# Test inventory for research retirement

Baseline: 46 Swift files, 272 `@Test` declarations (including existing opt-in fixtures).

| Baseline file | Tests | Disposition |
| --- | ---: | --- |
| AdaptiveTests.swift | 31 | Archive research; retain actualInventoryInspectsLocalModel in LegacyProfileTests; reconstruct runtime capability/launch checks there |
| AssistantCheckTests.swift | 3 | Retain all 3; AssistantCheck helper now in test target |
| AutoTuneTests.swift | 11 | Archive search/grading; retain process inspection and empty response finalization in RuntimeRegressionTests |
| BloomTests.swift | 2 | Retain unchanged |
| BoundaryTests.swift | 6 | Retain 3 ordinary tests; archive 3 research tests and old research document fixture; bounded read uses Profile instead of Experiment |
| CatalogTests.swift | 7 | Retain 7 and add staging cleanup coverage. MLX admission/round trip uses direct Profile/Deployment; archive parameter enumeration |
| ContinuityTests.swift | 10 | Retain all 10; replace injected Lab with isolated SelectionStore |
| DirectionGalleryTests.swift | 6 | Retain 6; replace retired benchmark/studio simulation with load/reply/settings; archive historical expectations |
| DiscoveryTests.swift | 10 | Archive search/builder tests; retain saved-recipe validity and legacy key rejection in LegacyProfileTests |
| DraftTests.swift | 4 | Retain unchanged |
| EngineLaunchTests.swift | 4 | Retain all 4; provider fixture directly checks every RequestTrace condition previously in EvidenceChecks |
| EngineStatusTests.swift | 3 | Retain unchanged |
| GuardianTests.swift | 1 | Retain unchanged |
| HistoryTests.swift | 2 | Retain unchanged |
| HubTests.swift | 6 | Retain unchanged |
| InterfaceTests.swift | 8 | Retain unchanged |
| LiveVoiceTests.swift | 19 | Retain all 19; add denial → granted retry → denial regression without devices |
| LocalProbeTests.swift | 3 | Retain unchanged |
| MLXPrefixTests.swift | 4 | Retain unchanged |
| MaxPlusTests.swift | 8 | Retain unchanged |
| MotionTests.swift | 7 | Retain six motion tests and archive the campaign measurement display test |
| PlacementReservationTests.swift | 6 | Retain unchanged |
| PortableLlamaTests.swift | 2 | Retain unchanged |
| PresenceTests.swift | 3 | Retain unchanged |
| ProfileProofTests.swift | 8 | Archive trial proofs; retain visible-answer detection in RuntimeRegressionTests and prefill/key boundary in LegacyProfileTests |
| PromptEditorTests.swift | 1 | Retain unchanged |
| ResearchTests.swift | 6 | Archive complete research-only suite |
| ResponseActivityTests.swift | 4 | Retain unchanged |
| RouterAdmissionTests.swift | 4 | Retain unchanged |
| SearchTests.swift | 5 | Retain 5; add local evidence serialization test extracted from StudioTests |
| SplashTests.swift | 6 | Archive trial evidence; retain guardian compatibility and direct provider status checks in ProviderStatusTests |
| StudioMotionTests.swift | 7 | Retain unchanged |
| StudioTests.swift | 4 | Archive 3 research tests; retain alternateEvidenceUsesOnlyLocalGeneration in SearchTests |
| StudioThreeTests.swift | 1 | Archive complete research-only suite |
| StudioTwoTests.swift | 9 | Archive campaign tests; reconstruct ordinary backend/import/deployment checks in LegacyProfileTests |
| ThinkingMatrixTests.swift | 4 | Retain unchanged |
| ToolTests.swift | 1 | Retain unchanged |
| TranscriptionTests.swift | 3 | Retain all 3; replace injected Lab with isolated SelectionStore |
| TuneStorageTests.swift | 6 | Archive complete research-only suite |
| TuneTests.swift | 6 | Archive complete research-only suite |
| UpdateTests.swift | 1 | Retain unchanged |
| VerifiedSelectionTests.swift | 12 | Retain all 12; corrupt-selection Workspace uses injected SelectionStore |
| VoiceTests.swift | 4 | Retain unchanged |
| WidgetStreamTests.swift | 5 | Retain unchanged |
| WidgetTests.swift | 3 | Retain unchanged |
| WorkspaceDesignTests.swift | 6 | Retain 5 ordinary tests; archive 1 research comparison test |

## After extraction

Shipping test target: 40 Swift files, 183 `@Test` declarations. Research archive: 16 Swift files, 103 `@Test` declarations. Archive totals include mixed historical expectations; they are outside SwiftPM test discovery. Counts alone do not establish equivalence.

New runtime files: RuntimeRegressionTests.swift, LegacyProfileTests.swift, ProviderStatusTests.swift. AssistantCheck.swift is a test fixture helper, not a test declaration.

The original emptyLibraryDefersKeychainAndDoesNotClobberConcurrentCreation was already in MaxPlusTests.swift and legacyProfileAndCalibratedKeysAreDistinct already in EngineLaunchTests.swift in this snapshot; both remain. StudioMotionTests.swift contains only ordinary motion, trace, engine-state and retry coverage despite its filename; all seven tests remain. HistoryTests, archiveEncryptionRecoveryAndGC and original voice-stage tests remain.

## Permission and recovery coverage retained

- LiveVoiceTests distinguishes explicit microphone denial from connection failure, rejects stale open packets, preserves the first failure when cleanup fails, and retries the same session across denial/grant/denial. Injected access and failing transport stop before device audio.
- TranscriptionTests revokes approved Mac upload, re-enables it, and still rejects the stale upload; malformed saved permissions deny speech.
- ContinuityTests rechecks handoff authority at acceptance, blocks unauthorized/private/temporary data, and checks pairing/session conflicts.
- PlacementReservationTests rejects unauthorized, constrained and unknown-headroom loads; cancellation retains reservations until native completion.
- VerifiedSelectionTests keeps failed activation plus failed restoration durable across relaunch, cancellation-safe restoration, corrupt/newer records, publication failure, first activation, superseded intent and explicit recovery backup assertions.
- MaxPlusTests retains wrong-key/corrupt-index preservation, attachment collection, concurrent-index no-clobber and partial transcript/lock recovery. CatalogTests retains unreadable shelf preservation and missing-shelf first install behavior.

## Verification

The active target passed its first complete build and test run after extraction. New checks cover phone authorization changes and staged transfer cleanup. Existing opt-in fixtures retain their opt-in conditions. The [execution record](../../Docs/ImplementationPlan.md#execution-record) distinguishes local tests from physical release checks.
