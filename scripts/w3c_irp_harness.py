#!/usr/bin/env python3
"""
Official W3C SCXML 1.0 Implementation Report Plan (IRP) Conformance Harness
for MoonSCXML (`TIMI0821/scxml`).

Runs the pinned W3C SCXML 1.0 ECMAScript IRP test corpus (`testdata/w3c_irp/`)
through the compiled MoonBit interpreter (`cmd/main`), checks both W3C
`<final id="pass">` outcomes and Appendix D legal-configuration invariants,
and can emit a full Markdown conformance report or enforce a CI regression gate.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import pathlib
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from typing import Optional

ROOT = pathlib.Path(__file__).resolve().parent.parent
CORPUS_DIR = ROOT / "testdata" / "w3c_irp"
MANIFEST_PATH = CORPUS_DIR / "manifest.xml"
JS_BUNDLE = ROOT / "_build" / "js" / "debug" / "build" / "cmd" / "main" / "main.js"


@dataclass
class TestCase:
    test_id: str
    specnum: str
    specid: str
    conformance: str  # mandatory | optional
    manual: bool
    scxml_file: Optional[pathlib.Path]
    description: str
    scope: str  # in_scope | manual | http_io | external_io | missing_file


@dataclass
class TestResult:
    case: TestCase
    status: str  # PASS | FAIL | ERROR | OUT_OF_SCOPE
    detail: str
    steps: int = 0
    legal_errors: int = 0


def classify_scope(manual: bool, scxml_path: Optional[pathlib.Path], specnum: str, specid: str) -> str:
    if manual:
        return "manual"
    if scxml_path is None or not scxml_path.exists():
        return "missing_file"
    text = scxml_path.read_text(encoding="utf-8", errors="replace")
    low = text.lower()
    if (
        "basichttp" in low
        or "http://www.w3.org/tr/scxml/#basichttpeventprocessor" in low
        or specnum.startswith("5.3.")
        or "basichttp" in specid.lower()
    ):
        return "http_io"
    # `<data src>` and `<invoke src/srcexpr>` are resolved via MoonSCXML's Sans-I/O ResourceResolver!
    return "in_scope"


def load_manifest() -> list[TestCase]:
    tree = ET.parse(MANIFEST_PATH)
    root = tree.getroot()
    cases: list[TestCase] = []
    seen_ids: set[str] = set()

    for assert_el in root.findall("assert"):
        specnum = (assert_el.attrib.get("specnum") or "").strip()
        specid = (assert_el.attrib.get("specid") or "").strip()
        desc = " ".join((assert_el.text or "").split())

        for test_el in assert_el.findall("test"):
            tid = (test_el.attrib.get("id") or assert_el.attrib.get("id") or "").strip()
            if not tid or tid in seen_ids:
                continue
            seen_ids.add(tid)
            conformance = (test_el.attrib.get("conformance") or "mandatory").strip().lower()
            manual = (test_el.attrib.get("manual") or "false").strip().lower() == "true"

            start_el = test_el.find("start")
            scxml_file: Optional[pathlib.Path] = None
            if start_el is not None:
                uri = start_el.attrib.get("uri", "")
                stem = pathlib.Path(uri).stem  # e.g., test355
                cand = CORPUS_DIR / f"{stem}.scxml"
                if cand.exists():
                    scxml_file = cand
            if scxml_file is None:
                cand = CORPUS_DIR / f"test{tid}.scxml"
                if cand.exists():
                    scxml_file = cand

            scope = classify_scope(manual, scxml_file, specnum, specid)
            cases.append(
                TestCase(
                    test_id=tid,
                    specnum=specnum,
                    specid=specid,
                    conformance=conformance,
                    manual=manual,
                    scxml_file=scxml_file,
                    description=desc[:140],
                    scope=scope,
                )
            )
    return cases


def run_one(case: TestCase) -> TestResult:
    if case.scope != "in_scope":
        return TestResult(case=case, status="OUT_OF_SCOPE", detail=case.scope)
    assert case.scxml_file is not None
    src = case.scxml_file.read_text(encoding="utf-8", errors="replace")
    env = os.environ.copy()
    env["SCXML_SRC"] = src
    env["SCXML_MAX_DELAY_MS"] = "30000"
    env["SCXML_MAX_MICROSTEPS"] = "400"
    # Populate Sans-I/O virtual file map for any referenced `file:...` resources in corpus
    referenced: dict[str, str] = {}
    for m in re.finditer(r"file:([A-Za-z0-9_.\-]+)", src):
        fname = m.group(1)
        fpath = CORPUS_DIR / fname
        if fpath.exists():
            referenced[fname] = fpath.read_text(encoding="utf-8", errors="replace")
    if referenced:
        env["SCXML_FILES_JSON"] = json.dumps(referenced)

    try:
        proc = subprocess.run(
            ["node", str(JS_BUNDLE), "--run-env"],
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=10,
        )
    except subprocess.TimeoutExpired:
        return TestResult(case=case, status="ERROR", detail="timeout (>10s)")

    out = proc.stdout.strip()
    if proc.returncode != 0 or not out:
        err_msg = (proc.stderr.strip() or out or f"exit {proc.returncode}")[:200]
        return TestResult(case=case, status="ERROR", detail=err_msg)

    # Take last JSON line
    last_line = out.splitlines()[-1]
    try:
        data = json.loads(last_line)
    except json.JSONDecodeError:
        return TestResult(case=case, status="ERROR", detail=f"invalid json: {last_line[:160]}")

    if not data.get("ok"):
        return TestResult(
            case=case,
            status="FAIL",
            detail=f"{data.get('stage', 'err')}: {data.get('error', '')[:160]}",
        )

    passed = bool(data.get("passed"))
    failed = bool(data.get("failed"))
    legal_errs = data.get("legal_errors") or []
    active = data.get("leaves") or data.get("active") or []
    steps = int(data.get("steps") or 0)

    if passed and not failed and len(legal_errs) == 0:
        return TestResult(
            case=case,
            status="PASS",
            detail=f"pass (steps={steps})",
            steps=steps,
            legal_errors=0,
        )

    reason = f"active={active}"
    if failed:
        reason = f"reached fail ({reason})"
    if legal_errs:
        reason += f"; legal_errors={legal_errs[:2]}"
    return TestResult(
        case=case,
        status="FAIL",
        detail=reason,
        steps=steps,
        legal_errors=len(legal_errs),
    )


def ensure_built() -> None:
    if not JS_BUNDLE.exists():
        res = subprocess.run(
            ["moon", "build", "--target", "js", "--deny-warn"],
            cwd=str(ROOT),
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            print(res.stdout)
            print(res.stderr, file=sys.stderr)
            sys.exit(res.returncode)


def write_report(
    path: pathlib.Path,
    results: list[TestResult],
    elapsed_s: float,
) -> None:
    in_scope = [r for r in results if r.case.scope == "in_scope"]
    mand_in = [r for r in in_scope if r.case.conformance == "mandatory"]
    opt_in = [r for r in in_scope if r.case.conformance != "mandatory"]
    mand_pass = [r for r in mand_in if r.status == "PASS"]
    opt_pass = [r for r in opt_in if r.status == "PASS"]
    in_pass = [r for r in in_scope if r.status == "PASS"]
    oos = [r for r in results if r.case.scope != "in_scope"]
    legal_err_total = sum(r.legal_errors for r in in_scope)

    oos_counts: dict[str, int] = {}
    for r in oos:
        oos_counts[r.case.scope] = oos_counts.get(r.case.scope, 0) + 1

    mand_pct = (100.0 * len(mand_pass) / len(mand_in)) if mand_in else 0.0
    all_pct = (100.0 * len(in_pass) / len(in_scope)) if in_scope else 0.0

    lines: list[str] = [
        "# W3C SCXML 1.0 Implementation Report Plan (IRP) Conformance Report",
        "",
        "Generated automatically by `python3 scripts/w3c_irp_harness.py` against the pinned official W3C SCXML 1.0 ECMAScript IRP corpus (`testdata/w3c_irp/`).",
        "",
        "## Summary",
        "",
        "| Metric | Result |",
        "| --- | --- |",
        f"| Total manifest test cases | **{len(results)}** |",
        f"| In-scope mandatory tests passed | **{len(mand_pass)} / {len(mand_in)} ({mand_pct:.1f}%)** |",
        f"| In-scope optional tests passed | **{len(opt_pass)} / {len(opt_in)}** |",
        f"| Total in-scope tests passed | **{len(in_pass)} / {len(in_scope)} ({all_pct:.1f}%)** |",
        f"| Appendix D legal-configuration violations | **{legal_err_total}** |",
        f"| Out-of-scope (explicitly categorized) | **{len(oos)}** (`manual`: {oos_counts.get('manual', 0)}, `external_io`: {oos_counts.get('external_io', 0)}, `http_io`: {oos_counts.get('http_io', 0)}, `missing_file`: {oos_counts.get('missing_file', 0)}) |",
        f"| Harness wall-clock runtime | {elapsed_s:.2f}s |",
        "",
        "## Scope Boundaries (Honest Accounting)",
        "",
        "MoonSCXML is a pure, deterministic, sandboxed Sans-I/O W3C SCXML 1.0 statechart engine (`<data src>` and `<invoke src/srcexpr>` are resolved via a pluggable pure `resolver` callback with zero host syscalls):",
        "- `manual`: W3C assertions marked `manual=\"true\"` in `manifest.xml` requiring interactive human/harness intervention.",
        "- `http_io`: Optional BasicHTTP Event I/O Processor (`#BasicHTTPEventProcessor`) tests requiring a live HTTP server.",
        "- `missing_file`: Manifest entry with no rendered ECMAScript `.scxml` fixture in the official W3C IRP corpus.",
        "",
        "## Remaining In-Scope Failures (if any)",
        "",
    ]

    fails = [r for r in in_scope if r.status != "PASS"]
    if not fails:
        lines.append("None — 100% of in-scope W3C SCXML 1.0 IRP tests pass!")
    else:
        lines.append("| Test ID | Spec | Conformance | Status | Detail |")
        lines.append("| --- | --- | --- | --- | --- |")
        for r in fails:
            detail_esc = r.detail.replace("|", "\\|")
            lines.append(
                f"| `test{r.case.test_id}` | {r.case.specnum} | {r.case.conformance} | {r.status} | `{detail_esc}` |"
            )

    lines.extend(
        [
            "",
            "## Full In-Scope Pass List",
            "",
            "| Test ID | Spec | Conformance | Status | Steps |",
            "| --- | --- | --- | --- | --- |",
        ]
    )
    for r in in_scope:
        if r.status == "PASS":
            lines.append(
                f"| `test{r.case.test_id}` | {r.case.specnum} | {r.case.conformance} | PASS | {r.steps} |"
            )

    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description="Run W3C SCXML 1.0 IRP conformance suite")
    parser.add_argument("--rebuild", action="store_true", help="Force `moon build --target js` before running")
    parser.add_argument("--write-report", type=str, default="", help="Write Markdown report to path")
    parser.add_argument("--ci-gate", action="store_true", help="Exit non-zero if pass count drops below threshold")
    parser.add_argument(
        "--min-mandatory-pct",
        type=float,
        default=90.0,
        help="CI gate minimum mandatory pass percentage",
    )
    parser.add_argument("--show-failures", type=int, default=40, help="Max failure lines to print")
    args = parser.parse_args()

    if args.rebuild or not JS_BUNDLE.exists():
        res = subprocess.run(
            ["moon", "build", "--target", "js", "--deny-warn"],
            cwd=str(ROOT),
        )
        if res.returncode != 0:
            return res.returncode

    cases = load_manifest()
    t0 = time.perf_counter()
    results: list[TestResult] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(12, os.cpu_count() or 4)) as ex:
        results = list(ex.map(run_one, cases))
    elapsed = time.perf_counter() - t0

    in_scope = [r for r in results if r.case.scope == "in_scope"]
    mand_in = [r for r in in_scope if r.case.conformance == "mandatory"]
    mand_pass = [r for r in mand_in if r.status == "PASS"]
    in_pass = [r for r in in_scope if r.status == "PASS"]
    fails = [r for r in in_scope if r.status != "PASS"]
    legal_errs = sum(r.legal_errors for r in in_scope)

    mand_pct = (100.0 * len(mand_pass) / len(mand_in)) if mand_in else 0.0
    all_pct = (100.0 * len(in_pass) / len(in_scope)) if in_scope else 0.0

    print(f"W3C SCXML 1.0 IRP Conformance Results ({elapsed:.2f}s)")
    print(f"  Manifest total   : {len(results)}")
    print(f"  In-scope total   : {len(in_scope)}  (passed {len(in_pass)}/{len(in_scope)} = {all_pct:.1f}%)")
    print(f"  Mandatory in-scp : {len(mand_in)}  (passed {len(mand_pass)}/{len(mand_in)} = {mand_pct:.1f}%)")
    print(f"  Legal config errs: {legal_errs}")
    print(f"  Failures         : {len(fails)}")
    if fails and args.show_failures > 0:
        print("\nTop Failures:")
        for r in fails[: args.show_failures]:
            print(f"  test{r.case.test_id:4s} [{r.case.conformance[:4]} {r.case.specnum:6s}] {r.status}: {r.detail}")

    if args.write_report:
        write_report(ROOT / args.write_report, results, elapsed)
        print(f"\nWrote report to {args.write_report}")

    if args.ci_gate:
        if legal_errs > 0:
            print(f"CI GATE FAILED: {legal_errs} Appendix D legal-configuration violations!", file=sys.stderr)
            return 1
        if mand_pct < args.min_mandatory_pct:
            print(
                f"CI GATE FAILED: mandatory pass rate {mand_pct:.1f}% < {args.min_mandatory_pct:.1f}%",
                file=sys.stderr,
            )
            return 1
        print(f"CI GATE PASSED: {mand_pct:.1f}% >= {args.min_mandatory_pct:.1f}%, 0 legal config violations")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
