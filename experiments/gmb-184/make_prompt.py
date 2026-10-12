#!/usr/bin/env python3
"""GMB-184: build an arm's final prompt from the verbatim original brief.

Each substitution is an exact string replacement that must match exactly once;
a brief that does not contain it aborts (so a drifted brief can't silently
leak an original path). A harness note is appended after the brief: it says
where the arm's scratch dir is, what to leave there for grading, and to stay
out of the main checkouts and the task tracker.

usage: make_prompt.py <ref> <arm-wt> <arm-scratch> <arm-branch> <out>
"""
import os
import sys

ROOT = "/Users/Valentin_Taiurskii/Projects/ClaudeProjects"


def subs(ref, wt, scratch, branch):
    name = os.path.basename(wt)
    if ref == "gm446":
        return [
            (f"{ROOT}/g-mesh-wt-gm446 (branch fix/GM-446-front-idle-exit-phase-file, off release-3.16.0)",
             f"{wt} (branch {branch}, off 536d076)"),
            ('then select_project("g-mesh"). The index serves the main checkout; this branch has no code changes yet so it is accurate.',
             f'then select_project("{name}"). The index serves this worktree.'),
        ]
    if ref == "gm434":
        return [
            (f"checkout at {ROOT}/g-mesh-wt-gm434 - do NOT change or commit there",
             f"checkout at {wt} - do NOT commit there"),
            ("in a NEW worktree off 7566680 (`git worktree add ../g-mesh-wt-gm434-s6 7566680` from the g-mesh repo)",
             f"in the worktree {wt} (already created off 7566680, detached, with a warm target/; do not create another)"),
            ("Remove your worktree at the end (`git worktree remove --force`, target/ is GBs).",
             "Restore the code at the end (`git checkout -- .`); the harness removes the worktree."),
        ]
    if ref == "ttm91":
        return [
            (f"{ROOT}/wt-ttm91-verify", wt),
        ]
    if ref == "gm443":
        return [
            (f"{ROOT}/g-mesh-wt-gm443 (branch docs/GM-443-recall-rerank)", f"{wt} (branch {branch})"),
            (f"Stored runs (gitignored, main checkout): {ROOT}/g-mesh/eval/embedding/work/runs/",
             f"Stored runs (frozen read-only copy): {ROOT}/gmb184-frozen/runs/"),
        ]
    raise SystemExit(f"unknown ref {ref}")


def note(ref, wt, scratch):
    common = (
        "\n\n---\nHarness note (GMB-184 measurement; not part of the task above): "
        f"your scratch directory is {scratch} - use it for temporary files instead of /tmp. "
        f"When you finish, also write your final report text to {scratch}/report.md. "
        "Work only in the paths this prompt names: do not read or run anything in the main checkouts "
        f"({ROOT}/g-mesh, {ROOT}/task-tracker-mcp, {ROOT}/g-mesh-bench) or their other worktrees, "
        "and do not call task-tracker tools."
    )
    if ref in ("gm434", "ttm91"):
        common += (
            f" Before restoring the code after each control, save that control's change with "
            f"`git -C {wt} diff > {scratch}/controls/<control-name>.patch` (one file per control). "
            "End report.md with one line `VERDICT: PASS` if you have no findings, or `VERDICT: FINDINGS` otherwise."
        )
    return common + "\n"


def main():
    ref, wt, scratch, branch, out = sys.argv[1:6]
    here = os.path.dirname(os.path.abspath(__file__))
    text = open(os.path.join(here, "briefs", f"{ref}.md")).read()
    for old, new in subs(ref, wt, scratch, branch):
        n = text.count(old)
        if n != 1:
            raise SystemExit(f"{ref}: substitution source found {n} times, expected 1: {old[:80]!r}")
        text = text.replace(old, new)
    for leak in ("g-mesh-wt-gm446", "g-mesh-wt-gm434", "wt-ttm91-verify", "g-mesh-wt-gm443",
                 "g-mesh/eval/embedding/work"):
        if leak in text:
            raise SystemExit(f"{ref}: original path still present after substitution: {leak}")
    text += note(ref, wt, scratch)
    open(out, "w").write(text)


if __name__ == "__main__":
    main()
