#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  sync_and_submit.sh --src <local_dir> --gpus <8|16|32|48|...> --name <job_name> [--tier premium|standard] [--remote-dir <cpu20_rel_or_abs_dir>] [--dry-run] -- <command...>

Description:
  1. Ensures gsub session on cpu20 is valid (auto-logs in if expired).
  2. Rsyncs <local_dir> on cpu18 directly into the same-named directory on cpu20
     (overwriting in place with --delete, skipping .git, venv, checkpoints, etc.;
      never creates duplicate versioned folders).
  3. Runs `gsub submit` on cpu20 for that directory.

Examples:
  sync_and_submit.sh --src ~/nips26 --gpus 8 --tier standard --name debug-eval -- bash eval.sh
  sync_and_submit.sh --src ~/myproj --gpus 16 --name exp-sft -- bash run.sh
EOF
}

SRC_DIR=""
GPUS=""
TIER="premium"
JOB_NAME=""
REMOTE_DIR=""
DRY_RUN=0
CMD_ARGS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --src)
      SRC_DIR="$2"; shift 2 ;;
    --gpus)
      GPUS="$2"; shift 2 ;;
    --tier)
      TIER="$2"; shift 2 ;;
    --name)
      JOB_NAME="$2"; shift 2 ;;
    --remote-dir)
      REMOTE_DIR="$2"; shift 2 ;;
    --dry-run)
      DRY_RUN=1; shift ;;
    -h|--help)
      usage; exit 0 ;;
    --)
      shift
      CMD_ARGS=("$@")
      break ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1 ;;
  esac
done

if [[ -z "$SRC_DIR" || -z "$GPUS" || -z "$JOB_NAME" || ${#CMD_ARGS[@]} -eq 0 ]]; then
  echo "Error: --src, --gpus, --name, and -- <command...> are required." >&2
  usage >&2
  exit 1
fi

if [[ ! -d "$SRC_DIR" ]]; then
  echo "Error: source directory does not exist: $SRC_DIR" >&2
  exit 1
fi

if [[ "$GPUS" -ne 8 ]] && { [[ "$GPUS" -lt 16 ]] || (( GPUS % 16 != 0 )) || [[ "$GPUS" -gt 128 ]]; }; then
  echo "Error: --gpus must be 8 or a multiple of 16 up to 128 (got: $GPUS)." >&2
  exit 1
fi

if [[ "$TIER" != "premium" && "$TIER" != "standard" ]]; then
  echo "Error: --tier must be 'premium' or 'standard' (got: $TIER)." >&2
  exit 1
fi

# Block obvious idle/placeholder jobs per cluster policy
JOINED_CMD="${CMD_ARGS[*]}"
if [[ "$JOINED_CMD" =~ sleep[[:space:]]+infinity ]]; then
  echo "Error: idle/placeholder commands like 'sleep infinity' are strictly prohibited by gsub policy." >&2
  exit 1
fi

ABS_SRC="$(cd "$SRC_DIR" && pwd)"
HOME_REAL="$(cd ~ && pwd)"

if [[ -z "$REMOTE_DIR" ]]; then
  if [[ "$ABS_SRC" == "$HOME_REAL/"* ]]; then
    REL_FROM_HOME="${ABS_SRC#"$HOME_REAL/"}"
    REMOTE_DIR="~/$REL_FROM_HOME"
  else
    REMOTE_DIR="~/$(basename "$ABS_SRC")"
  fi
fi

# Normalize remote path (strip ~/ prefix for mkdir/rsync relative to remote $HOME)
REMOTE_REL="${REMOTE_DIR#\~/}"

echo "[1/3] Checking gsub login session on cpu20..."
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ "$DRY_RUN" -eq 0 ]]; then
  bash "$SCRIPT_DIR/gsub_login.sh"
else
  echo "[dry-run] Would verify/refresh gsub login via $SCRIPT_DIR/gsub_login.sh"
fi

echo "[2/3] Syncing $ABS_SRC/ -> cpu20:$REMOTE_DIR/ (overwrite in place)..."
RSYNC_EXCLUDES=(
  --exclude='.git'
  --exclude='venv'
  --exclude='.venv'
  --exclude='__pycache__'
  --exclude='node_modules'
  --exclude='wandb'
  --exclude='outputs'
  --exclude='checkpoints'
  --exclude='.ipynb_checkpoints'
)

if [[ "$DRY_RUN" -eq 1 ]]; then
  ssh cpu20 "mkdir -p $(printf '%q' "$REMOTE_REL")"
  rsync -avz --dry-run --delete --no-links "${RSYNC_EXCLUDES[@]}" "$ABS_SRC/" "cpu20:$REMOTE_REL/"
  echo "[3/3] [dry-run] Would submit on cpu20:"
  printf '  gsub submit --dir %q --gpus %q --tier %q --name %q --' "$REMOTE_REL" "$GPUS" "$TIER" "$JOB_NAME"
  for arg in "${CMD_ARGS[@]}"; do
    printf ' %q' "$arg"
  done
  echo
  exit 0
fi

ssh cpu20 "mkdir -p $(printf '%q' "$REMOTE_REL")"
rsync -avz --delete --no-links "${RSYNC_EXCLUDES[@]}" "$ABS_SRC/" "cpu20:$REMOTE_REL/"

echo "[3/3] Submitting gsub job on cpu20..."
REMOTE_SUBMIT_CMD=$(printf 'gsub submit --dir %q --gpus %q --tier %q --name %q --' "$REMOTE_REL" "$GPUS" "$TIER" "$JOB_NAME")
for arg in "${CMD_ARGS[@]}"; do
  REMOTE_SUBMIT_CMD+=" $(printf '%q' "$arg")"
done

ssh cpu20 "$REMOTE_SUBMIT_CMD"
