# Status of the corrected revision

The functional fix is documented in
[ADR 061](decisions/061_precise_synchronous_exceptions.md). 268 tests passed
with no failures or skipped cases, including the 60 programs of
`riscv-tests` on each architecture. The shared exception unit
and the retention of CSR result consumers resolve the cases
previously recorded as expected failures. The scope remains limited to
the conditions executed and the implemented machine-mode environment.

Five builds per architecture were completed to characterize the
corrected RTL, with CoreMark of 2000 iterations as the memory image.
All ten passed the nominal timing analysis. The six simulation programs
per architecture were regenerated and passed, with
comparison of registers, memory, and instructions against the model.

Physical readings from previous revisions do not validate these sources.
The pending physical campaign must run five builds of the same
RTL with different seeds per program and architecture, in accordance with
the proposal. A total of 50 observations is required.

The plan can be generated without accessing the board.

```sh
.venv/bin/python3 scripts/measure_replica_campaign.py
```

The physical session requires the board powered on and a person reading
the VGA console. The RISC-V toolchain, Quartus, and the project environment
must be on `PATH`.

```sh
.venv/bin/python3 scripts/measure_replica_campaign.py --capture
```

Each seed is compiled, verified, and programmed before being read.
The `HALTED` status, the counters, and the CoreMark CRC output status
are recorded. For hexadecimal values, `0x` must be used when
entering them. Observations are linked to the executable, the
bitstream, the seed, and the memory and timing reports.
Incomplete builds are archived before being regenerated.

The completeness check does not access the board.

```sh
.venv/bin/python3 scripts/measure_replica_campaign.py --check
```

The strict report generator uses that same check. It does not accept
five readings from a single seed as a substitute for five builds.
The helper `measure_physical_repetitions.py` studies restarts of the same
bitstream and serves a different purpose.

Once the physical campaign is complete, its results must be consolidated
by program and seed and the comparison in the manuscript updated. The
maximum-frequency projections and the physical timings must remain
identifiable separately.
