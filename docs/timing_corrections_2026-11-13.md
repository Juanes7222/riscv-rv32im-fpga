# Reset and console transfer corrections

> Update 2026-11-13: the pending VGA interface is addressed by [ADR 059](decisions/059_vga_output_timing.md). The results below describe the earlier reset/CDC candidates.


The use of the external reset in the processor logic and the direct capture of
processor signals from the video clock were corrected. The decision and the
timing contract are described in [ADR 058](decisions/058_reset_release_and_console_cdc.md).

## Changes applied

- Reset release synchronized in each domain; blocking until the corresponding
  PLL locks and initial reset state when configuring the FPGA.
- Transfer of the full inspection bus via request and acknowledgment.
  The 64-bit counters, registers, and instruction signals are captured together
  in the source domain and remain stable during the transfer.
- Correction of the loader press detector and the selector capture.
- Identical SDCs with a 50 MHz physical input, derived clocks, and model-
  recommended uncertainty. The global CPU–video exclusions were replaced by
  specific constraints for the synchronizers and the held bus.

## Evidence obtained

The 250 existing cocotb runs finished with no unexpected failures:
111 common, 51 single-cycle-specific, and 88 for the pipelined architecture.
This figure retains the known machine-mode limitations and does not represent
exhaustive RISC-V compliance. The five additional checks of reset, transfer,
and visualization also completed successfully.

A new implementation was generated per architecture, with seed 5, and examined
with Quartus Prime 25.1std.0. The following values are the minima of each type
between the slow and fast models, at 0 and 85 degrees Celsius and 1100 mV. They
are slacks of the paths included in the analysis, not averages of five replicas.

| Check | Single-cycle, ns | Pipelined, ns |
|---|---:|---:|
| Global setup of constrained paths | 1,895 | 2,807 |
| Global hold of constrained paths | 0,166 | 0,158 |
| Inspection bus transfer, 10 ns limit | 4,044 | 4,113 |
| Minimum pulse width | 0,612 | 0,612 |

The recovery and removal report found no active paths with the exclusions of
the reset boundaries. That result is not positive slack and does not replace
the structural review of those synchronizers.

Both designs have zero unconstrained inputs and zero unconstrained clocks.
28 VGA outputs remain without an external timing budget. This pending item is
retained; arbitrary delays were not assigned to obtain a warning-free summary.
Therefore, full timing closure of the VGA interface is not yet declared.

## Reproduction

For the reset and console tests, with Icarus Verilog available:

```sh
make verify-timing
```

The functional suites are run with `make verify-full` in the project's cocotb
environment. For a fresh build, run `make sync-all` first, since there are two
new shared modules. The detailed report of an already-timed implementation is
obtained with absolute paths:

```text
quartus_sta -t synthesis/report_physical_timing.tcl <directorio-del-proyecto> <directorio-de-informes>
```

The reports from this revision are kept in
`build/timing_corrections_2026-11-13/`, with the verification logs, source
fingerprints, reports of the four conditions, and programming candidates.
The synthesis baselines used to check them belong to an isolated working copy;
the original campaign and its `.sof` files were preserved. Internal paths in
the reports identify that copy.

## Scope relative to the thesis

The published campaign uses the frozen inputs prior to these corrections.
The new implementations need physical validation and their own campaign before
replacing the frequency, resource, or performance results. This revision does
not attribute to the clock crossing the cause of a previous physical reading
that was corrected manually: that origin was not demonstrated.

For the console, a coherent group capture does not imply a simultaneous capture
of the entire screen or of the mirror memories while the processor is writing.
Halted inspection allows waiting for the view to update stably.

## Technical references

- [Intel: clock-domain crossing considerations](https://www.intel.com/content/www/us/en/content-details/652881/clock-domain-crossing-considerations.html).
- [Intel: constraint rules for clock crossings](https://www.intel.com/content/www/us/en/docs/programmable/683353/23-4/clock-domain-crossing-constraint-guidelines).
- [Intel: transfer and acknowledgment mechanisms](https://cdrdv2-public.intel.com/654507/an545.pdf).

The Tcl syntax was also cross-checked against the help of the Quartus 25.1std.0
installation used to run the reports.
