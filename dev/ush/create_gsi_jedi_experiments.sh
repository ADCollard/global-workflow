#!/usr/bin/env bash
# Create independent GSI and JEDI GDAS experiments from the same global-workflow checkout.
set -euo pipefail

: "${HOMEglobal:?Set HOMEglobal to your patched global-workflow checkout}"
: "${EXPROOT:?Set EXPROOT to the parent of the two experiment directories}"
: "${COMROOT_BASE:?Set COMROOT_BASE to the parent of the two COM directories}"

IDATE=${IDATE:-2026100806}
EDATE=${EDATE:-$IDATE}
RESDET=${RESDET:-192}
RESENS=${RESENS:-192}
NENS=${NENS:-40}
START=${START:-warm}
APP=${APP:-ATM}
GSI_PSLOT=${GSI_PSLOT:-prgsi_test}
JEDI_PSLOT=${JEDI_PSLOT:-prjedi_test}
ANALYSIS_JCAP=${ANALYSIS_JCAP:-192}
ANALYSIS_JCAP_B=${ANALYSIS_JCAP_B:-384}
GENERATE_WORKFLOW=${GENERATE_WORKFLOW:-YES}

[[ $GSI_PSLOT != "$JEDI_PSLOT" ]] || { echo 'ERROR: PSLOTs must differ' >&2; exit 2; }
[[ $ANALYSIS_JCAP =~ ^[0-9]+$ && $ANALYSIS_JCAP_B =~ ^[0-9]+$ && $NENS =~ ^[0-9]+$ ]] || {
  echo 'ERROR: JCAP, JCAP_B and NENS must be integers' >&2; exit 2;
}
[[ -f "$HOMEglobal/dev/workflow/setup_expt.py" ]] || { echo 'ERROR: invalid HOMEglobal' >&2; exit 2; }
[[ -f "$HOMEglobal/dev/parm/config/gfs/yaml/defaults.yaml" ]] || { echo 'ERROR: missing defaults.yaml' >&2; exit 2; }

# setup_expt.py must render the switch BEFORE setup_workflow.py reads config.base.
# Copy the full defaults YAML so other experiment settings remain unchanged.
workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT

for engine in gsi jedi; do
  if [[ $engine == gsi ]]; then
    pslot=$GSI_PSLOT; jedi_switch=NO; comroot="$COMROOT_BASE/gsi"
  else
    pslot=$JEDI_PSLOT; jedi_switch=YES; comroot="$COMROOT_BASE/jedi"
  fi
  expdir="$EXPROOT/$pslot"
  if [[ -e $expdir || -e $comroot/$pslot ]]; then
    echo "ERROR: experiment or COM directory exists for $pslot; refusing to overwrite" >&2
    exit 2
  fi
  defaults="$workdir/${engine}_defaults.yaml"
  python3 - "$HOMEglobal/dev/parm/config/gfs/yaml/defaults.yaml" "$defaults" "$jedi_switch" <<'PY'
import pathlib, re, sys
source, dest, switch = sys.argv[1:]
s = pathlib.Path(source).read_text()
pattern = r'(?m)^(  DO_JEDIATMVAR:\s*)[^\n]*$'
s, count = re.subn(pattern, lambda m: m.group(1) + '"' + switch + '"', s)
if count != 1:
    raise SystemExit(f'Expected one DO_JEDIATMVAR in defaults.yaml, found {count}')
pathlib.Path(dest).write_text(s)
PY
  echo "Creating $engine experiment: $expdir (DO_JEDIATMVAR=$jedi_switch)"
  python3 "$HOMEglobal/dev/workflow/setup_expt.py" gfs cycled \
    --pslot "$pslot" --expdir "$EXPROOT" --comroot "$comroot" \
    --idate "$IDATE" --edate "$EDATE" \
    --resdetatmos "$RESDET" --resensatmos "$RESENS" \
    --nens "$NENS" --app "$APP" --start "$START" \
    --yaml "$defaults"

  base="$expdir/config.base"
  [[ -f $base ]] || { echo "ERROR: missing $base" >&2; exit 3; }
  # Put explicit analysis values into the generated experiment, not only the template.
  # These exports are appended so they win over any defaults in config.base.
  cat >> "$base" <<CONFIG

# Shared analysis overrides set by create_gsi_jedi_experiments.sh
export ANALYSIS_JCAP="$ANALYSIS_JCAP"
export ANALYSIS_JCAP_B="$ANALYSIS_JCAP_B"
CONFIG
  if ! grep -Eq "^export DO_JEDIATMVAR=['\"]?$jedi_switch['\"]?$" "$base"; then
    echo "ERROR: $base did not render DO_JEDIATMVAR=$jedi_switch" >&2
    exit 3
  fi
  if [[ $GENERATE_WORKFLOW == YES ]]; then
    python3 "$HOMEglobal/dev/workflow/setup_workflow.py" "$expdir" rocoto
  fi
  echo "Verified: $expdir/config.base: DO_JEDIATMVAR=$jedi_switch"
done

echo 'Created separate GSI and JEDI experiments. Inspect inputs and task configuration before submitting jobs.'

