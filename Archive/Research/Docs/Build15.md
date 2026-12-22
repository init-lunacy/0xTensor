# Studio 3.5 build 15 verification

[Documentation](../../../Docs/README.md) · [Reproduce the source checks](../../../CONTRIBUTING.md#run-the-checks) · [Research study](Auto/Studio35/Report.md)

Build 15 reorganized the app, optimizer, helper process management and native screens while retaining the 3.4 planner. The reference machine was an Apple M4 with 32 GB of unified memory.

| Check | Observed result |
| --- | --- |
| Standalone source checkout | 95 Swift tests passed. Four opt-in tests were skipped. The example policy reproduced the [96-case result](Auto/Studio35/Check.json) with no model weights. |
| Installed development environment | 96 Swift tests passed with the calibration input check enabled. The live service test ran separately before and after the app update. |
| Local inference | Five fixed requests exercised calculation, Python, SymPy, image input and a PDF. All passed on both runs. |
| Backend adapters | 19 Python tests passed. A generated GGUF fixture loaded, reported memory and streamed a reply. |
| Optimizer replay | 512 frozen cases matched the 3.4 executable byte for byte. The saved [controller run](Auto/Studio34/Controller.json) reproduced the [protected decision record](Auto/Studio34/Decision.json). |
| Native benchmark | 224 simulated records matched the previous export. The isolated review screen reproduced the proposal receipt and staged the proposal without starting a live campaign. |
| Agent research | The independent client reproduced the six-policy exploration and 96-case check. All 480 paired [replication records](Auto/Studio35/Replication.jsonl) matched byte for byte. |

The 3.4 reference manifests and signed bundles are checked by [check35.zsh](../Benchmarks/check35.zsh) on the reference installation. The public source checks do not require those installed copies.

These tests establish compatibility on the recorded cases. Build 15 did not repeat the full live 106-question campaign or the public search and external tool tests. No agent proposal was deployed.
