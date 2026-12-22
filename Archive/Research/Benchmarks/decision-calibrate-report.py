#!/usr/bin/env python3
"""Exact Clopper-Pearson bounds; no optional scientific packages required."""
import hashlib
import json
import math
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def cdf(k, n, p):
    if k < 0:
        return 0.0
    if p == 0:
        return 1.0
    if p == 1:
        return float(k >= n)
    return min(1.0, sum(math.exp(math.lgamma(n+1)-math.lgamma(i+1)-math.lgamma(n-i+1)
                               + i*math.log(p)+(n-i)*math.log1p(-p)) for i in range(k+1)))


def bounds(k, n, alpha):
    def root(k, target):
        lo, hi = 0.0, 1.0
        for _ in range(70):
            p = (lo+hi)/2
            if cdf(k, n, p) > target:
                lo = p
            else:
                hi = p
        return (lo+hi)/2
    return (root(k-1, 1-alpha) if k else 0.0,
            root(k, alpha) if k < n else 1.0)


def main(directory, binary, scratch, mode="128"):
    out = Path(directory)
    rows = [json.loads(x) for x in (out/'Calibration.jsonl').read_text().splitlines()]
    groups = defaultdict(list)
    for row in rows:
        s = row['scenario']
        groups[(row['policy'], s['family'], s['objective'], s['gain'], s['lostID'])].append(row)
    summaries = []
    for (policy, family, objective, gain, lost), group in sorted(groups.items()):
        n = len(group)
        approved = sum(r['approved'] for r in group)
        lo, hi = bounds(approved, n, .05)
        corrected_lo, corrected_hi = bounds(approved, n, .05/24)
        summary = dict(policy=policy, family=family, objective=objective, trueGain=gain, lostID=lost,
                       n=n, approved=approved, lower95=lo, upper95=hi,
                       lowerFamilywise95=corrected_lo, upperFamilywise95=corrected_hi,
                       falseApprovals=sum(r['falseApproval'] for r in group),
                       guardViolations=sum(r['guardViolation'] for r in group),
                       abstentions=sum(r['outcome']=='Inconclusive' for r in group),
                       keeps=sum(r['outcome']=='Keep current' for r in group),
                       meanSeconds=statistics.mean(r['seconds'] for r in group),
                       meanReplies=statistics.mean(r['replies'] for r in group))
        if policy != 'keep' and not lost and gain in (0, .10):
            summary['engineeringTargetMet'] = corrected_hi <= .05 if gain == 0 else corrected_lo >= .80
        summaries.append(summary)
    stability = [json.loads(x) for x in (out/'Stability.jsonl').read_text().splitlines()]
    changes = sum(r['accepts1000'] != r['accepts10000'] for r in stability)
    summary = {'schema':'decision-calibration-v1', 'simulationOnly':True,
               'boundDefinition':'Exact one-sided Clopper-Pearson; each direction 95%; also alpha=.05/24 for declared equality/10% targets across 3 families x 2 objectives x 2 versions.',
               'limitations':[
                   'Deterministic seeded synthetic worlds are not device measurements or held-out real workloads.',
                   'Common ceiling of 660 replies, six launches, 3600 seconds; actual cost differs and is reported.',
                   'Task perturbations are shared by both passes. Launch noise is sampled separately by block.',
                   'First-text v5 is deliberately diagnostic until supported by calibration policy; power can be zero.',
                   'Bootstrap seed is production fixed; stability varies scenario seed, not bootstrap seed.',
                   'No on-device badge or application authority follows from simulation.'],
               'groups':summaries, 'stability':{'comparisons':len(stability),'acceptanceChanges':changes,
                 'maxLowerDifference':max(abs(r['draws1000']['lower']-r['draws10000']['lower']) for r in stability)}}
    (out/'Summary.json').write_text(json.dumps(summary, indent=2, sort_keys=True))
    root = Path(scratch)
    files = sorted(p for p in root.rglob('*.swift') if 'module-cache' not in p.parts)
    (out/'Provenance.json').write_text(json.dumps({
        'binary':binary, 'binarySHA256':hashlib.sha256(Path(binary).read_bytes()).hexdigest(),
        'snapshot':scratch, 'sourceSHA256':{str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest() for p in files},
        'commands':[[binary,mode],[binary,'stability2' if mode == 'panel2' else 'stability']],
    }, indent=2, sort_keys=True))


if __name__ == '__main__':
    main(*sys.argv[1:])
