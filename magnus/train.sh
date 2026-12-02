#!/usr/bin/env bash
# Run one Magnus training job; all positional options are passed to stgtrain.train.
# EXIT delivery is best effort. The recovery entry also publishes each completed checkpoint.
#
# After a successful run, the routine probes run on this Job's GPU against checkpoints/best.pt
# (640 episodes each, about 1.5 min on an A100) and land in <run>/probe/ inside the bundle.
# PROBES overrides the list ("name|eval_ckpt flags;…"); PROBES= (empty) skips them.
set -euo pipefail
source "$(dirname "$0")/bootstrap.sh"
source "$(dirname "$0")/lib.sh"

out_dir="runs/job-${MAGNUS_JOB_ID:-local}"
trainer=(python -u -m stgtrain.train)
if [[ -n "${CLINAMEN_RECOVERY_KEY_FILE:-}" ]]; then
    # Keep a previous attempt intact if the scheduler happens to reuse its workspace.
    mkdir -p runs
    attempt_dir=$(mktemp -d runs/.recovery-attempt.XXXXXXXX)
    out_dir="$attempt_dir/job-${MAGNUS_JOB_ID:?}"
    trainer=(python -u "$(dirname "$0")/recover_train.py")
fi
mkdir -p "$out_dir"
MAGNUS_PIDS=()

on_exit() {
    local rc=$?
    set +e
    trap - EXIT TERM INT
    magnus_stop_runs
    if [[ -z "${CLINAMEN_RECOVERY_KEY_FILE:-}" ]] || compgen -G "$out_dir/*/checkpoints/latest.pt" >/dev/null || [[ -f "$out_dir/preflight.log" ]]; then
        if ! magnus_pack_upload "$out_dir"; then
            echo '[artifacts] Upload failed' >&2
            if [[ -n "${CLINAMEN_RECOVERY_KEY_FILE:-}" ]]; then rc=1; fi
        fi
    fi
    exit "$rc"
}
trap on_exit EXIT
trap 'echo "[train] Termination requested; archiving available results." >&2; if [[ -n "${CLINAMEN_RECOVERY_KEY_FILE:-}" ]]; then exit 143; else exit 0; fi' TERM INT

# Run a fresh-process gate on the actual configuration, including on a B2 retry.
# Diagnostics stay outside the recoverable run directory, never in a checkpoint.
if [[ -f "${1:-}" ]]; then
    control_mode=$(python - "$1" <<'PYMODE'
import sys, tomllib
with open(sys.argv[1], "rb") as f:
    print(tomllib.load(f).get("control", {}).get("mode", "frame"))
PYMODE
)
    if [[ "$control_mode" == hold6 || "$control_mode" == intent4 || "$control_mode" == intent6 ]]; then
        (
            set -o pipefail
            {
                echo "[preflight] $control_mode numerical checks"
                python -u -m stgtrain.gpucheck "$1" || exit $?
                echo "[preflight] $control_mode production shape"
                python -u "$(dirname "$0")/preflight.py" "$1" "$out_dir/preflight.json" || exit $?
                echo "[preflight] PASS; entering training"
            } 2>&1 | tee "$out_dir/preflight.log"
        ) &
        MAGNUS_PIDS=("$!")
        wait "${MAGNUS_PIDS[0]}"
        MAGNUS_PIDS=()
    fi
fi

(
    set -o pipefail
    "${trainer[@]}" "$@" --runs-dir "$out_dir" --no-pack 2>&1 | tee "$out_dir/console.log"
) &
MAGNUS_PIDS=("$!")
wait "${MAGNUS_PIDS[0]}"
MAGNUS_PIDS=()

DEFAULT_PROBES="boss_or_free16|--intent boss_or_free_v1;free|--intent follow_player_v1;anchor|--intent fixed_point_v1;motor_off|--motor off"
run_dir=$(ls -d "$out_dir"/*/ 2>/dev/null | head -n 1)
if [[ -n "${PROBES-$DEFAULT_PROBES}" && -n "$run_dir" && -f "$run_dir/checkpoints/best.pt" ]]; then
    mkdir -p "$run_dir/probe"
    IFS=';' read -ra probes <<<"${PROBES-$DEFAULT_PROBES}"
    for probe in "${probes[@]}"; do
        name=${probe%%|*}
        read -ra flags <<<"${probe#*|}"
        echo "[probe] $name | Arguments ${flags[*]}"
        python -u -m stgtrain.eval_ckpt "$run_dir/checkpoints/best.pt" --device "${PROBE_DEVICE:-cuda}" "${flags[@]}" \
            --out "$run_dir/probe/$name.json" > "$run_dir/probe/$name.log" 2>&1 \
            && grep -m1 '^  Completion rate ' "$run_dir/probe/$name.log" || echo "[probe] $name failed. See probe/$name.log"
    done
fi
