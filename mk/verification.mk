# ISA verification, cocotb suites and CoreMark smoke tests.

VERIF_COMMON_DIR = verification/cocotb/common
VERIF_ARCH_DIR = verification/cocotb/$(ARCH)

.PHONY: riscv-tests
riscv-tests:
	@echo "Building riscv-tests (rv32ui, rv32um, rv32mi)..."
	@$(MAKE) -C verification/riscv-tests-build all


.PHONY: verify
verify:
	@echo "[$(ARCH)] Running architecture-specific cocotb tests..."
	@$(WITH_VENV) $(MAKE) -C $(VERIF_ARCH_DIR)


.PHONY: verify-common
verify-common:
	@echo "Running shared RV32IM instruction tests (ARCH=[$(ARCH)])..."
	@$(WITH_VENV) $(MAKE) -C $(VERIF_COMMON_DIR) TOPLEVEL=top_$(ARCH)


.PHONY: verify-all
verify-all: verify-common
	@$(MAKE) verify

.PHONY: verify-all-sc
verify-all-sc:
	@$(MAKE) verify-all ARCH=single_cycle

.PHONY: verify-all-pipe
verify-all-pipe:
	@$(MAKE) verify ARCH=pipeline

.PHONY: verify-full
verify-full: verify-all-sc
	@$(MAKE) verify-all-pipe
	@echo "All verification tests completed."

# The board and its smoke tests share the CRC-enabled 2000-iteration workload.
COREMARK_ELF = build/coremark/coremark.elf

.PHONY: prepare-coremark
prepare-coremark:
	@$(VENV_PY) scripts/coremark_hardware.py

.PHONY: verify-coremark
verify-coremark:
	@$(MAKE) --no-print-directory prepare-coremark
	@set -e; for arch in $(VALID_ARCHS); do \
		echo "=== CoreMark smoke test ($$arch) ==="; \
		$(WITH_VENV) $(MAKE) -C verification/cocotb/$$arch \
			COCOTB_TEST_MODULES=test_coremark_smoke TOPLEVEL=top_$$arch \
			VALIDATION_ELF=$(abspath $(COREMARK_ELF)) SMOKE_CYCLES=2000 \
			COCOTB_RESULTS_FILE=$(abspath results)/coremark_smoke_$$arch.xml; \
	done


# Functional CRCs, full register/DMEM comparison, NOPs and common retirement boundary.
.PHONY: verify-audit
verify-audit:
	@$(WITH_VENV) $(VENV_PY) scripts/check_audit_fixes.py

.PHONY: verify-timing
verify-timing:
	bash verification/run_timing_checks.sh
