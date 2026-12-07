# Regression tests for the VGA console and for the step mode.
SIM ?= iverilog
VVP ?= vvp

TB  := tb_screen_writer_snapshot
RTL := ../../rtl/single_cycle/screen_writer_sc.sv

STEP_TB  := tb_step_mode
STEP_RTL := ../../rtl/shared/step_mode_ctrl.sv \
            ../../rtl/shared/perf_counter.sv \
            ../../rtl/single_cycle/pc.sv \
            ../../rtl/pipeline/pc_unit.sv \
            ../../rtl/pipeline/if_id_register.sv

PALETTE_TB  := tb_vga_palette
PALETTE_RTL := ../../rtl/shared/vga_text_mode.sv \
               ../../rtl/shared/vga_font_rom.sv

HL_TB := tb_stage_highlight

PIPE_HL_TB  := tb_pipeline_stage_highlight
PIPE_HL_RTL := ../../rtl/pipeline/screen_writer_pipeline.sv

TABLE_TB := tb_vga_table
PANEL_TB := tb_vga_panel
SNAPSHOT_RTL := ../../rtl/shared/debug_snapshot_cdc.sv \
                ../../rtl/shared/reset_release_sync.sv
SCREEN_WRITERS := ../../rtl/pipeline/screen_writer_pipeline.sv \
                  ../../rtl/single_cycle/screen_writer_sc.sv $(SNAPSHOT_RTL)

# The shadow memories include ../shared/mem_config.vh, so the include path
# of the shared directory is needed.  MEM_CONFIG_VH switches the memory
# images off: the shadow tests start from an empty memory and need none.
SHADOW_INC   := -I../../rtl/shared
SHADOW_NOIMG := -DMEM_CONFIG_VH

SHADOW_TB  := tb_vga_shadow
SHADOW_RTL := ../../rtl/shared/vga_mem_shadow.sv

MIRROR_TB  := tb_vga_shadow_mirror
MIRROR_RTL := ../../rtl/shared/vga_mem_shadow.sv \
              ../../rtl/single_cycle/data_memory.sv

ROM_TB  := tb_vga_rom_shadow
ROM_RTL := ../../rtl/shared/vga_rom_shadow.sv
ROM_IMG := ../../build/vga_rom_shadow.mem

all: run

define run_test
$(SIM) -g2012 $(3) -o $(1).vvp $(1).sv $(2)
$(VVP) $(1).vvp
endef

run: run-step run-palette run-highlight run-shadow run-rom run-table run-panel
	$(call run_test,$(TB),$(RTL) $(SNAPSHOT_RTL))

run-step:
	$(call run_test,$(STEP_TB),$(STEP_RTL))

run-palette:
	$(call run_test,$(PALETTE_TB),$(PALETTE_RTL))

run-highlight:
	$(call run_test,$(HL_TB),$(RTL) $(SNAPSHOT_RTL))
	$(call run_test,$(PIPE_HL_TB),$(PIPE_HL_RTL) $(SNAPSHOT_RTL))

run-shadow:
	$(call run_test,$(SHADOW_TB),$(SHADOW_RTL),$(SHADOW_NOIMG) $(SHADOW_INC))
	$(call run_test,$(MIRROR_TB),$(MIRROR_RTL),$(SHADOW_NOIMG) $(SHADOW_INC))

run-rom: $(ROM_IMG)
	$(call run_test,$(ROM_TB),$(ROM_RTL),$(SHADOW_INC) -DIMEM_FILE=\"$(abspath $(ROM_IMG))\")

run-table:
	$(call run_test,$(TABLE_TB),$(SCREEN_WRITERS))

run-panel:
	$(call run_test,$(PANEL_TB),$(SCREEN_WRITERS))

$(ROM_IMG):
	@mkdir -p $(dir $@)
	@printf 'AABBCCDD\n11223344\n55667788\n99AABBCC\n' > $@

clean:
	rm -f $(TB).vvp $(STEP_TB).vvp $(PALETTE_TB).vvp $(HL_TB).vvp \
	      $(PIPE_HL_TB).vvp $(SHADOW_TB).vvp $(MIRROR_TB).vvp $(ROM_TB).vvp \
	      $(TABLE_TB).vvp $(PANEL_TB).vvp

.PHONY: all run run-step run-palette run-highlight run-shadow run-rom \
	run-table run-panel clean
