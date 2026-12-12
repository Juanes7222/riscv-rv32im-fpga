.DEFAULT_GOAL := help

ARCH        ?= single_cycle
N_REPLICAS  ?= 5
PROGRAM     ?=
ELF         ?=

# Quartus timing and replica recipes use Bash.
SHELL       := /bin/bash

VALID_ARCHS := single_cycle pipeline

ifeq ($(filter $(ARCH), $(VALID_ARCHS)),)
$(error Invalid ARCH='$(ARCH)'. Valid values: $(VALID_ARCHS))
endif

# Paths shared by the workflows.
SYNTH_DIR        = synthesis/$(ARCH)
RESULTS_DIR      ?= results/$(ARCH)

# Project names
PROJECT_single_cycle = rv32im_single_cycle
PROJECT_pipeline     = rv32im_pipeline
PROJECT              = $(PROJECT_$(ARCH))

# Quartus tools
QUARTUS_SH  = quartus_sh.exe
QUARTUS_PGM = quartus_pgm.exe
QUARTUS_STA = quartus_sta.exe
QUARTUS_STP = quartus_stp.exe

# cocotb-config and the simulation tools must be visible to recursive Make calls.
VENV_PY = .venv/bin/python3
VENV_BIN = $(CURDIR)/.venv/bin
WITH_VENV = PATH="$(VENV_BIN):$$PATH"

# setup.sh records the tool directories locally so a new shell can run make.
BOOTSTRAP_TOOL_PATH ?= $(file <build/bootstrap/tool-path)
ifneq ($(BOOTSTRAP_TOOL_PATH),)
export PATH := $(VENV_BIN):$(BOOTSTRAP_TOOL_PATH):$(PATH)
endif
# Resolve includes relative to this file, including when Make is called with -f.
MAKE_FRAGMENTS := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))mk
include $(MAKE_FRAGMENTS)/fpga.mk
include $(MAKE_FRAGMENTS)/verification.mk
include $(MAKE_FRAGMENTS)/campaign.mk
include $(MAKE_FRAGMENTS)/frequency.mk

.PHONY: all
all: help


.PHONY: help
help:
	@printf '%s\n' \
		"" \
		"Usage: make <target> [ARCH=single_cycle|pipeline] [N_REPLICAS=5] [ELF=path]" \
		"" \
		"  ARCH defaults to 'single_cycle' if not specified." \
		"" \
		"Synthesis & Flash" \
		"  flash ELF=<path>   Full pipeline: ELF --> .mem --> synthesis --> program FPGA" \
		"  setup              Create Quartus project (run once per arch)" \
		"  sync               Sync RTL source files and DE1-SoC pin assignments" \
		"  sync-all           Sync both architectures" \
		"  build              Single synthesis run (requires .mem files)" \
		"  build-fpga         Build with SignalTap II for FPGA validation" \
		"  replicas           Run N_REPLICAS synthesis runs, extract Fmax" \
		"  rebuild            Clean then build" \
		"" \
		"FPGA Validation" \
		"  capture            Capture SignalTap data from programmed FPGA" \
		"  cross-validate     Parse captured data and compare vs cocotb" \
		"                     (set COCOTB_CSV=path to cocotb results CSV)" \
		"  measure-hardware   Measure one program on the FPGA (VGA console values)" \
		"                     (set ARCH=pipeline|single_cycle, ELF=path/to/program.elf)" \
		"  measure-all        Measure all available programs for one ARCH" \
		"                     (synthetic stress + CoreMark), one command" \
		"  measure-all-both   Same for both architectures" \
		"  hardware-status    Show pending measurements without touching the board" \
		"                     Measurements are reused when the RTL and ELF are" \
		"                     unchanged; use FORCE=1 to redo them." \
		"" \
		"Programming" \
		"  program            Program FPGA via TCL script (no rebuild)" \
		"  program-direct     Program FPGA via quartus_pgm directly" \
		"  build-program      Build then program" \
		"" \
		"Memory" \
		"  mem ELF=<path>     Generate .mem files from ELF without synthesizing" \
		"  screen             Regenerate the VGA console artifacts (.mif, writers)" \
		"" \
		"Verification" \
		"  riscv-tests        Build the riscv-tests ELFs (rv32ui, rv32um, rv32mi)" \
		"  verify             Run architecture-specific cocotb tests" \
		"  verify-common      Run shared RV32IM instruction tests" \
		"  verify-all         Run common and architecture-specific tests" \
		"  verify-all-sc      Run ALL single-cycle tests (common + arch)" \
		"  verify-all-pipe    Run ALL pipeline tests" \
		"  verify-full        Run ALL tests for both architectures" \
		"  verify-coremark    CoreMark smoke test in simulation (both architectures)" \
		"" \
		"Results" \
		"  report             Run tests, then export data, LaTeX tables and figures" \
		"  report-quick       Export data, LaTeX tables and figures from existing results" \
		"  results            Show Fmax per replica for ARCH" \
		"  results-all        Show Fmax for both architectures" \
		"  status             Show build and replica status for all archs" \
		"" \
		"Cleaning" \
		"  clean              Remove synthesis artifacts for ARCH" \
		"  clean-all          Remove synthesis artifacts for both archs" \
		"  clean-replicas     Remove replica results for ARCH" \
		"  clean-replicas-all Remove replica results for both archs" \
		"  free-space         Delete regenerable Quartus scratch under results/" \
		"                     (keeps manifests, reports, SOFs and all evidence)" \
		"  clean-deep         Delete git-ignored local artifacts after confirmation" \
		"                     (build, campaigns, archive, synthesis; keeps tracked files)" \
		"" \
		"Thesis" \
		"  thesis             Automated campaign (synthesis, verification," \
		"                     benchmarks, data, LaTeX tables and figures)" \
		"                     Incremental: unchanged stages are skipped." \
		"  thesis-quick       Same campaign reusing the existing replicas" \
		"  thesis-hardware    Measure every pending program on the DE1-SoC" \
		"  full-campaign      Automated campaign, pending hardware and final validation" \
		"  frequency-run      Start or resume the full frequency campaign" \
		"  frequency-plan     Audit and list pending work without starting Quartus" \
		"  frequency-pause    Stop dispatching work and pause active builds with a grace period" \
		"  frequency-export   Produce a portable academic package" \
		"  frequency-verify   Check package and campaign evidence" \
		"  frequency-init     Freeze pilot inputs (FREQUENCY_ID)" \
		"  frequency-search   Search or resume (FREQUENCY_JOBS)" \
		"  frequency-status   Show timing and board validation state" \
		"  frequency-progress Read candidate manifests during a running search" \
		"  frequency-select   Show the verified SOF for ARCH" \
		"  frequency-program  Program the verified SOF for ARCH" \
		"  frequency-observe  Program and capture remaining physical boots for ARCH" \
		"  frequency-observe-all Capture all selectable workloads in campaign order" \
		"  frequency-report   Generate candidate CSV and physical metrics" \
		"  frequency-jtag     List the FPGA programming chain" \
		"  frequency-test     Run frequency campaign regression tests" \
		"  validate-campaign  Require complete evidence and regenerate the artifacts" \
		"  check-artifacts    Check hashes and recompute metrics, tables and figures" \
		"  hardware-status    Show pending hardware measurements" \
		"  vga-timing         Check a current fit and sweep hypothetical VGA board loads/skew" \
		"                     Use a new VGA_TIMING_DIR for each diagnostic run." \
		""
