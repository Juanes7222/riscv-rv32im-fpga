#!/usr/bin/env python3
"""Export measured data, LaTeX tables and figures to a checked bundle."""

import argparse
import csv
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path

import report_data as data
import verification_results
import coremark_hardware as physical
import measure_benchmarks as benchmark_preparation
from campaign_state import source_fingerprint, verification_fingerprint
from replica_manifest import verified
from measure_replica_campaign import campaign_observations
from physical_campaign_report import write_physical_results
from report_checks import check_artifacts
from thesis_artifacts import generate_artifacts

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_OUTPUT = ROOT / "build/reports/latest"
GENERATOR_FILES = tuple(ROOT / "scripts" / name for name in (
    "generate_reports.py", "thesis_artifacts.py", "report_data.py", "report_latex.py",
    "report_checks.py", "verification_results.py", "campaign_state.py", "replica_manifest.py",
    "coremark_hardware.py", "measure_benchmarks.py", "physical_campaign_report.py",
    "measure_physical_repetitions.py", "measure_replica_campaign.py", "hardware_measure.py",
))


def digest(path):
    checksum = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            checksum.update(chunk)
    return checksum.hexdigest()


def input_files(results, verification):
    files = {results / name for name in ("results_benchmarks.csv", "results_coremark.csv",
             "timing_paths_single_cycle.txt", "timing_paths_pipeline.txt", "campaign_state.json")
             if (results / name).is_file()}
    for arch in data.ARCHES:
        for directory in (results / arch).glob("replica_*"):
            files.update(directory / name for name in ("meta.json", "manifest.json", "fmax.txt", "fit.summary")
                         if (directory / name).is_file())
            if (directory / "manifest.json").is_file():
                manifest = json.loads((directory / "manifest.json").read_text())
                files.update(directory / name for name in manifest.get("artifacts", {})
                             if (directory / name).is_file())
        if not (verification / arch / "results.xml").is_file():
            archived = results / f"verification_{arch}.xml"
            if archived.is_file():
                files.add(archived)
    files.update(verification / name / "results.xml"
                 for name in ("common", "single_cycle", "pipeline")
                 if (verification / name / "results.xml").exists())
    for arch, row in physical.latest_measurements(results).items():
        files.add(results / f"hardware_{arch}_coremark_v2.csv")
        files.update(path for path in physical.observation_inputs(row, results) if path.is_file())
    files.update(GENERATOR_FILES)
    files.update(results.glob('benchmark_*.csv'))
    repetitions = results / 'physical_replica_observations'
    if (results / 'physical_replica_plan.json').is_file():
        files.add(results / 'physical_replica_plan.json')
    for path in repetitions.glob('*.csv'):
        files.add(path)
        with path.open() as stream:
            for row in csv.DictReader(stream):
                files.update(artifact for artifact in physical.observation_inputs(row, results)
                             if artifact.is_file())
                timing = (results / row.get('timing_evidence', '')).resolve()
                if row.get('timing_evidence') and timing.is_relative_to(results.resolve()):
                    files.update(path for path in timing.rglob('*') if path.is_file())
                replica = (results / row.get('replica_directory', '')).resolve()
                if row.get('replica_directory') and replica.is_relative_to(results.resolve()):
                    files.update(path for path in replica.rglob('*') if path.is_file())
    return sorted(files)


def evidence_issues(source, replicas, benchmarks, verification, captures, fingerprint, tests_ran=False):
    """Report evidence gaps separately from the correctness of rendered values."""
    issues = []
    state_path = source / "campaign_state.json"
    state = json.loads(state_path.read_text()) if state_path.is_file() else {}
    if not tests_ran and state.get("verify", {}).get("inputs", {}).get("sources") != verification_fingerprint():
        issues.append("Verification results lack a matching RTL/test fingerprint")
    for arch in data.ARCHES:
        rows = [r for r in replicas if r["arch"] == arch]
        if {int(row["replica"]) for row in rows} != set(range(1, 6)):
            issues.append(f"{arch}: characterization requires seeds 1 through 5")
        for row in rows:
            directory = source / arch / f"replica_{row['replica']}"
            if not verified(directory, fingerprint):
                issues.append(f"{arch}/{directory.name}: provenance unverified or stale")
            if row["fmax_mhz"] is None or any(row.get(k) is None for k in data.RESOURCE_PATTERNS):
                issues.append(f"{arch}/{directory.name}: missing frequency or resource data")
        tests = [r for r in verification if r["arch"] == arch]
        if not tests:
            issues.append(f"{arch}: no verification results")
        expected = {suite for group in verification_results.TEST_SUITES[arch].values() for suite in group}
        missing = expected - {r["suite"] for r in tests}
        if missing:
            issues.append(f"{arch}: missing verification suites: {', '.join(sorted(missing))}")
        if any(r["failed"] or r["errors"] for r in tests):
            issues.append(f"{arch}: unexpected verification failures")
    if not benchmarks:
        issues.append("No benchmark measurements")
    for row in benchmarks:
        name = f"{row['architecture']}/{row['program']}"
        if row["result"] != "pass":
            issues.append(f"{name}: benchmark result {row['result']}")
        if row.get("rtl_sha256") != fingerprint:
            issues.append(f"{name}: benchmark source provenance missing or stale")
        if not row.get("elf_sha256"):
            issues.append(f"{name}: program hash missing")
        if row.get("reference_valid") != "True":
            issues.append(f"{name}: final-state differential validation missing")
        if int(row["cycle_count"]) <= 0 or int(row["instr_retired"]) <= 0:
            issues.append(f"{name}: nonpositive counters")
        if row.get("counter_protocol") != "retire-inclusive-v2":
            issues.append(f"{name}: retirement protocol missing or historical")
        if "coremark" in row["program"].lower() and row.get("coremark_functional_valid") != "True":
            issues.append(f"{name}: functional CRC evidence missing")
    for arch in data.ARCHES:
        cores = [row for (name, program, _), row in captures.items()
                 if name == arch and program == 'coremark']
        if not cores:
            continue
        for replica in (r for r in replicas if r["arch"] == arch):
            directory = source / arch / f"replica_{replica['replica']}"
            path = directory / "manifest.json"
            if path.is_file():
                manifest = json.loads(path.read_text())
                programs = [value for name, value in manifest.get("inputs", {}).items()
                            if name.endswith(".elf")]
                if any(programs != [row["elf_sha256"]] for row in cores):
                    issues.append(f"{arch}/{directory.name}: synthesized workload differs from physical CoreMark ELF")
    return issues


def standalone_figures(figures, render, compiler):
    for path in sorted(figures.glob("*.tex")):
        if path.name.endswith("_standalone.tex"):
            continue
        match = re.search(r"(\\begin\{tikzpicture\}.*?\\end\{tikzpicture\})", path.read_text(), re.S)
        if not match:
            raise ValueError(f"Missing TikZ figure: {path}")
        standalone = path.with_name(path.stem + "_standalone.tex")
        standalone.write_text("\\documentclass[tikz,border=6pt]{standalone}\n"
                              "\\usepackage[T1]{fontenc}\n\\usepackage{lmodern}\n"
                              "\\usepackage{pgfplots,siunitx}\n\\pgfplotsset{compat=1.18}\n"
                              "\\pgfplotsset{/pgf/number format/use comma,/pgf/number format/1000 sep={.}}\n"
                              "\\setlength{\\textwidth}{15cm}\n\\begin{document}\n"
                              + match[1] + "\n\\end{document}\n")
        if render:
            result = subprocess.run([compiler, "-interaction=nonstopmode", "-halt-on-error",
                                     standalone.name], cwd=standalone.parent,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            standalone.with_suffix(".build.log").write_text(result.stdout)
            if result.returncode or not standalone.with_suffix(".pdf").is_file():
                raise RuntimeError(f"Figure compilation failed: {standalone}\n{result.stdout[-3500:]}")


def check_manifest(output, source, verification):
    manifest = json.loads((output / "manifest.json").read_text())
    for name, expected in manifest["outputs"].items():
        if not (output / name).is_file() or digest(output / name) != expected:
            raise ValueError(f"Changed or missing output: {name}")
    check_input_paths(manifest["inputs"], source, verification)
    for name, expected in manifest["inputs"].items():
        if not Path(name).is_file() or digest(Path(name)) != expected:
            raise ValueError(f"Report input changed: {name}")


def check_input_paths(inputs, source, verification):
    current = {str(path) for path in input_files(source, verification)}
    changed = current.symmetric_difference(inputs)
    if changed:
        raise ValueError("Input files added or removed: " + ", ".join(sorted(changed)))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results-dir", type=Path, default=ROOT / "results")
    parser.add_argument("--verification-dir", type=Path, default=ROOT / "verification/cocotb")
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--run-tests", action="store_true")
    parser.add_argument("--strict", action="store_true", help="Reject incomplete or stale evidence")
    parser.add_argument("--render", action="store_true", help="Compile standalone figures to PDF")
    parser.add_argument("--compiler", default="pdflatex" if shutil.which("pdflatex") else "pdflatex.exe")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args(argv)
    source, output = args.results_dir.resolve(), args.output_dir.resolve()
    verification_dir = args.verification_dir.resolve()
    for input_dir in (source, verification_dir):
        if input_dir.is_relative_to(output) or output.is_relative_to(input_dir):
            parser.error("Output must be separate from the measurements and verification XML")
    if args.run_tests and (source != ROOT / "results" or verification_dir != ROOT / "verification/cocotb"):
        parser.error("--run-tests uses the repository verification and results directories")
    try:
        if args.check:
            check_manifest(output, source, verification_dir)
            return check_artifacts(output)
        if output.exists() and any(output.iterdir()):
            manifest_path = output / "manifest.json"
            if not manifest_path.is_file():
                raise ValueError(f"Output already contains files outside a generated bundle: {output}")
            previous_manifest = json.loads(manifest_path.read_text())
            if previous_manifest.get("schema") != 1 or "outputs" not in previous_manifest:
                raise ValueError(f"Output already contains a different artifact bundle: {output}")
        generator_hashes = {str(p): digest(p) for p in GENERATOR_FILES}
        tests_ok = verification_results.run_all_tests() if args.run_tests else True
        if any(digest(Path(name)) != expected for name, expected in generator_hashes.items()):
            raise ValueError("Generator sources changed while tests were running")
        inputs = {str(p): digest(p) for p in input_files(source, verification_dir)}
        replicas = data.collect_replicas(source)
        benchmarks = data.read_benchmarks(source)
        verification = verification_results.read_verification(source, verification_dir)
        fingerprint = source_fingerprint()
        captures, physical_issues = campaign_observations(source, fingerprint)
        issues = evidence_issues(source, replicas, benchmarks, verification, captures, fingerprint,
                                 tests_ran=args.run_tests and tests_ok) + physical_issues
        if args.strict and issues:
            raise ValueError("Evidence is not ready for a validated report:\n" + "\n".join(issues))
        output.parent.mkdir(parents=True, exist_ok=True)
        staging = Path(tempfile.mkdtemp(prefix=f".{output.name}-", dir=output.parent))
        try:
            generate_artifacts(source, staging, replicas, benchmarks, verification)
            if check_artifacts(staging):
                raise ValueError("Generated tables or figures failed consistency checks")
            standalone_figures(staging / "thesis/figures/diagrams", args.render, args.compiler)
            write_physical_results(staging, captures, physical_issues)
            check_input_paths(inputs, source, verification_dir)
            for name, expected in inputs.items():
                if digest(Path(name)) != expected:
                    raise ValueError(f"Input changed during generation: {name}")
            manifest = {"schema": 1, "created_at": datetime.now(timezone.utc).isoformat(),
                        "status": "diagnostic" if issues else "checked",
                        "issues": issues, "inputs": inputs,
                        "outputs": {str(p.relative_to(staging)): digest(p)
                                    for p in staging.rglob("*") if p.is_file()}}
            (staging / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
            backup = None
            if output.exists():
                backup = output.with_name(output.name + ".previous-" + staging.name.rsplit("-", 1)[-1])
                output.rename(backup)
            try:
                staging.rename(output)
            except OSError:
                if backup:
                    backup.rename(output)
                raise
        finally:
            if staging.exists():
                shutil.rmtree(staging)
        print(f"Tables, figures and data: {output} ({manifest['status']})")
        return 0 if tests_ok and not any(r["failed"] or r["errors"] for r in verification) else 1
    except (OSError, ValueError, KeyError, RuntimeError, ZeroDivisionError, ET.ParseError) as error:
        print(f"Report generation failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
