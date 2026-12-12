# Synthesis protocol

> Protocol of the archived campaign. [Current reproduction flow](report_generation.md)

## 1. Synthesis parameters

| Parameter | Value |
|---|---|
| Device | Cyclone V 5CSEMA5F31C6 |
| Family | Cyclone V |
| Tool | Intel Quartus Prime 25.1std (Lite Edition) |
| Clock constraint | `create_clock -period 10.000 -name clk [get_ports clk]` |
| Clock uncertainty | 0.100 ns (rising and falling) |
| Timing models | Slow 1100 mV 85 °C and Slow 1100 mV 0 °C |
| Fitter seed | `SEED = i`, with $i = 1 \dots 5$ |
| Replicas per architecture | 5 |

The two microarchitectures share the same constraint file (`synthesis/*/constraints.sdc`), the same device, and the same clock: they are control variables of the experiment.

## 2. Procedure per replica

1. Regenerate `rtl/shared/mem_config.vh` and `synthesis/*/screen.mif` with the same memory image for all replicas.
2. Compile the complete project (`quartus_sh -t build.tcl <seed>`), which runs analysis and synthesis, map, fitting, and Timing Analyzer.
3. Copy the timing report (`.sta.rpt`), the fitter summary (`.fit.summary`), and the bitstream (`.sof`) to the replica directory.
4. Extract Fmax from the Slow 85 °C model with `scripts/extract_fmax.py`.
5. Record the commit, RTL fingerprint, seed, and date in `meta.json`.

Replicas whose `meta.json` does not match the current RTL fingerprint are considered obsolete and regenerated: `make thesis` discards and repeats them.

## 3. Results obtained

### Single-cycle

- Mean Fmax: 49.10 MHz (standard deviation 1.35 MHz, CV 2.74 %, n = 5)
- Range: 46.72 MHz to 49.92 MHz

### Pipeline

- Mean Fmax: 62.15 MHz (standard deviation 1.03 MHz, CV 1.66 %, n = 5)
- Range: 60.96 MHz to 63.34 MHz

## 4. Traceability

| Replica | Commit | Date |
|---|---|---|
| single_cycle / 1 | `af0f217c` | 2026-11-06 11:03:14 |
| single_cycle / 2 | `cd27e8f8` | 2026-11-06 11:48:19 |
| single_cycle / 3 | `cd27e8f8` | 2026-11-06 11:50:39 |
| single_cycle / 4 | `cd27e8f8` | 2026-11-06 11:52:55 |
| single_cycle / 5 | `cd27e8f8` | 2026-11-06 11:55:21 |
| pipeline / 1 | `cd27e8f8` | 2026-11-06 11:57:32 |
| pipeline / 2 | `cd27e8f8` | 2026-11-06 11:59:46 |
| pipeline / 3 | `cd27e8f8` | 2026-11-06 12:02:12 |
| pipeline / 4 | `cd27e8f8` | 2026-11-06 12:04:30 |
| pipeline / 5 | `cd27e8f8` | 2026-11-06 12:06:42 |
