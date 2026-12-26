#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
fx_project hop-eval
# hop-site has a checkout on this machine: the line is printed only for one.
fx_agent hop-site
site="$(pwd -P)/.checkouts/hop-site"; mkdir -p "$site"
git init -q "$site"; git -C "$site" remote add origin "git@example.com:acme/hop-site.git"
fx_registry hop-site "$site"
