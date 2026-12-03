# Changelog

All notable changes to **MoonSCXML (`TIMI0821/scxml`)** are documented in this file.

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
- Initial public release of **MoonSCXML (`TIMI0821/scxml`)** on `mooncakes.io`: pure MoonBit XML 1.0 parser, W3C SCXML 1.0 AST & static validator, embedded ECMAScript-subset evaluator, W3C Appendix D execution engine, bounded BFS model checker, bidirectional XState v5 JSON interop, Mermaid/DOT/SVG visualizers, randomized property fuzzing, `moon bench` suite, and `169 / 169` (100.0%) W3C IRP pass rate.
