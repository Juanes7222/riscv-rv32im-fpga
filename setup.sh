#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
    cat <<'EOF'
Usage: bash setup.sh [options]

Set up the project on Ubuntu 24.04 x86-64 under WSL2 with Quartus for Windows.
  --software-only       Set up compilation, simulation, and reports on Ubuntu or WSL2.
  --update              Refresh APT and update the Ubuntu packages used by this project.
  --check               Verify the existing environment without installing tools.
  --accept-quartus-eula Accept the Altera license for a new Quartus installation.
  --quartus-files DIR   Directory with the official installer and Cyclone V device file.
  --quartus-dir DIR     Existing Quartus installation or new destination (WSL path).
  -h, --help            Show this help.
EOF
}

software_only=0
check_only=0
update=0
accept_eula=0
quartus_files=
quartus_install_dir=
while (($#)); do
    case "$1" in
        --software-only) software_only=1 ;;
        --check) check_only=1 ;;
        --update) update=1 ;;
        --accept-quartus-eula) accept_eula=1 ;;
        --quartus-files|--quartus-dir)
            if [[ $# -lt 2 || -z $2 || $2 == --* ]]; then
                printf '%s requires a directory.\n' "$1" >&2
                exit 2
            fi
            if [[ $1 == --quartus-files ]]; then
                quartus_files=$(realpath -m -- "$2")
            else
                quartus_install_dir=$(realpath -m -- "$2")
            fi
            shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown option: %s\n' "$1" >&2; exit 2 ;;
    esac
    shift
done
if ((check_only && update)); then
    printf 'Use --check to verify the environment or --update to update packages.\n' >&2
    exit 2
fi

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
cd -- "$repo"
module_dir=$repo/scripts/bootstrap
state_dir=$repo/build/bootstrap
tool_path_file=$state_dir/tool-path
venv=$repo/.venv
exec 3>&1

mkdir -p -- "$state_dir"
exec 9>"$state_dir/setup.lock"
if ! flock -n 9; then
    printf 'setup.sh is already running in this repository.\n' >&2
    exit 1
fi

log_file=$(mktemp "$state_dir/setup-$(date +%Y%m%d-%H%M%S)-XXXXXX.log")
exec >>"$log_file" 2>&1

stage=0
stage_count=6
if ((!software_only)); then
    stage_count=8
fi
activity_pid=
scratch=

note() {
    printf '%s\n' "$*"
    printf '%s\n' "$*" >&3
}

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

stop_activity() {
    if [[ -n $activity_pid ]]; then
        kill "$activity_pid" 2>/dev/null || true
        wait "$activity_pid" 2>/dev/null || true
        activity_pid=
    fi
}

cleanup() {
    local status=$?
    stop_activity
    if [[ -n $scratch ]]; then
        rm -rf -- "$scratch"
    fi
    if ((status)); then
        printf '\nSetup stopped (exit code %s). Recent log output follows.\n' "$status" >&3
        tail -n 20 -- "$log_file" >&3
        printf 'Full log: %s\n' "$log_file" >&3
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'printf "%s failed at line %s (exit code %s).\n" "${BASH_SOURCE[0]}" "$LINENO" "$?" >&2' ERR

step() {
    local label=$1 filled empty start=$SECONDS
    shift
    stage=$((stage + 1))
    printf -v filled '%*s' "$((stage - 1))" ''
    printf -v empty '%*s' "$((stage_count - stage + 1))" ''
    note "[${filled// /#}${empty// /-}] $stage/$stage_count $label"
    if [[ -t 3 ]]; then
        (
            while sleep 20; do
                printf '    %s in progress (%ss)\n' "$label" "$((SECONDS - start))" >&3
            done
        ) &
        activity_pid=$!
    fi
    "$@"
    stop_activity
    note "    OK ($((SECONDS - start))s)"
}

download_verified() {
    local url=$1 file=$2 algorithm=$3 digest=$4
    if ! verify_digest "$file" "$algorithm" "$digest"; then
        local -a options=(--silent --show-error)
        local progress_fd=2 result=0
        if [[ -t 3 ]]; then
            options=(--progress-bar --show-error)
            progress_fd=3
        fi
        options+=(--fail --location --proto '=https' --proto-redir '=https'
            --retry 3 --connect-timeout 15 --speed-time 45 --speed-limit 16384
            --output "$file.partial")
        note "    Downloading ${file##*/}"
        if ! verify_digest "$file.partial" "$algorithm" "$digest" 2>/dev/null; then
            curl "${options[@]}" --continue-at - "$url" 2>&"$progress_fd" || result=$?
            if ((result == 33 || result == 36)); then
                rm -f -- "$file.partial"
                curl "${options[@]}" "$url" 2>&"$progress_fd" || return 1
            elif ((result)); then
                return 1
            fi
            if ! verify_digest "$file.partial" "$algorithm" "$digest"; then
                rm -f -- "$file.partial"
                return 1
            fi
        fi
        mv -f -- "$file.partial" "$file"
    fi
}

verify_digest() {
    local file=$1 algorithm=$2 digest=$3 actual
    [[ -f $file ]] || return 1
    actual=$("$algorithm" < "$file") || return 1
    if [[ ${actual%% *} != "$digest" ]]; then
        printf 'Checksum mismatch for %s.\n' "$file" >&2
        return 1
    fi
}

source "$module_dir/software.sh"
source "$module_dir/quartus.sh"
source "$module_dir/verify.sh"

scratch=$(mktemp -d "$state_dir/work-XXXXXX")
note "Setup log: $log_file"
step 'Ubuntu and system tools' prepare_system
step 'riscv-tests and CoreMark sources' prepare_submodules
step 'RISC-V compiler' prepare_toolchain
step 'Python and cocotb' prepare_python
if ((!software_only)); then
    step 'Quartus, Cyclone V, and USB-Blaster II driver' prepare_quartus
fi

if ((software_only)); then
    IFS=: read -r -a configured_dirs <<< "$saved_tool_path"
    for directory in "${configured_dirs[@]}"; do
        if [[ -f $directory/quartus_sh.exe ]]; then
            quartus_bin=$directory
            break
        fi
    done
fi
paths=$riscv_bin${quartus_bin:+:$quartus_bin}
export BOOTSTRAP_TOOL_PATH="$paths"
export PATH="$venv/bin:$paths${saved_tool_path:+:$saved_tool_path}:$PATH"

step 'RV32IM programs and simulation smoke test' verify_software
if ((!software_only)); then
    step 'Quartus projects and DE1-SoC device support' prepare_quartus_projects
fi
step 'PDF report tools' verify_latex

if ((!check_only)); then
    case ":$paths:" in
        *":$latex_bin:"*) ;;
        *) paths=$paths:$latex_bin ;;
    esac
    printf '%s\n' "$paths" > "$scratch/tool-path"
    mv -f -- "$scratch/tool-path" "$tool_path_file"
fi

printf -v completed '%*s' "$stage_count" ''
note "[${completed// /#}] Environment verified."
if ((!check_only)); then
    note 'Run make verify-full to execute the RV32IM regression suites.'
fi
