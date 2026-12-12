# Review of results and compliance with the final document

Date: 2026-11-12. Governing document: `../ProyectoGrado/main.tex`, its chapters
and `../ProyectoGrado/out_dir/main.pdf`, of 183 pages. Priority is given to the
scope of the final version, especially objectives and §3.8 of protocol review;
the broader protocol of the thesis proposal is not required retrospectively.

## Assessment

The implementation and the campaign provide sufficient evidence to support a
bounded experimental comparison. The inconsistent instruction reading was
resolved with a new physical capture on November 12. The deliverable is not yet
closed: the document shows earlier data and the timing closure under the
physical clocks has not yet been demonstrated. Visual evidence of the teaching
use is also missing, as is synchronizing the copy of the code distributed with
the thesis.

That the pipeline does not outperform the single-cycle design in CoreMark at
40/50 MHz does not constitute a failure to meet the objective of determining
the effect of pipelining. The result may be negative or depend on the workload.
There is no need to redesign the processor to force a pipeline win.

This review does not change RTL, scripts, or the original measurements. The
author's new capture was added to the history and confirms the consistency of
retirement.

## 1. Evidence already improved and usable

- The XML files and the report retain 250 runs with no unexpected failures:
  162 for single-cycle and 88 for pipeline. These are not equivalent to 250
  independent ISA compliance tests: they include the expected wrapper failures.
- The twelve benchmark cases in simulation have a `pass` result, valid
  differential evidence, and comparison of the 32 registers and 32768 bytes of
  DMEM. The CoreMark CRCs for 1 and 10 iterations are also recorded.
- The ten current replicas include `manifest.json`, `timing.rpt`,
  `fit.summary`, `compile.log`, bitstream, and `inputs.tar.gz`. They share the
  RTL fingerprint and the corrected 2000-iteration physical ELF, hash
  `1d99dfc60cdf9da2b89ede209f472cc66103f58ef476919381505086a308c481`.
- The four synthetic benchmarks measured on each architecture match their
  simulation references exactly in cycles and instructions and use the same
  corresponding ELF. These are eight usable physical matches.
- CoreMark records `x5/t0=1` on both architectures with the method
  `crc-gated-t0-v1`, a JSON observation, and hashes of the program, bitstream,
  and IMEM verification log. It is evidence of the CRC check results; it is not
  a capture of the individual CRC words nor CoreMark certification.
- The bitstreams of those two observations match replica 5 of each
  architecture. No documented physical run was found for each of the other
  four replicas; this must be stated as the scope of the campaign, without
  turning five syntheses into five physical measurements.
- `scripts/generate_reports.py --check` passed its 16 checks. The current
  `evidence_issues` function returned an empty list. This verifies the
  implemented rules and package integrity, but it did not detect the
  transcription inconsistency documented in the next section.

## 2. Resolved: single-cycle CoreMark instructions

Update after the initial review: the capture from
`2026-11-12T12:45:14.321935+00:00`, kept in row 4 of the single-cycle CSV,
records `CyclesToPass=0x25689CD3`, `InstrToPass=0x25689CB1`, and `x5/t0=1`.
Its observation and archived provenance were verified. The current values are:

| Confirmed data | Single-cycle | Pipeline |
|---|---:|---:|
| Cycles | 627612883 | 802319745 |
| Instructions | 627612849 | 627612849 |
| Calculated CPI | 1.0000000542 | 1.2783673028 |
| Observed CRC status | 1 | 1 |

The two instruction counts match. In single-cycle there are 34 additional
cycles relative to retirement; no CPI of 15.9448 is recorded in the new
capture. The previous row remains as background and its JSON is not modified.
The new reading removes this experimental blocker; it is still advisable to
add to the capture tool the consistency check that would have detected the
earlier value before publication.

`make validate-campaign` was run after this capture. The package was
regenerated in the `checked` state, with both instruction counts equal and
all 16 table and figure checks passing. This does not by itself update the
`ProyectoGrado` document nor replace the pending timing analysis.

### Original finding and traceability

Source: `results/hardware_single_cycle_coremark_v2.csv:3` and its JSON observation.

| Recorded data | Single-cycle | Pipeline |
|---|---:|---:|
| Iterations | 2000 | 2000 |
| Cycles | 627612883 | 802319745 |
| Instructions | 39361713 | 627612849 |
| CPI | 15.9448 | 1.2784 |
| ELF | Same hash | Same hash |
| CRC check result | Observed success | Observed success |

The single-cycle reading is not consistent with execution of the same workload
and a homogeneous retirement window. Moreover, its cycles minus 34 give 627612849,
the count recorded by the pipeline. The hexadecimal comparison is suggestive:

- Previous record: `0x02589CB1` = 39361713.
- Value consistent with the other two data: `0x25689CB1` = 627612849.

The omission of a `6` digit is a transcription hypothesis, not a proven cause.
The number must not be replaced automatically, nor the sealed JSON edited to
make it match. The author indicated that the original reading was not retained
and repeated the measurement, keeping both rows.

Existing command to recapture only that workload:

```sh
make measure-hardware ARCH=single_cycle ELF=build/coremark/coremark.elf FORCE=1
```

`FORCE=1` is necessary because the previous record was listed as approved and
could be reused by the cache. It is advisable to keep a photo of the counters
and x5/t0 and enter the values with the `0x` prefix.

The generator's limitation is located in
`scripts/coremark_hardware.py:86`: it requires positive counters and checks
hashes and the observation, but does not compare instruction consistency across
architectures for the same ELF/protocol. The erroneous value therefore appears
as approved in the previous version of `build/reports/latest/report.md:40`.

Necessary workflow improvement: separate functional CRC success from acceptance
of the performance measurement, and reject unjustified retirement differences
between architectures for the same workload. A consistent copy of the same
error in the CSV and JSON does not constitute an independent check.

## 3. Current numerical results

Sources: CSV files from the package `build/reports/latest/results/`,
reconstructed from the reports of the five replicas and the original counters.

| Indicator | Single-cycle | Pipeline |
|---|---:|---:|
| Mean maximum frequency | 48.244 MHz | 63.886 MHz |
| Sample frequency deviation | 1.3958 MHz | 0.7374 MHz |
| Frequency CV | 2.893 % | 1.154 % |
| Mean ALMs | 3833.4 | 4511.4 |
| Mean registers | 4140.4 | 5144.6 |
| RAM blocks | 60 | 60 |
| DSP | 10 | 10 |
| Physical CPU clock | 40 MHz | 50 MHz |
| CoreMark time from recorded cycles | 15.690322 s | 16.046395 s |

The pipeline has 32.42 % higher mean maximum frequency, 17.69 % more ALMs, and
24.25 % more registers. The CoreMark speedup at the physical clocks is
0.977810: approximately 2.22 % fewer iterations per second. This calculation
uses cycles/clock and does not depend on the instruction count initially
questioned and now confirmed by the new capture. Manual readings must retain
their supporting evidence.

The paired projections at maximum frequency show:

| Program | Mean speedup | Interpretation |
|---|---:|---|
| RAW | 1.1760 | Pipeline advantage |
| M extension | 1.2893 | Pipeline advantage |
| Branches | 0.8836 | Pipeline penalty |
| Load-use | 0.7013 | Pipeline penalty |
| CoreMark, 1 iteration | 1.0402 ± 0.0422 | Close to parity |
| CoreMark, 10 iterations | 1.0372 ± 0.0421 | Close to parity |

These are projections from synthesis and simulation cycles, not physical runs
at maximum frequency. They do not contradict the slight physical disadvantage
at 40/50 MHz. For both CoreMark cases the mean minus deviation does not exceed
one; that descriptive rule does not establish a robust improvement and is not a
confidence interval. These scenarios should not be mixed into a single
conclusion.

## 4. The final document does not yet represent this campaign

The inspected PDF is from November 9; the new physical campaign has records
from the 12th. The sources for results and conclusions also retain the November
9 revision. Generating `build/reports/latest` does not automatically modify
`ProyectoGrado`.

Priority locations relative to `../ProyectoGrado/`:

| File and location | Current problem | Action |
|---|---|---|
| `chapters/06_results.tex:183` | Frequencies and means from the previous campaign | Replace table, figure, and analysis from the chosen campaign |
| `chapters/06_results.tex:317` | Historical resource counts | Update means, dispersions, and percentages |
| `chapters/06_results.tex:330` | Figure 6.2 and caption with 16.66 % and 21.56 % | Keep the layout and update data and caption |
| `chapters/06_results.tex:428` | Cycles and instructions from earlier benchmarks | Incorporate the current counters and protocol |
| `chapters/06_results.tex:598` | Earlier physical CoreMark | Replace with the already-confirmed single-cycle capture and the pipeline one |
| `chapters/06_results.tex:932` | Explains that the pipeline excludes legitimate NOPs | Update for the corrected validity bits and retirement boundary |
| `chapters/07_conclusions.tex:9` | 49.10/62.15 MHz and 3857.2/4499.8 ALMs | Rewrite conclusions from the current results |
| `chapters/07_conclusions.tex:21` | Physical CRC still pending as a historical limitation | Describe the new physical method and its limits, after correcting the capture |
| `chapters/07_conclusions.tex:27` | Four single-cycle differential tests as original evidence | Separate the history from the twelve current cases with state comparison |
| `chapters/03_methodology.tex:571` | Original reports still pending | Explain which are historical and which already exist in the new campaign |
| `chapters/03_methodology.tex:685` | Adaptations and evidence scope | Fix the effective protocol and link the final campaign with its hashes |

The conclusions chapter is already included and the test figures 250, 162,
and 88 are up to date: these points from the previous audit are no longer
pending. The abstract describes the project but does not present its main
quantitative results; completing it would improve the final version.

Figure 6.2 was reviewed visually on physical page 152 of the PDF, numbered
134. The side bars and top labels have margins and do not show the overlap
reported earlier. The remaining problem is the numerical campaign shown, not
redoing the bar layout.

## 5. Timing: comparison and physical closure are different checks

The current SDCs constrain the input clock to 10 ns. In single-cycle replica 1
the report derives 80 MHz for the CPU and 148.5 MHz for VGA under that
constraint, although 40 and 74.25 MHz are used physically. The pipeline is
analyzed with a 100 MHz input although it operates at 50 MHz.

The reports retain negative setup slack under that aggressive target;
for example, replica 1: -7.827 ns in the single-cycle CPU and -5.644 ns in the
pipeline. That does not demonstrate a failure at 40/50 MHz. Nor does it by itself
establish timing closure at the physical clocks. The report itself, in the Fmax
summary note, warns that this figure ignores transfers between different clocks.

The worst multicorner hold slacks of the ten inspected replicas are positive.
Unconstrained ports and timing exceptions between CPU and VGA are still present.
For example, the single-cycle replica 1 report lists 7 inputs and 80 outputs
without constraints. Not all of these ports are necessarily critical; they
must be classified according to their use, not hidden.

Closure action: analyze the corresponding implementations with the 20 ns
physical input clock, retain setup/hold and classification of unconstrained
paths, and justify the CPU/VGA crossings. This can be done as an analysis of
the existing implementation; it does not follow that the ten syntheses must be
redone solely to change the check constraint.

The SDC `set_false_path` excludes paths from analysis, but it does not
demonstrate that a multibit VGA capture is coherent. The thesis must explain
the stable capture of counters and the mechanisms used for teaching states.

## 6. Matrix against the objectives of the final document

Source: `chapters/01_introduction.tex:62` and following.

| Objective | Assessment | Closure needed |
|---|---|---|
| Implement both RV32IM microarchitectures and resolve hazards | Implementation supported by RTL, synthesis, and tests | Fix the revision that accompanies the document |
| Verify with riscv-tests and cocotb | Broad evidence, expanded with differential comparison | Keep scope and expected failures explicit; avoid confusing wrapper approval with exhaustive compliance |
| Develop teaching visualization on DE1-SoC | Module implemented and used to read physical results | Add captures of the step-by-step progress and a hazard example in step mode, linked to program and bitstream |
| Compare Fmax, CPI, throughput, and resources | Numerical campaign available, retirement confirmed, and traceability improved | Document timing closure and update chapter 6 |
| General objective: determine the improvement and its cost | The evidence allows an answer that depends on workload and clock | Rewrite conclusions with the final campaign and distinguish measurement from projection |

A user study of the teaching module is not required because the objective is
to develop it, not to experimentally demonstrate a pedagogical improvement. A
documented demonstration is sufficient to support that deliverable.

Chapter 5 distinguishes 37 RV32I tests and 8 M tests per architecture, in
addition to the machine-mode limitations. The 7/8 discrepancies in `rv32mi`
should not be turned into a new privileged-certification requirement outside
the scope; a clear matrix between instructions, tests, and limitations must
be maintained to support the use of "complete RV32IM" in the objective.

## 7. Reproducibility and delivery improvements

The copy `ProyectoGrado/rv32im-pipeline-de1soc` is still at revision
`e53e7bdc8b3443b4145a3dcd00a6e386ecfa5a3e`, while the reviewed repository is at
`ef8b61105bc841cbc5efffc63cb7715e32a25e7f`. The included copy retains 52.920 MHz
and 11400 ALMs for single-cycle in `results_statistics.csv`; it does not represent
the campaign in the current report or the figures in the text. Before delivery,
it must be synchronized and pinned to the correct revision, preserving local work.

Only the institutional logo was found as a raster image in the document's
figures folder. No photographs of the console or of step mode were found in
the inspected paths. This does not prove they do not exist outside the
repositories: they should be added if already available.

The LaTeX log shows no pending bibliography references or labels in the
performed search, but it retains content-overflow warnings, some over 80 points,
and a bibliography warning for the `standard` type. Tables/listings should be
reviewed visually and the PDF editing completed.

## Minimum closure order

1. **Completed:** repeat single-cycle CoreMark and record a new row with
   consistent retirement, keeping the previous row and its sealed files.
2. Add retirement consistency checks to the capture tool/generator.
3. Archive the timing analysis of the bitstreams with physical clocks and
   justify the relevant exceptions and crossings.
4. Replace the document's data, figures, interpretation, and conclusions with
   the same final campaign, and rebuild the PDF.
5. Add the teaching evidence and pin the copy of the repository that is
   distributed with the thesis.

After these steps, the work can defend the conclusion that pipelining
increases maximum frequency and resource cost, without a uniform improvement
in execution time. A new architecture or winning at CoreMark is not required
for that conclusion to meet the experimental objective.
