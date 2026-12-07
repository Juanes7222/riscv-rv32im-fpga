#!/usr/bin/env python3
"""Write the benchmark campaign's numerical data, LaTeX tables and figures."""

import shutil

import report_data as data
import report_latex as latex
from verification_results import write_verification_csv


def generate_artifacts(source, output, replicas, benchmarks, verification):
    results = output / "results"
    tables = output / "thesis/tables"
    figures = output / "thesis/figures/diagrams"
    for directory in (results, tables, figures):
        directory.mkdir(parents=True)

    stats = data.replica_stats(replicas)
    metrics = data.benchmark_metrics(benchmarks, stats)
    efficiency = data.efficiency_table(metrics, stats)
    coremark = data.read_coremark_hardware(source)

    write_verification_csv(results / "results_verification.csv", verification)
    benchmark_csv = source / "results_benchmarks.csv"
    if benchmark_csv.is_file():
        shutil.copyfile(benchmark_csv, results / benchmark_csv.name)
    else:
        (results / benchmark_csv.name).write_text(
            "architecture,program,result,cycle_count,instr_retired,cpi\n", encoding="utf-8")
    data.write_replicas_csv(results, replicas)
    data.write_fmax_csv(results, stats)
    data.write_statistics_csv(results, stats)
    data.write_benchmarks_csv(results, metrics)
    data.write_efficiency_csv(results, efficiency)
    data.write_coremark_csv(results, coremark)

    for name, content in {
        "fmax_replicas.tex": latex.table_fmax_replicas(replicas, stats),
        "critical_path.tex": latex.table_critical_path(data.read_timing_paths(source)),
        "resources.tex": latex.table_resources(stats),
        "benchmarks.tex": latex.table_benchmarks(metrics),
        "statistics.tex": latex.table_statistics(stats),
        "efficiency.tex": latex.table_efficiency(metrics, stats, efficiency),
        "speedup.tex": latex.table_speedup(metrics),
        "coremark.tex": latex.table_coremark(coremark),
        "coremark_scenarios.tex": latex.table_coremark_scenarios(coremark, stats),
        "verification_results.tex": latex.table_verification(verification),
    }.items():
        if content:
            (tables / name).write_text(content + "\n", encoding="utf-8")

    for name, content in {
        "fmax_comparison.tex": latex.figure_fmax(stats),
        "throughput_comparison.tex": latex.figure_throughput(metrics),
        "cpi_comparison.tex": latex.figure_cpi(metrics),
        "speedup.tex": latex.figure_speedup(metrics),
        "resources_comparison.tex": latex.figure_resources(stats),
    }.items():
        (figures / name).write_text(content + "\n", encoding="utf-8")


if __name__ == "__main__":
    from generate_reports import main

    raise SystemExit(main())
