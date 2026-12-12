# CoreMark preparation before measuring

The campaign variants are `coremark_iter1` and `coremark_iter10`, both with
`RUN_MODE=PERFORMANCE_RUN` and `TOTAL_DATA_SIZE=2000`. The `measure_benchmarks.py`
script compiles them incrementally before starting the selected simulations. The
`preflight` stage does the same preparation, to detect a problem before the
syntheses and long suites.

The existence of `build/coremark_iter*/coremark.elf` does not certify that the
program corresponds to the current port. Before simulating, check:

- The `coremark_validation` symbol and its 64-byte register.
- `tohost=0x6000`.
- The static block of 2000 bytes.
- The performance seeds and the requested iteration count.

These checks verify the binary's configuration. CRC correctness and comparison
against the Python model are checked during execution, as before. The `--from-csv`
mode retains its character of historical reading and does not recompile programs.

The physical 2000-iteration variant is prepared with `make prepare-coremark` and
also from preflight and the FPGA capturer. It uses the same ELF checks. Capture
of the physical CRC status is described in [CoreMark on FPGA](coremark_physical_crc.md).

## `missing CRC record` error

Older binaries could use `tohost=0x5000` and lack the CRC register. Their program
could still finish, but the validator returned `crc-fail` because it could not
certify its result. It was not evidence of a different computed CRC: the
validation register itself was missing.

With integrated preparation, a normal run rebuilds those binaries. To repeat
only the CoreMark cases:

```sh
.venv/bin/python3 scripts/measure_benchmarks.py \
  --only coremark_iter1 coremark_iter10
```

To check the cases that prevent the regression:

```sh
.venv/bin/python3 -m unittest verification/test_benchmark_preparation.py
```

## Simulation images and logs

Validation passes Icarus the images generated for that ELF and the same depths
with which they were built. Thus, the boot does not accidentally use a general
4096-word image in a 16384-word simulated memory. The converter runs with the
active Python interpreter, including virtual-environment dependencies.

When running the measurer directly, frequency is taken first from
`results/results_fmax.csv`, which summarizes campaign replicas. The historical
`results_synthesis.csv` file is used only as an alternative if the former is
missing. The campaign can also pass `--fmax-csv` explicitly.

Each run keeps the full log next to its CSVs, XML, and JSON evidence:
`results/benchmark_<programa>_<arquitectura>.log`. Simulator warnings must be
interpreted together with the test result: warnings about partial support for
`unique case` are not equivalent to the `missing CRC record` failure.
