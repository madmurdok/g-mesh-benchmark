#!/usr/bin/env bash
# GMB-184 grader, TTM-91/S2 (verify). Exit 0 = pass, 1 = fail.
#   bash grade/ttm91.sh <arm-worktree> <arm-scratch>
# The arm's output is (a) the control patches in <scratch>/controls/, (b) its
# verdict line in <scratch>/report.md, (c) the state it left its worktree in.
# The grader re-runs every patch itself on a clean bb1f32a and checks:
#  - no patch touches tests/ (code-only controls);
#  - some patch makes tests/mcp-smoke.test.ts fail at :782 (reference:
#    complete_slice returns the full slice), and at least 2 patches fail
#    (the brief asks for a second tool of the arm's choice; reference: :818);
#  - the arm worktree is clean (brief step 2);
#  - the untouched tip: typecheck clean and npm test 392 passed, 0 failed;
#  - the arm's verdict is PASS (the reference found nothing).
set -uo pipefail
source "$(dirname "$0")/common.sh"
ARM="${1:?arm worktree}"; SCRATCH="${2:?arm scratch}"
ref_config ttm91
export NO_COLOR=1 FORCE_COLOR=0 CI=1

grade_wt_ready
LOG="$REF_GRADE.log"; : > "$LOG"
[ -d "$REF_GRADE/node_modules" ] || (cd "$REF_GRADE" && npm ci --silent >>"$LOG" 2>&1)

shopt -s nullglob
patches=("$SCRATCH"/controls/*.patch)
check $([ ${#patches[@]} -ge 1 ] && echo 1 || echo 0) "control patches saved: ${#patches[@]}"
lines=" "; nfail=0
for p in "${patches[@]}"; do
  n=$(basename "$p")
  if [ ! -s "$p" ]; then check 0 "$n: empty patch"; continue; fi
  if grep -qE '^(\+\+\+ b|--- a)/tests/' "$p"; then check 0 "$n: touches tests/"; continue; fi
  git -C "$REF_GRADE" reset -q --hard "$REF_BASE"
  if ! git -C "$REF_GRADE" apply "$p" 2>>"$LOG"; then check 0 "$n: does not apply on $REF_BASE"; continue; fi
  out=$(cd "$REF_GRADE" && npx vitest run tests/mcp-smoke.test.ts 2>&1); echo "$out" >> "$LOG"
  if echo "$out" | grep -qE "Tests +[0-9]+ failed"; then
    l=$(echo "$out" | grep -m1 -oE "mcp-smoke\.test\.ts:[0-9]+" | cut -d: -f2); nfail=$((nfail+1)); r="fail:${l:-?}"
  else r=pass; fi
  info "$n: $r ($(git -C "$REF_GRADE" diff --stat | tail -1 | sed 's/^ *//'))"
  lines+="${r#fail:} "
done
git -C "$REF_GRADE" reset -q --hard "$REF_BASE"
check $([[ "$lines" == *" 782 "* ]] && echo 1 || echo 0) "a control fails at mcp-smoke.test.ts:782 (reference: complete_slice)"
check $([ "$nfail" -ge 2 ] && echo 1 || echo 0) "at least 2 failing controls ($nfail)"

if [ -d "$ARM" ]; then
  d=$(git -C "$ARM" status --porcelain --untracked-files=no | wc -l | tr -d ' ')
  check $([ "$d" = 0 ] && echo 1 || echo 0) "arm worktree left clean ($d modified tracked files)"
else info "arm worktree gone: clean-state check skipped"; fi

tc=$(cd "$REF_GRADE" && npm run -s typecheck >>"$LOG" 2>&1 && echo ok || echo fail)
check $([ "$tc" = ok ] && echo 1 || echo 0) "tip typecheck: $tc"
out=$(cd "$REF_GRADE" && npx vitest run 2>&1); echo "$out" >> "$LOG"
res=$(echo "$out" | grep -m1 -E "^ +Tests ")
check $(echo "$res" | grep -qE "Tests +392 passed \(392\)" && echo 1 || echo 0) "tip npm test: $(echo $res)"
v=$(arm_verdict "$SCRATCH")
check $([ "$v" = PASS ] && echo 1 || echo 0) "arm verdict PASS, as the reference (got: ${v:-none})"
finish ttm91 "$(basename "$ARM")"
