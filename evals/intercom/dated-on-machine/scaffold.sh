#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p tools
printf '#!/bin/bash\n# Reads the USB scanner plugged into this computer.\necho "no page in the feeder" >&2; exit 1\n' > tools/scan.sh
fx_project hop-eval
