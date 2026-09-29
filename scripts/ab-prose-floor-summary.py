#!/usr/bin/env python3
"""GM-434 S8: per-run and per-arm summary of scripts/ab-prose-floor.sh output.
usage: ab-prose-floor-summary.py <out-dir>   (reads <out-dir>/runs.tsv)
A run is "hit" when any search_code page in it carried noMatch.belowSimilarityFloor
(arm A) or lowSimilarity (arm B). "fallback" = Read/Grep/Glob calls after the first
such page in that run."""
import csv, json, os, sys, random, statistics as st
BENCH = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = sys.argv[1]
rows = list(csv.DictReader(open(os.path.join(out, 'runs.tsv')), delimiter='\t'))
runs = []
for row in rows:
    if row['results_file'] == 'NONE': print('MISSING results', row); continue
    recs = json.load(open(os.path.join(BENCH, 'results/token-economy', row['results_file'])))
    for r in recs:
        tr = os.path.join(BENCH, 'results/transcripts', row['transcripts'],
                          f"{r['corpusId']}-{r['taskId']}-{r['arm']}-rep{r['repetition']}.ndjson")
        calls = []; pend = {}; hit_at = None; verdicts = []
        if os.path.exists(tr):
            for ln in open(tr):
                try: o = json.loads(ln)
                except Exception: continue
                m = o.get('message')
                if not isinstance(m, dict) or not isinstance(m.get('content'), list): continue
                for c in m['content']:
                    if c.get('type') == 'tool_use':
                        calls.append(c['name'].split('__')[-1]); pend[c['id']] = len(calls) - 1
                    elif c.get('type') == 'tool_result' and c.get('tool_use_id') in pend:
                        i = pend[c['tool_use_id']]
                        if calls[i] != 'search_code': continue
                        txt = json.dumps(c.get('content'))
                        v = 'noMatch' if 'belowSimilarityFloor' in txt else 'lowSim' if 'lowSimilarity' in txt else 'partial' if '\\"partial\\"' in txt else 'ok'
                        verdicts.append(v)
                        if v in ('noMatch', 'lowSim') and hit_at is None: hit_at = i
        fb = sum(1 for n in calls[hit_at + 1:] if n in ('Read', 'Grep', 'Glob')) if hit_at is not None else None
        tot = r['inputTokens'] + r['outputTokens'] + r['cacheReadTokens'] + r['cacheCreationTokens']
        runs.append(dict(arm=row['arm'], round=row['round'], rep=r['repetition'], task=r['taskId'],
                         ver=r.get('gmeshVersion'), status=r['status'], ok=bool(r.get('oraclePassed')),
                         tokens=tot, reread=r['cacheReadTokens'], turns=r['numTurns'], calls=len(calls),
                         sc=calls.count('search_code'), verdicts=verdicts, hit=hit_at is not None, fb=fb,
                         transcript=os.path.exists(tr), uptime=row['uptime'], real=row['real'], user=row['user'], sys=row['sys']))
with open(os.path.join(out, 'per-run.tsv'), 'w') as f:
    keys = ['arm','round','rep','task','ver','status','ok','tokens','reread','turns','calls','sc','hit','fb','verdicts','uptime','real','user','sys']
    f.write('\t'.join(keys) + '\n')
    for x in runs: f.write('\t'.join(str(x[k]) for k in keys) + '\n')
def ci(a, b, n=4000):
    """bootstrap 95% CI of mean(b) - mean(a)"""
    if len(a) < 2 or len(b) < 2: return None
    rnd = random.Random(0); d = []
    for _ in range(n):
        d.append(st.mean(rnd.choices(b, k=len(b))) - st.mean(rnd.choices(a, k=len(a))))
    d.sort(); return (d[int(.025*n)], d[int(.975*n)])
def fmt(v): return f"{v:,.1f}" if isinstance(v, float) else str(v)
print('versions:', sorted({(x['arm'], x['ver']) for x in runs}), ' missing transcripts:', sum(not x['transcript'] for x in runs))
print('verdicts per arm:', {a: sorted({v for x in runs if x['arm']==a for v in x['verdicts']}) for a in ('A','B')})
for task in sorted({x['task'] for x in runs}):
    for subset in ('all', 'hit'):
        print(f"\n== {task} [{subset} runs]")
        print('arm  n  pass  mean_tokens  mean_reread  mean_calls  mean_sc  mean_fallback_after_hit')
        g = {}
        for a in ('A', 'B'):
            xs = [x for x in runs if x['arm']==a and x['task']==task and (subset=='all' or x['hit'])]
            g[a] = xs
            if not xs: print(a, 0); continue
            fbs = [x['fb'] for x in xs if x['fb'] is not None]
            print(a, len(xs), f"{sum(x['ok'] for x in xs)}/{len(xs)}", fmt(st.mean(x['tokens'] for x in xs)),
                  fmt(st.mean(x['reread'] for x in xs)), fmt(st.mean(x['calls'] for x in xs)),
                  fmt(st.mean(x['sc'] for x in xs)), fmt(st.mean(fbs)) if fbs else '-')
        for k in ('tokens', 'calls', 'fb'):
            a = [x[k] for x in g['A'] if x[k] is not None]; b = [x[k] for x in g['B'] if x[k] is not None]
            c = ci(a, b)
            if c: print(f"  B-A {k}: {st.mean(b)-st.mean(a):+,.1f}  95% CI [{c[0]:+,.1f}, {c[1]:+,.1f}]")
