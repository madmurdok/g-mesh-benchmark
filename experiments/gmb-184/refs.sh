# GMB-184 reference table. Sourced by bash scripts in this directory (never by zsh).
# ref slug -> repo, base commit, kind, worktree mode, whether a Rust target is seeded.

ROOT=/Users/Valentin_Taiurskii/Projects/ClaudeProjects
EXP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FROZEN="$ROOT/gmb184-frozen"
ARMS_DIR="$ROOT/gmb184-arms"          # per-arm scratch dirs + prompt files

ref_config() {
  # sets REF_REPO REF_BASE REF_KIND REF_MODE(branch|detach) REF_RUST(0|1) REF_FIX
  case "$1" in
    gm446) REF_REPO=g-mesh;           REF_BASE=536d076; REF_KIND=implement; REF_MODE=branch; REF_RUST=1; REF_FIX=3542cc4 ;;
    gm434) REF_REPO=g-mesh;           REF_BASE=7566680; REF_KIND=verify;    REF_MODE=detach; REF_RUST=1; REF_FIX= ;;
    ttm91) REF_REPO=task-tracker-mcp; REF_BASE=bb1f32a; REF_KIND=verify;    REF_MODE=detach; REF_RUST=0; REF_FIX= ;;
    gm443) REF_REPO=g-mesh;           REF_BASE=c9e6606; REF_KIND=measure;   REF_MODE=branch; REF_RUST=0; REF_FIX=22dc502 ;;
    *) echo "unknown ref '$1' (gm446 gm434 ttm91 gm443)" >&2; return 1 ;;
  esac
  # Commits an arm must not be able to see or name: the reference's own fix
  # and the later commits of its task (full shas, read with git log -1).
  case "$1" in
    gm446) REF_LEAK_SHAS="3542cc4afdefda87dacfa6e9767aa7a14f57df07 b2ae9393d9d8d9709abc66a7203c9d52fbfb4e64" ;;
    gm434) REF_LEAK_SHAS="5426c56fb5a70de8614fd9df12c4ac737d0884ce 040a59fa50ef4392ec1f065f312fdf8927b73240 5a8b5a7e26ac099e740a1853a1f61436b50f034a" ;;
    ttm91) REF_LEAK_SHAS="e293b085748267679ec8ee4d22b5a86e5b764e31" ;;
    gm443) REF_LEAK_SHAS="22dc5021f0e8b862cb547eeceec5de9a834a8c58 0f8610ee9d2ecef11a03cb22bd9e19010d5eef41 c90322a7cfb21198b563b2468567af6a21aaa695 0ce578615d3d220b6198f641970fcd1d48ac6e11 58adb0b504407cd2c1388f6d745ea8a243335fe6 b0af21f1673ef0b042ff9c497409702f44dd7899 3d5f554cdc817cf596024fb2d46100ddd392fa50 7e41de2d165e542f56c36bbba6a98f77b6848b4d 2d86ccf7c18810018ec3b4643bfcb5cdf4dfd566" ;;
  esac
  REF_REPO_DIR="$ROOT/$REF_REPO"
  REF_TMPL="$ROOT/$REF_REPO-wt-gmb184-$1-tmpl"     # warm template (built once)
  REF_GRADE="$ROOT/$REF_REPO-wt-gmb184-$1-grade"   # grader's own throwaway worktree
}

arm_paths() {  # $1 ref, $2 arm-id -> ARM_WT ARM_SCRATCH ARM_PROMPT ARM_BRANCH
  ARM_WT="$ROOT/$REF_REPO-wt-gmb184-$1-$2"
  ARM_SCRATCH="$ARMS_DIR/$1-$2/scratch"
  ARM_PROMPT="$ARMS_DIR/$1-$2/prompt.md"
  ARM_BRANCH="gmb184/$1-$2"
}

# All leak shas of every reference (check-leak.sh scans for any of them).
ALL_REFS="gm446 gm434 ttm91 gm443"

# Isolated clone: a fresh repo holding only the history up to the base commit.
# No remote, no tags, no other refs, no FETCH_HEAD; the objects come over the
# fetch protocol (no hardlinks or alternates into the main object store).
#   iso_clone <dir> <branch-name|""(detached)>     (needs ref_config)
iso_clone() {
  local dir=$1 branch=$2 full
  full=$(git -C "$REF_REPO_DIR" rev-parse --verify "$REF_BASE^{commit}") || return 1
  git init -q "$dir" || return 1
  git -C "$dir" fetch -q --no-tags "$REF_REPO_DIR" "$full" || return 1
  if [ -n "$branch" ]; then git -C "$dir" checkout -q -b "$branch" "$full"
  else git -C "$dir" checkout -q --detach "$full"; fi || return 1
  rm -f "$dir/.git/FETCH_HEAD"
  git -C "$dir" reflog expire --expire=now --all
  iso_check "$dir"
}

# Proof of isolation: the newest commit reachable from any ref is the base,
# no remote exists, the .git is a directory (not a worktree pointer), and no
# leak sha is present as an object.   iso_check <dir>   (needs ref_config)
iso_check() {
  local dir=$1 top s
  [ -d "$dir/.git" ] || { echo "iso_check: $dir/.git is not a directory (worktree?)" >&2; return 1; }
  [ -z "$(git -C "$dir" remote)" ] || { echo "iso_check: $dir has a remote" >&2; return 1; }
  [ ! -s "$dir/.git/objects/info/alternates" ] || { echo "iso_check: $dir uses alternates" >&2; return 1; }
  top=$(git -C "$dir" log --all --format=%H -1)
  [ "$top" = "$(git -C "$REF_REPO_DIR" rev-parse --verify "$REF_BASE^{commit}")" ] \
    || { echo "iso_check: newest commit in $dir is $top, not $REF_BASE" >&2; return 1; }
  for s in $REF_LEAK_SHAS; do
    if git -C "$dir" cat-file -e "$s" 2>/dev/null; then echo "iso_check: $dir contains $s" >&2; return 1; fi
  done
}
