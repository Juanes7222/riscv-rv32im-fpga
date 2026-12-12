# VGA interface check

This procedure supports the visualization and experimental comparison targets.
It does not add an electrical characterization of the DE1-SoC FPGA or an
educational evaluation. The policy is in
[ADR 060](../decisions/060_vga_sensitivity_gate.md).

## Execution

From WSL, with the environment and Quartus configured as in the project:

```bash
make full-campaign
```

The campaign runs the automation tests and the six display, reset, and transfer
banks. Each `make replica` runs the VGA analysis after fitting and before sealing
the replica manifest. A prior replica without that evidence is not reused
automatically. Strict report validation also uses this replica integrity check.
The physical stage still requests readings observed on the monitor; it does not
measure trace delays.

To examine an already fitted and current project:

```bash
make vga-timing ARCH=single_cycle VGA_TIMING_DIR=build/vga_timing/sc_run1
make vga-timing ARCH=pipeline VGA_TIMING_DIR=build/vga_timing/pipe_run1
```

The destination must be new or empty. If the fitting files are missing, or older
than the sources and inputs, compile first. The analysis does not program the
FPGA or change the RTL, the nominal SDC, or the bitstream. The scripts do not
export the timing loads into the projects.

## Reading the reports

- `sensitivity.csv`: 120 cases; each contains the minimums among the 25 paths to
  the DAC for setup and hold. Columns identify load, skew budget, model, and
  temperature.
- `baseline.csv`: global checks of the nominal project. A recovery/removal
  analysis with no paths is not equivalent to positive margin.
- `summary.csv` and `summary.json`: minimums per scenario with ±0,5 ns, highest
  budget tried that passes, and approximate linear zero-margin threshold.
  That threshold is an estimate of the fixed model, not a measured board delay.
- `board_model.txt`: explicit project parameters; the absence of an assignment
  means model defaults are used.
- Per-case reports, `analysis.log`, a copy of the analysis sources and SDC, and
  `manifest.json`: traceability and integrity verification.

The capacitive scenarios are 10/20 pF hypotheses, not limits guaranteed by the
manufacturer. The nominal ±0,5 ns budget is also a hypothesis. Sensitivity keeps
the project's other board-model parameters and does not represent a complete
distributed trace extraction. A favorable scenario must not be chosen to hide
violations in another.

## Complementary physical observation

1. Record revision, SOF hash, architecture, program, configured clock, and
   monitor. Confirm the board revision and the grade of the installed DAC.
2. Check text, visible-region edges, colors, and sync stability. Test reset,
   pause, and cycle stepping; note anomalies.
3. Wait for the console to present the stable final state before reading
   `CyclesToPass`, `InstrToPass`, and the functional status. Keep identified
   captures for both architectures.
4. Report these checks as observed functional validation. They do not allow
   claiming electrical timings measured at the DAC inputs.

An instrumental capture or a trace model would allow extending that evidence.
Without them, the result remains a conditional timing analysis and a functional
observation under the tested conditions. The DAC requirements are taken from its
datasheet, not attributed to the experimental procedure, nor is ±0,5 ns presented
as Terasic data.
