"""Read measurements and derive reproducible benchmark and synthesis metrics."""

import csv
import json
import math
import re
import statistics
from pathlib import Path

from campaign_state import source_fingerprint
from coremark_hardware import ITERATIONS, check_observation, latest_measurements


ARCHES = ["single_cycle", "pipeline"]
ARCH_LABELS = {"single_cycle": "Monociclo", "pipeline": "Pipeline"}

RESOURCE_PATTERNS = {
    "alms": r"Logic utilization \(in ALMs\)\s*:\s*([\d,]+)",
    "registers": r"Total registers\s*:\s*([\d,]+)",
    "ram_blocks": r"Total RAM Blocks\s*:\s*([\d,]+)",
    "dsp_blocks": r"Total DSP Blocks\s*:\s*([\d,]+)",
    "memory_bits": r"Total block memory bits\s*:\s*([\d,]+)",
    "pins": r"Total pins\s*:\s*([\d,]+)",
}

RESOURCE_LABELS = {
    "alms": "ALMs",
    "registers": "Registros",
    "ram_blocks": "Bloques RAM",
    "dsp_blocks": "Bloques DSP",
    "memory_bits": "Bits de memoria",
    "pins": "Pines",
}


def parse_fit_summary(path: Path) -> dict:
    """Resource counts of a .fit.summary file. Missing values are None."""
    resources = {key: None for key in RESOURCE_PATTERNS}
    if not path.exists():
        return resources
    text = path.read_text()
    for key, pattern in RESOURCE_PATTERNS.items():
        match = re.search(pattern, text)
        if match:
            resources[key] = int(match.group(1).replace(",", ""))
    return resources


def collect_replicas(results: Path) -> list:
    """One record per synthesis replica, with Fmax and resource usage."""
    records = []
    for arch in ARCHES:
        for replica_dir in sorted((results / arch).glob("replica_*"),
                                  key=lambda p: int(p.name.split("_")[-1])):
            meta_path = replica_dir / "meta.json"
            meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}
            fmax = None
            fmax_file = replica_dir / "fmax.txt"
            if fmax_file.exists():
                try:
                    fmax = float(fmax_file.read_text().strip())
                    if not math.isfinite(fmax) or fmax <= 0:
                        fmax = None
                except ValueError:
                    fmax = None
            record = {
                "arch": arch,
                "replica": replica_dir.name.replace("replica_", ""),
                "fmax_mhz": fmax,
                "git_commit": meta.get("git_commit", ""),
                "fingerprint": meta.get("fingerprint", ""),
                "seed": meta.get("seed", ""),
                "date": meta.get("date", ""),
            }
            record.update(parse_fit_summary(replica_dir / "fit.summary"))
            records.append(record)
    return records


def read_benchmarks(results: Path) -> list:
    """Rows of results/results_benchmarks.csv."""
    path = results / "results_benchmarks.csv"
    if not path.exists():
        return []
    with path.open() as fp:
        rows = list(csv.DictReader(fp))
    keys = [(r["program"], r["architecture"]) for r in rows]
    if len(set(keys)) != len(keys):
        raise ValueError("Duplicate benchmark (program, architecture) rows")
    return rows



def describe(values) -> dict:
    """Mean, sample standard deviation (n-1), CV, min and max."""
    vals = [v for v in values if v is not None]
    if not vals:
        return None
    n = len(vals)
    mean = sum(vals) / n
    sd = statistics.stdev(vals) if n > 1 else 0.0
    return {
        "n": n,
        "mean": mean,
        "std": sd,
        "cv": (sd / mean * 100.0) if mean else 0.0,
        "min": min(vals),
        "max": max(vals),
        "values": vals,
    }


def fmt(value, digits=2, dash="---"):
    """Format a number for the report, or the dash when it is missing."""
    if value is None:
        return dash
    return f"{value:.{digits}f}"



def replica_stats(replicas: list) -> dict:
    """Per-architecture statistics of Fmax and of every resource."""
    stats = {}
    for arch in ARCHES:
        rows = [r for r in replicas if r["arch"] == arch]
        arch_stats = {"fmax": describe([r["fmax_mhz"] for r in rows])}
        for key in RESOURCE_PATTERNS:
            arch_stats[key] = describe([r.get(key) for r in rows])
        arch_stats["replicas"] = rows
        stats[arch] = arch_stats
    return stats


def benchmark_metrics(benchmarks: list, stats: dict) -> list:
    """Throughput and speedup per program, spread over the synthesis replicas.

    The CPI is deterministic in simulation, so the variability of the
    throughput comes from the Fmax of each synthesis replica.
    """
    by_program = {}
    for row in benchmarks:
        by_program.setdefault(row["program"], {})[row["architecture"]] = row

    metrics = []
    for program, per_arch in sorted(by_program.items()):
        entry = {"program": program, "arch": {}}
        for arch in ARCHES:
            row = per_arch.get(arch)
            if row is None:
                continue
            cycles, instructions = int(row["cycle_count"]), int(row["instr_retired"])
            valid = row["result"] == "pass" and cycles > 0 and instructions > 0
            cpi = cycles / instructions if valid else None
            fmax_replicas = stats[arch]["fmax"]["values"] if stats[arch]["fmax"] else []
            # A run that did not finish leaves the counters frozen at an
            # arbitrary point: it has no valid throughput and no speedup.
            throughputs = [f / cpi for f in fmax_replicas] if valid else []
            entry["arch"][arch] = {
                "row": row,
                "valid": valid,
                "cpi": cpi,
                "fmax_mean": (sum(fmax_replicas) / len(fmax_replicas))
                if fmax_replicas else None,
                "ipc": 1.0 / cpi if cpi else None,
                "cycles": int(row["cycle_count"]),
                "instructions": int(row["instr_retired"]),
                "result": row["result"] if valid or row["result"] != "pass" else "invalid-counts",
                "note": row.get("note", ""),
                "throughputs": throughputs,
                "throughput": describe(throughputs),
            }
        sc = entry["arch"].get("single_cycle")
        pipe = entry["arch"].get("pipeline")
        if sc and pipe and sc["valid"] and pipe["valid"] and sc["throughputs"] and pipe["throughputs"]:
            # Pairing by index is a descriptive convention, not a variance claim.
            # Compare the duration of the same workload, independent of NOP counts.
            if all("replicas" in stats[a] for a in ARCHES):
                keyed = {a: {str(r.get("seed") or r["replica"]): r["fmax_mhz"]
                             for r in stats[a]["replicas"] if r["fmax_mhz"]}
                         for a in ARCHES}
                pairs = [(keyed["single_cycle"][key], keyed["pipeline"][key])
                         for key in sorted(keyed["single_cycle"].keys()
                                           & keyed["pipeline"].keys())]
            else:
                pairs = zip(stats["single_cycle"]["fmax"]["values"],
                            stats["pipeline"]["fmax"]["values"])
            speedups = [(sc["cycles"] / s) / (pipe["cycles"] / p)
                        for s, p in pairs if s and p]
            entry["speedups"] = speedups
            entry["speedup"] = describe(speedups)
        metrics.append(entry)
    return metrics


def efficiency_table(metrics: list, stats: dict) -> list:
    """Resource efficiency and resource overhead of the pipeline."""
    rows = []
    for arch in ARCHES:
        sc = stats["single_cycle"]
        pipe = stats["pipeline"]
        for key, label in RESOURCE_LABELS.items():
            sc_stat = sc.get(key)
            pipe_stat = pipe.get(key)
            if not sc_stat or not pipe_stat:
                continue
            overhead = ((pipe_stat["mean"] - sc_stat["mean"]) / sc_stat["mean"] * 100.0
                        if sc_stat["mean"] else None)
            rows.append({
                "arch": arch,
                "resource": key,
                "label": label,
                "single_cycle": sc_stat["mean"],
                "pipeline": pipe_stat["mean"],
                "overhead_pct": overhead if arch == "pipeline" else None,
            })
    return rows
def write_replicas_csv(results: Path, replicas: list) -> Path:
    path = results / "results_replicas.csv"
    fields = ["arch", "replica", "fmax_mhz", "alms", "registers", "ram_blocks",
              "dsp_blocks", "memory_bits", "pins", "seed", "date", "git_commit"]
    with path.open("w", newline="") as fp:
        writer = csv.DictWriter(fp, fieldnames=fields, restval="")
        writer.writeheader()
        for record in replicas:
            writer.writerow({field: record.get(field, "") for field in fields})
    return path


def write_fmax_csv(results: Path, stats: dict) -> Path:
    path = results / "results_fmax.csv"
    with path.open("w", newline="") as fp:
        writer = csv.writer(fp)
        writer.writerow(["arch", "fmax_mean_mhz", "fmax_std_mhz", "fmax_cv_pct",
                         "fmax_min_mhz", "fmax_max_mhz", "replicas"])
        for arch in ARCHES:
            stat = stats[arch]["fmax"]
            writer.writerow([
                arch,
                stat["mean"] if stat else "",
                stat["std"] if stat else "",
                stat["cv"] if stat else "",
                stat["min"] if stat else "",
                stat["max"] if stat else "",
                stat["n"] if stat else 0,
            ])
    return path


def write_statistics_csv(results: Path, stats: dict) -> Path:
    path = results / "results_statistics.csv"
    with path.open("w", newline="") as fp:
        writer = csv.writer(fp)
        writer.writerow(["arch", "metric", "n", "mean", "std", "cv_pct", "min", "max"])
        for arch in ARCHES:
            for key in ["fmax"] + list(RESOURCE_PATTERNS):
                stat = stats[arch].get(key)
                if not stat:
                    continue
                writer.writerow([arch, key, stat["n"], fmt(stat["mean"], 3),
                                 fmt(stat["std"], 3), fmt(stat["cv"], 3),
                                 fmt(stat["min"], 3), fmt(stat["max"], 3)])
    return path


def benchmark_summary_rows(metrics: list):
    """Derived summary records, preserving original counters as the authority."""
    for entry in metrics:
        for arch in ARCHES:
            data = entry["arch"].get(arch)
            if not data:
                continue
            speedup = entry.get("speedup")
            yield {
                "program": entry["program"],
                "architecture": arch,
                "result": data["result"],
                "cycle_count": data["cycles"],
                "instr_retired": data["instructions"],
                "cpi": fmt(data["cpi"], 4),
                "ipc": fmt(data["ipc"], 4),
                "fmax_mean_mhz": fmt(data["throughput"]["mean"] * data["cpi"])
                if data["throughput"] else "",
                "throughput_mean_mips": fmt(data["throughput"]["mean"], 3)
                if data["throughput"] else "",
                "throughput_std_mips": fmt(data["throughput"]["std"], 3)
                if data["throughput"] else "",
                "latency_ms": fmt(data["cycles"] / (data["fmax_mean"] * 1000.0), 4)
                if data["fmax_mean"] and data["valid"] else "",
                "speedup_mean": fmt(speedup["mean"], 4) if speedup else "",
                "speedup_std": fmt(speedup["std"], 4) if speedup else "",
            }


def write_benchmarks_csv(results: Path, metrics: list) -> Path:
    path = results / "results_benchmarks_summary.csv"
    fields = ["program", "architecture", "result", "cycle_count", "instr_retired",
              "cpi", "ipc", "fmax_mean_mhz", "throughput_mean_mips",
              "throughput_std_mips", "latency_ms", "speedup_mean", "speedup_std"]
    with path.open("w", newline="") as fp:
        writer = csv.DictWriter(fp, fieldnames=fields, restval="")
        writer.writeheader()
        writer.writerows(benchmark_summary_rows(metrics))
    return path


def write_efficiency_csv(results: Path, rows: list) -> Path:
    path = results / "results_efficiency.csv"
    with path.open("w", newline="") as fp:
        writer = csv.writer(fp)
        writer.writerow(["resource", "single_cycle_mean", "pipeline_mean",
                         "overhead_pct"])
        for row in rows:
            writer.writerow([row["label"], fmt(row["single_cycle"], 1),
                             fmt(row["pipeline"], 1),
                             fmt(row["overhead_pct"], 2) if row["overhead_pct"] is not None else ""])
    return path



DOMAIN_PERIOD_NS = {"single_cycle": 25.0, "pipeline": 20.0}


def _timing_field(block: str, name: str) -> str:
    match = re.search(rf"{name}\s*:\s*(\S+)", block)
    return match.group(1) if match else ""


def read_timing_paths(results: Path) -> dict:
    """Worst setup paths of each architecture, from the archived STA reports.

    The report gives the slack of each path against the period it was
    constrained with.  The period the path really needs follows from that
    slack: it is the constrained period plus what the slack is short by.  A
    path constrained at half the period is scaled back to a full one, so the
    periods of both architectures are comparable.
    """
    out = {}
    for arch in ARCHES:
        path = results / f"timing_paths_{arch}.txt"
        if not path.exists():
            continue
        rows = []
        for block in path.read_text().split("Path #")[1:]:
            start, target = _timing_field(block, "From Node"), _timing_field(block, "To Node")
            try:
                relation = float(_timing_field(block, "Relationship"))
                skew = float(_timing_field(block, "Clock Skew"))
                delay = float(_timing_field(block, "Data Delay"))
                slack = float(_timing_field(block, "Slack"))
            except ValueError:
                continue
            required = relation - slack
            period = required * (DOMAIN_PERIOD_NS[arch] / relation)
            rows.append({
                "from": start,
                "to": target,
                "relation_ns": relation,
                "delay_ns": delay,
                "skew_ns": skew,
                "period_ns": period,
                "fmax_mhz": 1000.0 / period,
            })
        # The report repeats the same transfer once per byte lane (and once per
        # duplicated register), so only the first of each is kept.  What
        # identifies a path here is which two blocks it joins and with which
        # period it was constrained.
        seen, unique = set(), []
        for row in sorted(rows, key=lambda r: -r["period_ns"]):
            key = (row["from"].split("|")[0], row["to"].split("|")[0],
                   row["relation_ns"])
            if key in seen:
                continue
            seen.add(key)
            unique.append(row)
        out[arch] = unique[:3]
    return out



COREMARK_PROVENANCE = (
    "git_commit", "rtl_fingerprint", "date_utc", "sof_sha256",
    "fmax_mhz", "tohost_addr", "coremark_functional_valid", "elf_sha256", "counter_protocol",
    "crc_method", "crc_status", "crc_evidence", "memory_check", "memory_check_sha256",
    "physical_evidence_issue",
)


def read_coremark_hardware(results: Path) -> list:
    """The recorded CoreMark workload runs, read from the frozen board counters.

    One row per architecture: iterations, cycles and instructions as the VGA
    console shows them, and the clock the CPU ran at.  Everything else is
    derived, so the file only stores what was measured.
    """
    measurements = []
    path = results / "results_coremark.csv"
    if path.exists():
        with path.open() as stream:
            for row in csv.DictReader(stream):
                row["coremark_functional_valid"] = "False"
                row["physical_evidence_issue"] = "historical row without an auditable physical CRC observation"
                measurements.append(row)
    physical = latest_measurements(results)
    measurements = [row for row in measurements if row["architecture"] not in physical]
    for arch, row in physical.items():
        valid, reason = check_observation(row, results, source_fingerprint())
        if row.get("architecture") != arch:
            valid, reason = False, "physical architecture does not match its CSV"
        measurements.append({**row, "architecture": arch,
                             "cycles": row["cycle_count"], "instructions": row["instr_retired"],
                             "iterations": row.get("iterations") or ITERATIONS,
                             "rtl_fingerprint": row.get("rtl_sha256", ""),
                             "coremark_functional_valid": str(valid),
                             "physical_evidence_issue": "" if valid else reason})
    rows = []
    for row in measurements:
        cycles = int(row["cycles"])
        instructions = int(row["instructions"])
        iterations = int(row["iterations"])
        clock = float(row["clock_mhz"])
        seconds = cycles / (clock * 1e6)
        score = iterations / seconds
        record = {
            "arch": row["architecture"],
            "iterations": iterations,
            "cycles": cycles,
            "instructions": instructions,
            "clock_mhz": clock,
            "seconds": seconds,
            "score": score,
            "per_mhz": score / clock,
            "cpi": cycles / instructions if instructions else 0.0,
        }
        for key in COREMARK_PROVENANCE:
            record[key] = row.get(key, "")
        rows.append(record)
    return rows


def write_coremark_csv(results: Path, rows: list) -> Path:
    """Persist the recorded CoreMark hardware run so it can be re-derived."""
    path = results / "results_coremark.csv"
    with open(path, "w", newline="") as fp:
        writer = csv.writer(fp)
        writer.writerow([
            "architecture", "iterations", "cycles", "instructions",
            "clock_mhz", "seconds", "score", "score_per_mhz",
        ] + list(COREMARK_PROVENANCE))
        for row in rows:
            writer.writerow([
                row["arch"], row["iterations"], row["cycles"],
                row["instructions"], row["clock_mhz"], row["seconds"],
                row["score"], row["per_mhz"],
            ] + [row.get(key, "") for key in COREMARK_PROVENANCE])
    return path
