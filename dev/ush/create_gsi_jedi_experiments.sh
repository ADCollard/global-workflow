#!/usr/bin/env bash
# Create independent GSI and JEDI GDAS experiments from the same
# global-workflow checkout.
set -euo pipefail

export HOMEglobal=${HOMEglobal:-${PWD}/../..}
export EXPROOT=${EXPROOT:-/scratch3/NCEPDEV/da/$USER/experiments}
export COMROOT_BASE=${COMROOT_BASE:-/scratch3/NCEPDEV/da/$USER/com}

IDATE=${IDATE:-2026020900}
EDATE=${EDATE:-$IDATE}
SDATE_GFS=${SDATE_GFS:-$IDATE}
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

source ./gw_setup.sh
HOMEglobal=$(cd "$HOMEglobal" && pwd -P)
export HOMEglobal

[[ $GSI_PSLOT != "$JEDI_PSLOT" ]] || {
  echo 'ERROR: PSLOTs must differ' >&2
  exit 2
}

[[ $ANALYSIS_JCAP =~ ^[0-9]+$ &&
   $ANALYSIS_JCAP_B =~ ^[0-9]+$ &&
   $NENS =~ ^[0-9]+$ ]] || {
  echo 'ERROR: JCAP, JCAP_B and NENS must be integers' >&2
  exit 2
}

[[ -f "$HOMEglobal/dev/workflow/setup_expt.py" ]] || {
  echo 'ERROR: invalid HOMEglobal' >&2
  exit 2
}

[[ -f "$HOMEglobal/dev/parm/config/gfs/yaml/defaults.yaml" ]] || {
  echo 'ERROR: missing defaults.yaml' >&2
  exit 2
}

# Require simple experiment names without path components.
for pslot in "$GSI_PSLOT" "$JEDI_PSLOT"; do
  [[ $pslot =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ &&
     $pslot != "." && $pslot != ".." ]] || {
    echo "ERROR: unsafe PSLOT: $pslot" >&2
    exit 2
  }
done

# Canonicalize root directories before any removal.
mkdir -p -- "$EXPROOT" "$COMROOT_BASE"
EXPROOT=$(cd "$EXPROOT" && pwd -P)
COMROOT_BASE=$(cd "$COMROOT_BASE" && pwd -P)

# Do not permit deletion through symlinked experiment paths.
check_safe_path() {
  local path=$1

  [[ -n $path && $path != "/" && $path != "." ]] || {
    echo "ERROR: unsafe directory path: $path" >&2
    exit 2
  }

  if [[ -L $path ]]; then
    echo "ERROR: refusing to delete symlink: $path" >&2
    exit 2
  fi
}

# Ask how to handle an existing experiment.
#
# Return:
#   0 = delete existing directories and recreate
#   1 = keep existing directories and skip experiment
#   2 = cancel entire script
#
confirm_existing() {
  local engine=$1
  local expdir=$2
  local rotdir=$3
  local reply

  if [[ ! -e $expdir && ! -L $expdir &&
        ! -e $rotdir && ! -L $rotdir ]]; then
    return 0
  fi

  echo
  echo "Existing $engine experiment directories:"
  [[ -e $expdir || -L $expdir ]] && echo "  EXPDIR: $expdir"
  [[ -e $rotdir || -L $rotdir ]] && echo "  ROTDIR: $rotdir"
  echo
  echo "Choose an action:"
  echo "  y = Delete existing directories and recreate"
  echo "  n = Keep existing directories and skip this experiment"
  echo "  q = Quit without processing further experiments"
  echo

  while true; do
    if ! read -r -p "Delete and recreate $engine? [y/N/q]: " reply </dev/tty; then
      echo "ERROR: interactive confirmation unavailable" >&2
      return 2
    fi

    case "${reply,,}" in
      y|yes)
        return 0
        ;;
      n|no|"")
        return 1
        ;;
      q|quit)
        return 2
        ;;
      *)
        echo "Please enter y, n, or q."
        ;;
    esac
  done
}

# setup_expt.py must render DO_JEDIATMVAR before
# setup_workflow.py reads config.base.
workdir=$(mktemp -d)
trap 'rm -rf -- "$workdir"' EXIT

for engine in gsi jedi; do

  if [[ $engine == gsi ]]; then
    pslot=$GSI_PSLOT
    jedi_switch=NO
    comroot="$COMROOT_BASE/gsi"
  else
    pslot=$JEDI_PSLOT
    jedi_switch=YES
    comroot="$COMROOT_BASE/jedi"
  fi

  expdir="$EXPROOT/$pslot"
  rotdir="$comroot/$pslot"

  check_safe_path "$expdir"
  check_safe_path "$rotdir"

  # Decide what to do before removing either directory.
  action=0
  confirm_existing "$engine" "$expdir" "$rotdir" || action=$?

  case $action in
    0)
      # User approved recreation, or neither directory exists.
      ;;
    1)
      echo "Keeping existing $engine experiment: $expdir"
      continue
      ;;
    2)
      echo "Cancelled by user."
      exit 0
      ;;
  esac

  # Only remove the two explicitly selected experiment paths.
  if [[ -e $expdir || -L $expdir ]]; then
    echo "Removing EXPDIR: $expdir"
    rm -rf -- "$expdir"
  fi

  if [[ -e $rotdir || -L $rotdir ]]; then
    echo "Removing ROTDIR: $rotdir"
    rm -rf -- "$rotdir"
  fi

  defaults="$workdir/${engine}_defaults.yaml"

  python3 - \
    "$HOMEglobal/dev/parm/config/gfs/yaml/defaults.yaml" \
    "$defaults" "$jedi_switch" <<'PY'
import pathlib
import re
import sys

source, dest, switch = sys.argv[1:]

s = pathlib.Path(source).read_text()

pattern = r'(?m)^(  DO_JEDIATMVAR:\s*)[^\n]*$'

s, count = re.subn(
    pattern,
    lambda m: m.group(1) + '"' + switch + '"',
    s
)

if count != 1:
    raise SystemExit(
        f'Expected one DO_JEDIATMVAR in defaults.yaml, found {count}'
    )

pathlib.Path(dest).write_text(s)
PY

  echo
  echo "Creating $engine experiment: $expdir"
  echo "  DO_JEDIATMVAR=$jedi_switch"
  echo "  ROTDIR=$rotdir"
  echo

  python3 "$HOMEglobal/dev/workflow/setup_expt.py" gfs cycled \
    --pslot "$pslot" \
    --expdir "$EXPROOT" \
    --comroot "$comroot" \
    --idate "$IDATE" \
    --edate "$EDATE" \
    --sdate_gfs "$SDATE_GFS" \
    --resdetatmos "$RESDET" \
    --resensatmos "$RESENS" \
    --nens "$NENS" \
    --app "$APP" \
    --start "$START" \
    --yaml "$defaults"

  base="$expdir/config.base"

  [[ -f $base ]] || {
    echo "ERROR: missing $base" >&2
    exit 3
  }

  # Explicit analysis overrides for this experiment.
  cat >> "$base" <<CONFIG

# Shared analysis overrides set by create_gsi_jedi_experiments.sh
export ANALYSIS_JCAP="$ANALYSIS_JCAP"
export ANALYSIS_JCAP_B="$ANALYSIS_JCAP_B"
CONFIG

  if ! grep -Eq \
    "^export DO_JEDIATMVAR=['\"]?$jedi_switch['\"]?$" \
    "$base"; then
    echo "ERROR: $base did not render DO_JEDIATMVAR=$jedi_switch" >&2
    exit 3
  fi

  if [[ $GENERATE_WORKFLOW == YES ]]; then
    echo "Generating Rocoto workflow for $engine"
  
    (
      cd "$HOMEglobal"
  
      # Allow config.base to define HOMEglobal itself.
      unset HOMEglobal
  
      python3 dev/workflow/setup_workflow.py "$expdir" rocoto
    )
  fi

  echo "Verified: $base: DO_JEDIATMVAR=$jedi_switch"
done

echo
echo "Finished processing GSI and JEDI experiments."
echo "Inspect inputs and task configuration before submitting jobs."

