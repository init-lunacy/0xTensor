#!/usr/bin/env python3
import sys, json, pathlib, hashlib, math, collections
OBJECTIVES=['firstStrict','firstPractical','accuracy','speedLoss','speedQuality','qualitySpeed','timingBlend','memory','routing']
def write(path, value): path.write_text(json.dumps(value, indent=2, sort_keys=True)+'\n')
def interval(k,n,alpha):
    # Exact binomial Clopper-Pearson by monotone bisection; no external packages.
    def cdf(k,p):
        if p<=0: return 1.
        if p>=1: return float(k>=n)
        return sum(math.exp(math.lgamma(n+1)-math.lgamma(i+1)-math.lgamma(n-i+1)+i*math.log(p)+(n-i)*math.log1p(-p)) for i in range(k+1))
    def solve(k,target):
        lo,hi=0.,1.
        for _ in range(60):
            mid=(lo+hi)/2
            if cdf(k,mid)>target: lo=mid
            else: hi=mid
        return (lo+hi)/2
    return [0. if k==0 else solve(k-1,1-alpha),1. if k==n else solve(k,alpha)]
mode,out=sys.argv[1],pathlib.Path(sys.argv[2])
if mode=='protocol':
    n=int(sys.argv[3]); root=pathlib.Path(sys.argv[4]); scratch=pathlib.Path(sys.argv[5])
    source_files=sorted(p for p in scratch.rglob('*') if p.is_file())
    write(out/'Source.json',{'root':str(root.resolve()),'scratch':str(scratch),'files':{str(p.relative_to(scratch)):hashlib.sha256(p.read_bytes()).hexdigest() for p in source_files}})
    write(out/'Protocol.json',{'schema':'studio5-objectives-panel-v1','countPerStratum':n,'objectives':OBJECTIVES,'noise':['task: paired task perturbation +/-6%','launch: independent block perturbation +/-4%'],'strata':['null','positive','protectedLoss','toolLoss','excessLoss','floor','lostID','screenLoss','slowdown','drift','closingControl','missingFirst'],'statisticalStrata':'task/launch x null/positive; deterministic controls one per objective/stratum','seeds':'203161117 + index*2341; deterministic219001731','predeclaredTargets':{'numericNullUpper':0.05,'numericPositiveLower':0.80,'deterministicForbiddenApprovals':0},'uncertainty':'Exact one-sided binomial limits; alpha=.05/36 for 9 objectives x 2 noises x 2 targets; no pooling','effects':'first text20%; completion10%; blends completion20% and two newly wrong full-bank IDs; timing blend completion15%+first20%; accuracy12 new full-bank hits and1 screening hit; memory20% peak; routing10% completion','limits':'firstPractical/accuracy/memory explicit2% slowdown; speedLoss/speedQuality/qualitySpeed explicit2pp loss; others strict0%. All memory ceilings22GiB. Absolute floor100% only floor adversary. All nondefault preferences retain production policy.','truthCaveat':'qualitySpeed positive is an adverse declared utility tradeoff (20% speed cannot compensate two losses). Not a detection target; measured rejection expected. Null quality worlds preserve same12 misses.','gate':'numericGate requires real scheduler reaching confirmation, replay validation, stable controls, both measured lower bounds above frozen threshold and both completion upper bounds within consent. Excludes only calibration support and reverse-order memory requirement; is NOT approval. Actual winner recorded separately.','independence':'Fresh synthetic worlds, fixed finite public106 workload; not hardware/session/population certification. Launch noise cannot be resolved by within-task bootstrap.','scope':'No local application authority, no live model, no physical timing claims.'})
    mode=sys.argv[6] if len(sys.argv)>6 else 'v1'
    if mode!='v1':
        assert mode in ['holdout','holdout-explore'] and n==512
        protocol=json.loads((out/'Protocol.json').read_text())
        protocol.update({'schema':'studio5-objectives-holdout-v2','mode':mode,'objectives':OBJECTIVES+['balanced'],
            'seeds':('407161117 + index*2341; deterministic419001731' if mode=='holdout-explore' else '307161117 + index*2341; deterministic319001731')+'; never pool with v1 or another exploration mode',
            'uncertainty':'Exact one-sided binomial limits; alpha=.05/40 for10 objectives x2 noises x2 targets; no pooling',
            'exploration':mode=='holdout-explore',
            'launchNoise':'Independent +/-4% time block perturbation, separate +/-4% peak perturbation; second B gets salt offset1013. Task perturbations remain paired.',
            'gate':'Actual scheduler/replay; stable two A controls; nonempty effects count=2*number of B final blocks; every B clears each A on gain, violation and explicit completion bound. Calibration support and memory advisory are separate from numeric eligibility.',
            'explorationScope':'Production TunePreferences currently defaults explore=true. Default holdout deliberately freezes explore=false (one provider alternative plus isolated routing/interaction). holdout-explore is a separate larger candidate-domain claim with explore=true; its outcomes may not be pooled with default. Both retain the production scheduler, finite60min ceiling and its actual reserve/coverage stops.',
            'effects':'v1 effects except: balanced40completion/20first/40quality has15% completion+20% first gain, no quality change; qualitySpeed20completion/80quality has20% completion+12 full-bank quality gains and1 pilot gain, zero losses; routing10% completion gain only on route-changed profiles (hardware-only alternatives are null).',
            'limits':'firstPractical/accuracy/memory explicit5% slowdown; adverse slowdown is8% for all holdout policies. qualitySpeed strict zero-loss consent; balanced strict zero loss/slowdown. speedLoss/speedQuality2pp loss as v1. All other limits as v1.',
            'truthCaveat':'All positive strata are beneficial utility shapes, including qualitySpeed. Accuracy baseline12 misses, repaired by candidate; pilot1 miss repaired. Balanced accuracy is unchanged. Routing changes are isolated from hardware-only alternatives.',
            'countPerStratum':512,
            'predeclaredTargets':{'numericNullUpper':.05,'numericPositiveLower':.80,'deterministicForbiddenApprovals':0},
            'authority':'Numeric calibration and actual production approvals remain separate; no automatic application claim.'})
        write(out/'Protocol.json',protocol)
else:
    protocol=json.loads((out/'Protocol.json').read_text()); rows=[json.loads(s) for s in (out/'Outcomes.jsonl').read_text().splitlines()]
    groups=collections.defaultdict(list)
    for r in rows: groups[(r['world']['objective'],r['world']['noise'],r['world']['stratum'])].append(r)
    summary=[]
    for (obj,noise,stratum),rs in sorted(groups.items()):
        n=len(rs); k=sum(r['numericGate'] for r in rs); bounds=interval(k,n,.05/(40 if protocol['schema']=='studio5-objectives-holdout-v2' else 36))
        target=None
        if noise!='deterministic':
            if stratum=='null': target=bounds[1]<=.05
            elif obj!='qualitySpeed' or protocol['schema']=='studio5-objectives-holdout-v2': target=bounds[0]>=.8
        summary.append({'objective':obj,'noise':noise,'stratum':stratum,'n':n,'numericPass':k,'actualApproval':sum(r['approved'] for r in rs),'invalidReplay':sum(r['invalidReplay'] for r in rs),'numericInterval':bounds,'targetMet':target,'outcomes':dict(collections.Counter(r['outcome'] for r in rs)),'reasons':dict(collections.Counter(r['reason'] for r in rs))})
    forbidden={'null','protectedLoss','toolLoss','excessLoss','floor','lostID','screenLoss','slowdown','drift'}
    controls=[r for r in rows if r['world']['noise']=='deterministic' and r['world']['stratum'] in forbidden]
    control_summary={'cases':len(controls),'numericViolations':sum(r['numericGate'] for r in controls),'forbiddenApprovals':sum(r['approved'] for r in controls),'lostIDInvalidations':sum(r['invalidReplay'] for r in controls if r['world']['stratum']=='lostID')}
    write(out/'Summary.json',{'deterministicControls':control_summary,'schema':'studio5-objectives-summary-v1','count':len(rows),'groups':summary,'actualApprovals':sum(r['approved'] for r in rows),'targetsMet':sum(x['targetMet'] is True for x in summary),'targetsFailed':sum(x['targetMet'] is False for x in summary)})
    lines=['# Remaining objective calibration','',f"{len(rows)} synthetic campaign executions. Real scheduler, serialized replay and production report. Numeric gates exclude policy support and memory launch-order requirement; they never authorize application.",'','| Objective | Task null/positive numeric | Launch null/positive numeric | Actual approvals |','| --- | --- | --- | --- | --- |']
    for obj in protocol['objectives']:
        cells=[]
        for noise in ['task','launch']:
            cells.append(' / '.join(f"{sum(r['numericGate'] for r in groups[(obj,noise,s)])}/{len(groups[(obj,noise,s)])}" for s in ['null','positive']))
        lines.append(f"| {obj} | {' | '.join(cells)} | {sum(r['approved'] for r in rows if r['world']['objective']==obj)} |")
    lines+=['','Exact binomial limits and corrected target outcomes are in Summary.json. Do not pool this panel with earlier completion panels. No result establishes physical provider performance, unseen prompt quality or replication.','']
    (out/'Results.md').write_text('\n'.join(lines))
