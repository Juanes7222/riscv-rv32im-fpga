# Experimental campaign, hardware measurements and LaTeX export.

REPORT_DIR ?= build/reports/latest
REPORT_FLAGS ?= --render
CAMPAIGN_REPORT_ARGS = --report-dir "$(abspath $(REPORT_DIR))" $(if $(filter --render,$(REPORT_FLAGS)),,--no-render)
REPORT_OUTPUT = --output-dir "$(abspath $(REPORT_DIR))"
generate_reports = $(VENV_PY) scripts/generate_reports.py
run_experiment = $(WITH_VENV) $(VENV_PY) scripts/run_experiment.py
measure_hardware = $(WITH_VENV) $(VENV_PY) scripts/hardware_measure.py
FORCE_ARG = $(if $(FORCE),--force)

.PHONY: report report-quick
report report-quick:
	@$(WITH_VENV) $(generate_reports) $(if $(filter report,$@),--run-tests) $(REPORT_OUTPUT) $(REPORT_FLAGS)


.PHONY: preflight
preflight:
	@$(run_experiment) --stages preflight


# The quick campaign reuses existing Quartus replicas.
.PHONY: thesis thesis-quick
thesis-quick: private CAMPAIGN_STAGES = --stages preflight verify benchmarks artifacts

thesis thesis-quick:
	@echo "[$@] Automated campaign and diagnostic artifacts"
	@$(run_experiment) $(CAMPAIGN_STAGES) --report-mode diagnostic $(CAMPAIGN_REPORT_ARGS) $(FORCE_ARG)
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
	@$(WITH_VENV) $(VENV_PY) scripts/measure_replica_campaign.py --capture
	@$(MAKE) --no-print-directory validate-campaign
	@echo "Campaign evidence and generated artifacts passed the final checks."

# Re-run the final gate after recording physical evidence, without resynthesis.
.PHONY: validate-campaign
validate-campaign:
	@echo "[thesis] Validating campaign evidence after physical measurements..."
	@$(generate_reports) --strict $(REPORT_OUTPUT) $(REPORT_FLAGS)
	@$(MAKE) --no-print-directory check-artifacts


# Fails the campaign when a generated table no longer matches the CSV it
# summarises (stale artifacts, or a collector that drifted from the table
# writer).  It runs after the artifacts stage, never before.
.PHONY: check-artifacts
check-artifacts:
	@echo "[thesis] Checking generated tables against the results CSVs..."
	@$(generate_reports) --check $(REPORT_OUTPUT)

# Programs the DE1-SoC with every benchmark and prints the values that the
# console must show, for the photographs of the hardware evidence.
.PHONY: thesis-hardware
thesis-hardware:
	@echo "[thesis] Hardware validation on the DE1-SoC"
	@$(run_experiment) --stages hardware

# Measure one program on the FPGA: automates memory images, synthesis and
# programming, then asks the user for the two VGA console values
# (CyclesToPass, InstrToPass) and saves them to results/hardware_<arch>_<program>.csv.
# Usage: make measure-hardware ARCH=pipeline ELF=build/coremark/coremark.elf
.PHONY: measure-hardware
measure-hardware: CHECK_ELF_USAGE = make measure-hardware ARCH=$(ARCH) ELF=path/to/program.elf
measure-hardware: check-elf
	@$(measure_hardware) --arch "$(ARCH)" --elf "$(ELF)" $(PROGRAM) $(FORCE_ARG)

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
	@$(measure_hardware) --arch "$(ARCH)" --all $(FORCE_ARG)

# Measure every available program for both architectures, one command.
# Same skip logic as measure-all.
# Usage: make measure-all-both
#        FORCE=1 make measure-all-both   (re-measure everything)
.PHONY: measure-all-both
measure-all-both:
	@$(measure_hardware) --all-both $(FORCE_ARG)

# Print which hardware measurements are pending, without touching the board.
.PHONY: hardware-status
hardware-status:
	@$(measure_hardware) --status
