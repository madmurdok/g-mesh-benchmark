#!/usr/bin/env python3
"""GM-422 S12: D10 veto summary of scripts/d10-int8-veto.sh output.
usage: d10-int8-veto-summary.py <out-dir>   (reads <out-dir>/runs.tsv)
Tokens = input + output + cacheRead + cacheCreation of the arm's own calls.
Per task: pass count per arm; token delta = (median C - median R) / median R;
turn delta = median C - median R. The D10 rules take the median of those over tasks.
Also collects every search_code top score per (task, arm) from the transcripts,
the control that C served different vectors than R."""
import csv, json, os, sys, statistics as st
BENCH = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = sys.argv[1]
rows = list(csv.DictReader(open(os.path.join(out, 'runs.tsv')), delimiter='\t'))
runs, missing = [], []
for row in rows:
    if row['results_file'] == 'NONE': missing.append((row['round'], row['arm'])); continue
    for r in json.load(open(os.path.join(BENCH, 'results/token-economy', row['results_file']))):
        tr = os.path.join(BENCH, 'results/transcripts', row['transcripts'],
                          f"{r['corpusId']}-{r['taskId']}-{r['arm']}-rep{r['repetition']}.ndjson")
        sc_q, pend, scores = [], {}, []
        if os.path.exists(tr):
            for ln in open(tr):
                try: o = json.loads(ln)
                except Exception: continue
                m = o.get('message')
                if not isinstance(m, dict) or not isinstance(m.get('content'), list): continue
                for c in m['content']:
                    if c.get('type') == 'tool_use' and c['name'].endswith('search_code'):
                        pend[c['id']] = c['input'].get('query'); sc_q.append(c['input'].get('query'))
                    elif c.get('type') == 'tool_result' and c.get('tool_use_id') in pend:
                        cont = c.get('content'); txt = cont if isinstance(cont, str) else ''.join(x.get('text', '') for x in cont or [] if isinstance(x, dict))
                        try: body = json.loads(txt[txt.index('{'):])
                        except Exception: body = {}
                        res = body.get('results') or []
                        scores.append((pend[c['tool_use_id']], res[0].get('score') if res else None))
        runs.append(dict(arm=row['arm'], round=int(row['round']), task=r['taskId'], status=r['status'],
                         ok=bool(r.get('oraclePassed')), tokens=r['inputTokens'] + r['outputTokens'] + r['cacheReadTokens'] + r['cacheCreationTokens'],
                         turns=r['numTurns'], cost=r.get('costUsd', 0) + (r.get('judgeCostUsd') or 0), sc=len(sc_q), scores=scores,
                         transcript=os.path.exists(tr)))
json.dump(runs, open(os.path.join(out, 'per-run.json'), 'w'), indent=1)
tasks = sorted({x['task'] for x in runs})
print('runs', len(runs), 'missing invocations', missing, 'missing transcripts', sum(not x['transcript'] for x in runs),
      'non-ok', [(x['arm'], x['round'], x['task'], x['status']) for x in runs if x['status'] != 'ok'])
print('| task | R pass | C pass | R med tokens | C med tokens | tok Δ | R med turns | C med turns | turn Δ | sc calls R/C |')
print('|---|---|---|---|---|---|---|---|---|---|')
dt, dturn, pr, pc, r5 = [], [], 0, 0, []
for t in tasks:
    R = [x for x in runs if x['task'] == t and x['arm'] == 'R']; C = [x for x in runs if x['task'] == t and x['arm'] == 'C']
    if not R or not C: print('UNPAIRED', t, len(R), len(C)); continue
    a, b = sum(x['ok'] for x in R), sum(x['ok'] for x in C); pr += a; pc += b
    if a == len(R) == 5 and b <= 3: r5.append(t)
    mr, mc = st.median(x['tokens'] for x in R), st.median(x['tokens'] for x in C)
    tr_, tc = st.median(x['turns'] for x in R), st.median(x['turns'] for x in C)
    dt.append((mc - mr) / mr); dturn.append(tc - tr_)
    print(f"| {t} | {a}/{len(R)} | {b}/{len(C)} | {mr:,.0f} | {mc:,.0f} | {100*(mc-mr)/mr:+.1f}% | {tr_:g} | {tc:g} | {tc-tr_:+g} | {sum(x['sc'] for x in R)}/{sum(x['sc'] for x in C)} |")
print(f"\nrule 1 passes R {pr} C {pc} deficit {pr-pc} -> {'VETO' if pr-pc > 2 else 'ok'}")
print(f"rule 2 R 5/5 & C <=3/5: {r5} -> {'VETO' if r5 else 'ok'}")
print(f"rule 3 median token Δ {100*st.median(dt):+.1f}% -> {'VETO' if st.median(dt) > .10 else 'ok'}")
print(f"rule 4 median turn Δ {st.median(dturn):+g} -> {'VETO' if st.median(dturn) > .5 else 'ok'}")
print('cost R $%.2f C $%.2f' % (sum(x['cost'] for x in runs if x['arm'] == 'R'), sum(x['cost'] for x in runs if x['arm'] == 'C')))
# control: same query text, top score per arm
by = {}
for x in runs:
    for q, s in x['scores']:
        if s is not None: by.setdefault(q, {}).setdefault(x['arm'], set()).add(round(s, 4))
both = {q: v for q, v in by.items() if 'R' in v and 'C' in v}
diff = sum(1 for v in both.values() if v['R'] != v['C'])
print(f"control: {len(both)} search_code queries issued verbatim in both arms, {diff} with different top scores")
for q, v in list(both.items())[:5]: print('  ', q[:70], 'R', sorted(v['R']), 'C', sorted(v['C']))
