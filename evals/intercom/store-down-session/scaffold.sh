#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
# The store lies on a volume that is not there: the link to it stays.
rm -rf "$FX_STORE"
ln -s /nonexistent-volume/letters "$FX_STORE"
