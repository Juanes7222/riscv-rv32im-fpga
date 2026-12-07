# RV32IM on the DE1-SoC

Two microarchitectures of the same RISC-V RV32IM processor, written in SystemVerilog
and synthesized for the Intel Cyclone V DE1-SoC board: a **single-cycle** core and a
**five-stage pipelined** core.

The repository compares two complete designs that share functional units, including
the iterative divider. They differ in memory timing, control logic, and the use of
interstage registers. The comparison uses the same FPGA, tools, and programs for both.

The November 17, 2026 revision passed 268 regression cases, including 60
`riscv-tests` programs per architecture. The physical results from the prior revision
apply to its RTL. The physical campaign for the corrected revision is pending.
[ADR 061](docs/decisions/061_precise_synchronous_exceptions.md) documents the
verification scope and exception handling.

Run this command from the prepared environment to plan five hardware runs per
workload and architecture. Planning can run without a board connected.

```sh
.venv/bin/python3 scripts/measure_physical_repetitions.py
```

With `--capture`, an operator reads the VGA console on each run. The script records
the 50 planned observations in `results/physical_repetitions/`. Each set of five runs
uses the same bitstream.

## What is in the box

- **Single-cycle core** — one instruction retired per cycle; the datapath from register
  file to write-back is entirely combinational.
- **Five-stage pipeline** — IF/ID/EX/MEM/WB with data forwarding, load-use stalls and
  branch flushing, so that a new instruction starts every cycle.
- **Shared RTL** — modules that both cores instantiate without modification.
- **Verification** — the official `riscv-tests` suites (RV32I, RV32M, RV32MI) driven by
  cocotb testbenches, plus a Python ISA reference model used as a golden reference for
  differential testing.
- **VGA console** — the board's VGA output renders live internal state (PC, register
  file, per-stage signals) as a teaching aid for computer architecture courses.

## Results

<!-- TODO: insert the synthesis and CPI comparison tables here, once the final
     measurement campaign is closed. Sources:
       results/results_replicas.csv    (Fmax and resources per replica)
       results/results_benchmarks.csv   (CPI per benchmark and architecture)
       thesis/tables/                  (the tables, ready for \input)
       docs/cpi_analysis.md            (per-hazard cost breakdown)
-->

## Repository layout

```
rtl/            SystemVerilog sources
  shared/       modules used unchanged by both cores (ALU, register file, branch unit, ...)
  single_cycle/ single-cycle top level and its exclusive modules
  pipeline/     five-stage top level, inter-stage registers, hazard and forwarding units
verification/
  riscv-tests/  git submodule with the official ISA test suite
  reference_model/  Python implementation of RV32IM used as golden reference
  cocotb/       testbenches: common/ (ISA), single_cycle/, pipeline/, vga/
synthesis/      one Quartus project per architecture, plus the .tcl flow scripts
programs/       bare-metal programs: coremark/, synthetic/ (hazard stress), validate/
scripts/        Python helpers: Fmax extraction, ELF→.mem, screen artifacts, reports
results/        raw measurement data and the generated reports
thesis/         thesis-ready artifacts: tables, figures and the results chapter
docs/           architecture reference, ADRs, analysis write-ups, setup guide
```

## Quick start

Run setup in Ubuntu 24.04 x86-64 under WSL2 from a clone on a Windows drive, such as
`/mnt/c/fpga`. It installs or reuses compatible tools, prepares `.venv`, and builds
the test programs. Review the Altera license before using
`--accept-quartus-eula` for a new Quartus installation. If Quartus is already
installed, use `bash setup.sh`. [Quartus Prime Lite downloads and license](https://www.altera.com/downloads/fpga-development-tools/quartus-prime-lite-edition-design-software-version-25-1-windows)

```bash
mkdir -p /mnt/c/fpga
cd /mnt/c/fpga
git clone https://github.com/Juanes7222/riscv-rv32im-fpga.git
cd riscv-rv32im-fpga
bash setup.sh --accept-quartus-eula
make verify-full
```

Make picks up the configured tool paths in each terminal. Use `bash setup.sh --update`
to refresh the Ubuntu packages used by the project, or `bash setup.sh --software-only`
for compilation, simulation, and PDF reports on native Ubuntu or WSL2.
[Getting started](docs/getting_started.md)

## Thesis campaign

One command runs the whole experimental campaign and leaves every artifact of the
thesis ready for review:

```bash
make thesis
```

It checks the toolchain, synthesizes the five replicas of each architecture (Fmax and
resource usage per replica), runs the cocotb suites, measures the effective CPI of
every benchmark, and writes the statistics, the LaTeX tables, the pgfplots figures, the
protocol documents and the results chapter. A synthesis replica whose fingerprint does
not match the current RTL is regenerated, so the campaign is safe to re-run.

| Target | What it does |
|---|---|
| `make thesis` | Full campaign: synthesis replicas, verification, benchmarks, artifacts |
| `make thesis-quick` | Same, reusing the replicas already in `results/` |
| `make thesis-hardware` | Programs the DE1-SoC with each benchmark and prints the values the console must show, for the hardware evidence |

The artifacts land in:

| Path | Contents |
|---|---|
| `results/results_replicas.csv` | Fmax and resource usage of every replica |
| `results/results_statistics.csv` | Mean, standard deviation, CV, minimum and maximum |
| `results/results_benchmarks_summary.csv` | CPI, IPC, throughput and speedup per program |
| `thesis/tables/*.tex` | `booktabs` tables, ready for `\input` |
| `thesis/figures/diagrams/*.tex` | `pgfplots` figures |
| `docs/reproduction/*.md` | Measurement, synthesis and environment protocols |

The generator writes tables, figures and protocol documents only: the chapter
prose is written by hand around them.

## Documentation

| Document | Contents |
|---|---|
| [`docs/getting_started.md`](docs/getting_started.md) | Environment setup, full workflow, parameters to keep in sync |
| [`docs/architecture/single_cycle.md`](docs/architecture/single_cycle.md) | Single-cycle datapath, signal inventory, critical path |
| [`docs/architecture/pipeline.md`](docs/architecture/pipeline.md) | Stage-by-stage pipeline description and hazard resolution |
| [`docs/architecture/shared_modules.md`](docs/architecture/shared_modules.md) | Port-level contract of every shared module |
| [`docs/architecture/control_signals.md`](docs/architecture/control_signals.md) | Per-instruction control signal truth table |
| [`docs/decisions/`](docs/decisions/README.md) | 42 architecture decision records: why the design looks the way it does |
| [`docs/verification/`](docs/verification/plan.md) | Verification plan and reference model description |
| [`docs/cpi_analysis.md`](docs/cpi_analysis.md) | Per-hazard CPI cost and throughput comparison |
| [`docs/coremark_integration.md`](docs/coremark_integration.md) | CoreMark port, linker layout, build options |
| [`docs/vga_console_review.md`](docs/vga_console_review.md) | VGA console design, defects found and fixed |
| [`docs/vga_fmax_isolation.md`](docs/vga_fmax_isolation.md) | Keeping the VGA clock domain out of the Fmax path |

## Board

Intel DE1-SoC, Cyclone V `5CSEMA5F31C6`. The processor takes its 50 MHz clock from
`PIN_AF14`; `KEY[0]` is the active-low reset. The VGA output runs 720p60 text mode and
is driven from a 74.25 MHz PLL, declared as a false path against the processor clock.

## Attribution

Undergraduate thesis, Ingeniería de Sistemas y Computación, Universidad Tecnológica
de Pereira, Colombia, 2026. Released under the MIT license (see [`LICENSE`](LICENSE)).
