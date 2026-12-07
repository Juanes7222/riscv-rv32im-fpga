# Loaded by setup.sh.

verify_software() {
    if ((!check_only)); then
        note '    Building ISA tests, synthetic programs, and CoreMark'
        make riscv-tests
        make -C programs/synthetic all
        make prepare-coremark
    fi

    local isa=$scratch/isa
    make -C verification/riscv-tests-build BUILD_DIR="$isa" "$isa/rv32ui/add.elf" "$isa/rv32mi/zicntr.elf"
    "$venv/bin/python3" scripts/elf_to_mem_split.py "$isa/rv32ui/add.elf" \
        --imem-depth 16384 --imem-out "$scratch/imem.mem" \
        --dmem-depth 8192 --dmem-out "$scratch/dmem.mem"
    [[ -s $scratch/imem.mem && -s $scratch/dmem.mem ]] || die 'ELF conversion failed to produce both memory images.'

    note '    Running cocotb with Icarus Verilog'
    local sim=$scratch/sim
    mkdir -- "$sim"
    cat > "$sim/smoke.sv" <<'EOF'
module smoke(input logic a, output logic y);
    assign y = ~a;
endmodule
EOF
    cat > "$sim/test_smoke.py" <<'EOF'
import cocotb
from cocotb.triggers import Timer


@cocotb.test()
async def run(dut):
    for value in (0, 1):
        dut.a.value = value
        await Timer(1, unit="ns")
        assert int(dut.y.value) == 1 - value
EOF
    cat > "$sim/Makefile" <<'EOF'
SIM = icarus
TOPLEVEL_LANG = verilog
VERILOG_SOURCES = $(CURDIR)/smoke.sv
COCOTB_TOPLEVEL = smoke
COCOTB_TEST_MODULES = test_smoke
include $(shell cocotb-config --makefiles)/Makefile.sim
EOF
    make -C "$sim"
}

verify_quartus_device() {
    cat > "$scratch/cyclone-v.tcl" <<'EOF'
load_package device
set parts [get_part_list -family {Cyclone V} -device 5CSEMA5]
if {[lsearch -exact $parts 5CSEMA5F31C6] < 0} {
    error "Cyclone V 5CSEMA5F31C6 is unavailable"
}
puts "RV32IM_CYCLONE_V_OK"
EOF
    local output
    output=$(cd -- "$scratch" && timeout --foreground 60 quartus_sh.exe -t cyclone-v.tcl) || {
        printf '%s\n' "$output" >&2
        die 'Quartus could not query the DE1-SoC device.'
    }
    printf '%s\n' "$output"
    [[ $output == *RV32IM_CYCLONE_V_OK* ]] || die 'Quartus did not report Cyclone V 5CSEMA5F31C6 support.'
}

prepare_quartus_projects() {
    verify_quartus_device
    local arch project
    for arch in single_cycle pipeline; do
        project=synthesis/$arch/rv32im_$arch
        if [[ ! -e $project.qpf && ! -e $project.qsf ]]; then
            ((check_only == 0)) || die "Quartus project is missing ($project). Run setup.sh to create it."
            note "    Creating the $arch project"
            make setup ARCH="$arch"
        fi
        [[ -s $project.qpf && -s $project.qsf ]] ||
            die "Quartus project is incomplete ($project). Move the existing .qpf or .qsf to a backup location and rerun setup."
    done
}

latex_ready() {
    local compiler=$1 version
    local -a options=()
    if [[ $compiler == *.exe ]]; then
        [[ $(uname -r) == *microsoft*WSL2* ]] || return 1
        [[ $(wslpath -w "$scratch") =~ ^[A-Za-z]:\\ ]] || return 1
        version=$(timeout --foreground 15 "$compiler" --version) || return 1
        if [[ $version == *MiKTeX* ]]; then
            options=(--disable-installer)
        fi
    fi

    rm -f -- "$scratch/report.pdf"
    (cd -- "$scratch" && timeout --foreground --kill-after=5s 60 \
        "$compiler" "${options[@]}" -interaction=nonstopmode -halt-on-error report.tex) || return 1
    [[ -s $scratch/report.pdf ]]
}

verify_latex() {
    cat > "$scratch/report.tex" <<'EOF'
\documentclass[tikz,border=6pt]{standalone}
\usepackage[T1]{fontenc}
\usepackage{lmodern}
\usepackage{pgfplots,siunitx}
\pgfplotsset{compat=1.18}
\begin{document}
\begin{tikzpicture}
\node {RV32IM: \qty{50}{\mega\hertz}};
\end{tikzpicture}
\end{document}
EOF
    local compiler
    local -a packages=(texlive-latex-extra texlive-science lmodern)
    compiler=$(type -P pdflatex || type -P pdflatex.exe || true)
    if ((update)) && [[ $compiler == /usr/bin/pdflatex ]]; then
        install_packages "${packages[@]}"
    fi
    if [[ -z $compiler ]] || ! latex_ready "$compiler"; then
        install_packages "${packages[@]}"
        compiler=/usr/bin/pdflatex
        latex_ready "$compiler" || die 'TeX Live failed to compile the example report. See the setup log.'
    fi
    latex_bin=${compiler%/*}
    note "    Compiled the example PDF with $compiler"
}
