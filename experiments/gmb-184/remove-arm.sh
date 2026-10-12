#!/usr/bin/env bash
# GMB-184: remove an arm's standalone clone. Keeps the scratch dir.
#   bash remove-arm.sh <ref> <arm-id>
set -euo pipefail
source "$(dirname "$0")/refs.sh"
ref_config "$1"; arm_paths "$1" "$2"
pkill -f "$ARM_WT" 2>/dev/null || true   # g-mesh daemons serving the worktree
case "$ARM_WT" in "$ROOT"/*-wt-gmb184-*) ;; *) echo "refusing to remove $ARM_WT" >&2; exit 1 ;; esac
if [ -d "$ARM_WT/.git" ]; then rm -rf "$ARM_WT"
elif [ -e "$ARM_WT" ]; then echo "$ARM_WT is not a standalone clone; not removed" >&2; exit 1; fi
echo "removed $ARM_WT"
