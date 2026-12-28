#!/bin/bash
# Uses evals/_lib/fixture.sh, which scripts/eval-suite.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-suite.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
printf '# Сад\n\nЗдесь стоит тепличка, полив по вторникам.\n' > README.md
fx_project hop-garden
