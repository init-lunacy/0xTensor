# On-device weight calibration

`Build/Calibrate.py` adapts `work/reason/cal.py`'s weighted affine fit. It rebuilds only the pinned Trial adapter's 44 target projections from the already-fused BF16 tensors and importance vectors in `work/tune/raw`. It does not merge the adapter a second time. Untouched checkpoint tensors are APFS clones of Heretic M4. Linear attention importance ordering follows the existing calibration experiment. Both orientations and the original affine fit remain candidates after BF16 rounding; each tensor must have weighted error no worse than the rounded baseline.

The application must stop inference before invoking:

```text
backend/runtime/python/bin/python3 -I -B Contents/Resources/Calibrate.py ABSOLUTE_OUTPUTS_DIR BITS GROUP
```

`BITS` is 4 or 8; `GROUP` is 32 or 64. No network, downloads, engine control or subprocesses are used. NumPy is required in the existing runtime. The only CLI output destination is `~/Library/Application Support/Heretic Max Plus/Models/Calibrated-BITS-GROUP`. The fixed folder name identifies format parameters; the structured result also has an explicit schema version. It is never overwritten. Existing folders are reused only after complete inventory, SHA256, tensor topology and provenance verification; corruption requires a separate explicit removal decision.

Inputs are resolved from the absolute outputs root: Swift Local's Imprint config/index, Heretic Trial's adapter config/weights/provenance, Heretic M4's model and SHA256 manifest, and `../work/tune/raw`. Ninety-four embedded hashes pin the calibration inputs and the original model manifest. Every cloned base file is hashed against that pinned manifest. Input paths reject symlinks; raw/config/adapter hashes are rechecked before publication. This detects accidental modifications, rather than trusting a newly generated manifest. Intentional model/input updates require a reviewed update to the embedded pins. The model manifest's replacement config, index and old `heretic.safetensors` are unused; newly generated equivalents replace them.

Builds hold one nonblocking file lock across variants and use one NumPy thread, eight row slabs per tensor and a sequential tensor loop. At least 1.5 GiB free space is required. Files are created in a private staging directory beside the destination; cloned checkpoints use the public `clonefile` API with no allocating-copy or hardlink fallback. Failure on a non-APFS volume is intentional. Generated data, index and config are verified and fsynced; files are private (`0600`) and the new folder is `0700`. Darwin `renamex_np(RENAME_EXCL)` publishes atomically without replacing an existing destination. Ordinary failure, SIGINT and SIGTERM clean only the current staging folder. SIGKILL/power loss can leave a hidden `.calibrating-*` folder; it is never selected or automatically reused. Such leftovers are intentionally not deleted by a subsequent build.

Each flushed stdout line is JSON. `progress` events contain `message`, `completed`, `total`; tensor events also contain `metrics`. `complete` contains `path`, `reused` and `result`. `error` contains `message` and exits nonzero. The UI can display message/counts without exposing filesystem contents. Completion result fields include `schema`, `bits`, `group_size`, `inputs_sha256`, `files_sha256`, aggregate weighted and baseline error, and per-tensor metrics. `calibration.json` inside the completed folder is the persistent result; its inventory covers every other file. Weighted error is a calibration metric, not a quality or benchmark claim.

## Isolated verification

Import via `importlib.util.spec_from_file_location`; importing does not build. `selftest()` checks packing, BF16 rounding and argument rejection with no filesystem writes. For one complete calibration, call:

```python
path = module.build(absolute_outputs, 4, 64,
                    destination_root=absolute_workspace / 'work/native/calibration-test')
```

The destination override is import-only and is not accepted by the shipping CLI. It isolates a real full-checkpoint fixture and result under `work/native`, with no Application Support writes. Calling the same build again exercises full integrity-checked reuse. Full calibration/benchmark execution is intentionally deferred until the lead's go-ahead; no performance or model-quality claims follow from source review or the lightweight self-test.

## Verification evidence

One complete 4-bit/group-64 calibration ran on the reference Mac. It completed in **39.977 seconds** and published only `work/native/calibration-test/Calibrated-4-64`. All 44 target tensors passed the rounded weighted-error guard. Aggregate error was **2976.990016123872**, versus **4096.708833993815** for the baseline, ratio **0.7266784476898381**. There are 24 model files plus `calibration.json`.

The rebuilt `heretic.safetensors` SHA256 is `d5b37945f412ca4d2ee527306efabc31ad888a671a0431a61f0c8e350135a2ba`, byte-identical to the pinned existing Heretic M4 calibration. Full inventory/provenance/tensor verification reused the fixture in **14.369 seconds**. Raw logs: `work/native/calibration-test.log`, `work/native/calibration-reuse.log`; structured results are in the fixture's `calibration.json`. Lightweight self-tests passed for 4/8-bit pack round-trips, exact BF16 values and rejection of unsupported bit/group combinations. Only the 4-bit/group-64 combination received this complete checkpoint build; no inference or application was launched by this worker.

An accidental-modification test appended one byte to the fixture's `generation_config.json`. Reuse rejected it with `Existing calibrated model failed integrity check`; the fixture was then restored and its original pinned output hash rechecked. Raw log: `work/native/calibration-corruption.log`. Production input directories were never edited and no Application Support files were written.
