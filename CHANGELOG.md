# Changelog

All notable changes to **MoonSCXML (`TIMI0821/scxml`)** are documented in this file.

## [0.5.0] - 2026-12-05

### Added & Hardened (ES5 Datamodel, Snapshot Fidelity & Spec Edge Cases)
- **Pure MoonBit ES5 `RegExp` Engine (`regexp.mbt` + `expr.mbt`)**:
  - Added `/pattern/flags` literal lexing (with division `/` & `/=` disambiguation), `new RegExp(pat, flags)` / `RegExp(pat, flags)`, `RegExp.prototype.test` / `.exec`, properties (`source`, `flags`, `global`, `ignoreCase`), `instanceof RegExp`, and regex-powered `String.prototype.match`, `.search`, `.replace` (`g`/`i`), and `.split`.
- **True ES5 Short-Circuit Evaluation, Lexical Closures, Hoisting, `arguments` & `instanceof UserCtor` (`expr.mbt`)**:
  - Fixed eager evaluation in `&&`, `||`, and `?:` so guard expressions like `obj && obj.nested.id === 1` and `arr.length > 0 ? arr[0].id : 'x'` never throw or execute skipped side effects.
  - Added `DmValue::DClosure` with shared mutable lexical scope capture (supporting curried functions, stateful counters, and HOF callbacks), `arguments` array binding, ES5 §10.5 top-level `function` declaration hoisting, and user constructor tagging for `instanceof UserCtor`.
- **Lossless v2 Snapshot Persistence for Closures, Functions, `RegExp` & `_event` (`snapshot.mbt`)**:
  - Upgraded `export_snapshot` / `restore_snapshot` to preserve `DFunc`, stateful `DClosure` (including captured lexical variables), `DRegExp`, `DUndefined` inside nested objects/arrays, and `_event`, verified including 2-level nested active `<invoke>` (`parent -> child -> grandchild`).
- **W3C §3.8/§3.9 `<onentry>`/`<onexit>` Block Export Isolation, §B.1 `NullDatamodel` Enforcement & Unbounded Timer Horizon (`export.mbt`, `engine.mbt`, `modelcheck.mbt`)**:
  - `to_scxml_xml` now preserves separate `<onentry>`/`<onexit>` elements for each sibling `Block` so W3C block error isolation survives XML round-trips and active-child snapshots.
  - Enforced W3C SCXML 1.0 §B.1 `NullDatamodel` semantics (`<assign>` raises `error.execution`, `<data>`/`<script>` ignored, `In()` predicates supported).
  - Removed the 24-hour cap in `expand_transitions` so model checking explores arbitrarily long-horizon timers (e.g. 7-day timeouts).
- **Red-Team Regression Suite (`redteam_v050_test.mbt`)**: Expanded offline Apache-2.0 MoonBit tests to **69 / 69** alongside **178 / 178 (100.0%)** W3C SCXML 1.0 IRP conformance.

## [0.4.0] - 2026-12-05

### Added & Fixed
- **Lossless Active `<invoke>` Sub-Machine Cloning & Snapshot v2 (`34af3a5`)**:
  - `Interpreter::clone_state()` now recursively deep-clones all active `invoked_children`, `invoke_owners`, `invoke_specs`, queues, and pending timers; added `Interpreter::active_invoke_ids()`.
  - Snapshot schema v2 (backwards-compatible with v1) recursively persists and restores live active `<invoke>` child sub-machines (canonical child XML via upgraded `to_scxml_xml` including `<invoke>` & `<donedata>`, owning state validation, invoke spec index, child datamodel, history, and child virtual-clock timers).
  - Upgraded `examples/snapshot_workflow` to demonstrate mid-flight active `<invoke>` sub-machine crash recovery (`active_children_before=1`, `active_children_after_restore=1`, `receipt=REC-299`).
- **Timer-Aware & Active-Child-Aware Model Checking (`925d839`)**:
  - `state_fingerprint()` now encodes canonical sorted pending timers (relative remaining delay `fire_at_ms - now_ms`, event, target, payload) and recursive active child session fingerprints, ensuring targetless timer-only transitions and timer cancellations are never missed.
  - Unified `expand_transitions()` across ALL five verification APIs (`model_check`, `find_shortest_path`, `check_liveness`, `check_invariants`, `to_reachability_mermaid`) to explore both external events and earliest parent/child `@advance(Δms)` timers.
- **Full W3C SCXML 1.0 §B.1 Null & §B.2 ECMAScript (ES5 Core) Data Model (`d48b2aa`, `0aba1f1`)**:
  - Implemented full ES5 control flow (`while`, `do..while`, `for`, `for..in`, `switch` with fallthrough/default, `try`/`catch`/`finally`, `throw`, `break`, `continue`), bitwise & shift operators (`&`, `|`, `^`, `~`, `<<`, `>>`, `>>>`), `delete`, nested compound/indexed lvalue assignments, `this`-bound object methods, arrow functions, higher-order `Array` methods (`map`, `filter`, `reduce`, `forEach`, `some`, `every`, `find`, `sort`, `slice`, `splice`, `shift`, `unshift`, `reverse`), and full `String`/`Object`/`Math`/`Number`/`Error`/XML DOM built-ins.
  - Offline test suite expanded to **60 / 60** original Apache-2.0 MoonBit tests alongside **178 / 178 (100.0%)** on-demand official W3C SCXML 1.0 IRP tests.

## [0.3.0] - 2026-12-03

### Changed (Licensing & Distribution Hygiene)
- **Zero Third-Party Fixture Redistribution**: Removed vendored `testdata/w3c_irp/` third-party XML files from both the Git repository and the published `mooncakes.io` package so 100% of all distributed files are original `Apache-2.0` code authored by `TIMI0821`.
- **On-Demand Pinned W3C IRP Fetcher**: Upgraded `scripts/w3c_irp_harness.py` (`--fetch`) to download the pinned upstream W3C SCXML 1.0 IRP fixtures (`tklab-tud/uscxml@11013b76a0` + `w3.org/Voice/2013/scxml-irp/manifest.xml`) on demand into gitignored `testdata/w3c_irp_cache/`, continuing to enforce **178 / 178 (100.0%)** in CI without redistributing third-party files.

### Added
- **`w3c_spec_conformance_test.mbt`**: 10 new 100%-original `Apache-2.0` offline conformance tests covering W3C SCXML 1.0 §3.2, §3.8–3.10, §4.6, §5.7, §5.10, §6.2, §6.4, and Appendix D (bringing the offline `moon test` suite to **50 / 50**).

## [0.2.0] - 2026-12-03

### Added
- **Sans-I/O Pluggable `ResourceResolver`** (`resolver~ : ((String) -> String?)?` on `Interpreter::new` and `start`): resolves `<data src>` (JSON, XML DOM, space-normalized text) and `<invoke src/srcexpr>` cleanly with zero host syscalls across `wasm-gc`, `wasm`, `js`, and `native`.
- **Versioned JSON Snapshot Persistence & Crash-Recovery Restore** (`snapshot.mbt`): `export_snapshot`, `export_snapshot_string`, `restore_snapshot`, `restore_snapshot_string` (with full W3C Appendix D legal-configuration integrity checks), and `export_trace_json`.
- **CTL Liveness & Livelock Verification + Multi-Invariant Checking + Reachability Graph Export** (`modelcheck.mbt`): `check_liveness` (`AG EF goal` via reverse BFS over the explored state graph), `check_invariants`, and `to_reachability_mermaid`.
- **ECMAScript `instanceof` operator** (`Array`, `Object`, `Function`) in `expr.mbt`.
- **Two Production Domain Examples**:
  - `examples/tcp_protocol_verifier`: Full RFC 9293 TCP connection lifecycle statechart formally verified for reachability, deadlock-freedom, and `AG EF (In('CLOSED'))` liveness.
  - `examples/snapshot_workflow`: Order fulfillment saga demonstrating Sans-I/O `<invoke src>`, mid-flight JSON snapshot persistence, crash recovery on a fresh interpreter, and persisted virtual-clock timer continuation.
- **Cross-Backend Determinism CI Gate** (`.github/workflows/ci.yml`): verifies byte-for-byte identical outputs across `wasm-gc`, `js`, and `native` on all 4 executable targets plus release benchmarks.

### Fixed
- **XState v5 root `"type": "parallel"` machines** (`a433673`): wrap root parallel regions inside a top-level `<parallel>` node instead of mutually exclusive compound states.

### Conformance Milestone
- Official W3C SCXML 1.0 IRP suite expanded from `169 / 169` to **`178 / 178` (100.0%)** — including **`157 / 157` (100.0%) mandatory** and **`21 / 21` (100.0%) optional** assertions (100% of all non-HTTP, non-manual fixtures in the W3C SCXML 1.0 Recommendation), with **0** Appendix D legal-configuration violations.

## [0.1.0] - 2026-12-03

### Added
- Initial public release of **MoonSCXML (`TIMI0821/scxml`)** on `mooncakes.io`: pure MoonBit XML 1.0 parser, W3C SCXML 1.0 AST & static validator, embedded ECMAScript evaluator, W3C Appendix D execution engine, bounded BFS model checker, bidirectional XState v5 JSON interop, Mermaid/DOT/SVG visualizers, randomized property fuzzing, `moon bench` suite, and `169 / 169` (100.0%) W3C IRP pass rate.
