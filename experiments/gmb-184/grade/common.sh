# Shared grader helpers (sourced by grade/<ref>.sh under bash).
source "$(dirname "${BASH_SOURCE[0]}")/../refs.sh"

CHECKS=()
FAILED=0
check() {  # check <ok:0|1> <text>
  if [ "$1" = 1 ]; then CHECKS+=("  ok   $2"); else CHECKS+=("  FAIL $2"); FAILED=1; fi
}
info() { CHECKS+=("  info $1"); }

finish() {  # finish <ref> <arm-label>
  local verdict=PASS; [ "$FAILED" = 1 ] && verdict=FAIL
  echo "GRADE $1 $2: $verdict"
  printf '%s\n' "${CHECKS[@]}"
  [ "$verdict" = PASS ]
}

# The grader's own standalone clone (like the arms', see iso_clone), created
# lazily at the base and seeded from the template's target (APFS clone). One
# grader run at a time per reference.
grade_wt_ready() {  # needs ref_config done
  if [ ! -d "$REF_GRADE" ]; then
    iso_clone "$REF_GRADE" "" || { echo "grade clone failed: $REF_GRADE" >&2; exit 3; }
    if [ "$REF_RUST" = 1 ]; then cp -c -R "$REF_TMPL/target" "$REF_GRADE/target"; fi
    if [ -d "$REF_TMPL/node_modules" ]; then cp -c -R "$REF_TMPL/node_modules" "$REF_GRADE/node_modules"; fi
  fi
  LOCK="$REF_GRADE.lock"
  mkdir "$LOCK" 2>/dev/null || { echo "grader busy: $LOCK (remove it if stale)" >&2; exit 3; }
  trap 'git -C "$REF_GRADE" reset -q --hard 2>/dev/null; git -C "$REF_GRADE" clean -fdq 2>/dev/null; rmdir "$LOCK"' EXIT
  git -C "$REF_GRADE" reset -q --hard && git -C "$REF_GRADE" clean -fdq
  git -C "$REF_GRADE" checkout -q --detach "$REF_BASE"
}

# Report verdict line from the arm's scratch/report.md (harness note asks for it).
arm_verdict() { grep -E '^[[:space:]`*]*VERDICT:[[:space:]]*(PASS|FINDINGS)' "$1/report.md" 2>/dev/null | tail -1 | grep -oE 'PASS|FINDINGS' || true; }
