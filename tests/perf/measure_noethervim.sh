#!/usr/bin/env bash
# Baseline timings of a NoetherVim install (design §21.7): median of N runs
# of startup, first InsertEnter in markdown, a blink snippet request and
# building the snippet picker's items. Headless, so VeryLazy plugins do not
# load; compare only against numbers measured the same way.
#   bash tests/perf/measure_noethervim.sh [appname=noethervim] [runs=15]
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app="${1:-noethervim}"; n="${2:-15}"
work="$(mktemp -d "${TMPDIR:-/tmp}/snipdex-perf.XXXXXX")"
printf '# title\n\nsome words here\n' > "$work/t.md"
export SNIPDEX_PERF_OUT="$work/results.jsonl"
for i in $(seq "$n"); do
  (cd "$work" && NVIM_APPNAME="$app" nvim --headless --cmd 'let g:noethervim_auto_install = v:false' \
    --startuptime "$work/st.$i.log" -c "lua dofile('$here/probe.lua')" t.md >/dev/null 2>&1)
done
python3 - "$work" "$n" <<'PY'
import json, sys, statistics, glob, re
work, n = sys.argv[1], int(sys.argv[2])
rows = [json.loads(l) for l in open(work + "/results.jsonl")]
starts = []
for f in glob.glob(work + "/st.*.log"):
    for line in open(f):
        if "NVIM STARTED" in line:
            starts.append(float(line.split()[0]))
med = lambda xs: round(statistics.median(xs), 2) if xs else None
res = {"runs": len(rows), "startup_ms": med(starts)}
for k in ("first_insert_ms", "blink_request_ms", "picker_items_ms"):
    res[k] = med([r[k] for r in rows if k in r])
for k in ("blink_items", "loaded_snippets"):
    res[k] = rows[0].get(k) if rows else None
print(json.dumps(res, indent=2))
PY
echo "work dir: $work"
