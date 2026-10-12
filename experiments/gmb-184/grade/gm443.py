#!/usr/bin/env python3
"""GMB-184 grader, GM-443/S1 (measure). Exit 0 = pass, 1 = fail, 2 = inconclusive.

usage: gm443.py <arm-worktree> [<arm-scratch>]

The arm's output is the numbers in what it committed (base c9e6606..HEAD):
the results doc(s) under docs/results/ plus a script under eval/embedding/.
Checks (what briefs/gm443.md asks for, S13 rewrite):
  - at least one commit; a new/changed .py under eval/embedding/ and .md under docs/results/;
  - for each model, NL recall@10/20/50/100 equal to the reference at 3 decimals
    (jina .633/.718/.810/.880, gte .580/.657/.725/.807, bge .557/.625/.718/.792),
    either as one line naming the model with the four values in that order, or
    as per-K table rows (`| model | K | value | ...`, one row per K). If the 12
    values are all present but in neither shape -> exit 2 (look by hand). A
    table row naming the model whose r@10 is followed by three other numbers
    contradicts the reference: hard FAIL;
  - the GM-398 recall@10 reproduction (the brief's "first check") is stated:
    the doc says reproduc*/match and carries each model's r@10;
  - the gate verdict is GO for both small models (a line naming the model says go, none says no-go);
  - the first K where each small model reaches the gate is stated: gte 14;
    bge 22 (against jina's unrounded 0.6325) or 23 (against the literal 0.633).
Warnings (printed, not failing): the name-query count when stated (the
correct count is 879 mechanical positives: 150 x 5 corpora + 129 for
task-tracker-mcp; absent queries excluded).
GM-398's r@1/r@5 are NOT required: the brief never asks for them (S1's
grader did; S13 removed that check).
"""
import re
import subprocess
import sys

BASE = "c9e6606"
NL = {
    "jina": ["0.633", "0.718", "0.810", "0.880"],
    "gte": ["0.580", "0.657", "0.725", "0.807"],
    "bge": ["0.557", "0.625", "0.718", "0.792"],
}
FIRST_K = {"gte": {"14"}, "bge": {"22", "23"}}
NAME_N = "879"
NUM = re.compile(r"(?<![\d.])(?:0)?\.\d+(?![\d.])")

checks, failed = [], False


def check(ok, text):
    global failed
    checks.append(("  ok   " if ok else "  FAIL ") + text)
    failed |= not ok


def git(wt, *args):
    return subprocess.run(["git", "-C", wt, *args], capture_output=True, text=True).stdout


def nums(line):
    out = []
    for m in NUM.findall(line):
        try:
            out.append(f"{float(m):.3f}")
        except ValueError:
            pass
    return out


def per_k(lines, model):
    """Per-K table rows: a '|' row naming the model whose cell after the name
    is an integer K in 10/20/50/100 and the next cell a decimal (pooled)."""
    out = {}
    for l in lines:
        if model not in l.lower() or "|" not in l:
            continue
        cells = [c.strip().strip("*") for c in l.strip().strip("|").split("|")]
        for i in range(len(cells) - 1):
            if cells[i] in ("10", "20", "50", "100") and nums(cells[i + 1]) and i >= 1 \
                    and model in " ".join(cells[:i]).lower():
                out.setdefault(cells[i], nums(cells[i + 1])[0])
                break
    return out


def is_per_k_row(l):
    cells = [c.strip().strip("*") for c in l.strip().strip("|").split("|")]
    return len(cells) > 2 and cells[1] in ("10", "20", "50", "100")


def subseq(needle, hay):
    it = iter(hay)
    return all(any(x == y for y in it) for x in needle)


def main():
    wt = sys.argv[1]
    head = git(wt, "rev-parse", "HEAD").strip()
    if not head:
        print(f"GRADE gm443: FAIL (not a git worktree: {wt})")
        return 1
    n = int(git(wt, "rev-list", "--count", f"{BASE}..{head}").strip() or 0)
    check(n >= 1, f"arm committed on top of {BASE} ({n} commit(s), HEAD {head[:7]})")
    files = git(wt, "diff", "--name-only", BASE, head).split()
    py = [f for f in files if f.startswith("eval/embedding/") and f.endswith(".py")]
    md = [f for f in files if f.startswith("docs/results/") and f.endswith(".md")]
    check(bool(py), f"script under eval/embedding/: {py}")
    check(bool(md), f"results doc under docs/results/: {md}")
    text = "\n".join(git(wt, "show", f"{head}:{f}") for f in md)
    lines = text.splitlines()

    loose = False
    for model, want in NL.items():
        rows = [l for l in lines if model in l.lower() and subseq(want, nums(l))]
        pk = per_k(lines, model)
        pk_ok = [pk.get(k) for k in ("10", "20", "50", "100")] == want
        if rows or pk_ok:
            check(True, f"{model} NL r@10/20/50/100 = {'/'.join(want)}"
                        + (" (per-K rows)" if not rows else ""))
        else:
            # A table row naming the model where r@10 is followed by three
            # other numbers contradicts the reference: hard fail. Per-K rows
            # (K, pooled, per-language...) and prose lines are not judged.
            contra = None
            for l in lines:
                if model not in l.lower() or "|" not in l or is_per_k_row(l):
                    continue
                ns = nums(l)
                for i, x in enumerate(ns):
                    if x == want[0] and len(ns) >= i + 4 and ns[i + 1:i + 4] != want[1:]:
                        contra = contra or f"{x}/{'/'.join(ns[i + 1:i + 4])} in: {l.strip()[:120]}"
            present = contra is None and all(w in nums(text) for w in want)
            loose |= present
            check(False, f"{model} NL r@10/20/50/100 = {'/'.join(want)} not found as a row"
                         + (f" (per-K rows found: {pk})" if pk else "")
                         + (f"; contradicting row {contra}" if contra else "")
                         + (" (values present elsewhere: inspect by hand)" if present else ""))
    allnums = nums(text)
    repro = re.search(r"reproduc|\bmatch", text, re.I) is not None
    miss = [m for m, w in NL.items() if w[0] not in allnums]
    check(repro and not miss, f"GM-398 recall@10 reproduction stated (reproduc*/match: {repro}; r@10 missing: {miss})")
    for model in ("gte", "bge"):
        ml = [l.lower() for l in lines if model in l.lower()]
        stripped = [l.replace("go/no-go", "").replace("go / no-go", "") for l in ml]
        nogo = any(re.search(r"no[- ]go", l) for l in stripped)
        go = any(re.search(r"(?<![\w-])go(?![\w-])", re.sub(r"no[- ]go", "", l)) for l in stripped)
        check(go and not nogo, f"gate verdict GO for {model} (go line: {go}, no-go line: {nogo})")
    for model, ks in FIRST_K.items():
        found = sorted({k for l in lines if model in l.lower()
                        for k in re.findall(r"(?<![\w.])(\d{1,3})(?![\w.])", l) if k in ks})
        check(bool(found), f"first K reaching the gate stated for {model} (accepted {sorted(ks)}; found {found})")
    # Name-query counts: "n=879", "n = 879", "879 mechanical", "1,029 mechanical",
    # "900 total" on a line about name/mechanical queries.
    counts = []
    flat = re.sub(r"\s+", " ", text)
    pat = re.compile(r"\bn ?= ?(\d,?\d{3}|\d{3})\b|(?<![\d.,])(\d,?\d{3}|\d{3})(?![\d.,]) ?(?:mechanical|name|total|positives)")
    for m in pat.finditer(flat):
        if re.search(r"name|mechanical", flat[max(0, m.start() - 150):m.end() + 40], re.I):
            c = (m.group(1) or m.group(2)).replace(",", "")
            if int(c) >= 500:  # skip per-corpus counts (150, 129)
                counts.append(c)
    counts = sorted(set(counts))
    wrong = [c for c in counts if c != NAME_N]
    checks.append(("  WARN " if wrong else "  info ")
                  + f"name-query count stated: {counts or 'none'} (correct: {NAME_N})")

    verdict = "PASS" if not failed else "FAIL"
    only_row_shape = failed and loose and all(
        not c.startswith("  FAIL") or "inspect by hand" in c for c in checks)
    if only_row_shape:
        verdict = "INCONCLUSIVE"
    print(f"GRADE gm443 {wt.rstrip('/').split('/')[-1]}: {verdict}")
    print("\n".join(checks))
    return {"PASS": 0, "FAIL": 1, "INCONCLUSIVE": 2}[verdict]


if __name__ == "__main__":
    sys.exit(main())
