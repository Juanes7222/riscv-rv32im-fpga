"""Run the verification suites and collect their XML results."""

import csv
import os
import subprocess
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path

from report_data import ARCHES

REPO_ROOT = Path(__file__).resolve().parents[1]
RESULTS_DIR = REPO_ROOT / "results"
VERIF_DIR = REPO_ROOT / "verification/cocotb"

# Test suites per architecture
TEST_SUITES = {
    "single_cycle": {
        "common": [
            "test_rv32i",      # 37 RV32I ISA tests
            "test_rv32m",      # 8 M-extension tests
            "test_rv32mi",     # 15 machine-mode tests
            "test_precise_exceptions", # Directed synchronous exceptions
            "test_alu_rv32i",  # ALU unit tests
            "test_branch",     # Branch unit tests
            "test_model_vs_dut", # Reference model comparison
        ],
        "arch": [
            "test_cpi_one",    # CPI=1 architectural invariant
            "test_step_mode",
            "test_program_loader",
        ],
    },
    "pipeline": {
        "arch": [
            "test_pipeline_smoke",    # 4 smoke tests
            "test_pipeline_debug",    # Debug/forwarding
            "test_pipeline_rv32i",    # 37 RV32I ISA tests
            "test_pipeline_rv32m",    # 8 M-extension tests
            "test_pipeline_rv32mi",   # 15 machine-mode tests
            "test_precise_exceptions",
            "test_pipeline_hazards",  # 7 hazard/forwarding tests
            "test_pipeline_control",  # 5 control hazard tests
            "test_pipeline_cpi",      # 4 CPI performance tests
            "test_pipeline_step_mode",
            "test_pipeline_tail_jump",
            "test_program_loader",
            "test_loader_executes",
        ],
    },
}

# Pretty names for LaTeX
TEST_SUITE_NAMES = {
    "test_rv32i":            "RV32I ISA (37 tests)",
    "test_rv32m":            "RV32M M-Extension (8 tests)",
    "test_rv32mi":           "RV32MI Machine-Mode (15 tests)",
    "test_alu_rv32i":        "ALU Unit Tests",
    "test_branch":           "Branch Unit Tests",
    "test_model_vs_dut":     "Model vs DUT Comparison",
    "test_cpi_one":          "Ciclo, retiro, excepciones y división (45 pruebas)",
    "test_precise_exceptions": "Excepciones síncronas precisas (9 pruebas)",
    "test_pipeline_smoke":   "Pipeline Smoke Tests (4 tests)",
    "test_pipeline_debug":   "Pipeline Debug/Forwarding",
    "test_pipeline_rv32i":   "Pipeline RV32I ISA (37 tests)",
    "test_pipeline_rv32m":   "Pipeline RV32M (8 tests)",
    "test_pipeline_rv32mi":  "Pipeline RV32MI (15 tests)",
    "test_pipeline_hazards": "Pipeline Hazard/Forwarding (8 tests)",
    "test_pipeline_control": "Pipeline Control Hazards (4 tests)",
    "test_pipeline_cpi":     "Pipeline CPI Counters (4 tests)",
    "test_step_mode":        "Step Mode",
    "test_pipeline_step_mode": "Pipeline Step Mode",
    "test_program_loader":   "Program Loader",
    "test_loader_executes":  "Loader Execution (1 test)",
    "test_pipeline_tail_jump": "Pipeline Tail Jump",
}


@dataclass
class SuiteSummary:
    passed: int = 0
    failed: int = 0
    skipped: int = 0
    errors: int = 0
    total: int = 0
    total_time: float = 0.0


def parse_results_xml(xml_path: Path) -> dict[str, SuiteSummary]:
    if not xml_path.exists():
        return {}

    suites = {}
    for case in ET.parse(xml_path).iterfind(".//testcase"):
        name = case.get("classname", "unknown")
        summary = suites.setdefault(name, SuiteSummary())
        summary.total += 1
        summary.total_time += float(case.get("time", "0"))
        if case.find("skipped") is not None:
            summary.skipped += 1
        elif case.find("failure") is not None:
            summary.failed += 1
        elif case.find("error") is not None:
            summary.errors += 1
        else:
            summary.passed += 1
    return suites


def run_make_target(target: str, arch: str, cwd: Path | None = None) -> bool:
    """Run a make target. Returns True on success."""
    if cwd is None:
        cwd = REPO_ROOT

    env = os.environ.copy()
    env["ARCH"] = arch

    cmd = ["make", target, f"ARCH={arch}"]
    print(f"  Running: {' '.join(cmd)} (ARCH={arch})")

    result = subprocess.run(
        cmd,
        cwd=cwd,
        env=env,
        capture_output=True,
        text=True,
        timeout=600,  # 10 min timeout per suite
    )

    if result.returncode != 0:
        print(f"  WARNING: make returned {result.returncode}")
        print(f"  stderr: {result.stderr[-500:]}")
        return False
    return True


def run_all_tests() -> bool:
    """Run all verification test suites for both architectures."""
    print("=" * 60)
    print("Running all verification tests...")
    print("=" * 60)

    all_ok = True

    # Common tests for single-cycle
    print(f"\n{'─' * 60}")
    print("Phase 1: Single-cycle common tests")
    print(f"{'─' * 60}")
    ok = run_make_target("verify-common", "single_cycle")
    if not ok:
        print("  FAILED: single-cycle common tests")
        all_ok = False

    # Single-cycle arch-specific tests
    print(f"\n{'─' * 60}")
    print("Phase 2: Single-cycle arch-specific tests")
    print(f"{'─' * 60}")
    ok = run_make_target("verify", "single_cycle")
    if not ok:
        print("  FAILED: single-cycle arch-specific tests")
        all_ok = False

    # Pipeline arch-specific tests.  The common suite is not run with the
    # pipeline top level: it would overwrite common/results.xml with
    # pipeline data, and the single-cycle verification table is built from
    # that file.  The pipeline has its own copies of the ISA suites.
    print(f"\n{'─' * 60}")
    print("Phase 3: Pipeline tests")
    print(f"{'─' * 60}")
    ok = run_make_target("verify", "pipeline")
    if not ok:
        print("  FAILED: pipeline tests")
        all_ok = False

    # Save the suite output for reuse when the live XML is absent.
    _archive_verification_xmls()

    print(f"\n{'─' * 60}")
    print(f"All tests {'PASSED' if all_ok else 'had SOME FAILURES'}")
    print(f"{'─' * 60}")
    return all_ok


def _archive_verification_xmls() -> None:
    """Copy the architecture suites to the results directory."""
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    for arch in ARCHES:
        src = VERIF_DIR / arch / "results.xml"
        dst = RESULTS_DIR / f"verification_{arch}.xml"
        if src.exists():
            dst.write_text(src.read_text())


def collect_verification_results(arch: str, results: Path, verification: Path) -> dict[str, SuiteSummary]:
    """Collect verification results from results.xml files.

    For single_cycle: reads common/ results (ISA tests, ALU, branch, model)
    and arch/ results (CPI=1 invariant).

    For pipeline: reads only arch/ results (which include adapted ISA tests,
    smoke, debug, hazards, control, CPI). The common/ results are generated
    with single_cycle as TOPLEVEL and do not apply to pipeline.

    Falls back to the archived copy under results/ when a current XML is absent.
    """
    suites = {}

    if arch == "single_cycle":
        # Common tests: ISA, ALU, branch, model-vs-dut - run with top_single_cycle
        common_xml = verification / "common" / "results.xml"
        common_suites = parse_results_xml(common_xml)
        suites.update(common_suites)

    # Validation runs have separate XML paths. Prefer the latest suite run,
    # including its failures, over a potentially stale archived success.
    arch_xml = verification / arch / "results.xml"
    if not arch_xml.exists():
        arch_xml = results / f"verification_{arch}.xml"
    arch_suites = parse_results_xml(arch_xml)
    suites.update(arch_suites)

    return suites


def read_verification(results: Path, verification: Path) -> list:
    return [
        {"suite": suite, "arch": arch, "passed": summary.passed, "failed": summary.failed,
         "skipped": summary.skipped, "errors": summary.errors, "total": summary.total,
         "total_time_s": f"{summary.total_time:.4f}"}
        for arch in ARCHES
        for suite, summary in collect_verification_results(arch, results, verification).items()
    ]


def write_verification_csv(path: Path, rows: list) -> None:
    fields = ["suite", "arch", "passed", "failed", "skipped", "errors", "total", "total_time_s"]
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
