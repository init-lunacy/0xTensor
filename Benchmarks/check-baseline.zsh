#!/bin/zsh
# Compile the exact 3.0 optimizer separately. Only the new harness fields
# need a compatibility shim. No writes inside the original checkout.
set -euo pipefail
cd "${0:A:h:h}"
src="../Max Plus Studio 3/Sources/MaxPlus"
base=.build/reference
mkdir -p "$base"
cat > "$base/Compatibility.swift" <<'SWIFT'
enum SearchRevision:String {
    case efficient="inaccessible"
    func plan(_ round:SearchRound,gaps:[StudioAxis]) throws -> SearchStep {fatalError("Unsupported by 3.0")}
}
extension StudioOptions {
    var planner:SearchRevision? {
        get {nil}
        set {precondition(newValue==nil)}
    }
}
SWIFT
swiftc -swift-version 6 -parse-as-library -O -whole-module-optimization -num-threads 4 Benchmarks/Optimizer/*.swift "$base/Compatibility.swift" "$src"/{Engine/Profile,Lab/Experiment,Lab/AutoSelection,Lab/AdaptiveScreen,Lab/Discovery,Lab/DiscoveryRecipe,Lab/FeedbackSearch,Lab/PilotDeadline,Lab/SearchReview,Conversations/Models}.swift "$src"/Optimizer/*.swift -o "$base/reference"
"$base/reference" blind 1000 96 16 0 3.0 cold > "$base/frozen.jsonl"
grep '"method":"3.0"' Docs/Auto/Studio31/Blind/traces.jsonl > "$base/replayed.jsonl"
cmp "$base/frozen.jsonl" "$base/replayed.jsonl"
wc -l "$base/frozen.jsonl"
