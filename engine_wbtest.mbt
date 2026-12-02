///|
test "engine: parallel regions, done.state synthesis, and deep history restoration" {
  let src =
    #|<scxml version="1.0" initial="work" datamodel="ecmascript">
    #|  <state id="work" initial="active">
    #|    <history id="h_deep" type="deep"><transition target="active"/></history>
    #|    <parallel id="active">
    #|      <state id="r1" initial="r1_a">
    #|        <state id="r1_a"><transition event="step1" target="r1_done"/></state>
    #|        <final id="r1_done"/>
    #|      </state>
    #|      <state id="r2" initial="r2_a">
    #|        <state id="r2_a"><transition event="step2" target="r2_done"/></state>
    #|        <final id="r2_done"/>
    #|      </state>
    #|      <transition event="done.state.active" target="finished"/>
    #|    </parallel>
    #|    <transition event="pause" target="paused"/>
    #|  </state>
    #|  <state id="paused">
    #|    <transition event="resume" target="h_deep"/>
    #|  </state>
    #|  <final id="finished"/>
    #|</scxml>
  let doc = parse_scxml(src)
  let interp = Interpreter::new(doc)
  interp.start()
  assert_true(interp.is_in("r1_a"))
  assert_true(interp.is_in("r2_a"))

  // Advance region 1, pause, then resume via deep history!
  interp.send("step1")
  assert_true(interp.is_in("r1_done"))
  assert_true(interp.is_in("r2_a"))

  interp.send("pause")
  assert_true(interp.is_in("paused"))
  assert_false(interp.is_in("r1_done"))

  interp.send("resume")
  assert_true(interp.is_in("r1_done"))
  assert_true(interp.is_in("r2_a"))

  // Complete region 2 -> triggers done.state.active -> finished!
  interp.send("step2")
  assert_true(interp.is_in("finished"))
  assert_true(interp.is_final())
}

///|
test "engine: virtual clock delayed send, cancel, and invoke child sub-machine" {
  let src =
    #|<scxml version="1.0" initial="wait" datamodel="ecmascript">
    #|  <datamodel><data id="result" expr="0"/></datamodel>
    #|  <state id="wait">
    #|    <onentry>
    #|      <send id="t1" event="timeout" delay="500ms"/>
    #|      <send id="t2" event="go" delay="200ms"/>
    #|    </onentry>
    #|    <transition event="go" target="sub">
    #|      <cancel sendid="t1"/>
    #|    </transition>
    #|    <transition event="timeout" target="failed"/>
    #|  </state>
    #|  <state id="sub">
    #|    <invoke type="scxml" id="worker">
    #|      <content>
    #|        <scxml version="1.0" datamodel="ecmascript">
    #|          <final id="child_done">
    #|            <donedata><param name="answer" expr="42"/></donedata>
    #|          </final>
    #|        </scxml>
    #|      </content>
    #|    </invoke>
    #|    <transition event="done.invoke.worker" target="passed">
    #|      <assign location="result" expr="_event.data.answer"/>
    #|    </transition>
    #|  </state>
    #|  <final id="passed"/>
    #|  <final id="failed"/>
    #|</scxml>
  let interp = Interpreter::new(parse_scxml(src))
  interp.start()
  assert_true(interp.is_in("wait"))
  assert_eq(interp.pending_timer_count(), 2)

  // Advance 250ms: fires t2 (200ms), cancels t1 (500ms), invokes child, completes!
  interp.advance_time(250L)
  assert_true(interp.is_in("passed"))
  assert_true(interp.is_final())
  assert_eq(interp.get_var("result"), Some(DNumber(42.0)))
}
