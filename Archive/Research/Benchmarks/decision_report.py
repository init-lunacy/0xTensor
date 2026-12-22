#!/usr/bin/env python3
"""Summarize decision-mode rows with explicit denominators; never replace legacy scores."""
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def summarize(rows):
    groups = defaultdict(list)
    for row in rows:
        if 'decision' not in row:
            raise ValueError('Expected decision-mode output, not historical oracle-only rows')
        groups[(row['method'], row['terrain'])].append(row)
    result = []
    for (method, terrain), records in sorted(groups.items()):
        decisions = [row['decision'] for row in records]
        summary = {'method': method, 'terrain': terrain, 'problems': len(records)}
        for flag in ('invalidRecommendation', 'falseApproval', 'wrongPick', 'missedImprovement',
                     'abstained', 'noFeasibleSetting'):
            summary[flag] = sum(d[flag] for d in decisions)
        for field in ('bestFeasibleGain', 'bestReachedGain', 'actualGain', 'discoveryLoss',
                      'selectionLoss', 'allInSeconds', 'setupSeconds', 'requestSeconds',
                      'timeToUsefulRecommendation', 'measuredSettings', 'confirmedSettings'):
            values = [d[field] for d in decisions if d.get(field) is not None]
            summary[field] = {'mean': statistics.mean(values) if values else None, 'n': len(values)}
        summary['worstRegression'] = min(d['worstRegression'] for d in decisions)
        for field in ('lostCorrectAnswers', 'completionSlowdown', 'peakChangeGiB'):
            values = [d[field] for d in decisions if d.get(field) is not None]
            summary[field] = {'worst': max(values) if values else None, 'n': len(values)}
        summary['historicalOracleFinalistMean'] = statistics.mean(row['selected'] for row in records)
        summary['opportunityCoverageMean'] = statistics.mean(
            d['measuredSettings'] / d['domainSettings'] for d in decisions)
        result.append(summary)
    return {'schema': 'decision-summary-v1', 'simulationOnly': True,
            'costComparison': 'Same pilot allowance; observed all-in costs reported, not equalized.',
            'groups': result}


if __name__ == '__main__':
    rows = [json.loads(line) for path in sys.argv[1:] for line in Path(path).read_text().splitlines() if line]
    print(json.dumps(summarize(rows), indent=2, sort_keys=True))
