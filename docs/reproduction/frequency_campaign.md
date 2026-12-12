# Complementary frequency campaign

The campaign characterizes the highest point with timing closure and functional validation by program, architecture, and seed. The experimental unit is a fresh Quartus implementation for one clock point. Adjusting the PLL re-runs the Fitter, so the result is limited to the recorded grid and flow. The original physical measurements at 40 and 50 MHz retain their own provenance.

## Full campaign

From Bash or WSL, with the DE1-SoC and VGA available when readings are required:

```bash
make frequency-plan FREQUENCY_ID=mi-campana
make frequency-run FREQUENCY_ID=mi-campana
```

`frequency-plan` is read-only. It audits the available combinations in the
indicated campaign, compares current inputs with archived ones, shows the
combinations and boots still pending, and estimates concurrency. The installed
version is validated at startup. Planning and tests can be run with Quartus and
the board disconnected.

`frequency-run` initializes or resumes the campaign indicated by `FREQUENCY_ID`.
It freezes the inputs of the 50 combinations, incorporates verifiable candidates
and boots from `FREQUENCY_REUSE_FROM` when indicated, and preserves the
provenance of each artifact. The version required for this reuse is
Quartus Prime Lite 25.1std.0 build 1129 with four Fitter threads. If the
grid, input fingerprints, or version differ, it reports incompatibility
before combining results. The protocol requires 100 valid boots for
50 configurations and 25 pairs.

| Operation | Command |
|---|---|
| Start or resume | `make frequency-run` |
| Run unattended or without a board | `make frequency-run FREQUENCY_BOARD=0` |
| Limit concurrency | `make frequency-run FREQUENCY_FULL_JOBS=2` |
| Follow progress in another terminal | `make frequency-progress FREQUENCY_ID=mi-campana FREQUENCY_FOLLOW=1` |
| Request an orderly pause | `make frequency-pause FREQUENCY_ID=mi-campana` |
| Audit timing and functionality | `make frequency-status FREQUENCY_ID=mi-campana` |
| Run only the eligible physical validation | `make frequency-observe-all FREQUENCY_ID=mi-campana` |
| Export candidate data | `make frequency-report FREQUENCY_ID=mi-campana` |
| Regenerate the academic package | `make frequency-export` |
| Verify package and evidence | `make frequency-verify` |

The terminal shows preparation, reuse, and the start and result of each
candidate. While jobs are active, it shows the frequency, elapsed time, stage,
and the last line of the tool log every 20 seconds. During a physical capture,
candidate output remains in the session file so the prompts stay visible.
Check progress from another terminal. With FREQUENCY_FOLLOW=1 it updates every
20 seconds and Ctrl+C closes only that query.

In an interactive terminal with JTAG available, the flow presents a candidate
once all higher points have been resolved. It identifies the program,
architecture, seed, frequency, and pending boot. Put the board in RUN, hold
KEY[0], and confirm the prompt in the terminal. Release KEY[0] after Quartus
confirms and follow the VGA reading procedure. The other combinations keep
compiling while waiting for operator intervention. The persistent build log
is under `sessions/` and the operator receives one prompt at a time. If the
cable does not appear at startup or the input is not interactive, the timing
work that can be done is completed and boots are deferred. Run
`make frequency-run` again when the board and operator are available.

`frequency-pause` signals the running flow from another terminal. Active jobs
have 90 seconds to finish and seal their evidence. When that deadline expires,
pending tools are stopped and attempts are kept with status `interrupted`.
If the operator is at a prompt to program, they can press Enter to exit that
wait after requesting the pause. If they have already released the reset, they
can finish the current reading. Ctrl+C in the integrated flow interrupts the
capture and applies the same deadline to active jobs. A boot without sealed
evidence is rescheduled on resume.

A tool log with no growth for 900 seconds is marked as `tool_timeout`. These
states are infrastructure errors that leave the point pending. On resume, the
Fitter restoration point is used if it exists and its fingerprints are
preserved. A sealed timing violation is kept as evidence. The limits are
adjusted with `FREQUENCY_PAUSE_GRACE_SECONDS` and
`FREQUENCY_TOOL_IDLE_SECONDS`. Windows process shutdown and partial export can
add time to the pause deadline.


Automatic concurrency reserves one logical processor for interaction, uses the
available memory in Linux/WSL as an approximation, and limits the plan to three
processes. If available memory is unknown it starts with one.
`FREQUENCY_FULL_JOBS` allows adjusting this without affecting artifact
identity. Changing the four Fitter threads can alter routing and prevents
reuse of seed 1. Each build writes to its own project. Reserve space for all
candidates produced and monitor the unit with the plan. A run on Linux/WSL and
a native Windows run in parallel fall outside the publication protocol and
JTAG locking.

Seed 1 recorded medians of 250 s for Quartus, 7,7 s for nominal TimeQuest
and 85 s for the VGA sweep after passing nominal analysis. The flow records
operator and board time separately for new boots. `sessions/*.json` records
elapsed time and wait per candidate. `data/results.json` includes accumulated
times per stage, whose sum can exceed wall-clock time when jobs run
concurrently. The overall flow performance improvement will be measurable once
the pending seeds are run. Per-executable builds are preserved. Updating the
MIFs of an adjusted SOF would require demonstrating, separately, the
equivalence of the artifacts and of the experimental unit.

## Academic export

```bash
make frequency-export FREQUENCY_ID=mi-campana
make frequency-verify FREQUENCY_ID=mi-campana
make frequency-export FREQUENCY_ID=mi-campana FREQUENCY_LATEX=pdflatex.exe
```

`frequency-run` exports the state reached at the end of the session. The
`academic/` directory holds the consolidated set with its SHA-256 manifest,
CSVs of observations, candidates and pairs, LaTeX and PGFPlots sources, and
`preview.tex`. It can be copied to another machine and validated with
`make frequency-verify FREQUENCY_PORTABLE=1 FREQUENCY_OUTPUT=/ruta/del/paquete`.
Without the portable option, the campaign's original evidence is also checked.
To compile with TeX Live, use `FREQUENCY_LATEX=pdflatex`. With MiKTeX on WSL,
the export directory must be on a path visible from Windows. The export keeps
the sources and the log if LaTeX fails.

Incorporate the tables and figures with the commands `\input{tables/...}` and
`\input{figures/...}`. Tables use `booktabs` and, for long appendices,
`longtable`. Figures use PGFPlots 1.18. The comparisons explicitly identify
the original physical speedups, the historical projections to constrained
Fmax, and the speedups relative to the newly validated frequencies. Results
from a single seed cover 5 of the 25 pairs. The manifest records campaign
coverage.

The `*_filas.tex` sources contain rows to insert into manuscript tables.
`aceleracion_estadisticos_filas.tex` presents the mean, the sample standard
deviation, the extremes, and the difference between the mean and the deviation.
To verify an export predating the format change, first regenerate the package
with `make frequency-export` from its measurements.

## Inputs and clock

GNU Make, Bash, Python 3.10 or later with the `requirements.txt` dependencies,
Git, and Quartus Prime with Cyclone V support for `5CSEMA5F31C6` are required.
The pilot uses Quartus Prime Lite 25.1std.0 build 1129. On WSL, keep the
repository on a drive visible from Windows and the Quartus tools on PATH. To
indicate other paths, define `VENV_PY`, `QUARTUS_SH`, `QUARTUS_STA`,
`QUARTUS_PGM`, or `JTAGCONFIG` when invoking Make.

`make frequency-init` creates an independent workspace and freezes the RTL,
constraints, pinout, and build inputs. It obtains the ELF, IMEM, DMEM, and
console template from the historical files of the combination and checks their
SHA-256 against the original manifest. It preserves the functional reference
and the fingerprint of the historical SOF. Each candidate builds a local
project from these inputs. The procedure recompiles per ELF and keeps
`tohost=0x6000` for CoreMark and `0x708` for the synthetic ones. Physical
depths remain 4096 and 1024 words.

The reference of both designs is 50 MHz. The single-cycle design uses the
existing CPU PLL and the pipelined design enables a CPU PLL for this campaign,
including the 50 MHz point. The pipelined design keeps the direct clock when
built with the historical flow. VGA takes its clock from its own PLL, referenced
to the 50 MHz input. The CPU PLL output is requested with zero phase and a
50 % duty cycle. Reset is asserted asynchronously and released in the local
domain when the PLL is locked. The single-cycle design preserves transfers
between memory clock edges.

The initial grid uses the integers 40 to 49 MHz for the single-cycle design and
50 to 63 MHz for the pipelined one. For an integer target (q), the highest
achievable ratio with integer counters and an even output divisor in the
interval ((q-1,q]) MHz is chosen. The PFD is bounded to 5–50 MHz and the VCO to
600–1600 MHz according to the device and the available reference. The
mathematical search offers a ratio for each point of the initial grid. Quartus
selects the physical counters and the VCO postdivisor. The manifest records the
requested ratio and the adjusted chain reported by TimeQuest. The ratio,
period, rising edge, and falling edge are checked with a rounding tolerance of
2 ps for the waveform. If the fit produces a different ratio, the point is left
undetermined and requires diagnosis. The frequency used in the calculations
comes from the adjusted chain. An external measurement of the oscillator would
be an additional variable. [Cyclone V Device Datasheet, table 31](https://www.intel.com/programmable/technical-pdfs/683801.pdf)

## Compilation and selection

From the repository root, with the dependencies in `.venv`:

```bash
make frequency-test
make frequency-init FREQUENCY_ID=mi-piloto
make frequency-search FREQUENCY_ID=mi-piloto FREQUENCY_JOBS=3
make frequency-status FREQUENCY_ID=mi-piloto
make frequency-report FREQUENCY_ID=mi-piloto
```

The pilot is initialized with `make frequency-init FREQUENCY_ID=mi-piloto`, the
identifier used in these examples. To continue it, run
`make frequency-search FREQUENCY_ID=mi-piloto`. The same command is repeated
after an interruption. `FREQUENCY_ARGS="--reuse-from ID"` allows keeping builds
from another campaign if the candidate, version, threads, synthesis input
fingerprints, and constraints match. Reports and the SOF are checked again and
the source manifest is preserved.

The search goes from highest to lowest and keeps the seed fixed. The scheduler
prioritizes independent combinations and moves on to those that have received
fewer builds in the session. Each combination of architecture, program, and
seed keeps at most one active candidate. Independent combinations run in
parallel. When a point is confirmed, lower ones wait until a verified
functional failure exists. Infrastructure errors remain unresolved and can be
retried on resume. A failure confirmed on the board allows `make frequency-search`
to continue downward. `FREQUENCY_JOBS` controls the number of simultaneous
projects and can be changed on resume. `FREQUENCY_THREADS` sets Quartus threads
per project at initialization. On a machine with 12 logical processors,
`FREQUENCY_JOBS=2` reserves capacity and `FREQUENCY_JOBS=3` allows using the
12 threads with the default of four threads per project. The number of active
jobs stays within the configured limit at all stages. Preparation, Quartus,
adjusted-base fingerprints, TimeQuest, VGA sweep, memory verification, and
sealing times are recorded separately. These values appear in the search log
and in `reports/candidates.csv`. The profile in `reports/report.json` aggregates
times by phase for new candidates. The sum of job times can exceed the campaign
wall-clock time because they run in parallel.

A candidate with intact evidence is reused on resume. Each attempt is kept in
its own directory. If the build finished and its adjusted base retains the
recorded fingerprints, recovery re-runs TimeQuest on the existing SOF and
preserves prior analyses. A run error, missing evidence, or clock discrepancy
leaves the point pending resolution and blocks confirmation of any lower
maximum. If it passes the upper bound, it is reported that the grid limit was
reached.

The SDC preserves the input clock, derived clocks, device uncertainty, reset
and synchronizer exceptions, the 10 ns maximum of the capture bus, and DAC
budgets. TimeQuest analyzes the slow and fast models at 0 and 85 °C, at
1100 mV. Non-negative setup, hold, pulse width, recovery, and removal slacks
are required when applicable paths exist, along with the 25 DAC endpoints,
both monitor synchronization links, and the CPU–VGA bus. Transfer and
metastability reports are kept together with endpoint coverage and review of
ignored exceptions. The transfer report lists both half-cycle directions in
the single-cycle design. Fmax and constrained Fmax of the CPU clock are kept
for each model that publishes them. Slacks and coverage decide acceptance.

Candidates that pass nominal analysis also go through the historical 120-case
VGA sweep. The ±0,5 ns budget must be met for the project's load models and
10/10 pF. The load change is verified to alter the model and the full sweep is
preserved. If nominal analysis already finds a violation, that candidate is
discarded and the sweep is skipped. Finally, compiled memory images are
compared using `check_mem_init.py`.

## Execution on the DE1-SoC

```bash
make frequency-jtag
make frequency-select ARCH=single_cycle
make frequency-program ARCH=single_cycle
```

`frequency-select` prints frequency, path, and SHA-256. `frequency-program`
verifies and immediately downloads the selected SOF to the FPGA using JTAG.
It shows Quartus output as it progresses and saves `program.log` in the
candidate's `programming/` directory. Success requires Quartus to confirm
`Configuration succeeded`. For the pipelined design, use `ARCH=pipeline`. The
defaults are `FREQUENCY_CABLE=DE-SoC` and `FREQUENCY_DEVICE=2`. If the chain
differs, use the values indicated by `make frequency-jtag`.

Use `frequency-observe` once per architecture. Complete the missing boots
until there are two valid observations. Each boot re-downloads the SOF and
saves its own log under `boots/`. If you interrupt the command, boots already
recorded are reused when you repeat it.

1. Connect VGA and put the board in RUN. Hold KEY[0] **before running**
   `make frequency-observe ARCH=single_cycle`. Hold KEY[0] until Quartus
   confirms configuration. The download initializes the memories.
2. Once programming is finished, release KEY[0] once and confirm in the
   terminal that it was held during the download. Leave STEP and LOAD untouched.
   Wait for VGA to stabilize and confirm `HALTED=1`.
3. Read `CyclesToPass`, `InstrToPass`, and the exit status in the register table.
   For CoreMark read x5/t0. For the synthetic programs read x10/a0, which holds
   the value written to `tohost`. Prefix `0x` to hexadecimal readings, even when
   they contain only digits. Exit status 1 and the exact counters are required
   for acceptance. See [the CoreMark protocol](coremark_physical_crc.md).
4. If a boot is missing, the terminal asks you to hold KEY[0] again and press
   Enter to program the next one. Once the single-cycle design is complete, run
   `make frequency-observe ARCH=pipeline`. Use `FREQUENCY_CAPTURE=RUTA` to
   archive a photo. If you record several photos in one session, update the
   file with the capture of the current boot before finishing entering its
   readings. A functional failure requires two matching readings, reviewed and
   accompanied by captures.
5. Run `make frequency-report` to validate the readings from both boots and
   update the report. Use `make frequency-status` to see the partial status.

For CoreMark seed 1, 627612883 cycles are expected in the single-cycle design
(`0x25689cd3`), 802319745 in the pipelined one (`0x2fd26d81`), and 627612849
retired instructions in both (`0x25689cb1`). Waiting and transcription require
an operator with physical access to the VGA console. Programming, evidence
validation, and report generation are automated.

## Results and extension

`results/frequency_campaign/<id>/` contains the campaign manifest, status,
frozen inputs, projects, and reports. Each candidate keeps its attempts under
`c/<programa>/<arquitectura>/s<semilla>/<MHz>/a<N>/`. The attempt manifest
records inputs, version, PLL ratios, SOF and SHA-256, timing closure, and
decision reason. Boots are recorded under `boots/`. `reports/candidates.csv`
shows both nominal clocks where adjusted evidence exists, Fmax, slacks, and
physical status. `reports/report.json` shows only metrics obtained from
selected candidates and verified physical observations. The results of this
campaign are stored outside the historical paths.

The report computes CPI, IPC, nominal time (C/f), and instructions per second.
It pairs times by program and seed with the same ELF, computes (S=T_m/T_s),
(K=C_s/C_m), and (F=f_s/f_m), and summarizes speedups and frequency dispersion
across seeds. It considers a tie (|S-1|\le 10^{-9}). The descriptive rule
requires (\bar S-s>1) in at least three workloads, with all 25 pairs available.
Partial tables do not issue a conclusion for the hypothesis.

To extend the pilot to the five workloads with seed 1:

```bash
make frequency-init FREQUENCY_ID=mi-campana FREQUENCY_PROGRAMS="coremark raw_stress load_use_stress branch_stress m_ext_stress"
make frequency-search FREQUENCY_ID=mi-campana FREQUENCY_REUSE_FROM=mi-piloto
make frequency-progress FREQUENCY_ID=mi-campana
make frequency-status FREQUENCY_ID=mi-campana
make frequency-observe-all FREQUENCY_ID=mi-campana
make frequency-report FREQUENCY_ID=mi-campana
```

`frequency-progress` reads the manifests and allows querying the search without
repeating integrity checks. For an audited status, use `frequency-status`. The
search preserves reused candidates and audited boots from the pilot if inputs,
version, frequencies, and SOF match. Original manifests and readings are
archived along with the imported evidence. The `frequency-observe-all` target
skips combinations already validated and those that still require timing
search. It asks to prepare KEY[0] before programming each combination and can be
resumed by repeating the command. Each board run still requires an operator for
the reset and the readings.

To program or capture a single combination use `ARCH`, `PROGRAM`, and, if
applicable, `FREQUENCY_SEED`. Extending to seeds 2–5 requires another manifest
and a separate authorized run.

## Comparison with the original physical campaign

The figures were verified by taking the last accepted observation per program,
architecture, and seed, linking each row to its replica manifest and the
slow-model Fmax table at 85 °C. Each CoreMark CSV contains a recapture that
shares a seed with another row. This yields 25 implementations per architecture
and 25 pairs in total.

| Architecture | Minimum constrained Fmax | Mean | Maximum | CoreMark seed 1 |
|---|---:|---:|---:|---:|
| Single-cycle | 43,60 | 45,3348 | 47,47 | 45,03 |
| Pipelined | 55,62 | 59,7468 | 61,81 | 59,82 |

| Workload | Pipelined/single-cycle cycles | Original nominal speedup | Historical projection to Fmax |
|---|---:|---:|---:|
| raw_stress | 1,1271 | 1,1091 | 1,1700 |
| load_use_stress | 1,8899 | 0,6614 | 0,6978 |
| branch_stress | 1,5001 | 0,8333 | 0,8791 |
| m_ext_stress | 1,0281 | 1,2159 | 1,2827 |
| coremark | 1,2784 | 0,9778 | 1,0307 |

The historical CSVs keep the original nominal clock of 40 and 50 MHz. To
regenerate their strict report, the historical revision corresponding to the
original fingerprints must be used, since the strict report checks the match
with the RTL of the checkout.
