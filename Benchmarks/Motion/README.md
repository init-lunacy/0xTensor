# Measuring the effect of the native UI

Build the release dependencies once with SwiftPM on macOS 26. Freeze the baseline before editing. Both builds use the same compiled package dependencies and comparison driver.

```sh
swift build -c release --disable-automatic-resolution
ditto Sources/MaxPlus .build/baseline-source
python3 Benchmarks/Motion/build.py .build/baseline-source .build/motion-A
# After editing
python3 Benchmarks/Motion/build.py Sources/MaxPlus .build/motion-B
python3 Benchmarks/Motion/compare.py --measure --pairs 8 .build/comparison.jsonl
python3 Benchmarks/Motion/compare.py .build/comparison.jsonl
```

Use an idle, managed Max Plus engine on this Mac. For an isolated installation, set `TENSOR_MOTION_INSTALLATION` to the root of the verified running service for both arms. The probe verifies both loopback listeners. It attaches to the existing service, creates an isolated workspace with a random vault key and lays out Home in a hidden panel. The default run never orders the panel on screen. For an explicit foreground render experiment only, set `TENSOR_VISIBLE_BENCHMARK=1` for the measurement command. Do not pool results from different visibility modes. Prompts are sent through temporary chat with reasoning off. No model switching, account access or saved conversations. The probe never starts or stops the service. Generation may warm model weights and caches.

Each pair compares optimized builds in alternating AB, BA, BA, AB order. The prompt order rotates. The three tasks reproduce fixed plain text, a Markdown table and Swift code. Each arm receives an unmeasured warm-up. A released model invalidates a timed block. The script stops for a busy engine, critical memory pressure or serious thermal limits. Avoid compiling, screen recording or performing other heavy tasks during measurements.

- **speed** is engine-reported tokens per second. **effective** divides the returned completion count by wall time from Send through observed completion.
- **first** measures the first answer text at the transport. **observed** includes listener verification, UI publication and the eight-millisecond observation interval.
- **p95ms** and **late** describe main-thread display-link delivery. Late callbacks exceed 1.5 times the scheduled interval with a 60 Hz floor for the interval. Neither metric counts frames presented by the GPU.
- **gpu** is sampled system-wide AGX device utilization, including inference and unrelated processes. CPU seconds cover the probe process. Use Instruments for renderer attribution.
- The report compares arm means and resamples complete paired launches 10,000 times with a fixed seed. Confidence intervals are descriptive for this workload. Check hashes before interpreting speed. For repeat sessions of identical clients, preserve both logs and renumber the second session’s pair indices to continue the first before combining. Keep slow replies and report why additional data was collected. These tasks do not estimate reasoning quality or tool latency.

