# Synthesis, memory images, FPGA programming and SignalTap.

SOF_FILE = $(SYNTH_DIR)/output_files/$(PROJECT).sof
STA_RPT  = $(SYNTH_DIR)/output_files/$(PROJECT).sta.rpt
FIT_SUMMARY = $(SYNTH_DIR)/output_files/$(PROJECT).fit.summary

VGA_TIMING_DIR ?= build/vga_timing/$(ARCH)

# Screen console artifacts.  The .mif carries the memory dump of the program
# that is loaded, so it is regenerated whenever the memory image changes.
SCREEN_MIF = $(SYNTH_DIR)/screen.mif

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

IMEM_MEM = $(BUILD_DIR)/imem.mem
DMEM_MEM = $(BUILD_DIR)/dmem.mem

MEM_CONFIG_VH = rtl/shared/mem_config.vh

# Always regenerate the header: it carries paths relative to the Quartus
# project directory, and any other flow (a simulation run, a previous
# architecture) may have left a header with the wrong paths behind.
$(MEM_CONFIG_VH): FORCE $(IMEM_MEM) $(DMEM_MEM)
	python3 scripts/gen_mem_config.py \
		--imem $(abspath $(IMEM_MEM)) \
		--dmem $(abspath $(DMEM_MEM)) \
		--relative-to $(abspath $(SYNTH_DIR)) \
		--validate-linux-path $(abspath $(IMEM_MEM)) \
		--validate-linux-dmem $(abspath $(DMEM_MEM)) \
		--out "$@"

.PHONY: FORCE
FORCE:

# 'screen' refreshes explicitly. File consumers regenerate only when stale.
SCREEN_INPUTS = $(IMEM_MEM) $(DMEM_MEM) scripts/RiscVScreenV3.xlsx \
                scripts/gen_screen_artifacts.sh scripts/gen_screen_mif.py scripts/gen_screen_writer.py
generate_screen = IMEM=$(IMEM_MEM) DMEM=$(DMEM_MEM) bash scripts/gen_screen_artifacts.sh

$(SCREEN_MIF): $(SCREEN_INPUTS)
	$(generate_screen)


# Run both architectures in order since some synthesis artifacts are shared.
ARCH_GROUP_TARGETS := sync-all results-all clean-all clean-replicas-all
.PHONY: $(ARCH_GROUP_TARGETS)
$(ARCH_GROUP_TARGETS): %-all:
	@set -e; for arch in $(VALID_ARCHS); do \
		$(MAKE) $* ARCH=$$arch; \
	done


.PHONY: setup
setup:
	@echo "[$(ARCH)] Creating Quartus project..."
	@$(quartus_project) setup.tcl
	@echo "[$(ARCH)] Project created. Run 'make build ARCH=$(ARCH)' to synthesize."


# Retry intermittent Quartus failures. Both output timestamps must advance
# after a successful invocation. The optional second argument is the fitter seed.
QUARTUS_ATTEMPTS ?= 3
quartus_project = cd $(SYNTH_DIR) && $(QUARTUS_SH) -t

define quartus_compile
	before=$$(stat -c %Y $(abspath $(STA_RPT)) 2>/dev/null || echo 0); \
	sof_before=$$(stat -c %Y $(abspath $(SOF_FILE)) 2>/dev/null || echo 0); \
	attempt=1; \
	while : ; do \
		compile_ok=0; \
		if ($(quartus_project) $(1) $(2)); then compile_ok=1; fi; \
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
	@$(quartus_project) sync.tcl


define synthesize
SECONDS=0; \
	$(call quartus_compile,build.tcl); \
	echo "[$(ARCH)] Synthesis completed in $$SECONDS seconds"
endef

# build-only reuses the existing memory configuration and images.
.PHONY: build build-only
build build-only: check-project
build: $(MEM_CONFIG_VH) $(SCREEN_MIF)

build build-only:
	@echo "[$(ARCH)] Starting synthesis$(if $(filter build-only,$@), (without mem refresh))..."
	@$(synthesize)


# Build with SignalTap II for FPGA validation.
# Prerequisite: run 'python scripts/fpga_validate.py --elf <path> --fpga-only' first
# to generate .mem files and mem_config.vh for the validation program.
# Usage: make build-fpga ARCH=pipeline
.PHONY: build-fpga
build-fpga: check-project $(MEM_CONFIG_VH) $(SCREEN_MIF)
	@echo "[$(ARCH)] Building with SignalTap II for FPGA validation..."
	@echo "[$(ARCH)] Using mem_config.vh: $$(grep 'IMEM_FILE\|DMEM_FILE' $(MEM_CONFIG_VH) | tr -d '\n')"
	@echo "[$(ARCH)] Generating .stp file..."
	@$(quartus_project) ../../scripts/create_stp.tcl $(ARCH) || \
		echo "[$(ARCH)] Warning: create_stp.tcl failed. Using existing .stp file if any."
	@echo "[$(ARCH)] Starting SignalTap compilation..."
	@SECONDS=0; \
	($(quartus_project) ../../scripts/build_fpga.tcl $(ARCH)) || exit 1; \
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
	@$(VENV_PY) scripts/parse_stp_csv.py \
		$(CROSS_VAL_DIR)/capture_$(ARCH).csv \
		$(if $(COCOTB_CSV),--cocotb-csv $(COCOTB_CSV)) \
		--output-dir $(CROSS_VAL_DIR)
	@echo "[$(ARCH)] Cross-validation complete. See $(CROSS_VAL_DIR)/cross_validation_$(ARCH).csv"


# Flash and replicas prepare the same ELF, memory configuration and console.
.PHONY: flash replica
flash: check-elf check-project
replica: check-project check-elf
flash replica: mem $(MEM_CONFIG_VH)

flash:
	@echo "[$(ARCH)] Flashing program: $(ELF)"
	@$(synthesize)
	@$(quartus_project) program.tcl
	@echo "[$(ARCH)] Flash complete: $(ELF)"


# One synthesis replica.  The fitter seed is the replica index, so every
# replica is an independent place-and-route of the same design.
REPLICA ?= 1
REPLICA_DIR = $(RESULTS_DIR)/replica_$(REPLICA)

replica:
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
	@$(quartus_project) program.tcl


.PHONY: program-direct
program-direct: check-sof
	@echo "[$(ARCH)] Programming FPGA directly..."
	$(QUARTUS_PGM) -c "DE-SoC" -m JTAG -o "P;$(SOF_FILE)@2"


.PHONY: build-program
build-program: build
	@$(MAKE) program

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


.PHONY: status
status:
	@echo "=== Project Status ==="
	@for entry in $(foreach arch,$(VALID_ARCHS),$(arch):$(PROJECT_$(arch))); do \
		arch=$${entry%:*}; project=$${entry#*:}; \
		echo ""; \
		echo "  Architecture: $$arch"; \
		sof=synthesis/$$arch/output_files/$$project.sof; \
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


.PHONY: clean-replicas
clean-replicas:
	@echo "[$(ARCH)] Removing replica results..."
	@rm -rf $(RESULTS_DIR)/replica_*
	@echo "[$(ARCH)] Replica results removed."


# Only db/*.mif are sealed evidence; the rest is regenerable Quartus scratch.
.PHONY: free-space
free-space:
	@echo "Removing regenerable Quartus scratch under results/..."
	@find results -type d -name incremental_db -prune -exec rm -rf {} +
	@find results -type d -name db -prune -exec sh -c 'find "$$1" -type f ! -name "*.mif" -delete' _ {} +
	@echo "Kept manifests, timing reports, SOFs, memory .mif and all sealed evidence."


.PHONY: clean-deep
clean-deep:
	@read -r -p "Delete ignored local artifacts (build, results/frequency_campaign, results/archive, synthesis)? [y/N] " a; \
	case "$$a" in [yY]*) ;; *) echo "Aborted."; exit 0;; esac; \
	git clean -fdXq -- build results/frequency_campaign results/archive synthesis; \
	echo "Ignored local artifacts removed; tracked sources and results kept."


.PHONY: rebuild
rebuild: clean
	@$(MAKE) build


.PHONY: mem
mem: $(IMEM_MEM) $(DMEM_MEM) $(SCREEN_MIF)

# Regenerate the VGA console artifacts on their own: the video-memory images
# (.mif), the field maps and the two screen writers.
.PHONY: screen
screen: $(SCREEN_INPUTS)
	$(generate_screen)

# The images are rebuilt whenever an ELF is given.  Timestamps alone are not
# enough: two different programs can carry the same mtime, and the resulting
# bitstream would silently hold the previous program.
#
# The two memories have separate address decoders, so each one gets its own
# image: the code sections at their own addresses, the data sections relative
# to the base of the data window (ADR 047).
ifneq ($(ELF),)
$(IMEM_MEM) $(DMEM_MEM) &: FORCE
	@mkdir -p $(BUILD_DIR)
	python3 scripts/elf_to_mem_split.py "$(ELF)" \
		--imem-depth $(IMEM_DEPTH) --imem-out "$(IMEM_MEM)" \
		--dmem-depth $(DMEM_DEPTH) --dmem-out "$(DMEM_MEM)"
else
$(IMEM_MEM) $(DMEM_MEM):
	@echo "Error: $@ not found. Generate it with: make mem ELF=<path/to/program.elf>"
	@exit 1
endif


CHECK_ELF_USAGE = make flash ELF=path/to/program.elf

.PHONY: check-elf
check-elf:
	@if [ -z "$(ELF)" ]; then \
		echo "Error: ELF is not set."; \
		echo "Usage: $(CHECK_ELF_USAGE)"; \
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

# Analyse an already fitted, current project without rebuilding it.
.PHONY: vga-timing
vga-timing:
	@$(VENV_PY) scripts/vga_timing.py --project "$(SYNTH_DIR)" \
		--output "$(VGA_TIMING_DIR)" --quartus-sta "$(QUARTUS_STA)"
