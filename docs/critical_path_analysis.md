# Critical path analysis: what each design measures

This document interprets the measured result of the campaign: the pipeline reaches
an Fmax 21.4 % above the single-cycle design (58.74 MHz versus 48.37 MHz,
n = 5) and the single-cycle design, in exchange, executes one instruction per cycle.

The evidence comes from the Timing Analyzer, not from interpretation:

```console
$ cd synthesis/pipeline && quartus_sta -t report_paths.tcl
$ cd synthesis/single_cycle && quartus_sta -t report_paths.tcl
```

## 1. The two critical paths

| | Critical path | Data delay | Fmax (n = 5) |
|---|---|---|---|
| Single-cycle | `instruction_memory:u_imem\|…~PORT_A_WRITE_ENABLE_REG` → `register_file:u_rf\|regs[28][23]` | 17.4 ns | 48.37 MHz (47.58-48.79) |
| Pipeline | `mem_wb_register:u_mem_wb\|wb_csr_addr[10]` → `ex_mem_register:u_ex_mem\|mem_alu_result[28]` | 16.6 ns | 58.74 MHz (57.13-60.28) |

### Single-cycle, segment by segment

| Segment | Delay |
|---|---|
| Clock → IMEM output (M10K with registered read, ADR 046) | 4.5 ns |
| Decode | 1.3 ns |
| Register file read | 2.0 ns |
| Operand A selection | 2.2 ns |
| **DSP multiplier + result adder** | **7.2 ns** |
| ALU output mux | 2.9 ns |
| Writeback mux and capture | 1.0 ns |

The single-cycle path is **one complete instruction**: fetch, decode,
register file read, ALU, and write-back, all in one cycle.

### Pipeline, segment by segment

| Segment | Delay |
|---|---|
| Clock → MEM/WB | 3.9 ns |
| CSR read | 1.5 ns |
| Writeback mux and forwarding to EX | 2.2 ns |
| **DSP multiplier + result adder** | **7.3 ns** |
| ALU output mux and capture in EX/MEM | 2.6 ns |

The CSR value is forwarded from the write stage to the execute stage because
the register file cannot be read and written in the same cycle; a
multiplication using that value drags the DSP delay into the
EX/MEM register.

## 2. What the previous campaign did not see (ADR 050)

With the memory depths that CoreMark needs (`IMEM_DEPTH = 4096`,
`DMEM_DEPTH = 1024`, ADR 047), both architectures lost frequency: the
single-cycle design dropped to 28-29 MHz and the pipeline to 47-49 MHz. The cause was not the
memory but the **shared ALU output mux**: the load address
and the branch target were taken from `alu_res`, and the worst arc of that mux is
the multiplier (7.2 ns), which for those two uses is a functional *don't-care*
(a load always adds, a branch always adds).

The dedicated adder (`alu_sum`, ADR 050) restored the figures:

| Design | Before the dedicated adder | After |
|---|---|---|
| Single-cycle | 28.15-29.61 MHz | 47.58-48.79 MHz |
| Pipeline | 46.93-48.65 MHz | 57.13-60.28 MHz |

## 3. Why the pipeline now wins on frequency

* The **single-cycle design** cannot split its path: the whole instruction fits in
  one cycle and the critical path is the sum of all its segments.
* The **pipeline** splits that same route into five stages, and its longest
  path is no longer a single stage: it is the **CSR (WB) → EX** forwarding plus the
  multiplication, because the branch is resolved in EX and the PC needs that
  result to fetch the next instruction.

The multiplier appears in both paths and is functional in both (in the
pipeline, a `mul` can use a forwarded CSR value). What the
pipeline does not have to pay for is the IMEM read, decode, and
register file read in the same segment.

## 4. The structural difference in area

The fitter breakdown (`Fitter Resource Utilization by Entity`) with the
current campaign configuration:

| | Single-cycle | Pipeline |
|---|---|---|
| ALMs | 3 831 | 5 752 |
| Registers | 4 117 | 5 109 |
| RAM blocks | 60 | 44 |
| DSP | 10 | 10 |
| PLL | 2 (VGA + CPU, ADR 049) | 1 (VGA) |

The pipeline uses more ALMs (the five-stage registers and the forwarding
networks) and less memory: the single-cycle data memory needs four
M10K blocks with half-cycle read (ADR 048) and the pipeline's needs four with
registered output.

## 5. Reading for the results chapter

1. The pipeline gains 21.4 % in frequency (58.74 versus 48.37 MHz), well
   above the spread between replicas (CV 0.97 % and 2.04 %).
2. The hazard penalty is of another order: the CPI of
   CoreMark is 1.0000 in the single-cycle design and 1.4018 in the pipeline, so the
   **single-cycle throughput is still higher**: 48.37/1.0000 = 48.37 MIPS
   versus 58.74/1.4018 = 41.91 MIPS (1.15×). On the board, with the single-cycle design
   at 40 MHz (ADR 049) and the pipeline at 50 MHz, the comparison is 40.0 MIPS
   versus 35.7 MIPS (1.12×).
3. The frequency difference is therefore real and localizable: the branch
   resolution loop in the pipeline's EX stage and the complete path of one
   instruction in the single-cycle design. Neither is synthesis noise.

## 6. Warning about the June 2026 data

The June 2026 replicas (36.91 MHz and 56.61 MHz) are not comparable with
these: they were from an RTL prior to the VGA console redesign, in which the
console shadow memories were not inferred as M10K and the single-cycle design had
17 503 registers. The current campaign replaces those numbers with those of the design
to be documented.
