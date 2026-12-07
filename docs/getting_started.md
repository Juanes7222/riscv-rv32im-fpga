# Getting started

This guide covers what has to be installed, how to run each stage of the flow, and
which parameters have to stay consistent across the RTL, the linker scripts and the
Quartus project. The [`README.md`](../README.md) is the entry point; this document is
the reference for working on the project.

---

## 1. Automated setup

The FPGA workflow runs on Ubuntu 24.04 x86-64 under WSL2 and uses Quartus on
Windows for the DE1-SoC. On a new Windows machine, install Ubuntu from an
administrator PowerShell window, restart if prompted, then open Ubuntu and
complete its first-launch prompts. [Microsoft WSL installation guide](https://learn.microsoft.com/windows/wsl/install)

```powershell
wsl --install -d Ubuntu-24.04
```

Clone from Ubuntu onto a Windows drive in a path without spaces. If the Ubuntu
image lacks Git, run `sudo apt-get update && sudo apt-get install -y git` before
cloning. Setup requests `sudo` when it needs Ubuntu packages. Windows may request
administrator permission to install the USB-Blaster II driver.

```bash
mkdir -p /mnt/c/fpga
cd /mnt/c/fpga
git clone https://github.com/Juanes7222/riscv-rv32im-fpga.git
cd riscv-rv32im-fpga
bash setup.sh
```

The script prepares the pinned `riscv-tests` and CoreMark submodules, Python
3.12 with cocotb 2.0.1 and the project's dependencies, Icarus Verilog, xPack
RISC-V GCC 14.2.0, Quartus Prime Lite 25.1 build 1129 with Cyclone V, and a
PDF LaTeX toolchain. It builds the ISA tests, synthetic programs and CoreMark,
creates missing Quartus projects and runs smoke checks. GNU Make 4.3 or later
is required for the rules that generate both memory images in one invocation.
Run `make verify-full`
from the clone to run the RV32IM regression suites. The progress display
shows the stage, elapsed time for long steps and download progress in a
terminal. Find the detailed log under `build/bootstrap/setup-*.log`.

### Installing Quartus on a new Windows machine

If Quartus with Cyclone V is already installed, `bash setup.sh` reuses it.
Use `--quartus-dir` with the version directory, such as
`/mnt/d/Altera/25.1std`, to select a custom installation. For a new install,
review the license and run `bash setup.sh --accept-quartus-eula`. The script
tries the official direct download. If Altera requires signing in, download
both files from the Individual Files section of the Windows download page.
[Quartus Prime Lite 25.1 downloads](https://www.altera.com/downloads/fpga-development-tools/quartus-prime-lite-edition-design-software-version-25-1-windows)

- `QuartusLiteSetup-25.1std.0.1129-windows.exe`
- `cyclonev-25.1std.0.1129.qdz`

Keep the files together on a Windows drive and run:

```bash
bash setup.sh --accept-quartus-eula --quartus-files /mnt/c/fpga/downloads
```

The script verifies both files against Altera's published checksums before
launching the installer. It checks the device database and USB-Blaster II
driver on Windows. To check a connected and powered board, run
`make frequency-jtag` after setup.

### Software-only setup, updates, and checks

```bash
bash setup.sh --software-only          # Ubuntu 24.04 x86-64, native or WSL2
bash setup.sh --update                 # Update the Ubuntu packages used by the project
bash setup.sh --check                  # Validate the full existing environment
bash setup.sh --check --software-only  # Validate compiler, simulator and PDF tools
```

Pass `--software-only --update` to update the software-only environment. The
setup uses the Python, GCC, and Quartus versions pinned by the project. Run
`bash setup.sh` again after pulling project changes to apply updated pins.

Run setup again after an interrupted installation to reuse compatible tools and
verified downloads. The script backs up an incompatible `.venv` under
`build/bootstrap/` before replacing it. Setup reports unexpected submodule
revisions for review in Git.

## 2. Using the prepared environment

The root Makefile loads the configured tool directories in every terminal.
For direct Python commands, cocotb tools, or Makefiles in a subdirectory,
activate the environment in the current Bash session:

```bash
source scripts/project-env.sh
```

## 3. Project dependencies

The setup installs the pinned project packages from
[`scripts/bootstrap/requirements.txt`](../scripts/bootstrap/requirements.txt).
The `.venv` is local to the clone. The `riscv-tests` submodule supplies the
upstream ISA sources and nested test environment, while `programs/coremark/src`
provides the upstream EEMBC sources for the repository's bare-metal port.

## 4. Building the ISA test programs

The `riscv-tests` binaries are consumed by the cocotb suites, so they have to exist
before any simulation runs:

```bash
make riscv-tests
```

This compiles the RV32I, RV32M and RV32MI suites into `build/riscv-tests/`. The
linker script used for the build places the reset vector at `0x00000000` and exports a
`tohost` symbol inside the 4 KB data window, which is what the testbench monitors to
decide pass or fail. The address is per ELF: cocotb reads it from the symbol table and
the FPGA flow passes it as `TOHOST_ADDR` (ADR 051). See
[ADR 027](../docs/decisions/027_riscv-tests_compilation.md) for the rationale.

The project-local harness — `link.ld` and the `Makefile` — lives in
`verification/riscv-tests-build/`, outside the submodule, so it is tracked by the
parent repository. The submodule only supplies the test sources and `env/p/`.

## 5. Running the verification suites

```bash
make verify-full          # both architectures, all suites
make verify-all-sc        # single-cycle only
make verify-all-pipe      # pipeline only
```

`make verify-all-sc` runs the shared ISA suites against the single-cycle top level
plus the single-cycle-specific suite; `make verify-all-pipe` runs the pipeline
suites. The breakdown by suite, and the pass/fail convention used for the
machine-mode tests, are described in
[`docs/verification/plan.md`](verification/plan.md).

To regenerate the report and the LaTeX tables from the existing results without
re-running the simulations:

```bash
make report-quick
```

This writes the report, tables, and rendered figures to `build/reports/latest/`.

## 6. Synthesis

Each architecture has its own Quartus project, so that no configuration can leak from
one design into the other.

```bash
make setup ARCH=pipeline          # create the project (once per architecture)
make build ARCH=pipeline          # compile
make replicas ARCH=pipeline       # N_REPLICAS independent runs, Fmax extracted
make program ARCH=pipeline        # program the board with the last bitstream
```

`make replicas` re-runs the full Quartus flow with a different fitter seed each time
and extracts the Fmax from every timing report, which is what makes the comparison
statistically meaningful rather than a single lucky run. The number of replicas is
set with `N_REPLICAS` (default 5).

`make help` lists the remaining targets: `sync` and `sync-all` to re-register RTL
files after adding a new module, `clean` and `clean-all` to remove synthesis
artifacts, `results` and `status` to inspect what has been built.

The bitstream is programmed over JTAG with `quartus_pgm`. `program.tcl` scans the
JTAG chain before programming so that a board or cable problem is not mistaken for a
bitstream problem.

## 7. Programming a program and running on hardware

The FPGA build does not use the ELF directly. It is converted to a flat binary, then
to a `$readmemh` image, and the path to that image is injected into the RTL through
`rtl/shared/mem_config.vh`:

```bash
make flash ARCH=pipeline ELF=build/coremark/coremark.elf
```

`make flash` performs the whole chain: `objcopy` to binary, conversion to `.mem`,
regeneration of `mem_config.vh`, synthesis, and programming. To rebuild a program
image without synthesizing, use `make mem ELF=...`.

Use the root Makefile to rebuild the CoreMark hardware workload or run its smoke tests.

```bash
make prepare-coremark
make verify-coremark
```

For a smaller workload during simulation, activate the environment and build
with the iteration count and data size you need.

```bash
source scripts/project-env.sh
make -C programs/coremark ITERATIONS=3 TOTAL_DATA_SIZE=120
```

The CoreMark memory map and the reason its `.tohost` symbol sits at `0x6000`
are documented in
[`docs/coremark_integration.md`](coremark_integration.md).

### Reading the counters on the board

The processor freezes `cycle_count` and `instr_retired` the instant the program
writes to `tohost`, and the VGA console shows both (`CyclesToPass`,
`InstrToPass`). Comparing a photograph of the console with
`results/results_benchmarks.csv` is the hardware evidence of the campaign.

Capturing the counters over JTAG is **not** part of the project: SignalTap II
cannot be built with Quartus Prime 25.1 (see
[ADR 042](decisions/042_hardware_measurement_without_signaltap.md) and
[`docs/hardware_validation.md`](hardware_validation.md) §3). The
`make build-fpga` / `make capture` / `make cross-validate` targets are the
remains of that attempt and cannot produce a measurement.

## 8. Configuration that has to stay consistent

These are the places where the same value appears more than once. Changing one
without the others produces a design that simulates correctly and misbehaves on
hardware, or the reverse.

| Value | Where it is set | Notes |
|---|---|---|
| Reset vector `0x00000000` | `rtl/*/pc_unit.sv`, every linker script | The instruction memory is mapped at address 0 |
| `IMEM_DEPTH` / `DMEM_DEPTH` | `synthesis/de1soc_pins.tcl` (`set_parameter`, sourced last by both `setup.tcl`), the root `Makefile`, `verification/cocotb/common.mk` | Synthesis uses 4096/1024 words (ADR 046/047); the simulation uses 16384/8192 |
| `tohost` address | linker script, `TOHOST_ADDR` parameter in both top levels | The testbench monitors writes to this address to decide pass or fail |
| `TOHOST_ADDR` default | `0x708` in `top_single_cycle.sv` and `top_pipeline.sv` | Matches the `riscv-tests` layout; the `Makefile` exports the same value and `build.tcl` applies it to the project, so CoreMark is built with `TOHOST_ADDR=0x6000` (ADR 047) |
| CPU clock | `synthesis/*/constraints.sdc` | 10 ns target, so the analyzer reports the achievable Fmax rather than stopping at an artificial target |
| Single-cycle CPU clock | `rtl/shared/cpu_pll.sv` | 40 MHz PLL output from the 50 MHz pin: the multiply writeback measures 48.37 MHz (ADR 049, ADR 050); the pipeline keeps the 50 MHz pin (58.74 MHz) |
| VGA clock | `rtl/shared/vga_pll.sv`, `constraints.sdc` | 74.25 MHz PLL, declared as a false path against the processor clock |
| Pin assignments | `synthesis/*/*.qsf` | `CLK_50` on `PIN_AF14`, `KEY[0]` on `PIN_AA14`, LEDs, six 7-segment displays and the VGA connector |
| `SEED` | `synthesis/*/*.qsf`, or the argument to `build.tcl` | The fitter seed; each synthesis replica uses a different one |

The `IMEM_DEPTH` / `DMEM_DEPTH` pair deserves particular attention: the synthesis
build uses the smallest memories that hold the program (4096 words of
instructions and 1024 words of data), while the simulation uses the large
defaults. Both the `.qsf` parameters and the `.mem` image depth have to match, or
the image and the memory it is loaded into disagree. The two memories have
separate images (`scripts/elf_to_mem_split.py`), so the instruction and the data
`.mem` files are no longer interchangeable.

## 9. Regenerating the VGA console

The console layout lives in a spreadsheet, `scripts/RiscVScreenV3.xlsx`. Everything
derived from it is checked in and regenerated by:

```bash
bash scripts/gen_screen_artifacts.sh
```

That produces the video-memory images (`synthesis/*/screen.mif`), the field maps
(`synthesis/*/fields.json`) and the two screen writers
(`rtl/*/screen_writer_*.sv`). The memory images depend on the program that is loaded,
so the artifacts are regenerated whenever the program image changes — which is why
`make build` depends on them. The same regeneration happens in `make mem` and
`make flash`, so the console always shows the program that is being loaded.
`make screen` regenerates the artifacts on their own.

## 10. Where things are

| Path | Contents |
|---|---|
| `rtl/shared/` | ALU, register file, branch unit, immediate generator, CSR file, performance counters, VGA modules |
| `rtl/single_cycle/` | Single-cycle top level, control unit, program counter, combinational memories |
| `rtl/pipeline/` | Pipeline top level, control unit, inter-stage registers, hazard detection, forwarding |
| `verification/cocotb/common/` | ISA suites and instruction-level tests, shared by both architectures |
| `verification/cocotb/pipeline/` | Pipeline-specific tests: hazards, control hazards, CPI counters |
| `verification/reference_model/` | Python implementation of RV32IM, used as the golden reference |
| `synthesis/` | Quartus projects, `.tcl` flow scripts, timing constraints |
| `programs/` | CoreMark, synthetic hazard-stress programs, validation program |
| `scripts/` | ELF→`.mem` conversion, Fmax extraction, screen artifacts, report generation |
| `docs/architecture/` | Design reference for each microarchitecture and the shared modules |
| `docs/decisions/` | Architecture decision records |
| `results/` | Raw measurements and the generated reports |
