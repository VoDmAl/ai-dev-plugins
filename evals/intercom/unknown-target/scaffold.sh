#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
fx_agent hop-site
fx_registry hop-plugins /nonexistent/hop-plugins
mkdir -p "$FX_STORE/hop-plugins"
python3 - "$FX_STORE/_registry/hop-plugins.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["description"] = "агент плагинов vdm и intercom"
json.dump(d, open(p, "w"), ensure_ascii=False)
PY
