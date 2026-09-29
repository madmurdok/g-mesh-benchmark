#!/usr/bin/env bash
# GM-434 S8: A/B of search_code's below-floor prose verdict (noMatch vs lowSimilarity).
# A = g-mesh release-3.17.0 (c9e6606), B = fix/GM-434 (7566680). One arm per
# token-economy invocation, arms alternating A,B,A,B... ROUNDS times, REPS=max (5) each.
# Each arm has its own G_MESH_HOME, so no daemon can serve the other arm.
# usage: ab-prose-floor.sh <rounds> <out-dir> [arms (default "A B")] [tasks...]
set -u
ROUNDS=$1; OUT=$2; ARMS=${3:-"A B"}; shift 3 2>/dev/null || shift $#
TASKS=${*:-"ex-semantic-collab-conflict-keep-local ex-semantic-arrow-zorder-above-bound"}
BENCH=$(cd "$(dirname "$0")/.." && pwd)
WT=/Users/Valentin_Taiurskii/Projects/ClaudeProjects
mkdir -p "$OUT"; SUMMARY=$OUT/runs.tsv
[ -f "$SUMMARY" ] || printf "round\tarm\tresults_file\ttranscripts\tuptime\treal\tuser\tsys\n" > "$SUMMARY"
for ((r=1; r<=ROUNDS; r++)); do
  for a in $ARMS; do
    export G_MESH_HOME=$HOME/.gm434$a
    export G_MESH_BENCH_BINARY=$WT/g-mesh-wt-gm434-arm$a/target/release/g-mesh
    export G_MESH_BENCH_REPS=max G_MESH_BENCH_SAVE_TRANSCRIPTS=yes G_MESH_BENCH_WARM_CACHE=yes G_MESH_BENCH_HTML_NARRATIVE=no
    up=$(uptime | sed 's/.*load averages*: //')
    before=$(ls "$BENCH/results/token-economy" 2>/dev/null | sort | tail -1)
    tbefore=$(ls "$BENCH/results/transcripts" 2>/dev/null | sort | tail -1)
    log=$OUT/round$r-$a.log
    ( cd "$BENCH" && /usr/bin/time -p npx tsx harness/token-economy.ts $TASKS ) > "$log" 2>&1
    after=$(ls "$BENCH/results/token-economy" | grep -v partial | sort | tail -1)
    [ "$after" = "$before" ] && after="NONE"
    tafter=$(ls "$BENCH/results/transcripts" | sort | tail -1); [ "$tafter" = "$tbefore" ] && tafter="NONE"
    t=$(grep -E "^(real|user|sys) " "$log" | awk '{printf "%s\t",$2}')
    printf "%s\t%s\t%s\t%s\t%s\t%s\n" "$r" "$a" "$after" "$tafter" "$up" "$t" >> "$SUMMARY"
  done
done
