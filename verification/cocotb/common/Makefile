TOPLEVEL            ?= top_single_cycle
COCOTB_TEST_MODULES  = test_rv32i,test_rv32m,test_rv32mi,test_alu_rv32i,test_branch,test_model_vs_dut,test_precise_exceptions

COCOTB_IMPORT_PATH = $(CURDIR):$(REPO_ROOT)/verification/reference_model

# The archived common-suite evidence belongs to single_cycle.
ifeq ($(TOPLEVEL),top_pipeline)
SIM_BUILD ?= sim_build/pipeline
COCOTB_RESULTS_FILE ?= $(SIM_BUILD)/results.xml
endif

include ../common.mk
