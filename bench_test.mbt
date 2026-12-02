///|
/// Reproducible `moon bench` performance benchmarks for MoonSCXML.
/// Run with: `moon bench --release --target wasm-gc`
let bench_machine_xml : String =
  #|<?xml version="1.0" encoding="UTF-8"?>
  #|<scxml xmlns="http://www.w3.org/2005/07/scxml" version="1.0" datamodel="ecmascript" initial="system">
  #|  <datamodel>
  #|    <data id="count" expr="0"/>
  #|  </datamodel>
  #|  <parallel id="system">
  #|    <state id="motor" initial="idle">
  #|      <history id="motor_h" type="deep"><transition target="idle"/></history>
  #|      <state id="idle">
  #|        <transition event="start" target="running"/>
  #|      </state>
  #|      <state id="running">
  #|        <onentry><assign location="count" expr="count + 1"/></onentry>
  #|        <transition event="tick" target="running"/>
  #|        <transition event="stop" target="idle"/>
  #|      </state>
  #|    </state>
  #|    <state id="sensor" initial="ok">
  #|      <state id="ok">
  #|        <transition event="warn" target="degraded"/>
  #|      </state>
  #|      <state id="degraded">
  #|        <transition event="recover" target="ok"/>
  #|      </state>
  #|    </state>
  #|    <transition event="halt" target="halted"/>
  #|  </parallel>
  #|  <state id="halted">
  #|    <transition event="resume" target="motor_h"/>
  #|  </state>
  #|</scxml>

///|
test "bench: parse_scxml + validate parallel statechart" (b : @bench.T) {
  b.bench(fn() {
    let doc = @scxml.parse_scxml(bench_machine_xml) catch {
      _ => abort("parse failed")
    }
    let ok = @scxml.is_valid(doc)
    b.keep(ok)
  })
}

///|
test "bench: 100 Appendix D macrosteps on parallel+history statechart" (
  b : @bench.T,
) {
  let doc = @scxml.parse_scxml(bench_machine_xml) catch {
    _ => abort("parse failed")
  }
  b.bench(fn() {
    let interp = @scxml.Interpreter::new(doc, record_trace=false)
    interp.start()
    for _ in 0..<25 {
      interp.send("start")
      interp.send("warn")
      interp.send("halt")
      interp.send("resume")
    }
    b.keep(interp.step_count)
  })
}

///|
test "bench: bounded BFS model_check full state-space exploration" (
  b : @bench.T,
) {
  let doc = @scxml.parse_scxml(bench_machine_xml) catch {
    _ => abort("parse failed")
  }
  b.bench(fn() {
    let report = @scxml.model_check(doc, max_states=256)
    b.keep(report.explored_states)
  })
}

///|
test "bench: XState v5 JSON + SVG export pipeline" (b : @bench.T) {
  let doc = @scxml.parse_scxml(bench_machine_xml) catch {
    _ => abort("parse failed")
  }
  b.bench(fn() {
    let xs = @scxml.to_xstate_json(doc)
    let svg = @scxml.to_svg(doc, active=["running", "ok"])
    b.keep(xs.stringify().length() + svg.length())
  })
}
