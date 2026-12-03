# W3C SCXML 1.0 Implementation Report Plan (IRP) Conformance Report

Generated automatically by `python3 scripts/w3c_irp_harness.py --fetch` against the pinned upstream W3C SCXML 1.0 IRP corpus (`uscxml@11013b76a0` + `w3.org/Voice/2013/scxml-irp/manifest.xml`, fetched on demand and never redistributed in this repository).

## Summary

| Metric | Result |
| --- | --- |
| Total manifest test cases | **200** |
| In-scope mandatory tests passed | **157 / 157 (100.0%)** |
| In-scope optional tests passed | **21 / 21** |
| Total in-scope tests passed | **178 / 178 (100.0%)** |
| Appendix D legal-configuration violations | **0** |
| Out-of-scope (explicitly categorized) | **22** (`http_io`: 12, `manual`: 9, `missing_file`: 1) |
| Harness wall-clock runtime | 2.93s |

## Scope Boundaries (Honest Accounting)

MoonSCXML is a pure, deterministic, sandboxed Sans-I/O W3C SCXML 1.0 statechart engine (`<data src>` and `<invoke src/srcexpr>` are resolved via a pluggable pure `resolver` callback with zero host syscalls):
- `http_io`: Optional BasicHTTP Event I/O Processor (`#BasicHTTPEventProcessor`) tests requiring a live HTTP server.
- `manual`: W3C assertions marked `manual="true"` in `manifest.xml` requiring interactive human/harness intervention.
- `missing_file`: Manifest entry with no rendered ECMAScript `.scxml` fixture in the official W3C IRP corpus.

## Remaining In-Scope Failures (if any)

None — 100% of in-scope W3C SCXML 1.0 IRP tests pass!

## Full In-Scope Pass List

| Test ID | Spec | Conformance | Status | Steps |
| --- | --- | --- | --- | --- |
| `test355` | 3.2 | mandatory | PASS | 1 |
| `test576` | 3.2 | mandatory | PASS | 1 |
| `test364` | 3.3 | mandatory | PASS | 3 |
| `test372` | 3.7 | mandatory | PASS | 1 |
| `test570` | 3.7 | mandatory | PASS | 5 |
| `test375` | 3.8 | mandatory | PASS | 2 |
| `test376` | 3.8 | mandatory | PASS | 1 |
| `test377` | 3.9 | mandatory | PASS | 3 |
| `test378` | 3.9 | mandatory | PASS | 2 |
| `test387` | 3.10 | mandatory | PASS | 4 |
| `test579` | 3.10 | mandatory | PASS | 6 |
| `test580` | 3.10 | mandatory | PASS | 3 |
| `test388` | 3.10 | mandatory | PASS | 5 |
| `test396` | 3.12 | mandatory | PASS | 1 |
| `test399` | 3.12 | mandatory | PASS | 6 |
| `test401` | 3.12 | mandatory | PASS | 1 |
| `test402` | 3.12 | mandatory | PASS | 3 |
| `test403` | 3.13 | mandatory | PASS | 2 |
| `test404` | 3.13 | mandatory | PASS | 5 |
| `test405` | 3.13 | mandatory | PASS | 5 |
| `test406` | 3.13 | mandatory | PASS | 5 |
| `test407` | 3.13 | mandatory | PASS | 2 |
| `test409` | 3.13 | mandatory | PASS | 2 |
| `test411` | 3.13 | mandatory | PASS | 1 |
| `test412` | 3.13 | mandatory | PASS | 4 |
| `test413` | 3.13 | mandatory | PASS | 1 |
| `test416` | 3.13 | mandatory | PASS | 2 |
| `test417` | 3.13 | mandatory | PASS | 2 |
| `test419` | 3.13 | mandatory | PASS | 1 |
| `test421` | 3.13 | mandatory | PASS | 2 |
| `test422` | 3.13 | mandatory | PASS | 4 |
| `test423` | 3.13 | mandatory | PASS | 2 |
| `test503` | 3.13 | mandatory | PASS | 4 |
| `test504` | 3.13 | mandatory | PASS | 7 |
| `test505` | 3.13 | mandatory | PASS | 4 |
| `test506` | 3.13 | mandatory | PASS | 5 |
| `test533` | 3.13 | mandatory | PASS | 6 |
| `test144` | 4.2 | mandatory | PASS | 2 |
| `test147` | 4.3 | mandatory | PASS | 1 |
| `test148` | 4.3 | mandatory | PASS | 1 |
| `test149` | 4.3 | mandatory | PASS | 1 |
| `test150` | 4.6 | mandatory | PASS | 3 |
| `test151` | 4.6 | mandatory | PASS | 3 |
| `test152` | 4.6 | mandatory | PASS | 3 |
| `test153` | 4.6 | mandatory | PASS | 1 |
| `test155` | 4.6 | mandatory | PASS | 1 |
| `test156` | 4.6 | mandatory | PASS | 1 |
| `test525` | 4.6 | mandatory | PASS | 1 |
| `test158` | 4.9 | mandatory | PASS | 2 |
| `test159` | 4.9 | mandatory | PASS | 1 |
| `test276` | 5.3 | mandatory | PASS | 1 |
| `test277` | 5.3 | mandatory | PASS | 2 |
| `test279` | 5.3 | mandatory | PASS | 1 |
| `test280` | 5.3 | mandatory | PASS | 2 |
| `test550` | 5.3 | mandatory | PASS | 1 |
| `test551` | 5.3 | mandatory | PASS | 1 |
| `test552` | 5.3 | mandatory | PASS | 1 |
| `test286` | 5.4 | mandatory | PASS | 1 |
| `test287` | 5.4 | mandatory | PASS | 1 |
| `test487` | 5.4 | mandatory | PASS | 1 |
| `test294` | 5.5 | mandatory | PASS | 4 |
| `test527` | 5.6 | mandatory | PASS | 2 |
| `test528` | 5.6 | mandatory | PASS | 3 |
| `test529` | 5.6 | mandatory | PASS | 2 |
| `test298` | 5.7 | mandatory | PASS | 2 |
| `test343` | 5.7 | mandatory | PASS | 3 |
| `test488` | 5.7 | mandatory | PASS | 3 |
| `test302` | 5.8 | mandatory | PASS | 1 |
| `test303` | 5.8 | mandatory | PASS | 1 |
| `test304` | 5.8 | mandatory | PASS | 1 |
| `test309` | 5.9 | mandatory | PASS | 1 |
| `test310` | 5.9 | mandatory | PASS | 1 |
| `test311` | 5.9 | mandatory | PASS | 1 |
| `test312` | 5.9 | mandatory | PASS | 1 |
| `test344` | 5.9 | mandatory | PASS | 2 |
| `test318` | 5.10 | mandatory | PASS | 2 |
| `test319` | 5.10 | mandatory | PASS | 1 |
| `test321` | 5.10 | mandatory | PASS | 1 |
| `test322` | 5.10 | mandatory | PASS | 3 |
| `test323` | 5.10 | mandatory | PASS | 1 |
| `test324` | 5.10 | mandatory | PASS | 2 |
| `test325` | 5.10 | mandatory | PASS | 1 |
| `test326` | 5.10 | mandatory | PASS | 3 |
| `test329` | 5.10 | mandatory | PASS | 4 |
| `test330` | 5.10 | mandatory | PASS | 2 |
| `test331` | 5.10 | mandatory | PASS | 6 |
| `test332` | 5.10 | mandatory | PASS | 2 |
| `test333` | 5.10 | mandatory | PASS | 1 |
| `test335` | 5.10 | mandatory | PASS | 1 |
| `test336` | 5.10 | mandatory | PASS | 2 |
| `test337` | 5.10 | mandatory | PASS | 1 |
| `test338` | 5.10 | mandatory | PASS | 2 |
| `test339` | 5.10 | mandatory | PASS | 1 |
| `test342` | 5.10 | mandatory | PASS | 2 |
| `test346` | 5.10 | mandatory | PASS | 4 |
| `test172` | 6.2 | mandatory | PASS | 1 |
| `test173` | 6.2 | mandatory | PASS | 1 |
| `test174` | 6.2 | mandatory | PASS | 1 |
| `test175` | 6.2 | mandatory | PASS | 2 |
| `test176` | 6.2 | mandatory | PASS | 2 |
| `test179` | 6.2 | mandatory | PASS | 1 |
| `test183` | 6.2 | mandatory | PASS | 1 |
| `test185` | 6.2 | mandatory | PASS | 2 |
| `test186` | 6.2 | mandatory | PASS | 2 |
| `test187` | 6.2 | mandatory | PASS | 1 |
| `test194` | 6.2 | mandatory | PASS | 1 |
| `test198` | 6.2 | mandatory | PASS | 1 |
| `test199` | 6.2 | mandatory | PASS | 1 |
| `test200` | 6.2 | mandatory | PASS | 1 |
| `test205` | 6.2 | mandatory | PASS | 2 |
| `test521` | 6.2 | mandatory | PASS | 1 |
| `test553` | 6.2 | mandatory | PASS | 1 |
| `test207` | 6.3 | mandatory | PASS | 2 |
| `test208` | 6.3 | mandatory | PASS | 1 |
| `test210` | 6.3 | mandatory | PASS | 1 |
| `test215` | 6.4 | mandatory | PASS | 1 |
| `test216` | 6.4 | mandatory | PASS | 1 |
| `test220` | 6.4 | mandatory | PASS | 1 |
| `test223` | 6.4 | mandatory | PASS | 2 |
| `test224` | 6.4 | mandatory | PASS | 2 |
| `test225` | 6.4 | mandatory | PASS | 2 |
| `test226` | 6.4 | mandatory | PASS | 1 |
| `test228` | 6.4 | mandatory | PASS | 2 |
| `test229` | 6.4 | mandatory | PASS | 2 |
| `test232` | 6.4 | mandatory | PASS | 3 |
| `test233` | 6.4 | mandatory | PASS | 1 |
| `test234` | 6.4 | mandatory | PASS | 2 |
| `test235` | 6.4 | mandatory | PASS | 1 |
| `test236` | 6.4 | mandatory | PASS | 3 |
| `test237` | 6.4 | mandatory | PASS | 2 |
| `test239` | 6.4 | mandatory | PASS | 2 |
| `test240` | 6.4 | mandatory | PASS | 2 |
| `test241` | 6.4 | mandatory | PASS | 2 |
| `test242` | 6.4 | mandatory | PASS | 2 |
| `test243` | 6.4 | mandatory | PASS | 1 |
| `test244` | 6.4 | mandatory | PASS | 1 |
| `test245` | 6.4 | mandatory | PASS | 1 |
| `test247` | 6.4 | mandatory | PASS | 1 |
| `test252` | 6.4 | mandatory | PASS | 2 |
| `test253` | 6.4 | mandatory | PASS | 3 |
| `test530` | 6.4 | mandatory | PASS | 1 |
| `test554` | 6.4 | mandatory | PASS | 1 |
| `test278` | B.2 | optional | PASS | 1 |
| `test444` | B.2 | optional | PASS | 1 |
| `test445` | B.2 | optional | PASS | 1 |
| `test448` | B.2 | optional | PASS | 2 |
| `test449` | B.2 | optional | PASS | 1 |
| `test451` | B.2 | optional | PASS | 1 |
| `test452` | B.2 | optional | PASS | 1 |
| `test453` | B.2 | optional | PASS | 1 |
| `test456` | B.2 | optional | PASS | 1 |
| `test446` | B.2 | optional | PASS | 2 |
| `test557` | B.2 | optional | PASS | 2 |
| `test558` | B.2 | optional | PASS | 2 |
| `test560` | B.2 | optional | PASS | 1 |
| `test578` | B.2 | optional | PASS | 1 |
| `test561` | B.2 | optional | PASS | 1 |
| `test562` | B.2 | optional | PASS | 1 |
| `test569` | B.2 | optional | PASS | 1 |
| `test457` | B.2 | optional | PASS | 4 |
| `test459` | B.2 | optional | PASS | 1 |
| `test460` | B.2 | optional | PASS | 1 |
| `test189` | C.1 | mandatory | PASS | 1 |
| `test190` | C.1 | mandatory | PASS | 2 |
| `test191` | C.1 | mandatory | PASS | 1 |
| `test192` | C.1 | mandatory | PASS | 2 |
| `test193` | C.1 | optional | PASS | 2 |
| `test347` | C.1 | mandatory | PASS | 2 |
| `test348` | C.1 | mandatory | PASS | 1 |
| `test349` | C.1 | mandatory | PASS | 2 |
| `test350` | C.1 | mandatory | PASS | 1 |
| `test351` | C.1 | mandatory | PASS | 4 |
| `test352` | C.1 | mandatory | PASS | 2 |
| `test354` | C.1 | mandatory | PASS | 4 |
| `test495` | C.1 | mandatory | PASS | 2 |
| `test496` | C.1 | mandatory | PASS | 1 |
| `test500` | C.1 | mandatory | PASS | 1 |
| `test501` | C.1 | mandatory | PASS | 1 |
