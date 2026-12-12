# Physical capture of the CoreMark CRC validation

The «physical CoreMark CRC evidence missing» failure does not indicate a JTAG
programmer fault. Frozen counters certify completion; older binaries could finish
even when the CRCs were incorrect.

It was found that `build/coremark/coremark.elf`, the 2000-iteration workload
used on the board, still lacked `coremark_validation`. The flow already prepared
the 1- and 10-iteration variants but omitted this physical variant. Previous
data is preserved without being promoted to results with a valid CRC.

## Preparation and execution

`make prepare-coremark`, the preflight, and the capturer incrementally prepare
the physical workload: 2000 iterations, `PERFORMANCE_RUN`, 2000 bytes of work
area, and `tohost=0x6000`. They check the CRC register and the ELF seeds. Before
replacing an obsolete ELF, they save it in `build/coremark/previous/<sha256>.elf`.
Smoke tests use the same variant, without accidentally creating another
configuration in their directory.

To resume the full campaign:

```sh
make full-campaign
```

Comparing the manifest with the rebuilt ELF invalidates replicas containing the
old binary: they are archived and recompiled. Suites and benchmarks whose
provenance still matches are reused. The RTL was not modified for this capture.

If the replicas already correspond to the corrected ELF and only CoreMark
remains to be measured:

```sh
make measure-hardware ARCH=single_cycle ELF=build/coremark/coremark.elf
make measure-hardware ARCH=pipeline ELF=build/coremark/coremark.elf
make validate-campaign
```

## Reading on the VGA console

1. Release reset with KEY[0] and wait for execution to finish and the counters
   to freeze.
2. Write down `CyclesToPass` and `InstrToPass`. Prefix `0x` to hexadecimal
   readings, especially if they contain only numeric digits.
3. Read **x5**, also called **t0**, in the register table. Do not read
   `Data Write`, which shows a signal from another part of the processor.
4. Enter the observed value when the capturer asks for it.

| Observed x5/t0 | Interpretation of the corrected port |
|---|---|
| `00000001` | The CRC functional checks finished successfully |
| `00000003` | The port detected a validation failure |
| No reading | Evidence pending; no CRC success is recorded |

`core_validation.c` compares the CRCs of lists, matrices, and states with the
known CoreMark tables. `main` returns 0 only if that register indicates success.
`start.S` transforms that return value into 1 or 3, keeps it in x5/t0, and
writes it to `tohost`. The final loop does not change x5. The status is read
after the counters confirm the end of the program. A 1 from an old binary
without this contract does not certify a CRC and is rejected.

This method captures **the result of the CRC checks**, through the physical exit
status. It does not capture the individual CRC words or validate CoreMark's
internal timer. Rates are still derived from cycles and clock; this evidence
does not claim official benchmark certification.

## Evidence and reports

Before programming, `check_mem_init.py` runs and compares the available compiled
memory images with the sources. IMEM match is required; if Quartus implements
DMEM in logic without exporting its image, that limitation remains in the log
and no DMEM reading is claimed. The capture records:

- Cycles, instructions, architecture, clock, `tohost` address, and x5/t0.
- Hashes of the RTL, ELF, and bitstream, and the retirement protocol.
- Archived ELF and bitstream, and the image-check log.
- A JSON observation identified by its hash in `results/hardware_evidence/`.

The `_v2` CSVs extend their schema while keeping earlier rows. The most recent
row of each architecture replaces the historical row only in the derived
report. The original historical CSV remains intact.

The generator re-checks hashes, ELF configuration, observed status, counters,
and correspondence with replicas. Evidence files are among the inputs to the
report manifest. An observation from another run or an isolated boolean flag
does not clear the pending validation.
