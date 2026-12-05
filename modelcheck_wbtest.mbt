///|
test "modelcheck: finds shortest counterexample for safety violation, deadlock, and unreachable state" {
  let src =
    #|<scxml version="1.0" initial="system" datamodel="ecmascript">
    #|  <parallel id="system">
    #|    <state id="alarm" initial="disarmed">
    #|      <state id="disarmed"><transition event="arm" target="armed"/></state>
    #|      <state id="armed"><transition event="disarm" target="disarmed"/></state>
    #|    </state>
    #|    <state id="door" initial="closed">
    #|      <state id="closed"><transition event="open" target="open_door"/></state>
    #|      <state id="open_door"><transition event="close" target="closed"/></state>
    #|    </state>
    #|  </parallel>
    #|  <state id="orphan_state"/>
    #|</scxml>
  let doc = parse_scxml(src)
  let report = model_check(
    doc,
    safety_cond=Some("!(In('armed') && In('open_door'))"),
  )
  assert_true(report.legal_config_violations.is_empty())
  assert_true(report.deadlocks.is_empty())
  assert_true(report.unreachable_state_ids.contains("orphan_state"))
  assert_true(!report.invariant_violations.is_empty())
  // Shortest counterexample should be 2 events (arm + open)
  assert_eq(report.invariant_violations[0].event_trace.length(), 2)

  // Shortest path query
  let path = find_shortest_path(doc, "open_door")
  assert_eq(path, Some(["open"]))
}

///|
test "modelcheck: detects non-final deadlock state with shortest trace" {
  let src =
    #|<scxml version="1.0" initial="idle">
    #|  <state id="idle"><transition event="start" target="stuck"/></state>
    #|  <state id="stuck"/>
    #|</scxml>
  let doc = parse_scxml(src)
  let report = model_check(doc)
  assert_eq(report.deadlocks.length(), 1)
  assert_eq(report.deadlocks[0].event_trace, ["start"])
  assert_eq(report.deadlocks[0].leaf_states, ["stuck"])
}

///|
test "modelcheck: CTL liveness detects livelock trap cycle vs live protocol" {
  let livelock_xml =
    #|<scxml version="1.0" initial="idle">
    #|  <state id="idle">
    #|    <transition event="ok" target="done"/>
    #|    <transition event="bad" target="trap_a"/>
    #|  </state>
    #|  <state id="trap_a"><transition event="tick" target="trap_b"/></state>
    #|  <state id="trap_b"><transition event="tick" target="trap_a"/></state>
    #|  <final id="done"/>
    #|</scxml>
  let doc = parse_scxml(livelock_xml)
  // No deadlocks (trap_a <-> trap_b keeps transitioning!), YET liveness catches the livelock!
  let mc = model_check(doc)
  assert_eq(mc.deadlocks.length(), 0)
  let live = check_liveness(doc)
  assert_false(live.is_live())
  assert_eq(live.trap_states.length(), 2)
  assert_eq(live.trap_states[0].event_trace, ["bad"])

  // Multi-invariant check + reachability graph export
  let invs = check_invariants(doc, [
    ("never-trap", "!In('trap_a')"),
    ("always-valid", "true"),
  ])
  assert_eq(invs.length(), 1)
  assert_eq(invs[0].event_trace, ["bad"])

  let graph = to_reachability_mermaid(doc)
  assert_true(graph.contains("flowchart LR"))
  assert_true(graph.contains("finalState"))
  assert_true(graph.contains("trap_a"))
}

///|
test "modelcheck: timer-only targetless transitions and timer cancellations are explored across all APIs" {
  // Transition on `arm` is TARGETLESS and modifies NO datamodel variables —
  // it ONLY schedules a 500ms timer that later fires `boom` -> `exploded`!
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="standby">
    #|  <state id="standby">
    #|    <transition event="arm">
    #|      <send id="fuse" event="boom" delay="500ms"/>
    #|    </transition>
    #|    <transition event="disarm">
    #|      <cancel sendid="fuse"/>
    #|    </transition>
    #|    <transition event="boom" target="exploded"/>
    #|  </state>
    #|  <final id="exploded"/>
    #|</scxml>
  let doc = parse_scxml(xml)
  // 1. model_check finds `exploded` reachable via ["arm", "@advance(500ms)"] and catches safety violation!
  let rep = model_check(
    doc,
    events=["arm", "disarm"],
    safety_cond=Some("!In('exploded')"),
  )
  assert_true(rep.reachable_state_ids.contains("exploded"))
  assert_eq(rep.unreachable_state_ids.length(), 0)
  assert_eq(rep.deadlocks.length(), 0)
  assert_eq(rep.invariant_violations.length(), 1)
  assert_eq(rep.invariant_violations[0].event_trace, ["arm", "@advance(500ms)"])

  // 2. find_shortest_path finds the exact timer-driven path
  let path = find_shortest_path(doc, "exploded", events=["arm", "disarm"])
  assert_eq(path, Some(["arm", "@advance(500ms)"]))

  // 3. check_liveness sees that even after disarm, standby can still arm -> @advance -> <final>
  let live = check_liveness(doc, events=["arm", "disarm"])
  assert_true(live.is_live())

  // 4. check_invariants catches the timer-driven violation too
  let invs = check_invariants(doc, [("no-explosion", "!In('exploded')")], events=[
    "arm", "disarm",
  ])
  assert_eq(invs.length(), 1)
  assert_eq(invs[0].event_trace, ["arm", "@advance(500ms)"])

  // 5. to_reachability_mermaid includes the @advance(500ms) edge
  let mmd = to_reachability_mermaid(doc, events=["arm", "disarm"])
  assert_true(mmd.contains("@advance(500ms)"))
  assert_true(mmd.contains("exploded"))
}

///|
test "modelcheck: explores active <invoke> child sub-machine states and child timers" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="waiting">
    #|  <state id="waiting">
    #|    <invoke type="scxml" id="sub" autoforward="true">
    #|      <content>
    #|        <scxml version="1.0" initial="c0">
    #|          <state id="c0">
    #|            <transition event="kick" target="c1">
    #|              <send event="child_done" delay="250ms"/>
    #|            </transition>
    #|          </state>
    #|          <state id="c1">
    #|            <transition event="child_done" target="cfin"/>
    #|          </state>
    #|          <final id="cfin"/>
    #|        </scxml>
    #|      </content>
    #|    </invoke>
    #|    <transition event="done.invoke.sub" target="finished"/>
    #|  </state>
    #|  <final id="finished"/>
    #|</scxml>
  let doc = parse_scxml(xml)
  let path = find_shortest_path(doc, "finished", events=["kick"])
  assert_eq(path, Some(["kick", "@advance(250ms)"]))
  let rep = model_check(doc, events=["kick"])
  assert_true(rep.is_clean())
  assert_true(rep.reachable_state_ids.contains("finished"))
}
