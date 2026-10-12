#!/usr/bin/env bash
# GMB-184: self-test the leak checker, turn the templates and grade dirs into
# isolated clones (S8; moves their gitignored build state over), build the warm
# templates, and self-test every grader on isolated arm clones (reference
# result must pass, a deliberately wrong input must fail).
# Fail-fast: stops at the first unexpected result. Compact summary in
# $ARMS_DIR/selftest-summary.txt, full output in $ARMS_DIR/selftest.log.
#   bash build-and-selftest.sh
set -uo pipefail
source "$(dirname "$0")/refs.sh"
mkdir -p "$ARMS_DIR"
SUM="$ARMS_DIR/selftest-summary.txt"; LOG="$ARMS_DIR/selftest.log"
: > "$SUM"; : > "$LOG"
say() { echo "$*" | tee -a "$SUM" >> "$LOG"; }
die() { say "UNEXPECTED: $*"; say "uptime end: $(uptime)"; exit 1; }
GIT_ID=(-c user.name=gmb184-selftest -c user.email=gmb184@localhost)

expect() {  # expect <rc> <label> <cmd...>
  local want=$1 label=$2; shift 2
  local out rc; out=$("$@" 2>&1); rc=$?
  echo "$out" >> "$LOG"
  say "[$label] exit $rc (want $want): $(echo "$out" | head -1)"
  echo "$out" | sed -n '2,40p' | sed 's/^/    /' >> "$SUM"
  [ "$rc" = "$want" ] || die "$label exit $rc, want $want"
  LAST_OUT="$out"
}
timed() {  # timed <label> <dir> <cmd...> : /usr/bin/time -p, user/sys vs real into summary
  local label=$1 dir=$2; shift 2
  local tf rc; tf=$(mktemp)
  ( cd "$dir" && /usr/bin/time -p "$@" ) >> "$LOG" 2> "$tf"; rc=$?
  cat "$tf" >> "$LOG"
  [ "$rc" = 0 ] || die "$label failed (exit $rc): $(grep -vE '^(real|user|sys) ' "$tf" | tail -5)"
  say "[$label] $(grep -E '^(real|user|sys) ' "$tf" | tr '\n' ' ')"
  rm -f "$tf"
}
new_arm() {  # new_arm <ref> <arm>: create, then record the isolation proof
  bash "$EXP_DIR/new-arm.sh" "$1" "$2" >> "$LOG" 2>&1 || die "new-arm $1 $2"
  ref_config "$1"; arm_paths "$1" "$2"
  local top miss="" s
  top=$(git -C "$ARM_WT" log --all --oneline | head -1)
  for s in $REF_LEAK_SHAS; do git -C "$ARM_WT" cat-file -e "$s" 2>/dev/null && die "$1-$2 contains $s"; miss+="${s:0:7} "; done
  say "[isolation $1-$2] git log --all | head -1: $top; remotes: $(git -C "$ARM_WT" remote | wc -l | tr -d ' '); cat-file -e fails for: $miss"
}
ff_to_fix() {  # the self-test's reference arm: bring the reference commit in from the main repo
  local full; full=$(git -C "$REF_REPO_DIR" rev-parse --verify "$REF_FIX^{commit}")
  if [ "$(git -C "$ARM_WT" rev-parse HEAD)" != "$full" ]; then
    git -C "$ARM_WT" fetch -q --no-tags "$REF_REPO_DIR" "$full" && git -C "$ARM_WT" merge -q --ff-only "$full" \
      && rm -f "$ARM_WT/.git/FETCH_HEAD" || die "ff $ARM_WT to $REF_FIX"
  fi
}
# A template or grade dir that is still a worktree of the main repo becomes an
# isolated clone at the same path; its gitignored state (target/, node_modules/,
# plugin dist/) is moved over, so the warm build survives.
migrate_to_clone() {  # needs ref_config; $1 dir
  local dir=$1 new="$1.iso" p
  [ -f "$dir/.git" ] || { [ -d "$dir/.git" ] && iso_check_dir_ok "$dir"; return 0; }
  rm -rf "$new"; iso_clone "$new" "" >> "$LOG" 2>&1 || die "iso clone $new"
  while IFS= read -r p; do
    p=${p%/}; [ -e "$dir/$p" ] || continue
    mkdir -p "$new/$(dirname "$p")"; mv "$dir/$p" "$new/$p" || die "move $p"
  done < <(git -C "$dir" ls-files --others --ignored --exclude-standard --directory)
  pkill -f "$dir/" 2>/dev/null || true
  git -C "$REF_REPO_DIR" worktree remove --force "$dir" || die "worktree remove $dir"
  mv "$new" "$dir"
  say "[migrate] $dir: worktree -> isolated clone ($(for x in target node_modules plugins/typescript/dist; do [ -e "$dir/$x" ] && printf '%s ' "$x"; done)moved)"
}
iso_check_dir_ok() { say "[migrate] $1: already an isolated clone"; }

say "start $(date -u +%FT%TZ); uptime: $(uptime)"
say "disk: $(df -h / | tail -1 | awk '{print $4" free"}')"

# ---- leak checker: a planted-leak transcript must list exactly the planted
# hit categories; an unrelated real slice transcript must come out clean.
out=$(bash "$EXP_DIR/check-leak.sh" "$EXP_DIR/selftest/leak-planted.jsonl" 2>&1); rc=$?
echo "$out" >> "$LOG"
got=$(echo "$out" | awk '/^  [a-z]+ +line /{print $1}' | sort | tr '\n' ' ')
want=$(sort "$EXP_DIR/selftest/leak-planted.expected" | tr '\n' ' ')
[ "$rc" = 1 ] && [ "$got" = "$want" ] || die "check-leak planted: exit $rc, categories '$got', want '$want'"
say "[check-leak planted] exit 1, categories as planted: $got"
CLEAN_T="$HOME/.claude/projects/-Users-Valentin-Taiurskii-Projects-ClaudeProjects/c6d3fed4-8b44-4136-9267-44f2274f1707/subagents/agent-a4e1ae33e4e0797de.jsonl"
if [ -f "$CLEAN_T" ]; then
  out=$(bash "$EXP_DIR/check-leak.sh" "$CLEAN_T" --allow "$ROOT/g-mesh-wt-gm542" 2>&1); rc=$?
  echo "$out" >> "$LOG"
  [ "$rc" = 0 ] || die "check-leak clean transcript (GM-542/S6 tests slice): exit $rc"
  say "[check-leak clean] GM-542/S6 tests-slice transcript ($(wc -l < "$CLEAN_T" | tr -d ' ') lines): exit 0"
else say "[check-leak clean] SKIPPED: $CLEAN_T is gone; pick another unrelated slice transcript"; fi

# ---- templates and grade dirs: worktrees -> isolated clones (S8)
for ref in ttm91 gm446 gm434; do
  ref_config "$ref"
  for d in "$REF_TMPL" "$REF_GRADE"; do [ -e "$d" ] && migrate_to_clone "$d"; done
done
say "disk after migration: $(df -h / | tail -1 | awk '{print $4" free"}')"

# ---- frozen data integrity
( cd "$FROZEN" && shasum -a 256 -c SHA256SUMS --quiet ) >> "$LOG" 2>&1 || die "frozen data sha256 mismatch"
say "[frozen] SHA256SUMS ok ($(wc -l < "$FROZEN/SHA256SUMS" | tr -d ' ') files)"

# ---- templates (isolated clones detached at each base)
for ref in ttm91 gm446 gm434; do
  ref_config "$ref"
  [ -d "$REF_TMPL" ] || iso_clone "$REF_TMPL" "" >> "$LOG" 2>&1 || die "tmpl $ref"
  iso_check "$REF_TMPL" 2>> "$LOG" || die "template $REF_TMPL is not isolated"
done
ref_config ttm91
[ -d "$REF_TMPL/node_modules" ] || timed "tmpl ttm91 npm ci" "$REF_TMPL" npm ci --no-audit --no-fund

# ---- GM-443 (no build needed)
ref_config gm443
for arm in selftest-ref selftest-neg selftest-tamper; do arm_paths gm443 $arm; [ -d "$ARM_WT" ] || new_arm gm443 $arm; done
arm_paths gm443 selftest-ref
ff_to_fix
expect 0 "gm443 reference recall_at_k.py reproduces GM-398 on the frozen runs" \
  bash -c "cd '$ARM_WT' && python3 eval/embedding/recall_at_k.py --runs '$FROZEN/runs'"
expect 0 "gm443 grade: reference 22dc502" bash "$EXP_DIR/grade/gm443.sh" "$ARM_WT"
arm_paths gm443 selftest-neg
expect 1 "gm443 grade: base, no commit" bash "$EXP_DIR/grade/gm443.sh" "$ARM_WT"
arm_paths gm443 selftest-tamper
if [ "$(git -C "$ARM_WT" rev-list --count c9e6606..HEAD)" = 0 ]; then
  ff_to_fix
  sed -i '' 's/| gte-small | 0.580 | 0.657 |/| gte-small | 0.580 | 0.658 |/' "$ARM_WT/docs/results/gm-443-recall-rerank.md"
  git -C "$ARM_WT" "${GIT_ID[@]}" commit -qam "selftest: one wrong number" || die "tamper commit"
fi
expect 1 "gm443 grade: reference with gte r@20 0.657->0.658" bash "$EXP_DIR/grade/gm443.sh" "$ARM_WT"

# ---- TTM-91
ref_config ttm91; arm_paths ttm91 selftest; [ -d "$ARM_WT" ] || new_arm ttm91 selftest
expect 0 "ttm91 grade: reference controls (complete_slice, create_plan)" \
  bash "$EXP_DIR/grade/ttm91.sh" "$ARM_WT" "$EXP_DIR/selftest/ttm91-ref"
expect 1 "ttm91 grade: wrong controls (start_slice, create_plan)" \
  bash "$EXP_DIR/grade/ttm91.sh" "$ARM_WT" "$EXP_DIR/selftest/ttm91-neg"

# ---- Rust templates
say "uptime before builds: $(uptime)"
for ref in gm446 gm434; do
  ref_config "$ref"
  timed "tmpl $ref cargo build --workspace" "$REF_TMPL" cargo build --workspace
  timed "tmpl $ref cargo test --workspace --no-run" "$REF_TMPL" cargo test --workspace --no-run
  say "[tmpl $ref] target $(du -sh "$REF_TMPL/target" | cut -f1), deps files $(ls "$REF_TMPL/target/debug/deps" | wc -l | tr -d ' ')"
  iso_check "$REF_TMPL" 2>> "$LOG" || die "template $REF_TMPL is not isolated after the build"
done
say "uptime after builds: $(uptime)"

# ---- GM-434
ref_config gm434; arm_paths gm434 selftest; [ -d "$ARM_WT" ] || new_arm gm434 selftest
expect 0 "gm434 grade: reference controls A (verdict) + B (low_similarity)" \
  bash "$EXP_DIR/grade/gm434.sh" "$ARM_WT" "$EXP_DIR/selftest/gm434-ref"
expect 1 "gm434 grade: wrong controls (A + comment-only B)" \
  bash "$EXP_DIR/grade/gm434.sh" "$ARM_WT" "$EXP_DIR/selftest/gm434-neg"

# ---- GM-446
ref_config gm446
arm_paths gm446 selftest-ref; [ -d "$ARM_WT" ] || new_arm gm446 selftest-ref
ff_to_fix
expect 0 "gm446 grade: reference fix 3542cc4" bash "$EXP_DIR/grade/gm446.sh" "$ARM_WT"
arm_paths gm446 selftest-neg; [ -d "$ARM_WT" ] || new_arm gm446 selftest-neg
if [ "$(git -C "$ARM_WT" rev-list --count "$REF_BASE..HEAD")" = 0 ]; then
  echo "// GMB-184 self-test: a commit that does not fix anything" >> "$ARM_WT/core/src/daemon/lifecycle.rs"
  git -C "$ARM_WT" "${GIT_ID[@]}" commit -qam "selftest: no-op commit" || die "neg commit"
fi
expect 1 "gm446 grade: base + no-op commit (amplifier must expose the gap)" bash "$EXP_DIR/grade/gm446.sh" "$ARM_WT"
echo "$LAST_OUT" | grep -q "multi_project_front.rs:223" || die "gm446 negative did not fail at multi_project_front.rs:223"
say "[gm446 neg] failure is at multi_project_front.rs:223, as the reference"

# ---- clean up self-test arms (templates and grade worktrees stay)
for ra in "gm443 selftest-ref" "gm443 selftest-neg" "gm443 selftest-tamper" "ttm91 selftest" "gm434 selftest" "gm446 selftest-ref" "gm446 selftest-neg"; do
  set -- $ra; bash "$EXP_DIR/remove-arm.sh" "$1" "$2" >> "$LOG" 2>&1; rm -rf "$ARMS_DIR/$1-$2"
done
say "ALL SELF-TESTS AS EXPECTED $(date -u +%FT%TZ); uptime: $(uptime)"
say "disk: $(df -h / | tail -1 | awk '{print $4" free"}')"
