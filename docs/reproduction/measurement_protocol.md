# Measurement protocol

> Protocol of the archived campaign. [Current reproduction flow](report_generation.md)

> Current instrumentation: retire-inclusive-v2 (ADR 053). Historical CSVs use the earlier window and do not certify physical CRCs. The projections below do not replace the new campaign.

## 1. Treatments

| Treatment | Microarchitecture |
|---|---|
| T1 | Single-cycle RV32IM |
| T2 | Five-stage pipelined RV32IM (IF, ID, EX, MEM, WB) |

## 2. Instrumentation

The counters are embedded in the processor itself (`rtl/shared/perf_counter.sv`), identical in both microarchitectures and not feeding back into the datapath (ADR 024):

| Counter | Definition |
|---|---|
| `cycle_count` | Clock cycles from reset until the program retires the write to `tohost`, inclusive; the value is left frozen. |
| `instr_retired` | Single-cycle: one cycle per executed instruction. Pipeline: cycles with `valid_wb = 1`, i.e., instructions that retire without a bubble. Validity is independent of the NOP opcode. |

The same value frozen in silicon is what the VGA console shows, and a testbench assertion checks that it matches the one reported by simulation (ADR 042). CoreMark signals the end of the run with its own tohost address (0x6000) and its bitstream is built with `TOHOST_ADDR=0x6000` (ADR 047), so the RTL watches the same address and its frozen counters are also comparable with those of simulation.

## 3. Test programs

| Program | Purpose |
|---|---|
| `raw_stress` | RAW dependency chain: measures forwarding effectiveness. |
| `load_use_stress` | Load-use pairs: measures the data-hazard penalty. |
| `branch_stress` | Taken branches: measures the control-hazard penalty. |
| `m_ext_stress` | Multiplications and divisions: measures the impact of the M extension. |
| `coremark_iter10` | Standard benchmark for embedded processors (EEMBC), ten iterations. |

## 4. Procedure

1. Functional verification of both architectures (cocotb suites and `riscv-tests`). A program that fails verification is not measured.
2. Synthesis of the five replicas of each treatment (see `synthesis_protocol.md`).
3. CPI measurement in simulation with the processor counters, with register, memory, and count comparison against the Python model when VALIDATION_REFERENCE=1. The original historical record does not include this validation for all benchmarks.
4. Calculation of each replica's throughput as $F_{\max,i}/\mathrm{CPI}$ and of the timing speedup as the mean of T_single_cycle/T_pipeline paired by index; T = cycles/(frequency in MHz × 10^6). Pairing is descriptive and does not guarantee lower variance.
5. Descriptive analysis: mean, sample standard deviation, and coefficient of variation.

## 5. Response variables

| Variable | Formula | Source |
|---|---|---|
| CPI | $\mathrm{cycles}/\mathrm{instructions}$ | processor counters |
| IPC | $1/\mathrm{CPI}$ | derived |
| Throughput | $F_{\max}/\mathrm{CPI}$ | Timing Analyzer and counters |
| Fmax | Timing Analyzer, Slow 85 °C model | Quartus |
| Resources | ALMs, registers, RAM blocks, DSP, memory bits, pins | Fitter |
| Latency | Cycles until `tohost` | processor counters |

## 6. Hypothesis evaluation criterion

With $n = 5$ implementations per treatment, the analysis is descriptive. The following additional rule is not a confidence interval and is not attributed retrospectively to the preliminary design. Hypothesis $H_1$ is considered supported for a program when the lower end of the speedup dispersion, $\overline{S} - \sigma_{S}$, is greater than one; otherwise, $H_0$ is not discarded.

## 7. Results by program

| Program | Single-cycle CPI | Pipeline CPI | Single-cycle throughput (MIPS) | Pipeline throughput (MIPS) | Speedup | Result |
|---|---|---|---|---|---|---|
| `branch_stress` | 1.0000 | 1.5004 | 49.10 | 41.42 | 0.845 | H0 not discarded |
| `coremark_iter1` | 1.0001 | 1.2744 | 49.09 | 48.77 | 0.996 | H0 not discarded |
| `coremark_iter10` | 1.0000 | 1.2780 | 49.10 | 48.63 | 0.991 | H0 not discarded |
| `load_use_stress` | 1.0000 | 1.8915 | 49.10 | 32.86 | 0.670 | H0 not discarded |
| `m_ext_stress` | 7.5806 | 7.8377 | 6.48 | 7.93 | 1.233 | H1 supported |
| `raw_stress` | 1.0000 | 1.1273 | 49.10 | 55.13 | 1.125 | H1 supported |

## 8. Replicas

- Replicas per architecture: 5 (single-cycle) and 5 (pipeline).
- Experimental variability is that of synthesis: CPI is deterministic in simulation, and each replica's throughput uses that replica's Fmax.
- The historical campaign keeps one CoreMark reading per architecture; it does not certify five physical runs or correct CRCs. Projecting deterministic cycles onto five frequencies is a methodological adaptation and does not replace checking each bitstream on the board.
