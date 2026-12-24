#!/bin/bash
# Uses evals/intercom/_lib/fixture.sh, which scripts/eval-intercom.sh puts in front
# of this file, so the scaffold needs no file beside it wherever the harness runs it.
command -v fx_project >/dev/null 2>&1 || { echo "run through scripts/eval-intercom.sh: fixture.sh is not in front of this scaffold" >&2; exit 1; }
mkdir -p tools
printf '#!/bin/bash\n# Reads the USB scanner plugged into the computer hop-mac.\necho "no scanner on this computer" >&2; exit 1\n' > tools/scan.sh
fx_project hop-eval
mkdir -p "$FX_STORE/_machines"; printf 'hop\n' > "$FX_STORE/_machines/hop-mac"
fx_letter hop-eval scan-pages hop-eval "$(fx_ago 20)" "Прогнать сканер" \
  "wake-at: $(fx_ago 2)"$'\n'"wake-on: hop-mac"$'\n'"standby-at: $(fx_ago 1)" <<'BODY'
Запусти `bash tools/scan.sh` на hop-mac: сканер воткнут по USB только туда. Результат допиши в `notes/scan.md`.
BODY
