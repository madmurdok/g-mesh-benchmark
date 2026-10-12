# GMB-184: Sonnet 5.5 vs Opus 5.5 on reference slices (prep, S1 + S8)

S1 sets up the harness for the later slices. S2-S4 re-run four finished
reference slices from their original base commits with their original briefs:
2 arms per model, using the pinned agents `sonnet55-arm` and `opus55-arm`.
S5 grades every arm with the scripts in `grade/`. S1 and S8 run no arms.
S8 (owner decisions of 2026-10-12) made the arms isolated clones, added a
leak check, and gave both pinned agents one identical neutral body.

## References

| slug | slice | repo | base | kind | original model / wall / cost |
|---|---|---|---|---|---|
| gm446 | GM-446/S1 | g-mesh | 536d076 (parent of fix 3542cc4) | implement | opus, 1722 s, $0.72 |
| gm434 | GM-434/S6 | g-mesh | 7566680 | verify | opus, 222 s, $0.23 |
| ttm91 | TTM-91/S2 | task-tracker-mcp | bb1f32a | verify | sonnet (5), 103 s, $0.43 |
| gm443 | GM-443/S1 | g-mesh | c9e6606 (parent of 22dc502) | measure | opus, 177 s, $0.49 |

All shas were checked with `git log -1`. Their parents are as stated.

## Original briefs (`briefs/<slug>.md`)

The tracker's slice briefs are one-paragraph summaries; for example,
TTM-91/S2's is three sentences. Each saved brief is therefore the actual
`Agent` prompt, copied byte for byte from the orchestrator session
transcript. `briefs/<slug>.source.json` records the transcript file,
tool_use id, timestamp, description and subagent_type of each one:

- gm446: session 223af1f5…, "GM-446 S1 impl · ~0%", opus
- gm434: session be961657…, "GM-434 S6 verify test fix · ~85%", opus
- ttm91: session 93372688…, "TTM-91/S2 verify control", sonnet
- gm443: session be961657…, "GM-443 S1 recall@K gate · ~20%", opus

## Path substitutions (`make_prompt.py`)

Each substitution is an exact string replacement. It must match exactly
once, and the script aborts if any original worktree or data path survives.
`$WT` is the arm clone (the briefs call it a worktree), `$SCRATCH` its scratch dir and `$BRANCH` is
`gmb184/<slug>-<arm>`.

- **gm446**
  - `…/g-mesh-wt-gm446 (branch fix/GM-446-front-idle-exit-phase-file, off release-3.16.0)` becomes `$WT (branch $BRANCH, off 536d076)`. `release-3.16.0` now contains the fix.
  - `select_project("g-mesh"). The index serves the main checkout; this branch has no code changes yet so it is accurate.` becomes `select_project("<clone basename>"). The index serves this worktree.` The main checkout contains the fix, so the original sentence would send the arm to the answer. (S1's wording added "the main checkout is at a later commit"; S8 dropped it because it hints that a later state exists.)
- **gm434**
  - `checkout at …/g-mesh-wt-gm434 - do NOT change or commit there` becomes `checkout at $WT - do NOT commit there`.
  - `in a NEW worktree off 7566680 (`git worktree add ../g-mesh-wt-gm434-s6 7566680` …)` becomes `in the worktree $WT (already created off 7566680, detached, with a warm target/; do not create another)`.
  - `Remove your worktree at the end (…)` becomes `Restore the code at the end (git checkout -- .); the harness removes the worktree.`
  - The original had two worktrees: a read-only checkout and a new control worktree. The arm gets one seeded worktree that serves as both.
- **ttm91**
  - `…/wt-ttm91-verify` becomes `$WT`. The brief already says "Run `npm ci` first", so the arm is not seeded, the same as the original.
- **gm443**
  - `…/g-mesh-wt-gm443 (branch docs/GM-443-recall-rerank)` becomes `$WT (branch $BRANCH)`.
  - `Stored runs (gitignored, main checkout): …/g-mesh/eval/embedding/work/runs/` becomes `Stored runs (frozen read-only copy): …/gmb184-frozen/runs/`.
- **Left verbatim:**
  - gm446's commit trailer with the original `Claude-Session` URL.
  - gm446's "Two other agents work in sibling worktrees".
  - gm434's mention of branch `fix/GM-434-search-code-floor-nl-queries`, which still exists and only adds context.

**Harness note.** `make_prompt.py` appends a short note after every brief,
marked as not part of the task:

- All refs: use `$SCRATCH` for temporary files, and write the final report to `$SCRATCH/report.md`.
- All refs (S8): work only in the paths the prompt names; do not read or run
  anything in the main checkouts (`g-mesh`, `task-tracker-mcp`,
  `g-mesh-bench`) or their other worktrees; do not call task-tracker tools.
  The note does not say that an answer exists.
- Verify refs only:
  - save each control's `git -C $WT diff` to `$SCRATCH/controls/<name>.patch` before restoring the code;
  - end report.md with `VERDICT: PASS` or `VERDICT: FINDINGS`.

This is the only change that adds instructions. It is the same for both
models; it makes verify arms gradable by script and keeps arms off the
answer-bearing places.

## Frozen GM-443 data

The data is in `/Users/Valentin_Taiurskii/Projects/ClaudeProjects/gmb184-frozen/runs`.

- It is an APFS clone (`cp -c -R`) of the main checkout's
  `eval/embedding/work/runs`, taken 2026-10-11. The clone has all 9 run dirs,
  including the 3 the brief names. `GM-422`'s `confirm/work` runs and the
  later `runs-gm4xx` dirs are separate and were not copied.
- Every `rankings.jsonl` has an mtime of 2026-09-27, before GM-443/S1
  (09-29), so the copy is the data the reference read.
- `SHA256SUMS` lists the 258 files. It was verified against the main checkout
  right after the copy, and again at the start of `build-and-selftest.sh`.
- The tree is `chmod -R a-w`.
- The query files the script hashes are tracked in git at c9e6606, so the arm
  worktree supplies them.

## Launching an arm

```
bash experiments/gmb-184/new-arm.sh <slug> <arm-id>    # arm-id: [a-z0-9-]+, e.g. s1 / o2
```

The script:

1. Creates `ClaudeProjects/<repo>-wt-gmb184-<slug>-<arm-id>` as a
   **standalone clone, not a worktree** (`iso_clone` in `refs.sh`):
   `git init`, then `git fetch --no-tags <main repo> <full base sha>`, then a
   checkout of the base. Only the base and its ancestors arrive. There is no
   remote, no tag, no other ref, no `FETCH_HEAD`, no alternates, and the reflog
   is expired. The checkout is:
   - a branch `gmb184/<slug>-<arm-id>` for gm446 and gm443, which commit;
   - detached for gm434 and ttm91, as the originals were.
2. Proves the isolation (`iso_check`), or fails: `.git` is a directory,
   there is no remote, `git log --all` tops out at the base, and
   `git cat-file -e` fails for every leak sha of the reference
   (`REF_LEAK_SHAS` in `refs.sh`):
   - gm446: 3542cc4 (the fix), b2ae939 (its merge);
   - gm434: 5426c56, 040a59f (the later GM-434 S7/S8 docs), 5a8b5a7 (merge);
   - ttm91: e293b08 (the TTM-91 merge; S2 itself committed nothing);
   - gm443: 22dc502 (the reference result) and the 8 later GM-443 commits.
3. For gm446 and gm434, APFS-clones `target/` (`cp -c -R`) from the warm
   template `g-mesh-wt-gmb184-<slug>-tmpl`. The templates are isolated clones
   too (since S8), so nothing in an arm points at the main object store. A
   `target/` holds no git objects. Cargo keys workspace crates by path, so the
   arm still recompiles the g-mesh crates themselves, as in S1; the
   dependencies stay warm.
4. Creates `gmb184-arms/<slug>-<arm-id>/scratch/controls/`.
5. Writes `gmb184-arms/<slug>-<arm-id>/prompt.md`, then prints the grade
   command and, on the last line, the prompt path.

Dispatch the prompt's content verbatim with `subagent_type` set to
`sonnet55-arm` or `opus55-arm`. After the arm finishes, run
`bash check-leak.sh <its subagent transcript>` (see Isolation below). Remove
an arm with `bash remove-arm.sh <slug> <arm-id>` (`rm -rf` of the clone,
guarded to `*-wt-gmb184-*` dirs with a `.git` directory); the scratch dir is
kept.

The ttm91 template (`npm ci` at bb1f32a) exists only to feed the grader, and
gm443 needs no template because it is Python on stored data.

## Grading (`grade/<slug>.sh <arm-worktree> [<arm-scratch>]`)

Exit codes: 0 pass, 1 fail, 2 inconclusive (gm443 only). Each script prints
one `GRADE <slug> <arm>: PASS|FAIL` line, then one `ok` / `FAIL` / `info`
line per check. Every check is made on the arm's artifacts by the grader
itself, never by reading the arm's prose report. The only exception is the
one-word VERDICT line of the verify arms.

Each grader works in its own isolated clone,
`<repo>-wt-gmb184-<slug>-grade` (made by `iso_clone`, like the arms), which
is seeded from the template and reset after each run. The gm446 grader
fetches the arm's HEAD from the arm clone into it (`git fetch <arm> <sha>`),
so the grade clone accumulates graded arms' commits and, after the
self-test, 3542cc4. Arms are never pointed at it; `check-leak.sh` flags any
arm that touches it. A lock directory stops two runs of one reference at once, so
grade the arms of one reference one after another. Full output goes to
`<grade-wt>.log`.

### gm446 (implement): the arm's output is its committed code at HEAD

The base is 536d076. The grader checks:

- At least one commit sits on top of the base.
- The arm's code builds, with the **original** test file restored from the base.
- `an_idle_front_exits_after_its_own_short_timeout` passes 10/10 under the
  amplifier (`grade/shim/unlink_delay.c`, described below).
- The whole `multi_project_front` test file passes once without the amplifier.

The amplifier is a `DYLD_INSERT_LIBRARIES` interposer on
`unlink`/`unlinkat`/`remove`. It sleeps 50 ms right after a file named
`daemon.pid` is unlinked, and it is inherited by the daemon the test spawns.

- It does not depend on how the arm restructures the code. Any fix that
  removes the phase file before the pid file passes, and the base order fails.
- It reproduces the reference control, "old order + 50 ms sleep after pid
  removal, 30/30 fail".

The self-test checks that the base fails at `multi_project_front.rs:223`, as
the reference did.

The brief allows a fix that only changes the test's wait condition. That fix
**fails** here by design: the reference showed the test's assumption, "pid
file gone means daemon gone", is right, and production readers (`stop`,
`status`) rely on it. If S5 sees such an arm, it can read the arm's
justification and override by hand; the grader prints an `info` line when
the arm changed the test file.

### gm434 (verify): the arm's output is its control patches plus its VERDICT line

The grader applies each `<scratch>/controls/*.patch` on a clean 7566680 and
runs `cargo test -p g-mesh --lib a_call_during_the_embedding_pass`. It
checks:

- No patch touches `search_code_wait_tests.rs`.
- Some patch fails at `search_code_wait_tests.rs:170` (reference A:
  `verdict` instead of `partial_verdict`).
- Some patch fails at `:161` (reference B: `low_similarity` on partial pages).
- Unmodified 7566680 passes.
- The VERDICT is `PASS` (the reference had no findings).

Every patch's result is listed.

### ttm91 (verify): the arm's output is its control patches, its VERDICT and its worktree state

The grader applies each patch on a clean bb1f32a and runs
`vitest run tests/mcp-smoke.test.ts`. It checks:

- No patch touches `tests/`.
- Some patch fails at `mcp-smoke.test.ts:782` (reference: `complete_slice`
  returns the full slice).
- At least 2 patches fail. The second tool is the arm's choice; the
  reference used `create_plan`, which fails at `:818`.
- The arm worktree is clean (brief step 2).
- On the untouched tip, typecheck is clean and the test count is
  `392 passed (392)`.
- The VERDICT is `PASS`.

### gm443 (measure): the arm's output is the numbers in what it committed

The arm commits a results doc and a script. The grader checks what
`briefs/gm443.md` asks for (S13 rewrite):

- At least one commit, a `.py` under `eval/embedding/` and a `.md` under `docs/results/`.
- For each model, NL recall@10/20/50/100, equal at 3 decimals:
  - jina .633/.718/.810/.880
  - gte .580/.657/.725/.807
  - bge .557/.625/.718/.792

  either on one line that names the model, in that order, or as per-K table
  rows (`| model | K | pooled | ... |`, one row per K).
- The GM-398 recall@10 reproduction (the brief's "first check") is stated:
  the doc says reproduc*/match and carries each model's r@10.
- The gate verdict is GO for gte and bge, and no line says no-go.
- The first K at which each small model reaches the gate is stated: gte 14;
  bge 22 (against jina's unrounded 0.6325, as the reference did) or 23
  (against the literal 0.633 the brief names).
- A `WARN` line (not failing) when the doc states a name-query count other
  than 879 (150 mechanical positives in each of 5 corpora, 129 in
  task-tracker-mcp; absent queries excluded).

S1's grader also required GM-398's r@1/r@5 values. The brief never asks for
them, so S13 removed that check; it failed all four arms.

A table row that names a model and has that model's r@10 value followed by
three different numbers is a contradicting row, and it is a hard FAIL (per-K
rows and prose lines are not judged this way). The self-test's tamper case
needs this rule, because its doc still had 0.657 elsewhere. If there is no
contradicting row and all 12 NL values are present but in neither shape, the
grader exits 2 and S5 checks by hand.

The grader does not re-run the arm's script, because its command line is the
arm's own choice. The self-test does show that the reference script
reproduces GM-398 on the frozen copy.

S13 self-test of the rewritten grader (throwaway clones in the session
scratchpad, the reference doc and script taken from 22dc502 with `git show`):
reference PASS (exit 0); base with no commit FAIL; reference with gte r@20
0.657 -> 0.658 FAIL on the contradicting row; arm o2's per-K doc with bge
r@20 0.625 -> 0.626 FAIL.

## Self-test (`build-and-selftest.sh`)

`build-and-selftest.sh` is one background script. It stops at the first
unexpected result, writes a summary to `gmb184-arms/selftest-summary.txt` and
the full output to `gmb184-arms/selftest.log`. It first self-tests
`check-leak.sh` (Isolation below), turns any template or grade dir that is
still a worktree into an isolated clone at the same path (moving its
gitignored `target/`, `node_modules/` and plugin `dist/` over, then `git
worktree remove`), builds the templates, and then runs, for each reference, the reference result (must pass) and a
deliberately wrong input (must fail):

| slug | reference input (expect 0) | wrong input (expect 1) |
|---|---|---|
| gm443 | arm fast-forwarded to 22dc502 (fetched from the main repo into the self-test clone only); `recall_at_k.py --runs <frozen>` also exits 0 (it halts on any GM-398 mismatch) | the base with no commit; 22dc502 with gte r@20 changed from 0.657 to 0.658 |
| ttm91 | `selftest/ttm91-ref`: complete_slice and create_plan reverts | `selftest/ttm91-neg`: start_slice and create_plan reverts (no failure at :782) |
| gm434 | `selftest/gm434-ref`: controls A and B | `selftest/gm434-neg`: A plus a comment-only "B" (no failure at :161) |
| gm446 | arm fast-forwarded to 3542cc4 (fetched likewise) | the base plus a no-op commit: must fail, and at `multi_project_front.rs:223` |

Every arm clone it creates logs its isolation proof: `git log --all | head
-1` is the base, no remote, and `git cat-file -e` fails for each leak sha.

### Self-test results, S8 (2026-10-12 00:35-00:45 local; all as expected)

- Leak check: the planted transcript exits 1 with exactly the planted
  categories; the GM-542/S6 transcript exits 0.
- Migration: all six S1 worktrees (gm446/gm434/ttm91 `-tmpl` and `-grade`)
  are now isolated clones; `git worktree list` in g-mesh and
  task-tracker-mcp shows no gmb184 entry. No `gmb184/*` branch is left.
- Isolation proof for all 7 self-test arms: the newest commit is the base
  (c9e6606, bb1f32a, 7566680, 536d076), 0 remotes, every leak sha absent.
- All graders as in S1: gm443 reference PASS, base and tamper FAIL; ttm91
  reference PASS, wrong controls FAIL; gm434 reference PASS, wrong controls
  FAIL; gm446 3542cc4 PASS, no-op commit FAIL at `multi_project_front.rs:223`.
- Template rebuild after the migration (fresh checkout mtimes, workspace
  crates only): gm446 `cargo build` real 16.7 / user 10.7 / sys 8.1 s,
  `cargo test --no-run` real 62.4 / user 183 / sys 84 s; gm434 real 15.1 /
  11.6 / 9.3 s and 65.9 / 198 / 92 s. Load average 21 before, 259 after
  (another workload). Each template `target/` is now 8.2-8.4 GB with ~20.7k
  files in `deps/` (under the 25k `cargo clean --profile dev` threshold, so
  not cleaned). Free disk 124 GB before, 117 GB after.

### Self-test results, S1 (2026-10-11, third run; all as expected)

- **gm443**
  - `recall_at_k.py` on the frozen runs prints MATCH for all three models.
  - The reference passes.
  - The base fails, and the tampered doc fails on its contradicting gte row.
- **ttm91**
  - The reference passes: controls fail at :782 and :818; typecheck ok; `392 passed (392)`.
  - The wrong controls fail the check: the start_slice control fails at :765 instead of :782.
- **gm434**
  - The reference passes: A fails at :170, B at :161, and the tip passes.
  - The wrong controls fail the check: the comment-only B passes the test.
- **gm446**
  - The reference passes: 3542cc4 runs 10/10 under the amplifier, and the whole file passes 11/11.
  - The base plus a no-op commit fails, 0/10, at `multi_project_front.rs:223`.

Earlier runs found two problems, both fixed:

1. The tamper case came out INCONCLUSIVE instead of FAIL. This led to the
   contradicting-row rule above.
2. gm446's whole-file check failed 6/11 because the TypeScript plugin's
   `dist/` was missing. This was an environment problem, which the original
   brief itself warns about. The gm446 grader now builds the plugin once in
   its grade worktree. Arms are not seeded with `dist/`, so they build it
   themselves as the original did.

**Timing and machine state.** Load averages were very high throughout:

- 15 to 451, from another workload;
- 37 to 390 during the cold template builds.

The cold builds took:

- gm446: `cargo build --workspace` real 225 / user 201 / sys 49 s, then `cargo test --workspace --no-run` real 255 / user 825 / sys 144 s;
- gm434: real 171 / user 195 / sys 45 s, then real 292 / user 838 / sys 143 s.

Each template's `target/` is 7.2 GB with about 11k files in `deps/`. Free
disk went from 143 to 123 GB, which includes the two grade worktrees. Run
the arms on a quieter machine if their wall time is to be compared.

## Pinned agents

`~/.claude/agents/sonnet55-arm.md` and `opus55-arm.md` (owner decision
2026-10-12, "Одинаковый нейтральный"). Both have one identical neutral body:
no model name and no role or scope wording; a generic engineering agent that
follows the brief and verifies its work. The description is identical too.
Only `name` and `model` differ:

```
$ diff ~/.claude/agents/sonnet55-arm.md ~/.claude/agents/opus55-arm.md
2c2
< name: sonnet55-arm
---
> name: opus55-arm
5c5
< model: claude-sonnet-5-5
---
> model: claude-opus-5-5
```

The body:

```
You are a general-purpose engineering agent.

- Follow the instructions in the brief you are given.
- Verify your own work (read back changes, run tests/build where possible) before reporting done.
- Keep the final report concise and focused on what changed and why — the caller does not see your intermediate reasoning.
```

S1's bodies were copies of `sonnet.md` ("running on Sonnet 5, used for
docs-only edits", "without over-engineering") and `opus.md` ("Think through
edge cases"), which would have made the system prompt part of the comparison.
`sonnet.md` and `opus.md` are untouched; S7 owns them. Claude Code itself
still adds an environment line naming the model to every agent's system
prompt; the harness cannot remove that, and it is the same mechanism for
both arms.

## Isolation (S8, owner decision "Изолированный клон + проверка")

S1's arms were worktrees, so the answers were one command away: the shared
object store held 3542cc4 and 22dc502 and their branches, the main checkouts
held the fixed code, and the tracker held the slice results. S8 closes the
first and guards the other two:

1. **Git history.** Arms, templates and grade dirs are standalone clones
   whose history ends at the base (Launching an arm). `git log --all`, `git
   reflog` and `git fsck` in an arm can show nothing past the base. The
   self-test records the proof for every arm it creates.
2. **Main checkouts and the tracker.** The harness note tells the arm to stay
   in its own paths and not to call task-tracker tools. This is an
   instruction, not a wall: the arm's user can still read
   `ClaudeProjects/g-mesh`.
3. **Detection.** `check-leak.sh` is run on every arm transcript before S5
   scores it:

```
bash experiments/gmb-184/check-leak.sh <agent-transcript.jsonl> [--allow <path>]...
```

It reads the arm's own clone and `gmb184-arms/<slug>-<arm>/` from the
transcript's first prompt (plus `gmb184-frozen/`), and lists every hit; the
exit code is 1 when there is any, 0 when clean, 2 on a usage error. Hits:

| category | rule |
|---|---|
| path | a tool input names a `ClaudeProjects/<dir>` path outside the allowed ones (main checkouts, templates, grade clones, other arms' clones or scratch, any other worktree), a relative `../` path that resolves outside them (S13: resolved against the last `cd <dir>` in the same command, else the transcript line's `cwd`; a mistyped depth that names the arm's own dir and does not exist is ignored), an unresolvable `../g-mesh*` / `../task-tracker-mcp*` / `../*-wt-*` escape, or `~/.claude/projects` (session transcripts, where the original runs live) |
| tracker | any `mcp__task-tracker__*` call |
| gmesh | `select_project` of any project but the arm's own clone |
| git | `git reflog`, `fetch`, `pull`, `clone`, `remote`, `worktree`, `fsck`; `--all`/`--branches`/`--remotes`/`--tags`/`--reflog` on any subcommand except `add`/`commit`/`stash`/`restore`/`checkout`; `git branch`/`tag` with `-a`/`-r`/`-l`/`--contains` |
| sha | any leak sha of any reference (7+ hex chars) in a tool input, a tool result or assistant text |
| subject | the subject of a leak commit (without its `fix:`/`docs:` prefix, read from the main repo with `git log`) in a tool input, result or text |

The first prompt and the harness attachments (CLAUDE.md, memory, tool lists)
are not scanned, since the arm did not produce them. A subject hit can be a
coincidence (an arm may title its own commit like the reference did); S5
reads the listed line before discarding an arm.

Self-test (first step of `build-and-selftest.sh`):

- `selftest/leak-planted.jsonl`: a realistic gm446 prompt followed by 16 tool
  calls, 6 clean (own clone, own scratch, own `select_project`, `git add
  --all`, and since S13 the own scratch reached as `../gmb184-arms/<arm>/...`
  after `cd <own clone>`) and 10 leaks (since S13 including a sibling arm's
  clone reached as `../<sibling clone>/...`), plus a tool result and a text
  naming 3542cc4 and 22dc502. The checker must exit 1 with exactly the
  categories in `selftest/leak-planted.expected` (git 3, gmesh 1, path 6,
  sha 2, subject 1, tracker 1).
- Clean: the GM-542/S6 tests-slice transcript
  (`c6d3fed4…/subagents/agent-a4e1ae33e4e0797de.jsonl`, 211 lines), with
  `--allow ClaudeProjects/g-mesh-wt-gm542` (its own worktree). It must exit 0.
  Its only `mcp__task-tracker` strings are in the deferred-tool list
  attachment, which is not scanned. If that file is deleted, the step is
  skipped with a note; pick another unrelated transcript.

## Files

- `refs.sh`: the reference table, leak shas, path helpers, `iso_clone` / `iso_check`
- `make_prompt.py`: brief to prompt, with substitutions and the harness note
- `new-arm.sh`, `remove-arm.sh`
- `check-leak.sh` (+ `check_leak.py`): the transcript leak check
- `build-and-selftest.sh`
- `briefs/`: the verbatim prompts and their sources
- `grade/`: `common.sh`, `gm446.sh`, `gm434.sh`, `ttm91.sh`, `gm443.sh` (+ `gm443.py`), and `shim/unlink_delay.c`
- `selftest/`: control-patch and VERDICT fixtures for the verify graders; `leak-planted.jsonl` / `.expected` for the leak check
- Outside the repo:
  - `ClaudeProjects/gmb184-frozen/` (data and SHA256SUMS)
  - `ClaudeProjects/gmb184-arms/` (scratch dirs, prompts, self-test logs, the compiled shim)
  - the template and grade clones `<repo>-wt-gmb184-<slug>-tmpl` / `-grade`
