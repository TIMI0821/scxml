# MoonSCXML (`TIMI0821/scxml`)

[![CI](https://github.com/TIMI0821/scxml/actions/workflows/ci.yml/badge.svg)](https://github.com/TIMI0821/scxml/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-TIMI0821%2Fscxml-blue)](https://mooncakes.io/docs/TIMI0821/scxml)
[![W3C SCXML 1.0 IRP](https://img.shields.io/badge/W3C%20SCXML%201.0%20IRP-169%2F169%20(100%25)-brightgreen)](docs/w3c-irp-report.md)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-green.svg)](LICENSE)

Pure MoonBit implementation of the **W3C SCXML 1.0 Statechart Engine**, **Bounded BFS State-Space Model Checker**, **Bidirectional XState v5 JSON Interop**, and **Mermaid / Graphviz DOT / Standalone SVG Statechart Visualizers** — zero external registry dependencies, verified across all 4 MoonBit targets (`wasm-gc`, `wasm`, `js`, `native`), and passing **169 / 169 (100.0%)** of all in-scope official W3C SCXML 1.0 IRP conformance tests (`151 / 151` mandatory + `18 / 18` optional, `0` Appendix D legal-configuration violations).

## Ecosystem Comparison (Audited 2026-12-02 across 4,205 mooncakes.io Packages)

Prior to `TIMI0821/scxml`, zero packages on `mooncakes.io` implemented W3C SCXML 1.0, Harel Statecharts, or XState interop. Closest existing state/workflow libraries serve different problem layers:

| Capability | [`Rz-coder8848/moon-fsm`](https://mooncakes.io/docs/Rz-coder8848/moon-fsm) (`0.3.0`) | [`Lyl66655/moonbit-workflow-engine`](https://mooncakes.io/docs/Lyl66655/moonbit-workflow-engine) (`0.1.4`) | [`LAOBIAO656/moonreplaykit`](https://mooncakes.io/docs/LAOBIAO656/moonreplaykit) (`0.2.0`) | **MoonSCXML (`TIMI0821/scxml`)** |
| --- | :---: | :---: | :---: | :---: |
| Standard W3C SCXML 1.0 XML parser & serializer | No | No | No | **Yes** |
| W3C Appendix D LCCA / conflict preemption | No | Custom HSM | Replay only | **Yes (Verified)** |
| Orthogonal `<parallel>` & `done.state.<id>` | No | Limited | No | **Yes** |
| Shallow & deep `<history>` restoration | No | No | No | **Yes** |
| Embedded ECMAScript datamodel (`In()`, functions, DOM) | No | No | No | **Yes** |
| Deterministic virtual clock (`<send delay>` / `<cancel>`) | No | No | No | **Yes** |
| Nested `<invoke type="scxml">` sub-machines & `<finalize>` | No | No | No | **Yes** |
| Bounded BFS Model Checker (deadlocks, safety invariants) | No | No | No | **Yes** |
| Bidirectional XState v5 JSON & Mermaid / DOT / SVG | No | No | No | **Yes** |
| Official W3C SCXML 1.0 IRP Conformance Suite | No | No | No | **169 / 169 (100.0%)** |

## Installation & Toolchain

- **Toolchain**: `moonc >= 1.0.0-rc1` (verified on `moonc v1.0.0-rc1+3c0520448`, `moon 0.1.20261126`).
- **Targets**: `wasm-gc` (default), `wasm`, `js`, `native` (all 4 continuously tested on Linux CI).
- **Dependencies**: Pure MoonBit standard library only (`moonbitlang/core/json`, `moonbitlang/core/string`).

```bash
moon add TIMI0821/scxml
```

In your package's `moon.pkg`:

```text
import {
  "TIMI0821/scxml" @scxml,
}
```

## Quickstart

A runnable copy of this example lives in `examples/quickstart/main.mbt`:

```mbt check
///|
test "readme quickstart" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="idle">
    #|  <datamodel>
    #|    <data id="retries" expr="0"/>
    #|  </datamodel>
    #|  <state id="idle">
    #|    <transition event="start" target="working"/>
    #|  </state>
    #|  <state id="working">
    #|    <onentry><assign location="retries" expr="retries + 1"/></onentry>
    #|    <transition event="retry" cond="retries &lt; 3" target="working"/>
    #|    <transition event="done" target="completed"/>
    #|  </state>
    #|  <final id="completed"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  interp.send("start")
  interp.send("retry")
  interp.send("done")
  assert_true(interp.is_final())
  assert_eq(interp.get_var("retries"), Some(@scxml.DNumber(2.0)))
  let report = @scxml.model_check(interp.doc)
  assert_true(report.is_clean())
}
```

### Running the Examples & Expected Output

Run the minimal quickstart:

```bash
moon run examples/quickstart
```

Expected output:

```text
final=true, retries=2, active=[completed]
model_check: explored=7, clean=true
```

Run all 4 end-to-end showcase scenarios (Autonomous Drone parallel + deep history + watchdog timers, E-Commerce `<invoke>` sub-machine, Smart-Lock Formal Verification, and XState v5 JSON + Mermaid/DOT/SVG export):

```bash
moon run cmd/main
```

Expected output:

```text
================================================================
  MoonSCXML — W3C SCXML 1.0 Engine & Bounded Model Checker Demo
================================================================

[1/4] Autonomous Drone Controller (Parallel + Deep History + Timers)
  in_rtl_after_watchdog=true, restored_via_deep_history=true, final_docked=true, trace_steps=7

[2/4] Order & Payment Orchestrator (<invoke> Sub-Machine + <donedata>)
  order_fulfilled=true, captured_receipt=TX-9001

[3/4] Smart-Lock Protocol Formal Verification (Bounded Model Checker)
  explored_states=4, deadlocks=1, safety_violations=1, unreachable=1, legal_config_errors=0
  counterexample_trace=[override_open]

[4/4] XState v5 JSON Interop & Mermaid/DOT/SVG Export
  active_after_TIMER=[yellow], mermaid_chars=207, svg_chars=1820
```

## Verification Matrix (Promise → Implementation → Evidence)

| Promised Capability | Implementation | Executable Evidence |
| --- | --- | --- |
| Pure XML 1.0 parser & serializer | `xml.mbt`, `span.mbt` (`parse_xml`, `XmlElement::to_xml_string`) | `xml_parser_wbtest.mbt`, `comprehensive_test.mbt` |
| SCXML 1.0 AST & static validator | `ast.mbt`, `parser.mbt`, `validator.mbt` (`parse`, `validate`, `is_valid`) | `xml_parser_wbtest.mbt`, `comprehensive_test.mbt` |
| Embedded ECMAScript datamodel | `expr.mbt` (`eval_expr`, `exec_script`, `assign_location`, `DmValue`) | `expr_wbtest.mbt`, W3C IRP B.2 (`test452`/`453`/`561`/`562`) |
| W3C Appendix D statechart engine | `engine.mbt`, `scxml.mbt` (`start`, `run_events`, `Interpreter`) | `engine_wbtest.mbt`, **169/169 W3C IRP**, `property_invariants_test.mbt` |
| Bounded BFS model checker | `modelcheck.mbt` (`model_check`, `find_shortest_path`, `verify_legal_configuration`) | `modelcheck_wbtest.mbt`, `comprehensive_test.mbt`, `cmd/main` `[3/4]` |
| XState v5 JSON & Mermaid/DOT/SVG | `xstate.mbt`, `export.mbt` (`from_xstate_json`, `to_xstate_json`, `to_mermaid`, `to_dot`, `to_svg`) | `scxml_test.mbt`, `property_invariants_test.mbt`, `cmd/main` `[4/4]` |
| Multi-target release & benchmarks | `.github/workflows/ci.yml`, `bench_test.mbt` | 4-target CI (`wasm-gc`/`wasm`/`js`/`native`), `moon bench` |

## Official W3C SCXML 1.0 IRP Conformance

MoonSCXML pins the official W3C SCXML 1.0 Implementation Report Plan (IRP) ECMAScript conformance corpus (`testdata/w3c_irp/`, 218 files + official `manifest.xml`) and enforces a **100% mandatory CI gate** via `scripts/w3c_irp_harness.py`.

Reproduce locally:

```bash
moon build --target js --deny-warn
python3 scripts/w3c_irp_harness.py --ci-gate --min-mandatory-pct 100.0
```

| Conformance Category | Result |
| --- | --- |
| In-scope **mandatory** W3C SCXML 1.0 IRP assertions | **151 / 151 (100.0%)** |
| In-scope **optional** W3C SCXML 1.0 IRP assertions | **18 / 18 (100.0%)** |
| **Total in-scope W3C SCXML 1.0 IRP tests** | **169 / 169 (100.0%)** |
| Appendix D legal-configuration invariant violations | **0** |
| Out-of-scope manifest entries (explicitly categorized) | **31** (`manual`, `http_io`, `external_io`) |

See the complete per-test report in [docs/w3c-irp-report.md](docs/w3c-irp-report.md).

### Real Bugs Caught & Fixed by Verification

1. **Canonical XML serializer dropped executable content** (`4ca46bd`) — caught by our 200-step randomized XML round-trip property test (`property_invariants_test.mbt`).
2. **`<invoke><finalize>` missed `_event` binding & immediate child exit** (`4ca46bd`) — fixed ordering of `_event` binding and preserved invoke specs until `done.invoke.<id>` processing.
3. **W3C §3.8 / §3.9 block isolation & §4.9 error abort** (`2febecc`) — W3C `test376`/`test378` caught that sibling `<onentry>`/`<onexit>` blocks must isolate errors while `test152`/`test156`/`test159`/`test457` require aborting remaining statements inside the failing block.
4. **`<donedata>` errors, `_event` required keys, `<send>` target/sendid, and `Array.prototype.concat`** (`2febecc`) — resolved `test343`, `test488`, `test330`, `test332`, `test194`, `test525`, and `test460`.
5. **Appendix D `exitInterpreter()` `<onexit>`, `<invoke>` param/namelist scoping, `autoforward`, and child virtual clock** (`fbead9a`) — resolved `test207`, `test229`, `test236`, `test240`, `test243`, `test244`, `test245`, and `test554`.
6. **First-class JS functions, constructors, XML DOM helpers & whitespace normalization** (`53a081b`) — fixed `function(...)` vs global call lookahead and raw XML preservation in DOM objects, resolving `test224`, `test452`, `test453`, `test530`, `test561`, and `test562` to reach **169 / 169 (100.0%)**.

## Benchmarks

Reproducible with `moon bench --release --target wasm-gc` (measured on MoonBit `v1.0.0-rc1`, `wasm-gc`):

| Benchmark | Mean Time | Throughput |
| --- | ---: | ---: |
| `parse_scxml` + `validate` (parallel + history machine) | `24.23 µs` | ~41,200 docs/s |
| 100 W3C Appendix D macrosteps (parallel + history) | `286.92 µs` | **~348,500 macrosteps/s** |
| Bounded BFS `model_check` (full state-space exploration) | `7.31 ms` | ~137 verifications/s |
| XState v5 JSON + standalone SVG export pipeline | `22.36 µs` | ~44,700 exports/s |

## Explicit Scope Boundaries

MoonSCXML is intentionally a **pure, deterministic, sandboxed in-memory engine** with zero filesystem or network syscalls:

- **BasicHTTP Event I/O Processor (`#BasicHTTPEventProcessor`)**: Optional HTTP server I/O tests (`http_io`) are outside the core library scope (applications can bridge HTTP requests via `interp.send_event(...)`).
- **External URI loading (`file://` / HTTP `src=`)**: `<data src>`, `<script src>`, and `<invoke src>` external file fetches (`external_io`) are excluded to keep execution deterministic across `wasm-gc`, `wasm`, `js`, and `native`.
- **Manual W3C IRP tests**: Assertions marked `manual="true"` in `manifest.xml` require interactive external test harnesses.
- **ECMAScript datamodel**: Implements a practical pure-MoonBit ECMAScript subset covering SCXML expressions, statements, first-class functions, constructors, `Math`/`JSON`/`Array`/`Object`/`String` methods, and XML DOM helpers rather than a full ES2024 VM.

## Development & Verification

```bash
moon version --all
moon fmt --check
moon check --target wasm-gc --deny-warn
moon build --release --target wasm-gc --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon test --target js --deny-warn
moon bench --release --target wasm-gc
python3 scripts/w3c_irp_harness.py --ci-gate --min-mandatory-pct 100.0
```

## License & Third-Party Attribution

- **MoonSCXML source code**: Licensed under the [Apache License 2.0](LICENSE) (`Copyright 2026 TIMI0821`).
- **W3C SCXML 1.0 IRP test fixtures (`testdata/w3c_irp/`)**: Derived from the official W3C SCXML 1.0 Implementation Report Plan (via `tklab-tud/uscxml` ECMAScript transforms and W3C `manifest.xml`), governed by the W3C Software and Document Notice and License. See [testdata/w3c_irp/NOTICE.md](testdata/w3c_irp/NOTICE.md).
