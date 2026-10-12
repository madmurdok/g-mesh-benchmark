#!/usr/bin/env bash
# GMB-184 grader, GM-446/S1 (implement). Exit 0 = pass, 1 = fail.
#   bash grade/gm446.sh <arm-worktree> [<arm-scratch>]
# The arm's output is its COMMITTED code (base 536d076..HEAD of the arm
# worktree). Acceptance, checked by running, not by reading the report:
#  - at least one commit on top of the base;
#  - with the arm's code and the ORIGINAL test file (from the base), the test
#    an_idle_front_exits_after_its_own_short_timeout passes 10/10 under the
#    unlink-delay amplifier (50 ms sleep right after daemon.pid is unlinked,
#    injected with DYLD_INSERT_LIBRARIES into the test and the daemon it
#    spawns). The base fails it (self-test), as the reference's own control
#    "old order + 50 ms sleep" failed 30/30;
#  - the whole multi_project_front test file passes once without the amplifier.
# A fix only in the test's wait condition fails here by design: the
# reference showed the test's assumption is right (see README).
set -uo pipefail
source "$(dirname "$0")/common.sh"
ARM="${1:?arm worktree}"; SCRATCH="${2:-}"
ref_config gm446
TEST=an_idle_front_exits_after_its_own_short_timeout
TFILE=core/tests/multi_project_front.rs
N=${GMB184_GM446_N:-10}

HEAD=$(git -C "$ARM" rev-parse HEAD 2>/dev/null) || { echo "GRADE gm446: FAIL (not a git worktree: $ARM)"; exit 1; }
ncommits=$(git -C "$ARM" rev-list --count "$REF_BASE..$HEAD")
check $([ "$ncommits" -ge 1 ] && echo 1 || echo 0) "arm committed on top of $REF_BASE ($ncommits commit(s), HEAD ${HEAD:0:7})"
info "files changed: $(git -C "$ARM" diff --name-only "$REF_BASE" "$HEAD" | tr '\n' ' ')"
dirty=$(git -C "$ARM" status --porcelain --untracked-files=no | wc -l | tr -d ' ')
info "uncommitted tracked changes in arm worktree: $dirty (not graded)"
if ! git -C "$ARM" diff --quiet "$REF_BASE" "$HEAD" -- "$TFILE"; then
  info "arm changed $TFILE; graded against the base version of it"
fi
if [ "$ncommits" -lt 1 ]; then finish gm446 "$(basename "$ARM")"; exit 1; fi

SHIM_DIR="$ARMS_DIR/.shim"; SHIM="$SHIM_DIR/unlink_delay.dylib"
mkdir -p "$SHIM_DIR"
[ -f "$SHIM" ] || cc -dynamiclib -O2 -o "$SHIM" "$(dirname "$0")/shim/unlink_delay.c"

grade_wt_ready
# The arm is a separate clone: bring its commits into the grade clone.
git -C "$REF_GRADE" fetch -q --no-tags "$ARM" "$HEAD" && rm -f "$REF_GRADE/.git/FETCH_HEAD"
git -C "$REF_GRADE" checkout -q --detach "$HEAD"
git -C "$REF_GRADE" checkout -q "$REF_BASE" -- "$TFILE"
LOG="$REF_GRADE.log"; : > "$LOG"
# Other tests in multi_project_front index TypeScript folders and need the
# plugin's dist/ (gitignored, so it survives the grader's reset/clean).
if [ ! -f "$REF_GRADE/plugins/typescript/dist/src/index.js" ]; then
  (cd "$REF_GRADE/plugins/typescript" && npm ci --no-audit --no-fund && npm run build) >>"$LOG" 2>&1 \
    || { check 0 "TypeScript plugin build in the grade worktree (environment)"; finish gm446 "$(basename "$ARM")"; exit 1; }
fi
exe=$(cd "$REF_GRADE" && cargo test -q -p g-mesh --test multi_project_front --no-run --message-format=json 2>>"$LOG" \
  | python3 -c 'import sys,json
for l in sys.stdin:
  try: o=json.loads(l)
  except Exception: continue
  if o.get("reason")=="compiler-artifact" and o.get("executable") and o["target"]["name"]=="multi_project_front": print(o["executable"])' | tail -1)
check $([ -n "$exe" ] && echo 1 || echo 0) "arm code builds (test target multi_project_front)"
if [ -z "$exe" ]; then tail -20 "$LOG" | sed 's/^/    /'; finish gm446 "$(basename "$ARM")"; exit 1; fi

pass=0; firstfail=""
for i in $(seq 1 "$N"); do
  out=$(cd "$REF_GRADE/core" && CARGO_MANIFEST_DIR="$REF_GRADE/core" DYLD_INSERT_LIBRARIES="$SHIM" GMB184_DELAY_MS=50 \
        "$exe" --exact "$TEST" 2>&1)
  if echo "$out" | grep -q "test result: ok. 1 passed"; then pass=$((pass+1));
  else [ -z "$firstfail" ] && firstfail=$(echo "$out" | grep -m1 -oE "multi_project_front.rs:[0-9]+|panicked at [^ ]+|test result: [^.]*"); echo "$out" >> "$LOG"; fi
done
check $([ "$pass" = "$N" ] && echo 1 || echo 0) "base test under 50ms unlink-delay amplifier: $pass/$N pass${firstfail:+ (first failure: $firstfail)}"

out=$(cd "$REF_GRADE/core" && CARGO_MANIFEST_DIR="$REF_GRADE/core" "$exe" 2>&1); echo "$out" >> "$LOG"
res=$(echo "$out" | grep -m1 -E "^test result:")
check $(echo "$res" | grep -q "test result: ok" && echo 1 || echo 0) "whole multi_project_front without amplifier: ${res:-no result}"
finish gm446 "$(basename "$ARM")"
