# MoonSCXML (`TIMI0821/scxml`)

[![CI](https://github.com/TIMI0821/scxml/actions/workflows/ci.yml/badge.svg)](https://github.com/TIMI0821/scxml/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-TIMI0821%2Fscxml-blue)](https://mooncakes.io/docs/TIMI0821/scxml)
[![W3C SCXML 1.0 IRP](https://img.shields.io/badge/W3C%20SCXML%201.0%20IRP-178%2F178%20(100%25)-brightgreen)](docs/w3c-irp-report.md)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-green.svg)](LICENSE)

Pure MoonBit implementation of the **W3C SCXML 1.0 Statechart Engine**, **Bounded BFS & CTL Liveness Model Checker**, **Crash-Recovery JSON Snapshot Persistence**, **Bidirectional XState v5 JSON Interop**, and **Mermaid / Graphviz DOT / Standalone SVG Visualizers** — zero external registry dependencies, bit-for-bit deterministic across all 4 MoonBit targets (`wasm-gc`, `wasm`, `js`, `native`), and passing **178 / 178 (100.0%)** of all in-scope official W3C SCXML 1.0 IRP conformance tests (`157 / 157` mandatory + `21 / 21` optional, `0` Appendix D legal-configuration violations).

```mermaid
flowchart LR
  Input["SCXML 1.0 XML / XState v5 JSON"] --> Parse["XML 1.0 + SCXML AST & Static Validator"]
  Parse --> Engine["W3C Appendix D Engine\n(Parallel, History, Virtual Clock, <invoke>, Sans-I/O Resolver)"]
  Parse --> Verify["Bounded Model Checker\n(Deadlocks, Multi-Invariants, CTL AG EF Liveness)"]
  Engine --> Snap["JSON Snapshot / Restore\n& Structured Trace Export"]
  Engine --> Viz["SCXML XML / XState v5 JSON\nMermaid / DOT / SVG"]
  Verify --> Viz
```

## Ecosystem Comparison (Audited 2026-12-02 across 4,205 mooncakes.io Packages)

Prior to `TIMI0821/scxml`, zero packages on `mooncakes.io` implemented W3C SCXML 1.0, Harel Statecharts, or XState interop. Closest existing state/workflow libraries serve different problem layers:

| Capability | [`Rz-coder8848/moon-fsm`](https://mooncakes.io/docs/Rz-coder8848/moon-fsm) (`0.3.0`) | [`Lyl66655/moonbit-workflow-engine`](https://mooncakes.io/docs/Lyl66655/moonbit-workflow-engine) (`0.1.4`) | [`LAOBIAO656/moonreplaykit`](https://mooncakes.io/docs/LAOBIAO656/moonreplaykit) (`0.2.0`) | **MoonSCXML (`TIMI0821/scxml`)** |
| --- | :---: | :---: | :---: | :---: |
| Standard W3C SCXML 1.0 XML parser & serializer | No | No | No | **Yes** |
| W3C Appendix D LCCA / conflict preemption | No | Custom HSM | Replay only | **Yes (Verified)** |
| Orthogonal `<parallel>` & `done.state.<id>` | No | Limited | No | **Yes** |
| Shallow & deep `<history>` restoration | No | No | No | **Yes** |
| W3C §B.1 Null & §B.2 ECMAScript (ES5) datamodel (`In()`, short-circuit, closures, `RegExp`, loops, `try/catch`, HOFs, DOM) | No | No | No | **Yes** |
| Sans-I/O `ResourceResolver` (`<data src>`, `<invoke src>`) | No | No | No | **Yes** |
| Deterministic virtual clock & recursive active sub-machine JSON snapshots | No | No | Replay only | **Yes** |
| Timer- & child-aware BFS + CTL `AG EF` liveness model checker | No | No | No | **Yes** |
| Bidirectional XState v5 JSON & Mermaid / DOT / SVG | No | No | No | **Yes** |
| Official W3C SCXML 1.0 IRP Conformance Suite | No | No | No | **178 / 178 (100.0%)** |

## Installation & Toolchain

- **Toolchain**: `moonc >= 1.0.0-rc1` (verified on `moonc v1.0.0-rc1+3c0520448`, `moon 0.1.20261126`).
- **Targets**: `wasm-gc` (default), `wasm`, `js`, `native` — verified bit-for-bit identical in Linux CI.
- **Dependencies**: Pure MoonBit standard library only (`moonbitlang/core/json`, `moonbitlang/core/math`, `moonbitlang/core/string`).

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
  // Persist mid-flight state to JSON snapshot and restore cleanly
  let snap = interp.export_snapshot_string()
  let resumed = @scxml.Interpreter::restore_snapshot_string(interp.doc, snap)
  resumed.send("done")
  assert_true(resumed.is_final())
  assert_eq(resumed.get_var("retries"), Some(@scxml.DNumber(2.0)))
  let report = @scxml.model_check(interp.doc)
  assert_true(report.is_clean())
  assert_true(@scxml.check_liveness(interp.doc).is_live())
}
```

### Running the Examples & Expected Output

1. **Minimal Quickstart** (`moon run examples/quickstart`):

```text
final=true, retries=2, active=[completed]
model_check: explored=7, clean=true
```

2. **RFC 9293 TCP Connection Lifecycle Formal Verification** (`moon run examples/tcp_protocol_verifier`):

```text
=== RFC 9293 TCP Statechart Formal Verification ===
static_valid=true
explored_states=11, unreachable=0, deadlocks=0, legal_config_errors=0
liveness_AG_EF_CLOSED=true, trap_states=0
shortest_path_to_ESTABLISHED=[active_open -> rcv_syn_ack]
reachability_mermaid_chars=813, svg_chars=7527
```

3. **Order Fulfillment Saga with Sans-I/O `<invoke src>` & Live Active Sub-Machine Crash-Recovery Snapshot** (`moon run examples/snapshot_workflow`):

```text
=== Order Saga Active Sub-Machine Crash-Recovery Demo ===
snapshot_bytes=1537, active_children_before=1, active_children_after_restore=1
receipt=REC-299, final_completed=true
```

4. **All 4 Built-in CLI Showcase Scenarios** (`moon run cmd/main`):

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
| SCXML 1.0 AST & static validator | `ast.mbt`, `parser.mbt`, `validator.mbt` (`parse`, `validate`, `is_valid`) | `xml_parser_wbtest.mbt`, `edge_cases_test.mbt` |
| W3C §B.1 Null & §B.2 ECMAScript (ES5) datamodel | `expr.mbt`, `regexp.mbt` (`eval_expr`, `exec_script`, `assign_location`, `DmValue`) | `expr_wbtest.mbt`, `es5_datamodel_test.mbt`, `redteam_v050_test.mbt`, W3C IRP §B.2 (21/21) |
| W3C Appendix D engine + Sans-I/O `ResourceResolver` | `engine.mbt`, `scxml.mbt` (`start`, `Interpreter`, `resolver~`, `active_invoke_ids`) | `engine_wbtest.mbt`, **178/178 W3C IRP**, `property_invariants_test.mbt` |
| Recursive JSON snapshot v2 (incl. active `<invoke>` children, closures & `RegExp`) & trace | `snapshot.mbt` (`export_snapshot`, `restore_snapshot`, `export_trace_json`) | `snapshot_wbtest.mbt`, `redteam_v050_test.mbt`, `examples/snapshot_workflow` |
| Timer- & child-aware BFS + CTL `AG EF` liveness model checker | `modelcheck.mbt` (`model_check`, `check_liveness`, `check_invariants`, `to_reachability_mermaid`) | `modelcheck_wbtest.mbt`, `examples/tcp_protocol_verifier` |
| XState v5 JSON & Mermaid/DOT/SVG | `xstate.mbt`, `export.mbt` (`from_xstate_json`, `to_xstate_json`, `to_mermaid`, `to_dot`, `to_svg`) | `scxml_test.mbt`, `edge_cases_test.mbt`, `property_invariants_test.mbt` |
| Cross-backend determinism & benchmarks | `.github/workflows/ci.yml`, `bench_test.mbt` | 4-target CI (`wasm-gc`==`js`==`native` diff), `moon bench` |

## Official W3C SCXML 1.0 IRP Conformance

To keep this repository and the `mooncakes.io` package **100% original Apache-2.0 code** with **zero third-party fixture redistribution**, MoonSCXML does **not** vendor W3C test files. Instead, `scripts/w3c_irp_harness.py --fetch` downloads the pinned upstream W3C SCXML 1.0 IRP corpus (`tklab-tud/uscxml@11013b76a0` + `https://www.w3.org/Voice/2013/scxml-irp/manifest.xml`) on demand into a gitignored cache (`testdata/w3c_irp_cache/`) and enforces a **100% mandatory CI gate** on every push. Offline `moon test` independently runs **69 original Apache-2.0 tests** (including `w3c_spec_conformance_test.mbt`, `es5_datamodel_test.mbt`, `redteam_v050_test.mbt`, recursive active-child snapshot tests, timer-aware model-checking tests, and randomized Appendix D fuzzing).

Reproduce locally:

```bash
moon build --target js --deny-warn
python3 scripts/w3c_irp_harness.py --fetch --ci-gate --min-mandatory-pct 100.0
```

| Conformance Category | Result |
| --- | --- |
| In-scope **mandatory** W3C SCXML 1.0 IRP assertions | **157 / 157 (100.0%)** |
| In-scope **optional** W3C SCXML 1.0 IRP assertions | **21 / 21 (100.0%)** |
| **Total in-scope W3C SCXML 1.0 IRP tests** | **178 / 178 (100.0%)** |
| Appendix D legal-configuration invariant violations | **0** |
| Out-of-scope manifest entries (explicitly categorized) | **22** (`http_io`: 12, `manual`: 9, `missing_file`: 1) |

See the complete per-test report in [docs/w3c-irp-report.md](docs/w3c-irp-report.md).

### Real Bugs Caught & Fixed by Verification

1. **Canonical XML serializer dropped executable content** (`4ca46bd`) — caught by our 200-step randomized XML round-trip property test (`property_invariants_test.mbt`).
2. **`<invoke><finalize>` missed `_event` binding & immediate child exit** (`4ca46bd`) — fixed ordering of `_event` binding and preserved invoke specs until `done.invoke.<id>` processing.
3. **W3C §3.8 / §3.9 block isolation & §4.9 error abort** (`2febecc`) — W3C `test376`/`test378` caught that sibling `<onentry>`/`<onexit>` blocks must isolate errors while `test152`/`test156`/`test159`/`test457` require aborting remaining statements inside the failing block.
4. **`<donedata>` errors, `_event` required keys, `<send>` target/sendid, and `Array.prototype.concat`** (`2febecc`) — resolved `test343`, `test488`, `test330`, `test332`, `test194`, `test525`, and `test460`.
5. **Appendix D `exitInterpreter()` `<onexit>`, `<invoke>` param/namelist scoping, `autoforward`, and child virtual clock** (`fbead9a`) — resolved `test207`, `test229`, `test236`, `test240`, `test243`, `test244`, `test245`, and `test554`.
6. **First-class JS functions, constructors, XML DOM helpers & whitespace normalization** (`53a081b`) — fixed `function(...)` vs global call lookahead and raw XML preservation in DOM objects (`test224`, `test452`, `test453`, `test530`, `test561`, `test562`).
7. **Sans-I/O `ResourceResolver` & `instanceof`** (`d857366`) — added pluggable `<data src>` / `<invoke src/srcexpr>` resolution without host syscalls (`test216`, `test226`, `test239`, `test242`, `test276`, `test446`, `test552`, `test557`, `test558`) to reach **178 / 178 (100.0%)**.
8. **XState v5 root `"type": "parallel"` machines** (`a433673`) — caught by `edge_cases_test.mbt`; root parallel configs now wrap regions inside a top-level `<parallel>` node.
9. **Lossless active `<invoke>` sub-machine snapshots & timer-only model-checking transitions** (`34af3a5`, `925d839`) — upgraded `clone_state()` and snapshot schema v2 to recursively persist active child sessions + child timers, and added relative pending timers + active child fingerprints across all 5 model-checking APIs.
10. **True short-circuit `&&`/`||`/`?:`, lexical closures, `RegExp`, sibling `<onentry>` export isolation, and W3C §B.1 `NullDatamodel` enforcement** (`v0.5.0`) — eliminated eager RHS evaluation crashes, added `DClosure`/`DRegExp`/function hoisting/`arguments`/`instanceof UserCtor` + lossless v2 snapshot persistence, preserved per-block `<onentry>`/`<onexit>` XML round-tripping, enforced `datamodel="null"`, and removed the 24h timer exploration cap.

## Benchmarks

Reproducible with `moon bench --release --target wasm-gc` (measured on MoonBit `v1.0.0-rc1`, `wasm-gc`):

| Benchmark | Mean Time | Throughput |
| --- | ---: | ---: |
| `parse_scxml` + `validate` (parallel + history machine) | `24.23 µs` | ~41,200 docs/s |
| 100 W3C Appendix D macrosteps (parallel + history) | `286.92 µs` | **~348,500 macrosteps/s** |
| Bounded BFS `model_check` (full state-space exploration) | `7.31 ms` | ~137 verifications/s |
| XState v5 JSON + standalone SVG export pipeline | `22.36 µs` | ~44,700 exports/s |

## Explicit Scope Boundaries

MoonSCXML is intentionally a **pure, deterministic, sandboxed Sans-I/O engine** with zero filesystem or network syscalls inside the core library:

- **BasicHTTP Event I/O Processor (`#BasicHTTPEventProcessor`, 12 tests)**: Optional HTTP server I/O tests require a live HTTP daemon (host applications can bridge HTTP requests via `interp.send_event(...)`).
- **Manual W3C IRP tests (9 tests)**: Assertions marked `manual="true"` in `manifest.xml` require interactive external test harnesses.
- **W3C SCXML 1.0 Data Models (§B.1 Null & §B.2 ECMAScript)**: Implements both the normative **Null Data Model (`datamodel="null"`)** (enforcing `In()`-only conditions, ignoring `<data>`/`<script>`, and raising `error.execution` on `<assign>`) and the **ECMAScript Data Model (`datamodel="ecmascript"`, ES5 standard semantics per W3C SCXML 1.0 Recommendation — true short-circuit `&&`/`||`/`?:`, lexical closures, function hoisting, `arguments`, `instanceof`, pure-MoonBit `RegExp` literals & methods, loops, `switch`, `try`/`catch`/`finally`, `throw`, bitwise/shift ops, `delete`, nested assignments, `this`-bound methods, arrow functions, higher-order `Array` methods, `String`/`Object`/`Math`/`Number`/`JSON`/`Error`, and §B.2.8 XML DOM helpers). Non-deterministic host/browser APIs (`window`, live wall-clock `Date.now()`, `Math.random()`, async `Promise`/network I/O) are excluded by design to preserve bit-for-bit determinism across `wasm-gc`, `wasm`, `js`, and `native`.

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
python3 scripts/w3c_irp_harness.py --fetch --ci-gate --min-mandatory-pct 100.0
```

## License

- **MoonSCXML (`TIMI0821/scxml`)**: 100% original code licensed under the OSI-approved [Apache License 2.0](LICENSE) (`Copyright 2026 TIMI0821`).
- **External Conformance Fixtures**: No third-party W3C or `uscxml` test fixtures are vendored or redistributed in this repository or in the `mooncakes.io` package. Running `scripts/w3c_irp_harness.py --fetch` downloads upstream fixtures directly from W3C / `tklab-tud/uscxml` at test time into a gitignored local cache for independent conformance verification.
