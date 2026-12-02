///|
/// Black-box tests for XState v5 JSON bidirectional interop, canonical SCXML XML
/// round-trip, and Mermaid / Graphviz DOT / SVG diagram exporters.

///|
test "xstate: bidirectional XState v5 JSON -> SCXML -> execute -> XState JSON round-trip" {
  let xstate_src =
    #|{
    #|  "id": "trafficLight",
    #|  "initial": "green",
    #|  "states": {
    #|    "green":  { "on": { "TIMER": "yellow" } },
    #|    "yellow": { "on": { "TIMER": "red" } },
    #|    "red":    { "on": { "TIMER": "green", "SHUTDOWN": "off" } },
    #|    "off":    { "type": "final" }
    #|  }
    #|}
  let doc = @scxml.parse_xstate_json(xstate_src)
  assert_true(@scxml.is_valid(doc))

  // Execute imported XState machine directly on W3C Appendix D engine!
  let interp = @scxml.start_xstate(xstate_src)
  assert_true(interp.is_in("green"))
  interp.send("TIMER")
  assert_true(interp.is_in("yellow"))
  interp.send("TIMER")
  assert_true(interp.is_in("red"))
  interp.send("SHUTDOWN")
  assert_true(interp.is_in("off"))
  assert_true(interp.is_final())

  // Export to W3C SCXML XML and re-parse
  let xml = @scxml.to_scxml_xml(doc)
  assert_true(xml.contains("<scxml"))
  assert_true(xml.contains("<final id=\"off\""))
  let reparsed = @scxml.parse(xml)
  assert_true(@scxml.is_valid(reparsed))

  // Export back to XState v5 JSON
  let back_json = @scxml.to_xstate_json(reparsed).stringify()
  assert_true(back_json.contains("\"trafficLight\""))
  assert_true(back_json.contains("\"yellow\""))
}

///|
test "visualizers: Mermaid, Graphviz DOT, and SVG export with active highlights" {
  let src =
    #|<scxml name="drone" version="1.0" initial="mission">
    #|  <parallel id="mission">
    #|    <state id="nav" initial="takeoff">
    #|      <state id="takeoff"><transition event="airborne" target="cruise"/></state>
    #|      <state id="cruise"/>
    #|    </state>
    #|    <state id="battery" initial="nominal">
    #|      <state id="nominal"><transition event="low_bat" target="rtl"/></state>
    #|      <state id="rtl"/>
    #|    </state>
    #|  </parallel>
    #|</scxml>
  let doc = @scxml.parse(src)
  let interp = @scxml.Interpreter::new(doc)
  interp.start()
  interp.send("airborne")
  let active = interp.active_states()

  let mmd = @scxml.to_mermaid(doc, active~)
  assert_true(mmd.contains("stateDiagram-v2"))
  assert_true(mmd.contains("--"))
  assert_true(mmd.contains("class cruise active"))

  let dot = @scxml.to_dot(doc, active~)
  assert_true(dot.contains("digraph \"drone\""))
  assert_true(dot.contains("cluster_mission"))
  assert_true(dot.contains("#16a34a"))

  let svg = @scxml.to_svg(doc, active~)
  assert_true(svg.contains("<svg"))
  assert_true(svg.contains("MoonSCXML: drone"))
  assert_true(svg.contains("#dcfce7"))
}
