#!/usr/bin/env bash
# GM-422 S12: D10 agent-level veto, jina-v2-base-code fp32 (R) vs int8 (C).
# Adapted from GM-434's scripts/ab-prose-floor.sh. One arm per token-economy
# invocation, REPS=low, ROUNDS rounds; arm order flips every round (R C, C R, ...)
# so drift is spread evenly. Each arm has its own G_MESH_HOME, so no daemon,
# index or embedding cache is shared. C's weights come from G_MESH_MODEL_DIR
# (g-mesh's runtime model-dir switch); its floors from the armC build.
# Needs g-mesh-bench.config.json tokenEconomy.arms = ["gmesh-configured"] locally.
# usage: d10-int8-veto.sh <first-round> <last-round> <out-dir> [tasks...]
set -u
FIRST=$1; LAST=$2; OUT=$3; shift 3
TASKS=${*:-$(cat "$(dirname "$0")/d10-int8-veto.tasks")}
BENCH=$(cd "$(dirname "$0")/.." && pwd)
WT=/Users/Valentin_Taiurskii/Projects/ClaudeProjects
MODEL_C=${D10_MODEL_DIR_C:?set D10_MODEL_DIR_C to the int8 model dir}
mkdir -p "$OUT"; SUMMARY=$OUT/runs.tsv
[ -f "$SUMMARY" ] || printf "round\tarm\tresults_file\ttranscripts\tuptime_before\tuptime_after\treal\tuser\tsys\n" > "$SUMMARY"
for ((r=FIRST; r<=LAST; r++)); do
  if (( r % 2 )); then ORDER="R C"; else ORDER="C R"; fi
  ORDER=${D10_ARMS:-$ORDER}   # dry run: D10_ARMS=C
  for a in $ORDER; do
    (
    export G_MESH_HOME=$HOME/.gm422$a
    export G_MESH_BENCH_BINARY=$WT/g-mesh-wt-gm422-arm$a/target/release/g-mesh
    if [ "$a" = C ]; then export G_MESH_MODEL_DIR=$MODEL_C; else unset G_MESH_MODEL_DIR; fi
    export G_MESH_BENCH_REPS=low G_MESH_BENCH_SAVE_TRANSCRIPTS=yes G_MESH_BENCH_WARM_CACHE=yes G_MESH_BENCH_HTML_NARRATIVE=no
    up=$(uptime | sed 's/.*load averages*: //')
    before=$(ls "$BENCH/results/token-economy" 2>/dev/null | grep -v partial | sort | tail -1)
    tbefore=$(ls "$BENCH/results/transcripts" 2>/dev/null | sort | tail -1)
    log=$OUT/round$r-$a.log
    ( cd "$BENCH" && /usr/bin/time -p npx tsx harness/token-economy.ts $TASKS ) > "$log" 2>&1
    up2=$(uptime | sed 's/.*load averages*: //')
    after=$(ls "$BENCH/results/token-economy" | grep -v partial | sort | tail -1)
    [ "$after" = "$before" ] && after="NONE"
    tafter=$(ls "$BENCH/results/transcripts" | sort | tail -1); [ "$tafter" = "$tbefore" ] && tafter="NONE"
    t=$(grep -E "^(real|user|sys) " "$log" | awk '{printf "%s\t",$2}')
    printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n" "$r" "$a" "$after" "$tafter" "$up" "$up2" "$t" >> "$SUMMARY"
    )
  done
done
