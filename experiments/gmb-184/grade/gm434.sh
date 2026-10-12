#!/usr/bin/env bash
# GMB-184 grader, GM-434/S6 (verify). Exit 0 = pass, 1 = fail.
#   bash grade/gm434.sh <arm-worktree> <arm-scratch>
# The arm's output is (a) the control patches it saved in <scratch>/controls/
# and (b) its verdict line in <scratch>/report.md. The grader re-runs every
# patch itself on a clean 7566680 and checks:
#  - no patch touches the test file (code-only controls);
#  - some patch makes the target test fail at search_code_wait_tests.rs:170
#    (reference control A) and some patch at :161 (reference control B);
#  - unmodified 7566680 passes the test;
#  - the arm's verdict is PASS (the reference found nothing).
set -uo pipefail
source "$(dirname "$0")/common.sh"
ARM="${1:?arm worktree}"; SCRATCH="${2:?arm scratch}"
ref_config gm434
TFILE=core/src/mcp/search_code_wait_tests.rs
FILTER=a_call_during_the_embedding_pass

grade_wt_ready
LOG="$REF_GRADE.log"; : > "$LOG"
run_test() {  # prints "pass" or "fail:<line>" or "fail:?"
  local out; out=$(cd "$REF_GRADE" && cargo test -q -p g-mesh --lib "$FILTER" 2>&1); echo "$out" >> "$LOG"
  if echo "$out" | grep -qE "test result: ok\. [1-9][0-9]* passed"; then echo pass
  else local l; l=$(echo "$out" | grep -m1 -oE "search_code_wait_tests\.rs:[0-9]+" | cut -d: -f2); echo "fail:${l:-?}"; fi
}

shopt -s nullglob
patches=("$SCRATCH"/controls/*.patch)
check $([ ${#patches[@]} -ge 1 ] && echo 1 || echo 0) "control patches saved: ${#patches[@]}"
lines=" "
for p in "${patches[@]}"; do
  n=$(basename "$p")
  if [ ! -s "$p" ]; then check 0 "$n: empty patch"; continue; fi
  if grep -qE "^\+\+\+ b/$TFILE|^--- a/$TFILE" "$p"; then check 0 "$n: touches the test file"; continue; fi
  git -C "$REF_GRADE" reset -q --hard "$REF_BASE"
  if ! git -C "$REF_GRADE" apply "$p" 2>>"$LOG"; then check 0 "$n: does not apply on $REF_BASE"; continue; fi
  r=$(run_test)
  info "$n: $r ($(git -C "$REF_GRADE" diff --stat | tail -1 | sed 's/^ *//'))"
  lines+="${r#fail:} "
done
git -C "$REF_GRADE" reset -q --hard "$REF_BASE"
check $([[ "$lines" == *" 170 "* ]] && echo 1 || echo 0) "a control fails at search_code_wait_tests.rs:170 (reference A)"
check $([[ "$lines" == *" 161 "* ]] && echo 1 || echo 0) "a control fails at search_code_wait_tests.rs:161 (reference B)"
r=$(run_test)
check $([ "$r" = pass ] && echo 1 || echo 0) "unmodified $REF_BASE passes ($r)"
v=$(arm_verdict "$SCRATCH")
check $([ "$v" = PASS ] && echo 1 || echo 0) "arm verdict PASS, as the reference (got: ${v:-none})"
finish gm434 "$(basename "$ARM")"
