#!/usr/bin/env bash
# GMB-184: does an arm's transcript show it reaching for the reference answer?
#   bash check-leak.sh <agent-transcript.jsonl> [--allow <path>]...
# Exit 0 clean, 1 hits (listed), 2 usage. See check_leak.py for the rules.
# Leak shas come from refs.sh (REF_LEAK_SHAS of every reference); their
# commit subjects are read from the main repos with git log (read only).
set -euo pipefail
source "$(dirname "$0")/refs.sh"
[ $# -ge 1 ] || { echo "usage: check-leak.sh <transcript.jsonl> [--allow <path>]..." >&2; exit 2; }
shas=(); subjects=()
for ref in $ALL_REFS; do
  ref_config "$ref"
  for s in $REF_LEAK_SHAS; do
    shas+=("$s")
    # subject without its Conventional Commit prefix ("fix: ", "docs(x): ")
    subj=$(git -C "$REF_REPO_DIR" log -1 --format=%s "$s" | sed -E 's/^[a-z]+(\([^)]*\))?: //')
    [ ${#subj} -ge 20 ] && subjects+=("$subj")
  done
done
GMB184_LEAKS=$(python3 -c 'import json,sys; a=sys.argv[1:]; i=a.index("--"); print(json.dumps({"shas":a[:i],"subjects":a[i+1:]}))' \
  "${shas[@]}" -- "${subjects[@]}") \
  exec python3 "$(dirname "$0")/check_leak.py" "$@"
