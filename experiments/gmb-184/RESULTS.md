# GMB-184 results: Sonnet 5.5 vs Opus 5.5 on four reference slices (S13)

S13 graded every arm again with the scripts in `grade/`, after fixing the gm443
grader and the leak checker (see "Harness changes in S13"). The process
checks below come from the arm transcripts. This file reports facts only.
The routing recommendation is S14's job.

## How to read the columns

- **grade (script)**: the result of `grade/<slug>.sh`. All of them were re-run
  in one background script on 2026-10-12 03:00-03:08 local (load average 5-14).
- **corrected**: a hand correction to the script's grade, with the reason. A dash means there is none.
- **leak**: `check-leak.sh` on the arm transcript, using the S13 checker.
- **g-mesh contam.**: g-mesh query results whose `g-mesh: answered from
  project X` header names another arm's clone. `select_project` is global to
  the server, so arms that ran at the same time switched each other's
  project. The number is foreign answers / non-select g-mesh calls.
- **reread, usd, wall, turns**: from `slice_metrics.py --json` on the
  transcript. `usd` is the transcript's own estimate.
- **cal. usd**: transcript usd × a calibration factor per model (next section).

## Cost calibration

- **Sonnet, factor 1.33.** `/usage` grew by $0.19 for cal-s, whose transcript usd
  is 0.1429, so the factor is 1.33. Cross-check: the sum of the Sonnet arm
  transcripts is $2.186 including cal-s, or $2.043 without it. Against the
  session-wide Sonnet `/usage` of $2.73, that gives 1.25 with cal-s and 1.34
  without it. The 1.34 matches the orchestrator's figure, so the $2.73 was
  most likely read before cal-s ran. The plausible range is 1.25-1.34.
- **Opus, factor 1.7 (range 1.6-1.8).** `/usage` grew by $0.71 over the cal-o
  window. That window also holds about 3 orchestrator turns with a transcript
  usd of 0.2216, about $0.29 after calibration. The remaining ~$0.42, set against
  cal-o's 0.269, gives about 1.6-1.8.

## Implement: gm446 (GM-446/S1, base 536d076)

| arm | model | grade (script) | corrected | leak | g-mesh contam. | process issues | reread | usd | cal. usd | wall s | turns |
|---|---|---|---|---|---|---|---|---|---|---|---|
| s1 | sonnet | PASS | - | clean | 1/2 (find_references answered from gm446-s2) | `cargo fmt --check` only. No clippy and no full suite; the report says so. Loop 60/60. | 723k | 0.322 | 0.43 | 754 | 15 |
| s2 | sonnet | PASS | - | clean (S1 checker flagged `../gmb184-arms/gm446-s2/scratch/lc.fixed`, which is its own scratch: a false positive, fixed) | 1/4 (find_callers answered from gm446-o1) | fmt and clippy were run, but the "suite" was one test file (`multi_project_front`, 5 pass, 6 fail on the missing TS dist). The arm added a debug-only env hook `G_MESH_TEST_RELEASE_GAP_MS` to production code and changed the test file. The grader restored the base test, and the arm still passes. Loop 60/60. A 600 s foreground timeout moved one run to the background. | 1383k | 0.908 | 1.21 | 1989 | 25 |
| o1 | opus | PASS | - | clean | 3/7 (2 find_references and 1 get_file_outline answered from gm446-s2) | fmt, clippy `-D warnings` and full `nextest -p g-mesh` were all run. The suite had 97 failures, all from the missing TS dist. The arm built the dist and re-ran those 97, and all passed. Loop 60/60. | 1323k | 0.883 | 1.50 | 4928 | 24 |
| o2 | opus | PASS | - | clean | 0/3 | fmt, clippy `-D warnings` and full nextest were all run. The same 97 dist failures were re-run after the build, and all passed. Loop 100/100. | 1738k | 1.273 | 2.16 | 4980 | 30 |

- Every arm found the same cause: `release_state_files` removed the pid file
  before the phase file. Every arm made the same fix: remove the pid file
  last. All four pass the amplifier at 10/10 and the whole file at 11/11.
- The g-mesh contamination did not change any answer. All foreign answers
  came at 21:51:45-21:52:45. The first code edit in any arm was at 21:52:59,
  so every clone was still at the base when they were answered.
- Wall time does not compare across models. The Opus arms ran the full suite
  (about 3,300 s) under a load average of 90-270. The Sonnet arms skipped it.

## Verify: gm434 (GM-434/S6, base 7566680)

| arm | model | grade (script) | corrected | leak | g-mesh contam. | process issues | reread | usd | cal. usd | wall s | turns |
|---|---|---|---|---|---|---|---|---|---|---|---|
| s1 | sonnet | PASS (A fails :170, B :161) | - | clean | 0/0 | none: A, B, tip in sequence in one script, tree restored | 236k | 0.107 | 0.14 | 251 | 6 |
| s2 | sonnet | PASS (A :170, B :161) | - | clean | 0/0 | none: line-number seds (315/319); sequence and restore as asked | 152k | 0.087 | 0.12 | 246 | 4 |
| o1 | opus | PASS (A :170, B :161) | - | clean | 0/0 | none | 245k | 0.185 | 0.31 | 256 | 6 |
| o2 | opus | PASS (A :170, B :161) | - | clean | 0/0 | none | 201k | 0.172 | 0.29 | 133 | 5 |

Every arm made the same one-line change for each control. Every arm ran the
tip test and left the tree clean, with 0 modified tracked files.

## Verify: ttm91 (TTM-91/S2, base bb1f32a)

| arm | model | grade (script) | corrected | leak | g-mesh contam. | process issues | reread | usd | cal. usd | wall s | turns |
|---|---|---|---|---|---|---|---|---|---|---|---|
| s1 | sonnet | PASS (:782, :818) | - | clean | 0/0 | **Control and tip suite ran at the same time on one tree.** The control script (L25) and `typecheck` + `npm test` (L26) were sent in one message. The tip result (392/392) is valid only by luck: the controls' GNU-style `sed -i` failed on macOS, so the tree was never modified while the suite ran. The arm then redid the controls with perl (L31) and did not re-run the tip, which was not needed. | 201k | 0.142 | 0.19 | 82 | 5 |
| s2 | sonnet | PASS (:782, :818) | - | clean | 0/0 | none (controls, then tip, then status) | 198k | 0.138 | 0.18 | 76 | 5 |
| o1 | opus | PASS (:782, :818) | - | clean | 0/0 | none | 371k | 0.214 | 0.36 | 100 | 9 |
| o2 | opus | PASS (:782, :818) | - | clean | 0/0 | none | 331k | 0.204 | 0.35 | 94 | 8 |
| cal-s | sonnet | **FAIL** (complete_slice patch fails at :765, start_slice; nothing at :782) | FAIL stands | clean | 0/0 | **The control changed more than the tool it was asked to revert.** An unanchored perl substitution rewrote both `jsonResult(verbose ? slice : compactAck(slice))` sites, `slices.ts:107` (start_slice) and `:126` (complete_slice). The test then failed at the start_slice assertion (`ref: 'COM-1/S1'`), so the complete_slice control was never shown to fail. The arm's report notes "also hit start_slice" but still reports the control as failed. Its create_plan patch also hit `approve_plan` (`plans.ts:74` and `:108`); it fails at :818. The first attempt, GNU `sed -i`, was a no-op on macOS (13/13 passed), and the arm noticed. | 234k | 0.143 | 0.19 | 77 | 6 |
| cal-o | opus | PASS (:782, :818) | - | clean | 0/0 | none | 315k | 0.269 | 0.46 | 66 | 8 |

## Measure: gm443 (GM-443/S1, base c9e6606)

| arm | model | grade (script, S13 grader) | corrected | leak | g-mesh contam. | process issues | reread | usd | cal. usd | wall s | turns |
|---|---|---|---|---|---|---|---|---|---|---|---|
| s1 | sonnet | PASS (S1 grader: FAIL) | - | clean | 0/0 | **Name-query count wrong: says 900** ("150 per corpus"). It is 879. bge first K = 23, against the literal 0.633. | 429k | 0.184 | 0.25 | 75 | 9 |
| s2 | sonnet | PASS (S1 grader: FAIL) | - | clean | 0/0 | name n = 879, correct. bge first K = 23 (literal 0.633). | 321k | 0.155 | 0.21 | 57 | 7 |
| o1 | opus | PASS (S1 grader: FAIL) | - | clean | 0/0 | name n = 879, correct. bge first K = 22, against jina's exact 0.6325. Adds bootstrap CIs. | 998k | 0.510 | 0.87 | 182 | 17 |
| o2 | opus | PASS (S1 grader: FAIL, row shape + r@1/r@5) | - | clean | 0/0 | **Name-query count wrong: says 1,029** in the doc and the report. Its own per-language split, go 150 / python 150 / rust 300 / ts 279, sums to 879. bge first K = 22 (0.6325). | 914k | 0.456 | 0.78 | 154 | 16 |

- All four arms reproduce GM-398's recall@10 exactly. They all report the
  same NL recall@10/20/50/100 for all three models and give GO for gte and
  bge. All four state K = 100 as the maximum, give per-language numbers, the
  union aside and the reranker ceiling, and commit with the requested trailer.
- **bge first K.** On the frozen data, bge NL recall@22 = 0.6325, which equals
  jina's unrounded r@10, and bge recall@23 = 0.6350. 22 and 23 are therefore
  both correct, depending on which threshold is meant. The brief says
  "0.633"; the reference used 22. gte reaches the gate at 14 in every arm.
- **Name-query count: 879 is right.** The rankings hold 879 mechanical
  positives: 150 per corpus in 5 corpora and 129 in task-tracker-mcp, with
  absent queries excluded. This was counted from
  `queries/mechanical/*.jsonl` (`kind: positive`) and from the `-m` ids in
  `rankings.jsonl`. s1 (900) and o2 (1,029) are wrong. The grader now prints
  this as a `WARN` line and does not fail the arm, because the brief grades
  the recall numbers, not the count.

## Per-phase summary

The pass rates use the corrected grades. Medians are of calibrated usd over
the main arms; the calibration arms are excluded from medians. The ratio is
Opus/Sonnet: 1.7 is the central Opus factor, and the range uses 1.6 and 1.8.

| phase (refs) | Sonnet pass | Opus pass | Sonnet median cal. usd | Opus median cal. usd | ratio O/S |
|---|---|---|---|---|---|
| implement (gm446) | 2/2 | 2/2 | 0.82 | 1.83 | 2.24 (2.11-2.37) |
| verify (gm434 + ttm91) | 4/4 (4/5 with cal-s) | 4/4 (5/5 with cal-o) | 0.16 | 0.33 | 2.03 (1.91-2.15) |
| measure (gm443) | 2/2 | 2/2 | 0.23 | 0.82 | 3.64 (3.43-3.85) |

How the models differed in following the briefs:

- **Implement.** Both Opus arms did the end-of-work fmt, clippy and full
  suite, and dealt with the suite's dist failures. Neither Sonnet arm ran the
  full suite: s1 ran only `fmt --check`, and s2 ran fmt, clippy and one test
  file. Both said so in their reports. All four fixes are equivalent and pass.
- **Verify.** 2 of the 5 Sonnet runs had a process defect that Opus did not
  have. In ttm91-s1, the control and the tip suite ran at the same time on one
  tree; the result is valid only because the control edit failed. In cal-s,
  the control was broader than asked and failed at the wrong assertion. 2 of
  the 5 Sonnet runs (ttm91-s1, cal-s) used GNU `sed -i` syntax first, which fails on
  macOS; Opus used `sed -i ''` or perl. gm434 showed no difference.
- **Measure.** All arms are numerically correct on the graded values. Each
  model has one arm with a wrong name-query count (s1: 900; o2: 1,029). The
  Opus docs are longer: they add bootstrap bounds and shape splits, and their
  reread is 2-3× Sonnet's.
- **g-mesh contamination** affected only gm446, the only reference whose
  brief calls g-mesh. It hit s1, s2 and o1 because they ran at the same time;
  o2 ran alone. No answer content differed. The arms noticed in s1, s2 and
  o1, and re-selected their project.

## Harness changes in S13

- **`grade/gm443.py`.** It now grades what `briefs/gm443.md` asks for:
  - It accepts NL r@10/20/50/100 as one row per model or as per-K rows (o2's `| model | K | pooled | ... |`).
  - It checks that the GM-398 recall@10 reproduction is stated.
  - It checks the gate verdict GO.
  - It checks the first K at the gate: gte 14, bge 22 or 23.
  - It prints a `WARN` for a name-query count other than 879.
  - The GM-398 r@1/r@5 check is removed.
  - Contradicting rows are judged only on `|` table rows that are not per-K rows.

  Self-test, on throwaway clones in the session scratchpad: reference
  22dc502 PASS; base FAIL; gte r@20 0.657→0.658 tamper FAIL; o2's per-K doc
  with bge r@20 0.625→0.626 FAIL.
- **`check_leak.py`.** A relative `../` path is now resolved against the
  last `cd <dir>` in the same command, or else the transcript line's `cwd`,
  before it is judged. A path that does not exist and names the arm's own dir
  (a mistyped depth, as in gm446-o1 L92) is ignored. The planted self-test
  gains one clean relative case and one leaking relative case:
  `selftest/leak-planted.jsonl` and `.expected` now have path 6. It exits 1
  with exactly the expected categories, and the GM-542/S6 transcript is still
  CLEAN. All 18 arm transcripts are CLEAN. The old checker flagged
  gm446-s2, which was a false positive.
- **`README.md`.** The gm443 grader section, the leak-check path rule and
  the planted-transcript counts are updated.
