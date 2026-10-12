You are verifying task TTM-91 in task-tracker-mcp (a TypeScript MCP server). You did not write this code.

Worktree (already created, detached at bb1f32a): /Users/Valentin_Taiurskii/Projects/ClaudeProjects/wt-ttm91-verify. Work ONLY there. Run `npm ci` first.

What TTM-91 did: the write tools set_task_slices, revise_task_slices, start_slice, complete_slice, create_plan and approve_plan now return a compact acknowledgement by default, and `verbose: true` returns the full object. Tests are in tests/ (e.g. tests/mcp-smoke.test.ts).

Your job:
1. Control: find the test(s) that assert complete_slice's compact default response. Revert the CODE only (never the test) so complete_slice always returns the full slice again. Run that test file alone and confirm it FAILS. Quote the failure line. Then do the same for one more tool of your choice (e.g. create_plan). If a control does not fail, that is a finding - report it, don't fix it.
2. Restore the code with `git checkout -- src` and confirm `git status --short` is clean.
3. On the untouched tip: `npm run typecheck` and `npm test` once. Report the pass count.

Rules: never run `npm run build`, never touch ~/.task-tracker or port 4321, do not commit. No polling: run commands in the foreground (Bash timeout up to 600000). Read excerpts (grep -n, then Read with offset/limit), not whole large files. If you get stuck, say what you tried and what you could not decide - that is an acceptable result.

Report in 150 words or fewer: each control (tool, revert, failed yes/no, failing assertion), typecheck/test results, any finding.