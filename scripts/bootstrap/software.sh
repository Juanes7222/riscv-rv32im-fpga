# Loaded by setup.sh.
saved_tool_path=
riscv_bin=
quartus_bin=
apt_lists_refreshed=0

prepare_system() {
    [[ $(uname -s) == Linux && $(uname -m) == x86_64 && -r /etc/os-release ]] ||
        die 'Setup requires Ubuntu 24.04 x86-64.'
    local ID VERSION_ID
    source /etc/os-release
    [[ $ID == ubuntu && $VERSION_ID == 24.04 ]] || die 'Setup requires Ubuntu 24.04.'
    [[ $repo != *[[:space:]:]* ]] || die 'Use a clone path without whitespace or colons for the Makefiles.'

    if ((!software_only)); then
        [[ $(uname -r) == *microsoft*WSL2* ]] ||
            die 'The FPGA workflow requires WSL2. Use --software-only on native Ubuntu.'
        [[ $(wslpath -w "$repo") =~ ^[A-Za-z]:\\ ]] ||
            die 'Clone the project on a Windows drive, for example /mnt/c/fpga/riscv-rv32im-fpga.'
        find_windows_powershell ||
            die 'Windows PowerShell is unavailable. Check Windows interoperability and drive mounts in WSL.'
    fi

    if [[ -r $tool_path_file ]]; then
        IFS= read -r saved_tool_path < "$tool_path_file" || true
    fi

    local -a packages=()
    local tool
    for tool in git make curl; do
        if ((update)) || ! command -v "$tool" >/dev/null; then
            packages+=("$tool")
        fi
    done
    if ((update)) || ! command -v iverilog >/dev/null || ! command -v vvp >/dev/null; then
        packages+=(iverilog)
    fi
    if ((update)) || ! /usr/bin/python3.12 -c 'import ensurepip' >/dev/null 2>&1; then
        packages+=(python3.12-venv)
    fi
    if ((update)) || [[ ! -s /etc/ssl/certs/ca-certificates.crt ]]; then
        packages+=(ca-certificates)
    fi
    if ((${#packages[@]})); then
        install_packages "${packages[@]}"
    fi
    git rev-parse --git-dir >/dev/null || die 'Run setup from a Git clone of the project.'
}

install_packages() {
    if ((check_only)); then
        die "System packages are required ($*). Run setup.sh to install them."
    fi
    local -a elevate=()
    if ((EUID)); then
        command -v sudo >/dev/null || die "Installing these packages requires sudo ($*)."
        sudo -v >&3 2>&3
        elevate=(sudo)
    fi
    if ((!apt_lists_refreshed)); then
        note '    Refreshing APT package lists'
        "${elevate[@]}" apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=120 update
        apt_lists_refreshed=1
    fi
    note "    Installing or updating Ubuntu packages ($*)"
    "${elevate[@]}" env DEBIAN_FRONTEND=noninteractive apt-get \
        -o Acquire::Retries=3 -o DPkg::Lock::Timeout=120 -o Dpkg::Use-Pty=0 \
        install -y --no-remove --no-install-recommends "$@"
}

prepare_submodules() {
    local status attempt
    status=$(git submodule status --recursive)
    if [[ $status =~ (^|$'\n')[+U] ]]; then
        printf '%s\n' "$status" >&2
        die 'Submodules have unmerged or unexpected revisions. Review their Git status before rerunning setup.'
    fi
    if [[ $status =~ (^|$'\n')- ]]; then
        ((check_only == 0)) || die 'Submodules are missing. Run setup.sh to initialize them.'
        for attempt in 1 2 3; do
            if git submodule update --init --recursive --checkout; then
                break
            fi
            ((attempt < 3)) || die 'Submodule setup failed. Check GitHub access and local submodule changes.'
            note "    Retrying submodule setup ($((attempt + 1))/3)"
            sleep "$((attempt * 2))"
        done
    fi
    local path
    for path in verification/riscv-tests/isa/rv32ui/add.S \
        verification/riscv-tests/env/p/riscv_test.h programs/coremark/src/coremark.h; do
        [[ -s $path ]] || die "Required submodule file is missing ($path)."
    done
}

toolchain_ready() {
    local bin=$1 tool version
    [[ -n $bin ]] || return 1
    for tool in gcc objcopy objdump nm size; do
        [[ -x $bin/riscv-none-elf-$tool ]] || return 1
    done
    version=$("$bin/riscv-none-elf-gcc" --version) || return 1
    [[ ${version%%$'\n'*} == *xPack*' 14.2.0' ]]
}

prepare_toolchain() {
    local install_dir=$state_dir/xpack-riscv-none-elf-gcc-14.2.0-3 candidate
    local -a saved_dirs=()
    IFS=: read -r -a saved_dirs <<< "$saved_tool_path"
    for candidate in "$install_dir/bin" "${saved_dirs[@]}" \
        "$(type -P riscv-none-elf-gcc || true)" /opt/riscv/bin; do
        if [[ $candidate == */riscv-none-elf-gcc ]]; then
            candidate=${candidate%/*}
        fi
        if toolchain_ready "$candidate"; then
            riscv_bin=$candidate
            note "    xPack GCC 14.2.0: $riscv_bin"
            return
        fi
    done
    ((check_only == 0)) || die 'xPack RISC-V GCC 14.2.0 is missing. Run setup.sh to install it.'

    local archive=xpack-riscv-none-elf-gcc-14.2.0-3-linux-x64.tar.gz
    local release=https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v14.2.0-3
    local digest=f574415b63f12b09bdd3475223ab492a465d23810646c90c13a4c3b676c83503
    local cache=$state_dir/downloads
    mkdir -p -- "$cache" "$scratch/xpack"
    download_verified "$release/$archive" "$cache/$archive" sha256sum "$digest" ||
        die "Could not download and verify $archive from GitHub. Rerun setup to retry."
    tar -xzf "$cache/$archive" -C "$scratch/xpack" --strip-components=1
    toolchain_ready "$scratch/xpack/bin" || die 'The extracted RISC-V compiler failed its version check.'
    if [[ -e $install_dir ]]; then
        mv -- "$install_dir" "$(mktemp -d "$state_dir/previous-xpack-XXXXXX")/toolchain"
    fi
    mv -- "$scratch/xpack" "$install_dir"
    riscv_bin=$install_dir/bin
    note "    xPack GCC 14.2.0: $riscv_bin"
}

venv_ready() {
    [[ -x $venv/bin/python3 && -x $venv/bin/pip ]] || return 1
    "$venv/bin/python3" -c 'import sys; assert sys.version_info[:2] == (3, 12) and sys.prefix == sys.argv[1] and sys.prefix != sys.base_prefix' "$venv" || return 1
    local pip_version
    pip_version=$("$venv/bin/pip" --version) || return 1
    [[ $pip_version == *" from $venv/"* ]]
}

dependencies_ready() {
    "$venv/bin/python3" - "$module_dir/requirements.txt" <<'PY' || return 1
from importlib.metadata import version
from pathlib import Path
import sys

for spec in Path(sys.argv[1]).read_text().splitlines():
    if spec and not spec.startswith("#"):
        name, expected = spec.split("==", 1)
        if version(name) != expected:
            sys.exit(f"Required Python package: {spec}")

import cocotb
import elftools
import openpyxl
import pytest
PY
    [[ $("$venv/bin/cocotb-config" --python-bin) == "$venv"/bin/python* ]] || return 1
    "$venv/bin/python3" -m pip --disable-pip-version-check --no-cache-dir check
}

prepare_python() {
    if ! venv_ready; then
        ((check_only == 0)) ||
            die 'The local Python 3.12 environment is missing or invalid. Run setup.sh to prepare it.'
        if [[ -e $venv || -L $venv ]]; then
            local backup
            backup=$(mktemp -d "$state_dir/previous-venv-XXXXXX")
            mv -- "$venv" "$backup/venv"
            note "    Previous environment saved in $backup/venv"
        fi
        /usr/bin/python3.12 -m venv "$venv"
    fi
    if ! dependencies_ready; then
        ((check_only == 0)) || die 'Python dependencies are incomplete or incompatible. Run setup.sh to repair them.'
        "$venv/bin/python3" -m pip --disable-pip-version-check --cache-dir "$state_dir/pip-cache" install \
            --force-reinstall --only-binary=:all: --timeout 30 --retries 4 -r "$module_dir/requirements.txt"
        dependencies_ready || die 'Python dependency verification failed after installation. See the setup log.'
    fi
}
