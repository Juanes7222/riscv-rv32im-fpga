# Reproducible data, tables, and figures

From the environment prepared with [the installation guide](../getting_started.md),
the Makefile targets allow repeating the campaign or reusing its measurements.

| Command | Use |
|---|---|
| `make thesis` | Synthesizes the five seeds per architecture, runs the tests and benchmarks, and exports the artifacts in diagnostic mode. |
| `make thesis-quick` | Repeats verification and benchmarks, reusing saved replicas. |
| `make full-campaign` | Adds CoreMark validation, capture on the DE1-SoC, and strict evidence checking. |
| `make report` | Runs the cocotb suites and exports artifacts with saved measurements. |
| `make report-quick` | Exports with available data, without synthesizing, simulating, or accessing the board. |
| `make check-artifacts` | Checks hashes and recomputes metrics from published CSVs. |

`make thesis FORCE=1` repeats synthesis, tests, and benchmarks even if there are
saved results. Board captures resume by seed. [Physical capture protocol](coremark_physical_crc.md)

The default output is `build/reports/latest/`. `thesis/tables/` holds tables ready
for `\input`. `thesis/figures/diagrams/` holds PGFPlots figures, their standalone
sources, and, if compilation is enabled, their PDFs. Tables use `booktabs`, `float`, `siunitx`, `graphicx`, and `xcolor`.
Figures use PGFPlots 1.18. The default compiler is `pdflatex` if available, or `pdflatex.exe` on WSL. It also uses `standalone`
and `lmodern` for standalone figures.

The CSVs under `results/` keep counters and derived metrics. `manifest.json`
records status, evidence issues, and hashes of inputs and outputs. The manuscript
text is written separately.

To export without installing LaTeX, choose a folder separate from the measurements.

```sh
make report-quick REPORT_FLAGS= REPORT_DIR=build/reports/mi-campaña
make check-artifacts REPORT_DIR=build/reports/mi-campaña
```

To use CSVs, replicas, and XML from another run, indicate their directories when
generating and checking the package.

```sh
.venv/bin/python3 scripts/generate_reports.py \
  --results-dir /path/measurements --verification-dir /path/cocotb \
  --output-dir build/reports/mis-datos

.venv/bin/python3 scripts/generate_reports.py --check \
  --results-dir /path/measurements --verification-dir /path/cocotb \
  --output-dir build/reports/mis-datos
```

## Data provenance

- Recent XMLs in `verification/cocotb/` take priority over archived XMLs. CoreMark
  smoke test results are saved separately in `results/coremark_smoke_<arch>.xml`.
- The `results/<arch>/replica_<seed>/` directories provide Fmax and resources
  from the same implementation. Timing speedup pairs seeds present in both
  architectures. Performance calculated at Fmax is a projection.
- `results/results_benchmarks.csv` provides cycles and retired instructions.
  The generator recomputes CPI and IPC from those integers. Failed benchmarks
  keep their counters and status in the package. Throughput and speedup use the
  valid runs.
- CoreMark uses the latest capture from `results/hardware_<arch>_coremark_v2.csv`.
  When that capture is missing, the historical row of `results/results_coremark.csv`
  is shown with its corresponding validation status.
  [CoreMark CRC capture and validation](coremark_physical_crc.md)
- Critical-path tables use the optional reports `results/timing_paths_<arch>.txt`
  and must cite the implementation each report corresponds to.

Generation verifies inputs, outputs, and the requested compilation in a
temporary directory. If a failure is detected at that stage, the previous package
is kept. A successful publication saves the previous version as
`latest.previous-*` when the default destination is used.

`make validate-campaign` requires complete and current evidence after physical
captures. Diagnostic mode allows exporting available measurements and reviewing
issues in `manifest.json`.

## Generator tests

```sh
make frequency-test
.venv/bin/python3 -m unittest verification.test_campaign_integrity verification.test_campaign_order
```
