///|
/// White-box tests for JSON Snapshot Persistence, Crash-Recovery Restore,
/// Appendix D snapshot integrity validation, and structured trace export.

///|
test "snapshot: round-trip preserves parallel config, deep history, datamodel, and pending timers" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="mission">
    #|  <datamodel>
    #|    <data id="count" expr="0"/>
    #|    <data id="unset_var"/>
    #|  </datamodel>
    #|  <parallel id="mission">
    #|    <state id="nav" initial="takeoff">
    #|      <history id="nav_h" type="deep"><transition target="takeoff"/></history>
    #|      <state id="takeoff"><transition event="fly" target="cruise"/></state>
    #|      <state id="cruise">
    #|        <onentry>
    #|          <assign location="count" expr="count + 10"/>
    #|          <send id="wd" event="watchdog" delay="500ms"/>
    #|        </onentry>
    #|        <onexit><cancel sendid="wd"/></onexit>
    #|        <transition event="watchdog" target="rtl"/>
    #|      </state>
    #|    </state>
    #|    <state id="radio" initial="online">
    #|      <state id="online"><transition event="mute" target="muted"/></state>
    #|      <state id="muted"/>
    #|    </state>
    #|    <transition event="abort" target="rtl"/>
    #|  </parallel>
    #|  <state id="rtl">
    #|    <transition event="resume" target="nav_h"/>
    #|    <transition event="land" target="docked"/>
    #|  </state>
    #|  <final id="docked"/>
    #|</scxml>
  let doc = parse_scxml(xml)
  let orig = Interpreter::new(doc, session_id="drone-42")
  orig.start()
  orig.send("fly")
  orig.send("mute")
  orig.advance_time(200L) // watchdog still pending at 500ms!
  assert_eq(orig.pending_timer_count(), 1)

  // Persist live state to JSON string
  let snap_str = orig.export_snapshot_string()
  let trace_json = orig.export_trace_json()
  assert_true(trace_json.stringify().contains("fly"))

  // Restore into a brand-new Interpreter instance
  let restored = Interpreter::restore_snapshot_string(doc, snap_str)
  assert_eq(restored.session_id, "drone-42")
  assert_eq(restored.now_ms, 200L)
  assert_eq(restored.active_states(), orig.active_states())
  assert_eq(restored.get_var("count"), Some(DNumber(10.0)))
  assert_eq(restored.get_var("unset_var"), Some(DUndefined))
  assert_eq(restored.pending_timer_count(), 1)

  // Advancing 350ms on BOTH triggers the persisted watchdog timer identically!
  orig.advance_time(350L)
  restored.advance_time(350L)
  assert_true(restored.is_in("rtl"))
  assert_eq(restored.active_states(), orig.active_states())

  // Deep history restored from snapshot works identically!
  orig.send("resume")
  restored.send("resume")
  assert_true(restored.is_in("cruise"))
  assert_eq(restored.active_states(), orig.active_states())
}

///|
test "snapshot: rejects corrupted illegal parallel configuration and unknown states" {
  let xml =
    #|<scxml version="1.0" initial="p">
    #|  <parallel id="p">
    #|    <state id="r1" initial="a"><state id="a"/></state>
    #|    <state id="r2" initial="b"><state id="b"/></state>
    #|  </parallel>
    #|</scxml>
  let doc = parse_scxml(xml)
  // Missing parallel sibling `r2`/`b` -> violates W3C Appendix D invariant!
  let bad_parallel = "{\"version\":1,\"configuration\":[\"p\",\"r1\",\"a\"]}"
  let r1 = Ok(Interpreter::restore_snapshot_string(doc, bad_parallel)) catch {
    e => Err(e)
  }
  assert_true(r1 is Err(_))

  let bad_state = "{\"version\":1,\"configuration\":[\"ghost\"]}"
  let r2 = Ok(Interpreter::restore_snapshot_string(doc, bad_state)) catch {
    e => Err(e)
  }
  assert_true(r2 is Err(_))

  let bad_ver = "{\"version\":99,\"configuration\":[]}"
  let r3 = Ok(Interpreter::restore_snapshot_string(doc, bad_ver)) catch {
    e => Err(e)
  }
  assert_true(r3 is Err(_))
}
