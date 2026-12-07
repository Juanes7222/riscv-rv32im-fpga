ARCH        ?= single_cycle
N_REPLICAS  ?= 5
PROGRAM     ?=

# bash: SECONDS is a bash builtin, and it is not available in dash.
SHELL       := /bin/bash

VALID_ARCHS := single_cycle pipeline

ifeq ($(filter $(ARCH), $(VALID_ARCHS)),)
$(error Invalid ARCH='$(ARCH)'. Valid values: $(VALID_ARCHS))
endif

# Paths
SYNTH_DIR        = synthesis/$(ARCH)
RESULTS_DIR      ?= results/$(ARCH)
RTL_ROOT         = rtl
VERIF_COMMON_DIR = verification/cocotb/common
VERIF_ARCH_DIR   = verification/cocotb/$(ARCH)

# Project names
PROJECT_single_cycle = rv32im_single_cycle
PROJECT_pipeline     = rv32im_pipeline
PROJECT              = $(PROJECT_$(ARCH))

# Quartus tools
QUARTUS_SH  = quartus_sh.exe
QUARTUS_PGM = quartus_pgm.exe
QUARTUS_STA = quartus_sta.exe
QUARTUS_STP = quartus_stp.exe

SOF_FILE = $(SYNTH_DIR)/output_files/$(PROJECT).sof
STA_RPT  = $(SYNTH_DIR)/output_files/$(PROJECT).sta.rpt
FIT_SUMMARY = $(SYNTH_DIR)/output_files/$(PROJECT).fit.summary

# The virtualenv holds cocotb and its tools (cocotb-config).  The simulation
# makefiles need cocotb-config in the PATH, so the thesis targets prepend it.
VENV_PY = .venv/bin/python3
VENV_BIN = $(CURDIR)/.venv/bin

# setup.sh records the tool directories locally so a new shell can run make.
BOOTSTRAP_TOOL_PATH ?= $(file <build/bootstrap/tool-path)
ifneq ($(BOOTSTRAP_TOOL_PATH),)
export PATH := $(VENV_BIN):$(BOOTSTRAP_TOOL_PATH):$(PATH)
endif
REPORT_DIR ?= build/reports/latest
VGA_TIMING_DIR ?= build/vga_timing/$(ARCH)
REPORT_FLAGS ?= --render
CAMPAIGN_REPORT_ARGS = --report-dir "$(abspath $(REPORT_DIR))" $(if $(filter --render,$(REPORT_FLAGS)),,--no-render)

# Screen console artifacts.  The .mif carries the memory dump of the program
# that is loaded, so it is regenerated whenever the memory image changes.
WRITER_single_cycle = screen_writer_sc.sv
WRITER_pipeline     = screen_writer_pipeline.sv
SCREEN_MIF    = $(SYNTH_DIR)/screen.mif
SCREEN_WRITER = $(RTL_ROOT)/$(ARCH)/$(WRITER_$(ARCH)).sv

# Memory depths for synthesis.  Both memories are M10K block RAMs (ADR 046,
# ADR 048).  4096 instruction words (16 KB) hold CoreMark's .text and 1024 data
# words (4 KB) hold its 2 KB working block plus the stack (ADR 047).  cocotb
# overrides both via environment variables (16384 / 8192).
IMEM_DEPTH := 4096
DMEM_DEPTH := 1024

# Address at which the RTL freezes the performance counters.  The synthetic
# programs put tohost at 0x708; riscv-tests export a per-ELF `tohost` symbol
# and fpga_validate.py passes the value it reads from the ELF (ADR 051);
# CoreMark's packed data map puts it at 0x6000 (ADR 047), so its bitstream
# needs TOHOST_ADDR=0x6000.
TOHOST_ADDR ?= 0x00000708
export TOHOST_ADDR
# WSL only forwards the variables named in WSLENV to the Windows Quartus
# binaries; without this, build.tcl sees no TOHOST_ADDR and falls back to the
# default.  WSLENV is ignored on native Linux.
export WSLENV := TOHOST_ADDR

BUILD_DIR ?= build

# Results output directory for FPGA cross-validation
CROSS_VAL_DIR = results

# Entry point for the flash pipeline. Override with: make flash ELF=path/to/program.elf
ELF ?=

IMEM_MEM = $(BUILD_DIR)/imem.mem
DMEM_MEM = $(BUILD_DIR)/dmem.mem

MEM_CONFIG_VH = rtl/shared/mem_config.vh

# Always regenerate the header: it carries paths relative to the Quartus
# project directory, and any other flow (a simulation run, a previous
# architecture) may have left a header with the wrong paths behind.
$(MEM_CONFIG_VH): FORCE
	@if [ ! -f "$(IMEM_MEM)" ] || [ ! -f "$(DMEM_MEM)" ]; then \
	    echo "Error: $(IMEM_MEM) / $(DMEM_MEM) not found."; \
	    echo "Generate them first with: make mem ELF=<path/to/program.elf>"; \
	    exit 1; \
	fi
	python3 scripts/gen_mem_config.py \
		--imem $(abspath $(IMEM_MEM)) \
		--dmem $(abspath $(DMEM_MEM)) \
		--relative-to $(abspath $(SYNTH_DIR)) \
		--validate-linux-path $(abspath $(IMEM_MEM)) \
		--validate-linux-dmem $(abspath $(DMEM_MEM))

FORCE:

$(SCREEN_MIF): $(IMEM_MEM) $(DMEM_MEM) scripts/RiscVScreenV3.xlsx \
               scripts/gen_screen_mif.py scripts/gen_screen_writer.py
	IMEM=$(IMEM_MEM) DMEM=$(DMEM_MEM) bash scripts/gen_screen_artifacts.sh

$(SCREEN_WRITER): $(SCREEN_MIF)

# Default target: show help
all: help


.PHONY: setup
setup:
	@echo "[$(ARCH)] Creating Quartus project..."
	@cd $(SYNTH_DIR) && $(QUARTUS_SH) -t setup.tcl
	@echo "[$(ARCH)] Project created. Run 'make build ARCH=$(ARCH)' to synthesize."


# Runs the Quartus compilation and fails the target when the flow did not
# produce a new bitstream and a new timing report.
#
# The check is on the artifacts and not only on the exit code, because
# Quartus Lite 25.1 dies with an access violation in its STA engine while
# it reads the SDC file, in the middle of Analysis & Synthesis.  The crash
# belongs to the tool, not to the design, and it is intermittent: the same
# design compiles on the next attempt.  A run is accepted only when the
# timing report and the bitstream of that run were written, so a flow that
# died halfway can never pass off a stale artifact.
#
# The run is repeated up to QUARTUS_ATTEMPTS times before giving up.
#
# Usage: $(call quartus_compile,build.tcl)  |  $(call quartus_compile,build.tcl,3)
QUARTUS_ATTEMPTS ?= 3

define quartus_compile
	before=$$(stat -c %Y $(abspath $(STA_RPT)) 2>/dev/null || echo 0); \
	sof_before=$$(stat -c %Y $(abspath $(SOF_FILE)) 2>/dev/null || echo 0); \
	attempt=1; \
	while : ; do \
		compile_ok=0; \
		if (cd $(SYNTH_DIR) && $(QUARTUS_SH) -t $(1) $(2)); then compile_ok=1; fi; \
		after=$$(stat -c %Y $(abspath $(STA_RPT)) 2>/dev/null || echo 0); \
		sof_after=$$(stat -c %Y $(abspath $(SOF_FILE)) 2>/dev/null || echo 0); \
		if [ "$$compile_ok" -eq 1 ] && [ -f $(abspath $(STA_RPT)) ] && [ -f $(abspath $(SOF_FILE)) ] && \
		   [ "$$after" -gt "$$before" ] && [ "$$sof_after" -gt "$$sof_before" ]; then \
			break; \
		fi; \
		if [ $$attempt -ge $(QUARTUS_ATTEMPTS) ]; then \
			echo "[$(ARCH)] Error: $(STA_RPT) and $(SOF_FILE) were not regenerated after $(QUARTUS_ATTEMPTS) attempts."; \
			exit 1; \
		fi; \
		echo "[$(ARCH)] The compilation did not finish (attempt $$attempt/$(QUARTUS_ATTEMPTS)), repeating it."; \
		attempt=$$((attempt+1)); \
		sleep 10; \
	done
endef


.PHONY: sync
sync: check-project
	@echo "[$(ARCH)] Syncing RTL source files..."
	@cd $(SYNTH_DIR) && $(QUARTUS_SH) -t sync.tcl


.PHONY: sync-all
sync-all:
	@$(MAKE) sync ARCH=single_cycle
	@$(MAKE) sync ARCH=pipeline


.PHONY: build build-only
build: check-project $(MEM_CONFIG_VH) $(SCREEN_MIF)
	@echo "[$(ARCH)] Starting synthesis..."
	@SECONDS=0; \
	$(call quartus_compile,build.tcl); \
	echo "[$(ARCH)] Synthesis completed in $$SECONDS seconds"

# Same as build but skips mem_config.vh generation - use when .mem files
# already exist and you only want to recompile RTL changes.
build-only: check-project
	@echo "[$(ARCH)] Starting synthesis (without mem refresh)..."
	@SECONDS=0; \
	$(call quartus_compile,build.tcl); \
	echo "[$(ARCH)] Synthesis completed in $$SECONDS seconds"


# Build with SignalTap II for FPGA validation.
# Prerequisite: run 'python scripts/fpga_validate.py --elf <path> --fpga-only' first
# to generate .mem files and mem_config.vh for the validation program.
# Usage: make build-fpga ARCH=pipeline
.PHONY: build-fpga
build-fpga: check-project $(MEM_CONFIG_VH) $(SCREEN_MIF)
	@echo "[$(ARCH)] Building with SignalTap II for FPGA validation..."
	@echo "[$(ARCH)] Using mem_config.vh: $$(grep 'IMEM_FILE\|DMEM_FILE' $(MEM_CONFIG_VH) | tr -d '\n')"
	@echo "[$(ARCH)] Generating .stp file..."
	@cd $(SYNTH_DIR) && $(QUARTUS_SH) -t ../../scripts/create_stp.tcl $(ARCH) || \
		echo "[$(ARCH)] Warning: create_stp.tcl failed. Using existing .stp file if any."
	@echo "[$(ARCH)] Starting SignalTap compilation..."
	@SECONDS=0; \
	(cd $(SYNTH_DIR) && $(QUARTUS_SH) -t ../../scripts/build_fpga.tcl $(ARCH)) || exit 1; \
	echo "[$(ARCH)] SignalTap build completed in $$SECONDS seconds"


# Capture SignalTap data from the programmed FPGA.
# Requires the FPGA to be programmed with a SignalTap-enabled .sof.
# Usage: make capture ARCH=pipeline
.PHONY: capture
capture:
	@echo "[$(ARCH)] Running SignalTap capture..."
	@mkdir -p $(CROSS_VAL_DIR) 2>/dev/null || true
	$(QUARTUS_STP) -t scripts/run_capture.tcl $(ARCH) $(CROSS_VAL_DIR)


# Parse captured SignalTap data and compare with cocotb results.
# Usage: make cross-validate ARCH=pipeline COCOTB_CSV=results/cocotb_pipeline.csv
.PHONY: cross-validate
cross-validate:
	@echo "[$(ARCH)] Cross-validating FPGA vs cocotb..."
	@.venv/bin/python3 scripts/parse_stp_csv.py \
		$(CROSS_VAL_DIR)/capture_$(ARCH).csv \
		$(if $(COCOTB_CSV),--cocotb-csv $(COCOTB_CSV)) \
		--output-dir $(CROSS_VAL_DIR)
	@echo "[$(ARCH)] Cross-validation complete. See $(CROSS_VAL_DIR)/cross_validation_$(ARCH).csv"


# Full pipeline: ELF -> .bin -> .mem -> mem_config.vh -> screen.mif ->
# synthesis -> program FPGA.  The mem target carries the .mif generation, so
# the VGA console shows the program that is being loaded.
.PHONY: flash
flash: check-elf check-project mem $(MEM_CONFIG_VH)
	@echo "[$(ARCH)] Flashing program: $(ELF)"
	@SECONDS=0; \
	$(call quartus_compile,build.tcl); \
	echo "[$(ARCH)] Synthesis completed in $$SECONDS seconds"
	@cd $(SYNTH_DIR) && $(QUARTUS_SH) -t program.tcl
	@echo "[$(ARCH)] Flash complete: $(ELF)"


# One synthesis replica.  The fitter seed is the replica index, so every
# replica is an independent place-and-route of the same design.
REPLICA ?= 1
REPLICA_DIR = $(RESULTS_DIR)/replica_$(REPLICA)

.PHONY: replica
replica: check-project check-elf mem $(MEM_CONFIG_VH)
	@python3 scripts/replica_manifest.py prepare --directory "$(REPLICA_DIR)" \
		--arch $(ARCH) --seed $(REPLICA) --elf "$(ELF)"
	@set -o pipefail; { \
		$(call quartus_compile,build.tcl,$(REPLICA)); \
	} 2>&1 | tee "$(REPLICA_DIR)/compile.log"
	@$(VENV_PY) scripts/vga_timing.py --project "$(SYNTH_DIR)" \
		--output "$(REPLICA_DIR)/vga_timing" --quartus-sta "$(QUARTUS_STA)"
	@cp -p "$(STA_RPT)" "$(REPLICA_DIR)/timing.rpt"
	@cp -p "$(FIT_SUMMARY)" "$(REPLICA_DIR)/fit.summary"
	@cp -p "$(SOF_FILE)" "$(REPLICA_DIR)/$(PROJECT).sof"
	@python3 scripts/extract_fmax.py "$(REPLICA_DIR)/timing.rpt" > "$(REPLICA_DIR)/fmax.txt"
	@python3 scripts/replica_manifest.py finalize --directory "$(REPLICA_DIR)"


.PHONY: replicas
replicas: check-project
	@echo "[$(ARCH)] Running $(N_REPLICAS) synthesis replicas..."
	@mkdir -p $(RESULTS_DIR)
	@for i in $$(seq 1 $(N_REPLICAS)); do \
		replica_dir=$(RESULTS_DIR)/replica_$$i; \
		if [ -d "$$replica_dir" ]; then \
			python3 scripts/replica_manifest.py check --directory "$$replica_dir" --elf "$(ELF)" || exit 1; \
			echo "[$(ARCH)] Replica $$i verified, skipping."; \
			continue; \
		fi; \
		$(MAKE) replica ARCH=$(ARCH) REPLICA=$$i || exit 1; \
	done
	@echo "[$(ARCH)] All replicas complete. Results in $(RESULTS_DIR)/"


.PHONY: program
program: check-sof
	@echo "[$(ARCH)] Programming FPGA..."
	@cd $(SYNTH_DIR) && $(QUARTUS_SH) -t program.tcl


.PHONY: program-direct
program-direct: check-sof
	@echo "[$(ARCH)] Programming FPGA directly..."
	$(QUARTUS_PGM) -c "DE-SoC" -m JTAG -o "P;$(SOF_FILE)@2"


.PHONY: build-program
build-program: build program


.PHONY: riscv-tests
riscv-tests:
	@echo "Building riscv-tests (rv32ui, rv32um, rv32mi)..."
	@$(MAKE) -C verification/riscv-tests-build all


.PHONY: verify
verify:
	@echo "[$(ARCH)] Running architecture-specific cocotb tests..."
	@PATH="$(VENV_BIN):$$PATH" $(MAKE) -C $(VERIF_ARCH_DIR)


.PHONY: verify-common
verify-common:
	@echo "Running shared RV32IM instruction tests (ARCH=[$(ARCH)])..."
	@PATH="$(VENV_BIN):$$PATH" $(MAKE) -C $(VERIF_COMMON_DIR) TOPLEVEL=$(if $(filter pipeline,$(ARCH)),top_pipeline,top_single_cycle)


.PHONY: verify-all
verify-all: verify-common verify

.PHONY: verify-all-sc
verify-all-sc:
	@$(MAKE) verify-common ARCH=single_cycle
	@$(MAKE) verify ARCH=single_cycle

.PHONY: verify-all-pipe
verify-all-pipe:
	@$(MAKE) verify ARCH=pipeline

.PHONY: verify-full
verify-full: verify-all-sc verify-all-pipe
	@echo "All verification tests completed."

# The board and its smoke tests share the CRC-enabled 2000-iteration workload.
COREMARK_ELF = build/coremark/coremark.elf

.PHONY: prepare-coremark
prepare-coremark:
	@$(VENV_PY) scripts/coremark_hardware.py

.PHONY: verify-coremark
verify-coremark:
	@$(MAKE) --no-print-directory prepare-coremark
	@echo "=== CoreMark smoke test (single_cycle) ==="
	@PATH="$(VENV_BIN):$$PATH" $(MAKE) -C verification/cocotb/single_cycle COCOTB_TEST_MODULES=test_coremark_smoke TOPLEVEL=top_single_cycle VALIDATION_ELF=$(abspath $(COREMARK_ELF)) SMOKE_CYCLES=2000 COCOTB_RESULTS_FILE=$(abspath results/coremark_smoke_single_cycle.xml)
	@echo "=== CoreMark smoke test (pipeline) ==="
	@PATH="$(VENV_BIN):$$PATH" $(MAKE) -C verification/cocotb/pipeline COCOTB_TEST_MODULES=test_coremark_smoke TOPLEVEL=top_pipeline VALIDATION_ELF=$(abspath $(COREMARK_ELF)) SMOKE_CYCLES=2000 COCOTB_RESULTS_FILE=$(abspath results/coremark_smoke_pipeline.xml)

.PHONY: report report-quick
report:
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/generate_reports.py \
		--run-tests --output-dir "$(abspath $(REPORT_DIR))" $(REPORT_FLAGS)

report-quick:
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/generate_reports.py \
		--output-dir "$(abspath $(REPORT_DIR))" $(REPORT_FLAGS)


.PHONY: results
results:
	@echo "=== Results: $(ARCH) ==="
	@if [ ! -d "$(RESULTS_DIR)" ]; then \
		echo "No results found. Run 'make replicas ARCH=$(ARCH)' first."; \
		exit 0; \
	fi; \
	for replica_dir in $(RESULTS_DIR)/replica_*/; do \
		replica=$$(basename $$replica_dir); \
		fmax_file=$$replica_dir/fmax.txt; \
		if [ -f "$$fmax_file" ]; then \
			fmax=$$(cat $$fmax_file); \
			echo "  $$replica: $$fmax"; \
		else \
			echo "  $$replica: fmax not available"; \
		fi; \
	done


.PHONY: results-all
results-all:
	@$(MAKE) results ARCH=single_cycle
	@$(MAKE) results ARCH=pipeline


.PHONY: status
status:
	@echo "=== Project Status ==="
	@for arch in $(VALID_ARCHS); do \
		echo ""; \
		echo "  Architecture: $$arch"; \
		sof=synthesis/$$arch/output_files/$(PROJECT_$$arch).sof; \
		if [ -f "$$sof" ]; then \
			echo "  SOF : found ($$(ls -lh $$sof | awk '{print $$5}'))"; \
		else \
			echo "  SOF : not found"; \
		fi; \
		replica_count=$$(ls -d results/$$arch/replica_* 2>/dev/null | wc -l | tr -d ' '); \
		echo "  Replicas completed: $$replica_count / $(N_REPLICAS)"; \
	done
	@echo ""


.PHONY: clean
clean:
	@echo "[$(ARCH)] Cleaning synthesis artifacts..."
	@rm -rf $(SYNTH_DIR)/db \
	        $(SYNTH_DIR)/incremental_db \
	        $(SYNTH_DIR)/output_files \
	        $(SYNTH_DIR)/simulation
	@find $(SYNTH_DIR) -maxdepth 1 \
		\( -name "*.rpt" -o -name "*.summary" -o -name "*.qws" \
		-o -name "*.jdi" -o -name "*.pin" -o -name "*.done" \
		-o -name "*.qdf" \) -delete
	@echo "[$(ARCH)] Clean complete."


.PHONY: clean-all
clean-all:
	@$(MAKE) clean ARCH=single_cycle
	@$(MAKE) clean ARCH=pipeline


.PHONY: clean-replicas
clean-replicas:
	@echo "[$(ARCH)] Removing replica results..."
	@rm -rf $(RESULTS_DIR)/replica_*
	@echo "[$(ARCH)] Replica results removed."


.PHONY: clean-replicas-all
clean-replicas-all:
	@$(MAKE) clean-replicas ARCH=single_cycle
	@$(MAKE) clean-replicas ARCH=pipeline


.PHONY: rebuild
rebuild: clean build


.PHONY: mem
mem: $(BUILD_DIR)/imem.mem $(BUILD_DIR)/dmem.mem $(SCREEN_MIF)

# Regenerate the VGA console artifacts on their own: the video-memory images
# (.mif), the field maps and the two screen writers.
.PHONY: screen
screen: $(IMEM_MEM) $(DMEM_MEM)
	IMEM=$(IMEM_MEM) DMEM=$(DMEM_MEM) bash scripts/gen_screen_artifacts.sh

# The images are rebuilt whenever an ELF is given.  Timestamps alone are not
# enough: two different programs can carry the same mtime, and the resulting
# bitstream would silently hold the previous program.
#
# The two memories have separate address decoders, so each one gets its own
# image: the code sections at their own addresses, the data sections relative
# to the base of the data window (ADR 047).
ifneq ($(ELF),)
$(BUILD_DIR)/imem.mem $(BUILD_DIR)/dmem.mem: FORCE
	@mkdir -p $(BUILD_DIR)
	python3 scripts/elf_to_mem_split.py $(ELF) \
		--imem-depth $(IMEM_DEPTH) --imem-out $(BUILD_DIR)/imem.mem \
		--dmem-depth $(DMEM_DEPTH) --dmem-out $(BUILD_DIR)/dmem.mem
endif

ifeq ($(ELF),)
$(BUILD_DIR)/imem.mem $(BUILD_DIR)/dmem.mem:
	@echo "Error: $@ not found. Generate it with: make mem ELF=<path/to/program.elf>"
	@exit 1
endif


.PHONY: check-elf
check-elf:
	@if [ -z "$(ELF)" ]; then \
		echo "Error: ELF is not set."; \
		echo "Usage: make flash ELF=path/to/program.elf"; \
		exit 1; \
	fi
	@if [ ! -f "$(ELF)" ]; then \
		echo "Error: ELF file not found: $(ELF)"; \
		exit 1; \
	fi


.PHONY: check-sof
check-sof:
	@if [ ! -f "$(SOF_FILE)" ]; then \
		echo "Error: SOF not found at $(SOF_FILE)"; \
		echo "Run 'make build ARCH=$(ARCH)' first."; \
		exit 1; \
	fi


.PHONY: check-project
check-project:
	@if [ ! -f "$(SYNTH_DIR)/$(PROJECT).qpf" ]; then \
		echo "Error: Quartus project not found at $(SYNTH_DIR)/$(PROJECT).qpf"; \
		echo "Run 'make setup ARCH=$(ARCH)' first."; \
		exit 1; \
	fi


.PHONY: preflight
preflight:
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/run_experiment.py --stages preflight


.PHONY: thesis
thesis:
	@echo "[thesis] Automated campaign and diagnostic artifacts"
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/run_experiment.py --report-mode diagnostic $(CAMPAIGN_REPORT_ARGS) $(if $(FORCE),--force,)
	@$(MAKE) --no-print-directory check-artifacts

# Same campaign without the synthesis replicas: it reuses the replicas that
# are already in results/ and refreshes everything else.
.PHONY: thesis-quick
thesis-quick:
	@echo "[thesis] Experimental campaign without the synthesis replicas"
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/run_experiment.py \
		--stages preflight verify benchmarks artifacts --report-mode diagnostic $(CAMPAIGN_REPORT_ARGS) $(if $(FORCE),--force,)
	@$(MAKE) --no-print-directory check-artifacts

# The whole experimental campaign in one command.  The automated stages are
# incremental: synthesis replicas, cocotb suites and benchmarks are skipped
# when their RTL, tests or ELF did not change. Hardware measurements
# follow the automated artifacts because they need the DE1-SoC and a value
# read from the VGA console. Strict publication runs after physical capture.
# FORCE=1 refreshes automated evidence; verified physical seeds are resumable.
.PHONY: full-campaign
full-campaign:
	@$(VENV_PY) verification/test_vga_timing.py
	@$(MAKE) --no-print-directory verify-timing
	@$(MAKE) --no-print-directory thesis FORCE=$(FORCE)
	@$(MAKE) --no-print-directory verify-coremark
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/measure_replica_campaign.py --capture
	@$(MAKE) --no-print-directory validate-campaign
	@echo "Campaign evidence and generated artifacts passed the final checks."

# Re-run the final gate after recording physical evidence, without resynthesis.
.PHONY: validate-campaign
validate-campaign:
	@echo "[thesis] Validating campaign evidence after physical measurements..."
	@$(VENV_PY) scripts/generate_reports.py --strict --output-dir "$(abspath $(REPORT_DIR))" $(REPORT_FLAGS)
	@$(MAKE) --no-print-directory check-artifacts


# Fails the campaign when a generated table no longer matches the CSV it
# summarises (stale artifacts, or a collector that drifted from the table
# writer).  It runs after the artifacts stage, never before.
.PHONY: check-artifacts
check-artifacts:
	@echo "[thesis] Checking generated tables against the results CSVs..."
	@$(VENV_PY) scripts/generate_reports.py --check --output-dir "$(abspath $(REPORT_DIR))"

# Programs the DE1-SoC with every benchmark and prints the values that the
# console must show, for the photographs of the hardware evidence.
.PHONY: thesis-hardware
thesis-hardware:
	@echo "[thesis] Hardware validation on the DE1-SoC"
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/run_experiment.py --stages hardware

# Measure one program on the FPGA: automates memory images, synthesis and
# programming, then asks the user for the two VGA console values
# (CyclesToPass, InstrToPass) and saves them to results/hardware_<arch>_<program>.csv.
# Usage: make measure-hardware ARCH=pipeline ELF=build/coremark/coremark.elf
.PHONY: measure-hardware
measure-hardware:
	@if [ -z "$(ELF)" ]; then \
		echo "Error: ELF is not set."; \
		echo "Usage: make measure-hardware ARCH=$(ARCH) ELF=path/to/program.elf"; \
		exit 1; \
	fi
	@if [ ! -f "$(ELF)" ]; then \
		echo "Error: ELF file not found: $(ELF)"; \
		exit 1; \
	fi
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/hardware_measure.py \
		--arch "$(ARCH)" --elf "$(ELF)" $(PROGRAM) $(if $(FORCE),--force,)

# Measure every available program for one architecture, one command
# (synthetic programs and CoreMark when its ELF exists).
# Automates memory images, synthesis and programming for each program, and
# pauses between them so you can read CyclesToPass / InstrToPass from the VGA.
# Skips programs whose saved CSV was measured with the current RTL and ELF;
# use FORCE=1 to re-run all.
# Usage: make measure-all ARCH=pipeline   (or ARCH=single_cycle)
#        FORCE=1 make measure-all ARCH=pipeline   (re-measure everything)
.PHONY: measure-all
measure-all:
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/hardware_measure.py \
		--arch "$(ARCH)" --all $(if $(FORCE),--force,)

# Measure every available program for both architectures, one command.
# Same skip logic as measure-all.
# Usage: make measure-all-both
#        FORCE=1 make measure-all-both   (re-measure everything)
.PHONY: measure-all-both
measure-all-both:
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/hardware_measure.py --all-both $(if $(FORCE),--force,)

# Print which hardware measurements are pending, without touching the board.
.PHONY: hardware-status
hardware-status:
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/hardware_measure.py --status

.PHONY: help
help:
	@echo ""
	@echo "Usage: make <target> [ARCH=single_cycle|pipeline] [N_REPLICAS=5] [ELF=path]"
	@echo ""
	@echo "  ARCH defaults to 'single_cycle' if not specified."
	@echo ""
	@echo "Synthesis & Flash"
	@echo "  flash ELF=<path>   Full pipeline: ELF --> .mem --> synthesis --> program FPGA"
	@echo "  setup              Create Quartus project (run once per arch)"
	@echo "  sync               Sync RTL source files and DE1-SoC pin assignments"
	@echo "  sync-all           Sync both architectures"
	@echo "  build              Single synthesis run (requires .mem files)"
	@echo "  build-fpga         Build with SignalTap II for FPGA validation"
	@echo "  replicas           Run N_REPLICAS synthesis runs, extract Fmax"
	@echo "  rebuild            Clean then build"
	@echo ""
	@echo "FPGA Validation"
	@echo "  capture            Capture SignalTap data from programmed FPGA"
	@echo "  cross-validate     Parse captured data and compare vs cocotb"
	@echo "                     (set COCOTB_CSV=path to cocotb results CSV)"
	@echo "  measure-hardware   Measure one program on the FPGA (VGA console values)"
	@echo "                     (set ARCH=pipeline|single_cycle, ELF=path/to/program.elf)"
	@echo "  measure-all        Measure all available programs for one ARCH"
	@echo "                     (synthetic stress + CoreMark), one command"
	@echo "  measure-all-both   Same for both architectures"
	@echo "  hardware-status    Show pending measurements without touching the board"
	@echo "                     Measurements are reused when the RTL and ELF are"
	@echo "                     unchanged; use FORCE=1 to redo them."
	@echo ""
	@echo "Programming"
	@echo "  program            Program FPGA via TCL script (no rebuild)"
	@echo "  program-direct     Program FPGA via quartus_pgm directly"
	@echo "  build-program      Build then program"
	@echo ""
	@echo "Memory"
	@echo "  mem ELF=<path>     Generate .mem files from ELF without synthesizing"
	@echo "  screen             Regenerate the VGA console artifacts (.mif, writers)"
	@echo ""
	@echo "Verification"
	@echo "  riscv-tests        Build the riscv-tests ELFs (rv32ui, rv32um, rv32mi)"
	@echo "  verify             Run architecture-specific cocotb tests"
	@echo "  verify-common      Run shared RV32IM instruction tests"
	@echo "  verify-all         Run common and architecture-specific tests"
	@echo "  verify-all-sc      Run ALL single-cycle tests (common + arch)"
	@echo "  verify-all-pipe    Run ALL pipeline tests"
	@echo "  verify-full        Run ALL tests for both architectures"
	@echo "  verify-coremark    CoreMark smoke test in simulation (both architectures)"
	@echo ""
	@echo "Results"
	@echo "  report             Run tests, then export data, LaTeX tables and figures"
	@echo "  report-quick       Export data, LaTeX tables and figures from existing results"
	@echo "  results            Show Fmax per replica for ARCH"
	@echo "  results-all        Show Fmax for both architectures"
	@echo "  status             Show build and replica status for all archs"
	@echo ""
	@echo "Cleaning"
	@echo "  clean              Remove synthesis artifacts for ARCH"
	@echo "  clean-all          Remove synthesis artifacts for both archs"
	@echo "  clean-replicas     Remove replica results for ARCH"
	@echo "  clean-replicas-all Remove replica results for both archs"
	@echo ""
	@echo "Thesis"
	@echo "  thesis             Full experimental campaign (synthesis, verification,"
	@echo "                     benchmarks, tables, figures, protocol, chapter)"
	@echo "                     Incremental: unchanged stages are skipped."
	@echo "  thesis-quick       Same campaign reusing the existing replicas"
	@echo "  thesis-hardware    Measure every pending program on the DE1-SoC"
	@echo "  full-campaign      Automated campaign, pending hardware and final validation"
	@echo "  frequency-run      Start or resume the full frequency campaign"
	@echo "  frequency-plan     Audit and list pending work without starting Quartus"
	@echo "  frequency-pause    Stop dispatching work and pause active builds with a grace period"
	@echo "  frequency-export   Produce a portable academic package"
	@echo "  frequency-verify   Check package and campaign evidence"
	@echo "  frequency-init     Freeze pilot inputs (FREQUENCY_ID)"
	@echo "  frequency-search   Search or resume (FREQUENCY_JOBS)"
	@echo "  frequency-status   Show timing and board validation state"
	@echo "  frequency-progress Read candidate manifests during a running search"
	@echo "  frequency-select   Show the verified SOF for ARCH"
	@echo "  frequency-program  Program the verified SOF for ARCH"
	@echo "  frequency-observe  Program and capture remaining physical boots for ARCH"
	@echo "  frequency-observe-all Capture all selectable workloads in campaign order"
	@echo "  frequency-report   Generate candidate CSV and physical metrics"
	@echo "  frequency-jtag     List the FPGA programming chain"
	@echo "  frequency-test     Run frequency campaign regression tests"
	@echo "                     Incremental; FORCE=1 redoes all measurements."
	@echo "  validate-campaign  Require complete evidence and regenerate the artifacts"
	@echo "  check-artifacts    Check hashes and recompute metrics, tables and figures"
	@echo "  hardware-status    Show pending hardware measurements"
	@echo "  vga-timing         Check a current fit and sweep hypothetical VGA board loads/skew"
	@echo "                     Use a new VGA_TIMING_DIR for each diagnostic run."
	@echo ""

# Functional CRCs, full register/DMEM comparison, NOPs and common retirement boundary.
.PHONY: verify-audit
verify-audit:
	@PATH="$(VENV_BIN):$$PATH" $(VENV_PY) scripts/check_audit_fixes.py

.PHONY: verify-timing
verify-timing:
	bash verification/run_timing_checks.sh

# Analyse an already fitted, current project without rebuilding it.
.PHONY: vga-timing
vga-timing:
	@$(VENV_PY) scripts/vga_timing.py --project "$(SYNTH_DIR)" \
		--output "$(VGA_TIMING_DIR)" --quartus-sta "$(QUARTUS_STA)"

# Frequency campaign uses isolated projects and resumes from sealed evidence.
FREQUENCY_ID ?= fc-pilot
FREQUENCY_ACTION ?= status
FREQUENCY_JOBS ?= 3
FREQUENCY_FULL_JOBS ?= 0
FREQUENCY_BOARD ?= 1
FREQUENCY_OUTPUT ?=
FREQUENCY_LATEX ?=
FREQUENCY_PORTABLE ?= 0
FREQUENCY_FOLLOW ?= 0
FREQUENCY_TOOL_IDLE_SECONDS ?=
FREQUENCY_PAUSE_GRACE_SECONDS ?=
FREQUENCY_THREADS ?= 4
FREQUENCY_PROGRAMS ?=
FREQUENCY_REUSE_FROM ?=
FREQUENCY_SEED ?=
FREQUENCY_CABLE ?= DE-SoC
FREQUENCY_DEVICE ?= 2
FREQUENCY_CAPTURE ?=
FREQUENCY_ARGS ?=
JTAGCONFIG ?= jtagconfig.exe

FREQUENCY_TARGETS = frequency-init frequency-search frequency-progress frequency-status frequency-select \
                    frequency-program frequency-observe frequency-observe-all frequency-report \
                    frequency-run frequency-plan frequency-pause frequency-export frequency-verify

frequency-run frequency-plan frequency-pause frequency-export frequency-verify: FREQUENCY_ID = fc-full

.PHONY: $(FREQUENCY_TARGETS) frequency-campaign frequency-jtag frequency-test

frequency-campaign: frequency-$(FREQUENCY_ACTION)

$(FREQUENCY_TARGETS): frequency-%:
	@$(VENV_PY) -u scripts/frequency_campaign.py $* --id "$(FREQUENCY_ID)" \
		--quartus-sh "$(QUARTUS_SH)" --quartus-sta "$(QUARTUS_STA)" --quartus-pgm "$(QUARTUS_PGM)" \
		$(if $(filter search,$*),--jobs "$(FREQUENCY_JOBS)" $(if $(FREQUENCY_REUSE_FROM),--reuse-from "$(FREQUENCY_REUSE_FROM)")) \
		$(if $(filter init run plan,$*),--threads "$(FREQUENCY_THREADS)") \
		$(if $(filter init,$*),$(foreach name,$(FREQUENCY_PROGRAMS),--program "$(name)")) \
		$(if $(filter run plan,$*),--jobs "$(FREQUENCY_FULL_JOBS)" $(if $(FREQUENCY_REUSE_FROM),--reuse-from "$(FREQUENCY_REUSE_FROM)")) \
		$(if $(filter run,$*),--jtagconfig "$(JTAGCONFIG)" $(if $(filter 0,$(FREQUENCY_BOARD)),--no-board)) \
		$(if $(and $(filter run export verify,$*),$(FREQUENCY_OUTPUT)),--output "$(FREQUENCY_OUTPUT)") \
		$(if $(and $(filter run export,$*),$(FREQUENCY_LATEX)),--latex "$(FREQUENCY_LATEX)") \
		$(if $(and $(filter verify,$*),$(filter 1,$(FREQUENCY_PORTABLE))),--portable) \
		$(if $(and $(filter progress,$*),$(filter 1,$(FREQUENCY_FOLLOW))),--follow) \
		$(if $(and $(filter search run,$*),$(FREQUENCY_TOOL_IDLE_SECONDS)),--tool-idle-seconds "$(FREQUENCY_TOOL_IDLE_SECONDS)") \
		$(if $(and $(filter search run,$*),$(FREQUENCY_PAUSE_GRACE_SECONDS)),--pause-grace-seconds "$(FREQUENCY_PAUSE_GRACE_SECONDS)") \
		$(if $(filter select program observe,$*),--arch "$(ARCH)" $(if $(PROGRAM),--program "$(PROGRAM)") $(if $(FREQUENCY_SEED),--seed "$(FREQUENCY_SEED)")) \
		$(if $(filter program observe observe-all run,$*),--cable "$(FREQUENCY_CABLE)" --device-position "$(FREQUENCY_DEVICE)") \
		$(if $(and $(filter observe observe-all run,$*),$(FREQUENCY_CAPTURE)),--capture "$(FREQUENCY_CAPTURE)") \
		$(FREQUENCY_ARGS)

frequency-jtag:
	$(JTAGCONFIG)

frequency-test:
	@$(VENV_PY) -m unittest verification.test_frequency_campaign verification.test_frequency_workflow verification.test_vga_timing \
		verification.test_coremark_hardware verification.test_report_generation
