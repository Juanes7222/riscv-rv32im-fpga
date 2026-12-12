# VGA interface correction

The video outputs of both architectures were registered and their timing
constraints were defined. The TimeQuest reports go from 28 unconstrained VGA
outputs to zero. The decision and its hypotheses are in
[ADR 059](decisions/059_vga_output_timing.md).

## Corrected behavior

The color register updates its data on the rising edge of the pixel clock.
The clock sent to the ADV7123 is inverted: its rising edge falls half a period
after that update. The blanking and sync pulses are delayed to account for the
two cycles of the text generator and the new output register. The scan format of
1650 by 750 positions is retained, with a visible region of 1280 by 720 pixels
and positive sync pulses.

The 24 color signals and `vga_blank_n` use the setup and hold requirements of
the DAC at 3.3 V. `vga_clock` is a generated clock with its destination at its
physical port; the report includes its path to that pin. H/V reach the monitor
directly and have an independent latency limit of one pixel period, rather than
DAC capture requirements.

The external skew between data and clock has a design budget of
±0.5 ns. It is not a measured value or one extracted from the traces of the
DE1-SoC FPGA. With the setup and hold requirements of 0.2 ns and 1.5 ns from
[ADV7123, table 6](https://www.analog.com/media/en/technical-documentation/data-sheets/adv7123.pdf),
the external delays are `-max 0.700` and `-min -2.000`, in ns.

## Evidence

Baseline: revision `607043b`. Both designs were compiled with Quartus Prime
25.1std.0, seed 5, instruction/data memories of 4096/1024 words, and
`TOHOST_ADDR=0x6000`. The SDCs of both architectures are identical.
The existing PLL produces approximately 74.24 MHz (13.469 ns period),
with a nominal separation of 6.734 ns between update and sampling.

The six `make verify-timing` tests passed. The new test traverses a complete
frame: 1.237.500 positions, 921.600 visible pixels, horizontal pulses of
40 pixels, and one vertical pulse of five lines. It checks colors at cell
boundaries, blanking, sync pulses, sampling phase, and reset. The 250 cocotb
runs from the previous change were not repeated; those runs belong to the
evidence of ADR 058. Integration of the two top modules was verified by a full
Quartus compilation.

The following values are the minima between the slow and fast models,
at 0 and 85 degrees Celsius and 1100 mV; they correspond to one implementation
per architecture, not five experimental replicas.

| Check | Single-cycle, ns | Pipelined, ns |
|---|---:|---:|
| Global setup | 1.704 | 2.424 |
| Global hold | 0.161 | 0.161 |
| Setup of the 25 outputs to the DAC | 2.411 | 2.424 |
| Hold of the 25 outputs to the DAC | 4.857 | 4.843 |
| H/V maximum latency limit | 3.718 | 2.966 |
| H/V minimum latency limit | 4.004 | 4.139 |
| Inspection bus, 10 ns limit | 4.294 | 3.789 |
| FPGA model minimum pulse width | 0.612 | 0.612 |

Each corner reports 25 setup paths and 25 hold paths to the DAC,
and two paths of each type for H/V. There are no ignored SDC assignments,
illegal clocks, or unconstrained inputs, outputs, or clocks. The reset and
synchronizer exceptions remain scoped as in ADR 058; the VGA outputs are not
excluded from analysis. Recovery and removal show no active paths with those
exceptions and provide no measured slack.

The full reports per corner, simulation logs, fit summaries, candidate
bitstreams, constraints, and hashes are kept in
`build/vga_output_timing_2026-11-13/`. `manifest.json` identifies the corrected
sources and the evidence. The original campaign bitstreams are preserved.

## Scope pending physical validation

The timing result depends on the ±0.5 ns budget and the Quartus I/O model
for Cyclone V and 3.3-V LVTTL. The external loads and board delays must be
confirmed. Programming these candidates and observing the video on the DE1-SoC
FPGA also remain pending; the clock and signal integrity at the DAC pins have
not been measured.

DAC table 6 requires high and low pulses of at least 2.85 ns for the
140 MHz grade. The nominal waveform meets that duration, but the Quartus pulse
width report captures the requirements of the FPGA device; it does not replace
physical check on the ADV7123. The grade of the installed component must be
confirmed for the frequency used.

The thesis's historical replicas and measurements retain their original scope.
This later adjustment does not validate them retroactively or update their
maximum frequency, resource, or performance figures.
