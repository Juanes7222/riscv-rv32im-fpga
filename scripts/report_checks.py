"""Check that the published CSV data, LaTeX tables and figures agree."""

import csv
import math
import re
from pathlib import Path

from report_data import (
    ARCHES, ARCH_LABELS, RESOURCE_LABELS, RESOURCE_PATTERNS, benchmark_metrics,
    benchmark_summary_rows, efficiency_table, fmt, replica_stats,
)
from report_latex import replica_frequency_rows, tex_escape, verification_table_rows


def read_verification_csv(path: Path) -> list:
    """Rows of results/results_verification.csv as integer counts."""
    with path.open(newline="") as fp:
        return [
            {
                "suite": row["suite"],
                "arch": row["arch"],
                "passed": int(row["passed"]),
                "failed": int(row["failed"]),
                "errors": int(row.get("errors") or 0),
                "total": int(row["total"]),
            }
            for row in csv.DictReader(fp)
        ]



def _latex_count(cell: str):
    """Integer of a generated table cell: 0, 12, \\textcolor{red}{3} or dash."""
    if cell == r"\textemdash":
        return None
    match = re.search(r"\d+", cell)
    return int(match.group()) if match else None


def parse_tex_rows(path: Path) -> list:
    """Rows of a generated table as cell lists; header and rules skipped."""
    rows = []
    inside = False
    for line in path.read_text().splitlines():
        stripped = line.strip()
        if stripped == r"\midrule":
            inside = True
            continue
        if stripped == r"\bottomrule":
            break
        if not inside or not stripped.endswith(r"\\"):
            continue
        rows.append([cell.strip() for cell in stripped[:-2].split("&")])
    return rows


def parse_verification_table_tex(path: Path) -> dict:
    """Map each row label of the LaTeX table to its six counts."""
    return {row[0]: [_latex_count(cell) for cell in row[1:]]
            for row in parse_tex_rows(path) if len(row) == 7}


def _read_csv_rows(path: Path) -> list:
    with path.open(newline="") as fp:
        return list(csv.DictReader(fp))


def _table_problems(name: str, expected: dict, actual: dict) -> list:
    """Differences between expected and actual rows, keyed by label."""
    problems = []
    for label, cells in expected.items():
        if label not in actual:
            problems.append(f"{name}: falta la fila '{label}' en el .tex")
        elif actual[label] != cells:
            problems.append(f"{name}: '{label}' CSV {cells} != TeX {actual[label]}")
    for label in actual:
        if label not in expected:
            problems.append(f"{name}: sobra la fila '{label}' en el .tex")
    return problems


def verification_table_problems(results: Path, tables: Path) -> list:
    """Compare results_verification.csv with verification_results.tex.

    The per-suite counts must match the CSV derived from the results.xml files.
    """
    csv_path = results / "results_verification.csv"
    tex_path = tables / "verification_results.tex"
    for path in (csv_path, tex_path):
        if not path.exists():
            raise FileNotFoundError(path)

    expected = {}
    for label, counts in verification_table_rows(read_verification_csv(csv_path)):
        values = []
        for arch in ARCHES:
            values += list(counts[arch]) if counts[arch] else [None, None, None]
        expected[tex_escape(label)] = values
    return _table_problems("Verificación", expected,
                           parse_verification_table_tex(tex_path))


def fmax_table_problems(results: Path, tables: Path) -> list:
    """Compare results_fmax.csv and results_replicas.csv with the Fmax table."""
    replicas = {
        arch: [row for row in _read_csv_rows(results / "results_replicas.csv")
               if row["arch"] == arch]
        for arch in ARCHES
    }
    summary = {row["arch"]: row
               for row in _read_csv_rows(results / "results_fmax.csv")}

    expected = {}
    for identity, cells in replica_frequency_rows([r for rows in replicas.values() for r in rows]):
        expected[identity] = cells
    for label, key in (("Media", "fmax_mean_mhz"),
                       ("Desviación estándar", "fmax_std_mhz"),
                       ("Mínimo", "fmax_min_mhz"),
                       ("Máximo", "fmax_max_mhz")):
        expected[label] = [
            fmt(float(summary[arch][key]))
            if summary.get(arch, {}).get(key) else r"\textemdash"
            for arch in ARCHES]
    expected["Número de réplicas (n)"] = [
        str(int(summary[arch]["replicas"]))
        if summary.get(arch, {}).get("replicas") else "0"
        for arch in ARCHES]

    actual = {row[0]: row[1:]
              for row in parse_tex_rows(tables / "fmax_replicas.tex")}
    return _table_problems("Fmax", expected, actual)


def published_analysis(results: Path):
    """Rebuild full-precision statistics and metrics from the published inputs."""
    replicas = _read_csv_rows(results / "results_replicas.csv")
    for row in replicas:
        for key in ("fmax_mhz", *RESOURCE_PATTERNS):
            row[key] = float(row[key]) if row.get(key) else None
    stats = replica_stats(replicas)
    metrics = benchmark_metrics(_read_csv_rows(results / "results_benchmarks.csv"), stats)
    return stats, metrics


def resources_table_problems(results: Path, tables: Path) -> list:
    """Compare displayed resources using original replica precision."""
    stats, _ = published_analysis(results)
    expected = {}
    for key, label in RESOURCE_LABELS.items():
        cells = []
        for arch in ARCHES:
            stat = stats[arch].get(key)
            cells.append(f"{fmt(stat['mean'], 0)} $\\pm$ {fmt(stat['std'], 0)}"
                         if stat else r"\textemdash")
        sc, pipe = stats["single_cycle"].get(key), stats["pipeline"].get(key)
        overhead = (pipe["mean"] - sc["mean"]) / sc["mean"] * 100 if sc and pipe and sc["mean"] else None
        cells.append(f"{overhead:+.1f} \\%" if overhead is not None else r"\textemdash")
        expected[label] = cells
    actual = {row[0]: row[1:] for row in parse_tex_rows(tables / "resources.tex")}
    return _table_problems("Recursos", expected, actual)


def statistics_table_problems(results: Path, tables: Path) -> list:
    """Compare results_statistics.csv with the statistics table."""
    expected = {}
    problems = []
    for row in _read_csv_rows(results / "results_statistics.csv"):
        name = ("Fmax (MHz)" if row["metric"] == "fmax"
                else RESOURCE_LABELS[row["metric"]])
        key = f"{ARCH_LABELS[row['arch']]} / {name}"
        mean = float(row["mean"])
        std = float(row["std"])
        # The table derives the CV from mean and standard deviation instead of
        # reading the stored column, so the check must do the same.
        cv = std / mean * 100 if mean else 0.0
        # The stored CV comes from full-precision replicas: rounding mean and
        # std to three decimals can move the recomputed value by ~0.001.
        if abs(float(row["cv_pct"]) - cv) > 0.0015:
            problems.append(f"Estadísticas: '{key}' cv_pct del CSV "
                            f"{row['cv_pct']} no coincide con std/media "
                            f"({cv:.3f})")
        expected[key] = [
            fmt(mean, 3), fmt(std, 3), fmt(cv, 2),
            fmt(float(row["min"]), 3), fmt(float(row["max"]), 3),
        ]

    actual = {f"{row[0]} / {row[1]}": row[2:]
              for row in parse_tex_rows(tables / "statistics.tex")}
    return problems + _table_problems("Estadísticas", expected, actual)


def efficiency_table_problems(results: Path, tables: Path) -> list:
    """Compare efficiency with unrounded counters and replica measurements."""
    stats, metrics = published_analysis(results)

    def per_resource(arch, resource):
        values = [m["arch"][arch]["throughput"]["mean"] for m in metrics
                  if arch in m["arch"] and m["arch"][arch]["throughput"]]
        stat = stats[arch].get(resource)
        if not values or not stat or not stat["mean"]:
            return None
        return (sum(values) / len(values)) / (stat["mean"] / 1000)

    expected = {}
    for key, label in (("alms", "Throughput por 1000 ALMs (MIPS)"),
                       ("registers", "Throughput por 1000 registros (MIPS)")):
        expected[label] = [fmt(per_resource(arch, key), 3, dash=r"\textemdash") for arch in ARCHES]
    for row in efficiency_table(metrics, stats):
        if row["overhead_pct"] is not None:
            expected[f"Overhead de {row['label']} del pipeline"] = [
                "---", f"{row['overhead_pct']:+.1f} \\%"]
    actual = {row[0]: row[1:] for row in parse_tex_rows(tables / "efficiency.tex")}
    return _table_problems("Eficiencia", expected, actual)


def _benchmark_cell_matches(expected: str, actual: str, column: int) -> bool:
    """Throughput is stored with three decimals and shown with two."""
    if expected == actual:
        return True
    if column != 6 or r"\textemdash" in (expected, actual):
        return False
    try:
        return abs(float(expected) - float(actual)) <= 0.015
    except ValueError:
        return False


def benchmarks_table_problems(results: Path, tables: Path) -> list:
    """Compare results_benchmarks_summary.csv with the benchmarks table."""
    expected = []
    for row in _read_csv_rows(results / "results_benchmarks_summary.csv"):
        cells = [tex_escape(row["program"]), ARCH_LABELS[row["architecture"]],
                 str(int(row["cycle_count"])), str(int(row["instr_retired"]))]
        if row["result"] != "pass":
            cells += [r"\textemdash"] * 4
        else:
            cells += [f"{float(row['cpi']):.4f}",
                      f"{float(row['ipc']):.4f}",
                      fmt(float(row["throughput_mean_mips"]), 2) if row["throughput_mean_mips"] else r"\textemdash",
                      fmt(float(row["latency_ms"]), 4) if row["latency_ms"] else "---"]
        expected.append(cells)

    actual = parse_tex_rows(tables / "benchmarks.tex")
    problems = []
    if len(expected) != len(actual):
        problems.append(f"Benchmarks: {len(expected)} filas en el CSV y "
                        f"{len(actual)} en el .tex")
    for index, (exp, act) in enumerate(zip(expected, actual), start=1):
        if len(exp) != len(act):
            problems.append(f"Benchmarks fila {index}: {len(exp)} columnas en el "
                            f"CSV y {len(act)} en el .tex")
            continue
        for column, (csv_cell, tex_cell) in enumerate(zip(exp, act)):
            if not _benchmark_cell_matches(csv_cell, tex_cell, column):
                problems.append(f"Benchmarks fila {index}, columna {column + 1}: "
                                f"CSV {csv_cell} != TeX {tex_cell}")
    return problems


def speedup_table_problems(results: Path, tables: Path) -> list:
    """Compare displayed speedups without double-rounding the CSV summary."""
    _, metrics = published_analysis(results)
    expected = {}
    for entry in metrics:
        stat = entry.get("speedup")
        if stat:
            expected[tex_escape(entry["program"])] = [
                fmt(stat["mean"], 3), fmt(stat["std"], 3),
                fmt(stat["mean"] - stat["std"], 3)]
    actual = {row[0]: row[1:] for row in parse_tex_rows(tables / "speedup.tex")}
    return _table_problems("Speedup", expected, actual)


def coremark_table_problems(results: Path, tables: Path) -> list:
    """Compare results_coremark.csv with the CoreMark table."""
    expected = {}
    for row in _read_csv_rows(results / "results_coremark.csv"):
        expected[ARCH_LABELS[row["architecture"]]] = [
            f"{float(row['clock_mhz']):.0f}",
            str(int(row["cycles"])),
            str(int(row["instructions"])),
            f"{float(row['seconds']):.2f}",
            f"{float(row['score']):.2f}",
            f"{float(row['score_per_mhz']):.3f}",
        ]

    actual = {row[0]: row[1:]
              for row in parse_tex_rows(tables / "coremark.tex")}
    return _table_problems("CoreMark", expected, actual)


def coremark_scenarios_table_problems(results: Path, tables: Path) -> list:
    """Compare the three-frequency CoreMark table with both CSVs."""
    setup = {row["architecture"]: row for row in _read_csv_rows(results / "results_coremark.csv")}
    fmax = {row["arch"]: float(row["fmax_mean_mhz"])
            for row in _read_csv_rows(results / "results_fmax.csv")}
    if len(setup) < 2 or len(fmax) < 2:
        return []
    sc, pipe = setup["single_cycle"], setup["pipeline"]
    clocks = [
        (float(sc["clock_mhz"]), float(sc["clock_mhz"])),
        (float(sc["clock_mhz"]), float(pipe["clock_mhz"])),
        (fmax["single_cycle"], fmax["pipeline"]),
    ]
    scores = [
        (float(sc["clock_mhz"]) * float(sc["score_per_mhz"]),
         float(sc["clock_mhz"]) * float(pipe["score_per_mhz"])),
        (float(sc["score"]), float(pipe["score"])),
        (fmax["single_cycle"] * float(sc["score_per_mhz"]),
         fmax["pipeline"] * float(pipe["score_per_mhz"])),
    ]
    rows = parse_tex_rows(tables / "coremark_scenarios.tex")
    if len(rows) != len(clocks):
        return [f"CoreMark escenarios: {len(rows)} filas en el .tex y "
                f"{len(clocks)} esperadas"]
    problems = []
    for index, (row, (sc_mhz, pipe_mhz), (sc_score, pipe_score)) in enumerate(
            zip(rows, clocks, scores), start=1):
        for column, (tex_cell, target) in enumerate(
                zip(row[1:], (sc_mhz, pipe_mhz, sc_score, pipe_score,
                              pipe_score / sc_score))):
            if abs(float(tex_cell) - target) > 0.05 * max(1.0, abs(target)):
                problems.append(
                    f"CoreMark escenarios: fila {index}, columna {column + 1}: "
                    f"CSV {target:.3f} != TeX {tex_cell}")
    return problems


def critical_path_table_problems(results: Path, tables: Path) -> list:
    """The implied Fmax of each table must match the measured one.

    The project state of ``synthesis/`` is one replica, so the path that
    fixes its period reproduces the Fmax of that replica, not the mean.
    """
    problems = []
    fmax = {row["arch"]: row for row in _read_csv_rows(results / "results_fmax.csv")}
    rows = parse_tex_rows(tables / "critical_path.tex")
    by_arch = {label: [] for label in ARCH_LABELS.values()}
    for row in rows:
        by_arch.setdefault(row[0], []).append(row)
    for arch, label in ARCH_LABELS.items():
        paths = by_arch.get(label, [])
        if not paths:
            problems.append(f"Camino crítico: no hay filas de {label}")
            continue
        implied = 1000.0 / float(paths[0][-1])
        lowest = float(fmax[arch]["fmax_min_mhz"])
        highest = float(fmax[arch]["fmax_max_mhz"])
        if not 0.95 * lowest <= implied <= 1.05 * highest:
            problems.append(
                f"Camino crítico: {label} implica {implied:.2f} MHz, fuera del "
                f"rango medido {lowest:.2f}-{highest:.2f} MHz")
    return problems


def _figure_addplots(path: Path, error_bars: bool = False) -> list:
    """Points of every ``\\addplot`` of a generated pgfplots figure."""
    plots = []
    text = path.read_text()
    for match in re.finditer(r"\\addplot(?:\[[^\]]*\])? coordinates \{([^}]*)\};", text):
        body = match.group(1)
        if error_bars:
            points = [(int(m.group(1)), float(m.group(2)), float(m.group(3)))
                      for m in re.finditer(
                          r"\((\d+),([\d.]+|nan)\)\s*\+-\s*\(0,([\d.]+)\)", body)]
        else:
            points = [(int(m.group(1)), float(m.group(2)))
                      for m in re.finditer(r"\((\d+),([\d.]+|nan)\)", body)]
        plots.append(points)
    return plots


def _grouped_figure_problems(figures: Path, name: str, filename: str, expected: list,
                             tolerance: float = 0.0006) -> list:
    """Compare the series of a grouped bar figure with the expected values."""
    plots = _figure_addplots(figures / filename)
    if len(plots) != len(expected):
        return [f"Figura {name}: {len(plots)} series en la figura y "
                f"{len(expected)} esperadas"]
    problems = []
    for series, (wanted, points) in enumerate(zip(expected, plots), start=1):
        if len(points) != len(wanted):
            problems.append(f"Figura {name}: serie {series} tiene "
                            f"{len(points)} puntos y se esperaban {len(wanted)}")
            continue
        for index, ((x, value), target) in enumerate(zip(points, wanted), start=1):
            if x != index:
                problems.append(f"Figura {name}: serie {series}, x={x} donde "
                                f"se esperaba {index}")
            if (math.isnan(value) != math.isnan(target)
                    or (not math.isnan(target) and abs(value - target) > tolerance)):
                problems.append(f"Figura {name}: serie {series}, punto {index}: "
                                f"CSV {target:.3f} != figura {value:.3f}")
    return problems


def fmax_figure_problems(results: Path, figures: Path) -> list:
    """Compare results_fmax.csv with the Fmax bar figure."""
    summary = {row["arch"]: row
               for row in _read_csv_rows(results / "results_fmax.csv")}
    plots = _figure_addplots(figures / "fmax_comparison.tex", error_bars=True)
    if len(plots) != 1:
        return [f"Figura Fmax: {len(plots)} series en la figura y 1 esperada"]
    points = plots[0]
    if len(points) != len(ARCHES):
        return [f"Figura Fmax: {len(points)} barras en la figura y "
                f"{len(ARCHES)} esperadas"]
    problems = []
    for index, arch in enumerate(ARCHES):
        x, mean, std = points[index]
        row = summary[arch]
        if x != index + 1:
            problems.append(f"Figura Fmax: '{ARCH_LABELS[arch]}' en x={x}")
        # The figure shows two decimals of values stored with three.
        target = float(row["fmax_mean_mhz"]) if row["fmax_mean_mhz"] else math.nan
        if math.isnan(mean) != math.isnan(target) or (not math.isnan(target) and abs(mean - target) > 0.0055):
            problems.append(f"Figura Fmax: '{ARCH_LABELS[arch]}' media del "
                            f"CSV {row['fmax_mean_mhz']} != figura {mean}")
        if abs(std - float(row["fmax_std_mhz"] or 0)) > 0.0055:
            problems.append(f"Figura Fmax: '{ARCH_LABELS[arch]}' desviación "
                            f"del CSV {row['fmax_std_mhz']} != figura {std}")
    return problems


def _benchmark_figure_values(results: Path, column: str) -> list:
    """Per-architecture series of a benchmark figure, from the summary CSV."""
    rows = _read_csv_rows(results / "results_benchmarks_summary.csv")
    programs = sorted({row["program"] for row in rows})
    expected = []
    for arch in ARCHES:
        by_program = {row["program"]: row for row in rows
                      if row["architecture"] == arch}
        values = []
        for program in programs:
            row = by_program.get(program)
            if (row is None or row["result"] != "pass"
                    or not row[column].strip()):
                values.append(math.nan)
            else:
                values.append(float(row[column]))
        expected.append(values)
    return expected


def throughput_figure_problems(results: Path, figures: Path) -> list:
    """Compare results_benchmarks_summary.csv with the throughput figure."""
    return _grouped_figure_problems(figures, 
        "Throughput", "throughput_comparison.tex",
        _benchmark_figure_values(results, "throughput_mean_mips"))


def cpi_figure_problems(results: Path, figures: Path) -> list:
    """Compare results_benchmarks_summary.csv with the CPI figure."""
    return _grouped_figure_problems(figures, 
        "CPI", "cpi_comparison.tex",
        _benchmark_figure_values(results, "cpi"))


def speedup_figure_problems(results: Path, figures: Path) -> list:
    """Compare the speedup bars with results_benchmarks_summary.csv."""
    programs, means, stds = [], [], []
    for row in _read_csv_rows(results / "results_benchmarks_summary.csv"):
        if not row["speedup_mean"].strip() or row["program"] in programs:
            continue
        programs.append(row["program"])
        means.append(float(row["speedup_mean"]))
        stds.append(float(row["speedup_std"]))
    plots = _figure_addplots(figures / "speedup.tex", error_bars=True)
    if len(plots) < 2:
        return [f"Figura Speedup: {len(plots)} series y se esperaban 2"]
    points = plots[0]
    if len(points) != len(programs):
        return [f"Figura Speedup: {len(points)} barras y {len(programs)} "
                "programas"]
    problems = []
    for index, ((x, mean, std), wanted, wanted_std) in enumerate(
            zip(points, means, stds), start=1):
        if x != index:
            problems.append(f"Figura Speedup: '{programs[index - 1]}' en x={x}")
        if abs(mean - wanted) > 0.0006:
            problems.append(f"Figura Speedup: '{programs[index - 1]}' media "
                            f"{wanted:.3f} != figura {mean:.3f}")
        if abs(std - wanted_std) > 0.0006:
            problems.append(f"Figura Speedup: '{programs[index - 1]}' "
                            f"desviación {wanted_std:.3f} != figura {std:.3f}")
    if any(abs(y - 1.0) > 1e-9 for _, y in plots[1]):
        problems.append("Figura Speedup: la línea de referencia no está en 1")
    return problems


def resources_figure_problems(results: Path, figures: Path) -> list:
    """Compare results_statistics.csv with the resources figure."""
    stats = {(row["arch"], row["metric"]): float(row["mean"])
             for row in _read_csv_rows(results / "results_statistics.csv")}
    expected = [[stats.get((arch, key), math.nan) for key in
                 ("alms", "registers")]
                for arch in ARCHES]
    return _grouped_figure_problems(figures, "Recursos", "resources_comparison.tex",
                                    expected)


def derived_metric_problems(results: Path) -> list:
    """Recompute metrics from counters and replicas, independently of plots."""
    stats, metrics = published_analysis(results)
    wanted = [{k: str(v) for k, v in row.items()} for row in benchmark_summary_rows(metrics)]
    actual = _read_csv_rows(results / "results_benchmarks_summary.csv")
    problems = []
    if wanted != actual:
        problems.append("Métricas: el resumen no se deriva de los contadores y réplicas publicados")
    efficiency = [{"resource": row["label"],
                   "single_cycle_mean": fmt(row["single_cycle"], 1),
                   "pipeline_mean": fmt(row["pipeline"], 1),
                   "overhead_pct": fmt(row["overhead_pct"], 2) if row["overhead_pct"] is not None else ""}
                  for row in efficiency_table(metrics, stats)]
    if efficiency != _read_csv_rows(results / "results_efficiency.csv"):
        problems.append("Métricas: la eficiencia no se deriva de las réplicas publicadas")
    for row in _read_csv_rows(results / "results_fmax.csv"):
        expected = stats[row["arch"]]["fmax"]
        for field, key in (("fmax_mean_mhz", "mean"), ("fmax_std_mhz", "std"),
                           ("fmax_min_mhz", "min"), ("fmax_max_mhz", "max")):
            if expected is None:
                if row[field]:
                    problems.append(f"Métricas: {row['arch']} tiene frecuencia sin réplicas")
            elif not math.isclose(float(row[field]), expected[key], rel_tol=1e-10):
                problems.append(f"Métricas: {row['arch']}/{field} no concuerda con sus réplicas")
    for row in _read_csv_rows(results / "results_statistics.csv"):
        expected = stats[row["arch"]].get(row["metric"])
        if not expected or int(row["n"]) != expected["n"]:
            problems.append(f"Métricas: n incompatible en {row['arch']}/{row['metric']}")
            continue
        for field in ("mean", "std", "min", "max"):
            if abs(float(row[field]) - expected[field]) > 0.00051:
                problems.append(f"Métricas: {row['arch']}/{row['metric']}/{field} incompatible")
    return problems


def check_artifacts(output: Path) -> int:
    """Compare the generated tables and figures with their source CSVs."""
    results = output / "results"
    tables = output / "thesis/tables"
    figures = output / "thesis/figures/diagrams"
    checks = (
        ("Métricas", derived_metric_problems, (results,)),
        ("Verificación", verification_table_problems, (results, tables)),
        ("Fmax", fmax_table_problems, (results, tables)),
        ("Recursos", resources_table_problems, (results, tables)),
        ("Estadísticas", statistics_table_problems, (results, tables)),
        ("Eficiencia", efficiency_table_problems, (results, tables)),
        ("Benchmarks", benchmarks_table_problems, (results, tables)),
        ("Speedup", speedup_table_problems, (results, tables)),
        ("CoreMark", coremark_table_problems, (results, tables)),
        ("CoreMark escenarios", coremark_scenarios_table_problems, (results, tables)),
        ("Camino crítico", critical_path_table_problems, (results, tables)),
        ("Fmax", fmax_figure_problems, (results, figures)),
        ("Throughput", throughput_figure_problems, (results, figures)),
        ("CPI", cpi_figure_problems, (results, figures)),
        ("Speedup", speedup_figure_problems, (results, figures)),
        ("Recursos", resources_figure_problems, (results, figures)),
    )
    problems = []
    checked = 0
    for name, check, paths in checks:
        if name == "CoreMark" and not _read_csv_rows(results / "results_coremark.csv"):
            continue
        if name == "CoreMark escenarios" and not (tables / "coremark_scenarios.tex").exists():
            continue
        if name == "Camino crítico" and not (tables / "critical_path.tex").exists():
            continue
        checked += 1
        try:
            problems += check(*paths)
        except (OSError, KeyError, ValueError) as error:
            problems.append(f"{name}: no se pudo comprobar ({error})")
    if problems:
        print("DIVERGENCIA entre los CSV de results/ y los artefactos de "
              "thesis/:")
        for problem in problems:
            print(f"  - {problem}")
        print("Ejecute 'make report-quick' para regenerar "
              "las tablas y figuras.")
        return 1
    print(f"OK: {checked} comprobaciones de tablas y figuras coinciden con sus CSV.")
    return 0

