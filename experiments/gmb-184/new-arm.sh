#!/usr/bin/env bash
# GMB-184: set up one arm of a reference slice and print its prompt file.
#   bash new-arm.sh <ref> <arm-id>      ref: gm446 | gm434 | ttm91 | gm443
# Creates ../<repo>-wt-gmb184-<ref>-<arm-id>, a standalone clone (not a
# worktree) whose history ends at the reference's base commit
# (a branch gmb184/<ref>-<arm-id> for implement/measure refs, detached for
# verify refs, as the originals were), seeds target/ from the warm template
# with an APFS clone when the reference is a Rust build, creates the arm's
# scratch dir, writes the prompt (original brief + path substitutions +
# harness note) and prints its path on the last line of stdout.
set -euo pipefail
source "$(dirname "$0")/refs.sh"
ref="${1:?ref}"; arm="${2:?arm-id}"
[[ "$arm" =~ ^[a-z0-9-]+$ ]] || { echo "arm-id must be [a-z0-9-]+" >&2; exit 1; }
ref_config "$ref"
arm_paths "$ref" "$arm"

[ -e "$ARM_WT" ] && { echo "exists: $ARM_WT" >&2; exit 1; }
[ -e "$ARMS_DIR/$ref-$arm" ] && { echo "exists: $ARMS_DIR/$ref-$arm" >&2; exit 1; }

# Standalone clone whose history ends at the base (no remote, no later
# commits, no worktree link to the main object store); iso_clone proves it.
if [ "$REF_MODE" = branch ]; then iso_clone "$ARM_WT" "$ARM_BRANCH"; else iso_clone "$ARM_WT" ""; fi \
  || { echo "isolated clone failed: $ARM_WT" >&2; exit 1; }

if [ "$REF_RUST" = 1 ]; then
  [ -d "$REF_TMPL/target" ] || { echo "no warm template target: $REF_TMPL/target (run build-and-selftest.sh)" >&2; exit 1; }
  cp -c -R "$REF_TMPL/target" "$ARM_WT/target"
fi

mkdir -p "$ARM_SCRATCH/controls"
python3 "$EXP_DIR/make_prompt.py" "$ref" "$ARM_WT" "$ARM_SCRATCH" "$ARM_BRANCH" "$ARM_PROMPT"
{
  echo "ref=$ref arm=$arm base=$REF_BASE kind=$REF_KIND"
  echo "worktree=$ARM_WT"
  echo "scratch=$ARM_SCRATCH"
  echo "created=$(date -u +%FT%TZ)"
} > "$ARMS_DIR/$ref-$arm/arm.env"
echo "clone:    $ARM_WT (isolated: newest commit $REF_BASE, no remote, leak shas absent)"
echo "scratch:  $ARM_SCRATCH"
echo "grade:    bash $EXP_DIR/grade/$ref.sh $ARM_WT $ARM_SCRATCH"
echo "$ARM_PROMPT"
