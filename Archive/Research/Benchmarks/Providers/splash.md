# Physical Splash screen

`splash.py` uses the real runtime launcher, unmodified standard `app/server.py`
request handlers, production Swift request encoding and Studio 5 campaign scheduler.
The router module is imported and only its API/listen port globals are changed.
No existing provider helpers, assets, engine binaries, routes or profiles are edited.

Run `python3 -B Benchmarks/Providers/link.py .` after the coordinated debug build to link the updated `Screen.swift`.
Supply real existing local paths; the invocation prints a plan unless `--run` is added:

```sh
python3 -B Benchmarks/Providers/splash.py --core '/path/Heretic Max Plus' --model '/path/Heretic-Focus' --draft '/path/Qwen4-35B-A3B-DFlash2' --evidence '/path/new-evidence-directory'
python3 -B Benchmarks/Providers/splash_test.py
```

For physical execution, add `--run` and launch in the background with output
redirected to a new log. This harness does not detach itself. `--timeout` bounds
startup and each screen separately (default 1200 seconds); `--max-blocks` bounds
the campaign (default 13). Do not run another benchmark or build concurrently.

The first block uses the original Max Plus defaults with automatic verification, 100% GPU share, INT8 KV, BF16 state and exact cached states. Swift writes `next.json` with
`verification`, `gpu`, `format` and `stage` (`pilot` or `confirmation`), or null
to finish. Each requested block gets new isolated processes, ephemeral loopback
ports, SPLASH_DATA_DIR and TMPDIR. Campaign partial state persists only in its
private temporary folder; each block's evidence is copied before cleanup.

Disk policy is exactly **1GiB nonpersistent disk, 4K history spacing**. Neither
`--persistent-cache` nor `--cache-dir` is passed. The latter requires persistence.
The native temporary slot files are created under TMPDIR and immediately unlinked;
no user prefix-cache directory participates. Child process groups receive TERM,
then KILL after a ten-second grace period; isolated listeners must disappear.
Interrupt and termination signals unwind the same cleanup path.

The standard launcher still creates its own ephemeral-port serve records/locks in
the real user's Splash runtime directory. SPLASH_DATA_DIR does not relocate these;
keeping the real HOME preserves the runtime's installation upgrade lock.
No existing production record is modified. Existing listeners are only read.

Each block requires normal host pressure to begin. A transient warning while weights load is allowed. Strict measurement requires normal host and worker pressure. Known production API listeners at 8824/8834/8844/
8854/8864 must report released weights, no restore and no queued/active work.
Unknown status, critical pressure, routing failures, live-setting mismatch and any
production activation abort the run. Checks run before launch and once per second
during startup and each screen. Swift adds per-reply headroom checks. There is no
release request, production shutdown, install, restore or activation action.

`--diagnostic` permits warning pressure during measurements, keeps the 22 GiB ceiling and stops on capacity or Metal failures. It sets SPLASH_DIAGNOSTIC=1 for Swift, and records diagnostic intent in
identities.json. Use a separate new evidence directory. Diagnostic observations
cannot establish a performance recommendation or activate a winner.

Live settings checked: `verify_rows`, `gpu_share.percent`, `identity.kv.format`,
`disk.persistent == false`, `disk.limit_bytes == 1073741824`, memory pressure and
thermal state. Evidence preserves full pre/post status and production snapshots,
commands, settings, subprocess logs and Swift partial/terminal outputs. Identities
contain SHA256 of launcher, engine, Metal library, standard router and linked Swift
screen. Model identity fingerprints JSON contents plus safetensors size/mtime;
it is explicitly **not** a full weight-content hash.

A read-only 8864 status check confirmed released=true,
restoring=false, idle_release_seconds=600 and no active/queued requests. A listener
remaining alive does not imply weights remain resident. Existing process overhead
remains in memory after weight release. No action was taken against that engine.
