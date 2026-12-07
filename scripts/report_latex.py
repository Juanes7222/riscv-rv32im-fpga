"""LaTeX tables and PGFPlots figures for the benchmark campaign."""

import math
import re

from report_data import ARCHES, ARCH_LABELS, RESOURCE_LABELS, RESOURCE_PATTERNS, fmt
from verification_results import TEST_SUITE_NAMES


def tex_escape(text: str) -> str:
    """Escape the LaTeX specials of a free text field."""
    for old, new in (("&", r"\&"), ("%", r"\%"), ("$", r"\$"), ("#", r"\#"),
                     ("_", r"\_"), ("{", r"\{"), ("}", r"\}")):
        text = text.replace(old, new)
    return text


def table_header() -> list:
    return [
        "% Generado por scripts/thesis_artifacts.py - no editar a mano.",
    ]


def _short_node(node: str) -> str:
    """Drop the generated hierarchy of a node name, keep what identifies it.

    The M10K lane names (``ram_block1a20``) are noise: every lane carries the
    same signal, so only the block instance matters.
    """
    parts = node.split("|")
    leaf = parts[-1].replace("~DUPLICATE", "")
    if re.match(r"ram_block\d+a\d+", leaf):
        leaf = ""
    if len(parts) < 2:
        return tex_escape(leaf)
    return " ".join(tex_escape(part) for part in (parts[0], leaf) if part)


def table_critical_path(paths: dict) -> str:
    """The paths that fix the Fmax of each design."""
    if not paths:
        return ""
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\small",
        r"\caption{Caminos de datos que fijan la frecuencia máxima, ordenados "
        r"por periodo exigido (proyecto de la última réplica, modelo "
        r"\emph{Slow 1100 mV 85$^\circ$C}). La relación es el periodo con el "
        r"que se restringió el camino: 6.25 ns es medio ciclo.}",
        r"\label{tab:critical_path}",
        r"\resizebox{\linewidth}{!}{%",
        r"\begin{tabular}{llrrrr}",
        r"\toprule",
        r"Arquitectura & Camino (origen $\to$ destino) & Relación (ns) & "
        r"Retardo (ns) & Skew (ns) & Periodo exigido (ns) \\",
        r"\midrule",
    ]
    for arch in ARCHES:
        for row in paths.get(arch, []):
            source = _short_node(row["from"])
            target = _short_node(row["to"])
            # A path that stays inside one block is better read as
            # "block -> its output register" than as the block twice.
            if row["from"].split("|")[0] == row["to"].split("|")[0]:
                target = tex_escape(
                    row["to"].split("|")[-1].replace("~DUPLICATE", ""))
            lines.append(
                f"{ARCH_LABELS[arch]} & {source} $\\to$ {target} & "
                f"{fmt(row['relation_ns'], 3)} & "
                f"{fmt(row['delay_ns'], 3)} & {fmt(row['skew_ns'], 3)} & "
                f"{fmt(row['period_ns'], 2)} \\\\")
        lines.append(r"\midrule")
    lines = lines[:-1]
    lines += [r"\bottomrule", r"\end{tabular}%", r"}", r"\end{table}"]
    return "\n".join(lines)


def replica_frequency_rows(replicas: list):
    """Keep replica identities visible when either architecture has gaps."""
    indexed = {(r["arch"], int(r["replica"])): r for r in replicas}
    for identity in sorted({int(r["replica"]) for r in replicas}):
        cells = []
        for arch in ARCHES:
            value = indexed.get((arch, identity), {}).get("fmax_mhz")
            cells.append(fmt(float(value)) if value not in (None, "") else r"\textemdash")
        yield str(identity), cells


def table_fmax_replicas(replicas: list, stats: dict) -> str:
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\caption{Frecuencia máxima por réplica de síntesis "
        r"(modelo \emph{Slow 1100 mV 85$^\circ$C}).}",
        r"\label{tab:fmax_replicas}",
        r"\begin{tabular}{lrr}",
        r"\toprule",
        r"Réplica & Monociclo (MHz) & Pipeline (MHz) \\",
        r"\midrule",
    ]
    for identity, cells in replica_frequency_rows(replicas):
        lines.append(f"{identity} & {cells[0]} & {cells[1]} " + r"\\")
    lines.append(r"\midrule")
    for label, key in (("Media", "mean"), ("Desviación estándar", "std"),
                       ("Mínimo", "min"), ("Máximo", "max")):
        cells = []
        for arch in ARCHES:
            stat = stats[arch]["fmax"]
            cells.append(fmt(stat[key]) if stat else r"\textemdash")
        lines.append(f"{label} & {cells[0]} & {cells[1]} \\\\")
    counts = [stats[arch]["fmax"]["n"] if stats[arch]["fmax"] else 0 for arch in ARCHES]
    lines.append(f"Número de réplicas (n) & {counts[0]} & {counts[1]} \\\\")
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)


def table_resources(stats: dict) -> str:
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\caption{Utilización de recursos de la FPGA por réplica "
        r"(media $\pm$ desviación estándar; n por recurso en el CSV).}",
        r"\label{tab:resources}",
        r"\begin{tabular}{lrrl}",
        r"\toprule",
        r"Recurso & Monociclo & Pipeline & Overhead \\",
        r"\midrule",
    ]
    for key, label in RESOURCE_LABELS.items():
        cells = []
        for arch in ARCHES:
            stat = stats[arch].get(key)
            cells.append(f"{fmt(stat['mean'], 0)} $\\pm$ {fmt(stat['std'], 0)}"
                         if stat else r"\textemdash")
        sc_stat = stats["single_cycle"].get(key)
        pipe_stat = stats["pipeline"].get(key)
        if sc_stat and pipe_stat and sc_stat["mean"]:
            overhead = ((pipe_stat["mean"] - sc_stat["mean"]) / sc_stat["mean"] * 100.0
                        if sc_stat["mean"] else None)
            overhead_str = f"{overhead:+.1f} \\%"
        else:
            overhead_str = r"\textemdash"
        lines.append(f"{label} & {cells[0]} & {cells[1]} & {overhead_str} \\\\")
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)


def table_benchmarks(metrics: list) -> str:
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\small",
        r"\caption{CPI, IPC, throughput y latencia por programa y arquitectura. "
        r"El throughput y la latencia se obtienen con la Fmax media de las "
        r"réplicas disponibles de síntesis.}",
        r"\label{tab:benchmarks}",
        r"\setlength{\tabcolsep}{3pt}",
        r"\begin{tabular}{llrrrrrr}",
        r"\toprule",
        r"Programa & Arquitectura & Ciclos & Instrucciones & CPI & IPC & "
        r"Throughput (MIPS) & Latencia (ms) \\",
        r"\midrule",
    ]
    for entry in metrics:
        for arch in ARCHES:
            data = entry["arch"].get(arch)
            if not data:
                continue
            if not data["valid"]:
                lines.append(
                    f"{tex_escape(entry['program'])} & {ARCH_LABELS[arch]} & "
                    f"{data['cycles']} & {data['instructions']} & "
                    + " & ".join([r"\textemdash"] * 4) + r" \\")
                continue
            throughput = fmt(data["throughput"]["mean"], 2) if data["throughput"] else r"\textemdash"
            latency = (data["cycles"] / (data["fmax_mean"] * 1000.0)
                       if data["fmax_mean"] else None)
            lines.append(
                f"{tex_escape(entry['program'])} & {ARCH_LABELS[arch]} & "
                f"{data['cycles']} & {data['instructions']} & "
                f"{fmt(data['cpi'], 4)} & {fmt(data['ipc'], 4)} & {throughput} & "
                f"{fmt(latency, 4)} \\\\"
            )
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)



def table_coremark(rows: list) -> str:
    """CoreMark workload rates; legacy runs have no CRC evidence."""
    if not rows:
        return ""
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\caption{Carga CoreMark en hardware. Tasas derivadas de contadores; "
        r"la validación funcional se identifica en el manifiesto. Los contadores "
        r"proceden de la consola VGA.}",
        r"\label{tab:coremark}",
        r"\begin{tabular}{lrrrrrr}",
        r"\toprule",
        r"Arquitectura & Reloj (MHz) & Ciclos & Instrucciones & Tiempo (s) & "
        r"Iteraciones/s & Iteraciones/s/MHz \\",
        r"\midrule",
    ]
    for row in rows:
        lines.append(
            f"{ARCH_LABELS[row['arch']]} & {fmt(row['clock_mhz'], 0)} & "
            f"{row['cycles']} & {row['instructions']} & "
            f"{fmt(row['seconds'], 2)} & {fmt(row['score'], 2)} & "
            f"{fmt(row['per_mhz'], 3)} \\\\")
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)


def table_coremark_scenarios(rows: list, stats: dict) -> str:
    """CoreMark read at the three frequencies the comparison admits.

    The CPI is the measured one; the scenarios differ only in the clock each
    design is given, so the table isolates the frequency term of the speedup.
    """
    by_arch = {row["arch"]: row for row in rows}
    if len(by_arch) < 2 or any(not stats[a]["fmax"] for a in ARCHES):
        return ""
    sc, pipe = by_arch["single_cycle"], by_arch["pipeline"]
    sc_fmax = stats["single_cycle"]["fmax"]["mean"]
    pipe_fmax = stats["pipeline"]["fmax"]["mean"]
    # The lowest Fmax of every replica is still above 40 MHz, so 40 MHz is the
    # highest board clock that both designs meet in all five replicas.
    common = sc["clock_mhz"]
    scenarios = [
        (f"Frecuencia común hipotética ({fmt(common, 0)} MHz en ambos)",
         common, common,
         common * sc["per_mhz"], common * pipe["per_mhz"]),
        (f"Frecuencia desplegada ({fmt(sc['clock_mhz'], 0)} / "
         f"{fmt(pipe['clock_mhz'], 0)} MHz)",
         sc["clock_mhz"], pipe["clock_mhz"], sc["score"], pipe["score"]),
        (f"Fmax estimada ({fmt(sc_fmax)} / {fmt(pipe_fmax)} MHz, no validada "
         "en placa)",
         sc_fmax, pipe_fmax,
         sc_fmax * sc["per_mhz"], pipe_fmax * pipe["per_mhz"]),
    ]
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\caption{CoreMark según la frecuencia asignada a cada diseño. El CPI "
        r"medido es el mismo en las tres filas; solo cambia el reloj.}",
        r"\label{tab:coremark_scenarios}",
        r"\begin{tabular}{lrrrrr}",
        r"\toprule",
        r"Escenario & \multicolumn{2}{c}{Reloj (MHz)} & "
        r"\multicolumn{2}{c}{Iteraciones/s} & Speedup \\",
        r"\cmidrule(lr){2-3} \cmidrule(lr){4-5}",
        r" & Monociclo & Pipeline & Monociclo & Pipeline & \\",
        r"\midrule",
    ]
    for label, sc_mhz, pipe_mhz, sc_score, pipe_score in scenarios:
        lines.append(
            f"{label} & {fmt(sc_mhz, 2)} & {fmt(pipe_mhz, 2)} & "
            f"{fmt(sc_score, 1)} & {fmt(pipe_score, 1)} & "
            f"{fmt(pipe_score / sc_score, 3)} \\\\")
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)


def table_speedup(metrics: list) -> str:
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\caption{Speedup del pipeline respecto al monociclo. Media de cocientes "
        r"temporales pareados por semilla.}",
        r"\label{tab:speedup}",
        r"\begin{tabular}{lrrr}",
        r"\toprule",
        r"Programa & Speedup medio & Desviación estándar & Media $-$ SD \\",
        r"\midrule",
    ]
    for entry in metrics:
        speedup = entry.get("speedup")
        if not speedup:
            continue
        lower = speedup["mean"] - speedup["std"]
        lines.append(
            f"{tex_escape(entry['program'])} & {fmt(speedup['mean'], 3)} & "
            f"{fmt(speedup['std'], 3)} & {fmt(lower, 3)} \\\\"
        )
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)


def table_statistics(stats: dict) -> str:
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\caption{Estadística descriptiva de las réplicas disponibles de síntesis "
        r"por arquitectura (desviación estándar muestral, $n-1$).}",
        r"\label{tab:statistics}",
        r"\begin{tabular}{llrrrrr}",
        r"\toprule",
        r"Arquitectura & Métrica & Media & Desv. estándar & CV (\%) & Mínimo & Máximo \\",
        r"\midrule",
    ]
    for arch in ARCHES:
        for key in ["fmax"] + list(RESOURCE_PATTERNS):
            stat = stats[arch].get(key)
            if not stat:
                continue
            name = "Fmax (MHz)" if key == "fmax" else RESOURCE_LABELS[key]
            lines.append(
                f"{ARCH_LABELS[arch]} & {name} & {fmt(stat['mean'], 3)} & "
                f"{fmt(stat['std'], 3)} & {fmt(stat['cv'], 2)} & "
                f"{fmt(stat['min'], 3)} & {fmt(stat['max'], 3)} \\\\"
            )
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)


def table_efficiency(metrics: list, stats: dict, efficiency: list) -> str:
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\caption{Eficiencia relativa: throughput por recurso utilizado y "
        r"overhead de recursos del pipeline.}",
        r"\label{tab:efficiency}",
        r"\begin{tabular}{lrr}",
        r"\toprule",
        r"Indicador & Monociclo & Pipeline \\",
        r"\midrule",
    ]
    per_arch = {}
    for arch in ARCHES:
        throughputs = [m["arch"][arch]["throughput"]["mean"] for m in metrics
                       if arch in m["arch"] and m["arch"][arch].get("throughput")]
        if not throughputs:
            per_arch[arch] = {}
            continue
        mean_throughput = sum(throughputs) / len(throughputs)
        alms = stats[arch]["alms"]
        registers = stats[arch]["registers"]
        per_arch[arch] = {
            "per_alm": mean_throughput / (alms["mean"] / 1000.0) if alms and alms["mean"] else None,
            "per_reg": mean_throughput / (registers["mean"] / 1000.0) if registers and registers["mean"] else None,
        }
    for key, label in (("per_alm", "Throughput por 1000 ALMs (MIPS)"),
                       ("per_reg", "Throughput por 1000 registros (MIPS)")):
        cells = [fmt(per_arch[arch].get(key), 3, dash=r"\textemdash") if arch in per_arch else r"\textemdash"
                 for arch in ARCHES]
        lines.append(f"{label} & {cells[0]} & {cells[1]} \\\\")
    for row in efficiency:
        if row["overhead_pct"] is None:
            continue
        lines.append(f"Overhead de {row['label']} del pipeline & "
                     f"--- & {row['overhead_pct']:+.1f} \\% \\\\")
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)


def verification_table_rows(rows: list) -> list:
    """Rows of the verification table: (label, counts per architecture).

    ``counts[arch]`` is ``(passed, failed + errors, total)`` or None when the
    architecture does not run that suite. Suites keep the order of ``rows``.
    """
    by_suite = {}
    for row in rows:
        by_suite.setdefault(row["suite"], {})[row["arch"]] = row
    table = []
    for suite, per_arch in by_suite.items():
        counts = {}
        for arch in ARCHES:
            row = per_arch.get(arch)
            if not row:
                counts[arch] = None
                continue
            counts[arch] = (int(row["passed"]),
                            int(row["failed"]) + int(row.get("errors", 0)),
                            int(row["total"]))
        table.append((TEST_SUITE_NAMES.get(suite, suite), counts))
    return table


def table_verification(rows: list) -> str:
    """Verification table, reusing the collector of the verification results."""
    lines = table_header()
    lines += [
        r"\begin{table}[htbp]",
        r"\centering",
        r"\caption{Resultados de la verificación funcional "
        r"(suites de instrucciones, modelo de referencia y hazards).}",
        r"\label{tab:verification_results}",
        r"\begin{tabular}{lrrrrrr}",
        r"\toprule",
        r"Suite de pruebas & \multicolumn{3}{c}{Monociclo} & \multicolumn{3}{c}{Pipeline} \\",
        r"\cmidrule(lr){2-4} \cmidrule(lr){5-7}",
        r"& Aprobadas & Fallidas & Total & Aprobadas & Fallidas & Total \\",
        r"\midrule",
    ]
    for label, counts in verification_table_rows(rows):
        cells = []
        for arch in ARCHES:
            values = counts[arch]
            if values is None:
                cells += [r"\textemdash"] * 3
                continue
            passed, failed, total = values
            failed_str = (r"\textcolor{red}{" + str(failed) + "}") if failed else "0"
            cells += [str(passed), failed_str, str(total)]
        lines.append(f"{tex_escape(label)} & " + " & ".join(cells) + r" \\")
    lines += [r"\bottomrule", r"\end{tabular}", r"\end{table}"]
    return "\n".join(lines)



def figure_fmax(stats: dict) -> str:
    sc = stats["single_cycle"]["fmax"]
    pipe = stats["pipeline"]["fmax"]
    coords = []
    for index, arch in enumerate(ARCHES):
        stat = stats[arch]["fmax"]
        coords.append(f"({index + 1},{(stat['mean'] if stat else math.nan):.2f}) +- (0,{(stat['std'] if stat else 0):.2f})")
    return "\n".join([
        "% Generado por scripts/thesis_artifacts.py - no editar a mano.",
        r"\begin{figure}[htbp]",
        r"\centering",
        r"\begin{tikzpicture}",
        r"\begin{axis}[",
        r"  width=0.65\textwidth,",
        r"  height=7cm,",
        r"  ybar,",
        r"  unbounded coords=jump,",
        r"  bar width=25pt,",
        r"  ylabel={Fmax (MHz)},",
        r"  xtick={1,2},",
        r"  xticklabels={Monociclo,Pipeline},",
        r"  nodes near coords,",
        r"  nodes near coords align={vertical},",
        r"  ymin=0,",
        r"  xmin=0.5, xmax=2.5,",
        r"  enlarge y limits={upper,value=0.18},",
        r"  every node near coord/.append style={anchor=south,yshift=2pt},",
        r"  error bars/y dir=both, error bars/y explicit,",
        r"]",
        "  \\addplot coordinates {" + " ".join(coords) + "};",
        r"\end{axis}",
        r"\end{tikzpicture}",
        r"\caption{Frecuencia máxima de cada microarquitectura, media "
        r"$\pm$ desviación estándar de las réplicas disponibles de síntesis.}",
        r"\label{fig:fmax}",
        r"\end{figure}",
    ])


def _grouped_bar_figure(entries, values_by_arch, ylabel, caption, label, value_labels=False):
    ticks = [f"{{{tex_escape(name)}}}" for name in entries]
    options = [
        r"  width=0.95\textwidth,",
        r"  height=7cm,",
        r"  ybar,",
        r"  unbounded coords=jump,",
        r"  bar width=8pt,",
        f"  ylabel={{{ylabel}}},",
        "  xtick={" + ",".join(str(i + 1) for i in range(len(entries))) + "},",
        "  xticklabels={" + ", ".join(ticks) + "},",
        r"  xmin=0.5,",
        "  xmax=" + str(max(1, len(entries)) + 0.5) + ",",
        r"  ymin=0,",
        r"  enlarge y limits={upper,value=0.18},",
        r"  legend style={at={(0.5,-0.25)},anchor=north,legend columns=2},",
    ]
    if value_labels:
        options += [
            r"  width=10cm,",
            r"  bar width=22pt,",
            r"  nodes near coords,",
            r"  nodes near coords align={vertical},",
            r"  every node near coord/.append style={font=\scriptsize,anchor=south,yshift=2pt,text=black,/pgf/number format/fixed,/pgf/number format/precision=1},",
            r"  x tick label style={font=\small,align=center,text width=3.6cm},",
            r"  legend style={at={(0.5,-0.23)},anchor=north,legend columns=2},",
        ]
    else:
        options += [
            r"  x tick label style={rotate=45,anchor=east,font=\small},",
            r"  legend style={at={(0.5,-0.43)},anchor=north,legend columns=2},",
        ]
    lines = [
        "% Generado por scripts/thesis_artifacts.py - no editar a mano.",
        r"\begin{figure}[htbp]",
        r"\centering",
        r"\begin{tikzpicture}",
        r"\begin{axis}[",
        "\n".join(options),
        r"]",
    ]
    for arch in ARCHES:
        coords = " ".join(f"({index + 1},{value:.3f})"
                           for index, value in enumerate(values_by_arch[arch]))
        lines.append(f"  \\addplot coordinates {{{coords}}};")
    lines += [
        r"  \legend{Monociclo,Pipeline}",
        r"\end{axis}",
        r"\end{tikzpicture}",
        f"\\caption{{{caption}}}",
        f"\\label{{{label}}}",
        r"\end{figure}",
    ]
    return "\n".join(lines)


def figure_throughput(metrics: list) -> str:
    entries = [m["program"] for m in metrics]
    values = {arch: [] for arch in ARCHES}
    for arch in ARCHES:
        for entry in metrics:
            data = entry["arch"].get(arch)
            values[arch].append(data["throughput"]["mean"] if data and data["throughput"] else math.nan)
    return _grouped_bar_figure(
        entries, values, "Throughput (MIPS)",
        r"Throughput efectivo por programa y microarquitectura "
        r"($F_{\max}/\mathrm{CPI}$).",
        "fig:throughput")


def figure_cpi(metrics: list) -> str:
    entries = [m["program"] for m in metrics]
    values = {arch: [] for arch in ARCHES}
    for arch in ARCHES:
        for entry in metrics:
            data = entry["arch"].get(arch)
            values[arch].append(data["cpi"] if data and data["valid"] else math.nan)
    return _grouped_bar_figure(
        entries, values, "CPI",
        r"CPI efectivo por programa y microarquitectura.",
        "fig:cpi")


def figure_speedup(metrics: list) -> str:
    """Speedup per program with a reference line at parity."""
    measured = [m for m in metrics if m.get("speedup")]
    entries = [m["program"] for m in measured]
    ticks = [f"{{{tex_escape(name)}}}" for name in entries]
    coords = " ".join(
        f"({index + 1},{m['speedup']['mean']:.3f}) +- "
        f"(0,{m['speedup']['std']:.3f})"
        for index, m in enumerate(measured))
    options = [
        r"  width=0.95\textwidth,",
        r"  height=7cm,",
        r"  ybar,",
        r"  unbounded coords=jump,",
        r"  bar width=14pt,",
        r"  ylabel={Speedup temporal del pipeline},",
        "  xtick={" + ",".join(str(i + 1) for i in range(len(entries))) + "},",
        "  xticklabels={" + ", ".join(ticks) + "},",
        r"  xmin=0.5,",
        r"  ymin=0,",
        r"  x tick label style={rotate=45,anchor=east,font=\small},",
        r"  enlarge y limits={upper,value=0.18},",
        r"  xmax=" + str(max(1, len(entries)) + 0.5) + ",",
        r"  ymajorgrids,",
        r"  legend style={at={(0.5,-0.43)},anchor=north,legend columns=1},",
        r"  error bars/y dir=both, error bars/y explicit,",
    ]
    lines = [
        "% Generado por scripts/thesis_artifacts.py - no editar a mano.",
        r"\begin{figure}[htbp]",
        r"\centering",
        r"\begin{tikzpicture}",
        r"\begin{axis}[",
        "\n".join(options),
        r"]",
        "  \\addplot coordinates {" + coords + "};",
        "  \\addplot[black, dashed, sharp plot, update limits=false] "
        "coordinates {(0.5,1) (" + str(len(entries) + 0.5) + ",1)};",
        r"  \legend{Speedup medio $\pm$ desviación estándar,Paridad ($S=1$)}",
        r"\end{axis}",
        r"\end{tikzpicture}",
        r"\caption{Speedup temporal por programa, media de cocientes pareados. "
        r"La línea en $S=1$ indica igualdad de tiempo.}",
        r"\label{fig:speedup}",
        r"\end{figure}",
    ]
    return "\n".join(lines)


def figure_resources(stats: dict) -> str:
    entries = ["Elementos lógicos adaptativos (ALM)", "Registros"]
    keys = ["alms", "registers"]
    values = {arch: [] for arch in ARCHES}
    for arch in ARCHES:
        for key in keys:
            stat = stats[arch].get(key)
            values[arch].append(stat["mean"] if stat else math.nan)
    return _grouped_bar_figure(
        entries, values, "Cantidad de recursos",
        r"Utilización de los recursos lógicos de la FPGA por microarquitectura.",
        "fig:resources", value_labels=True)
