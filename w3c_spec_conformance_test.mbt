///|
/// 100% original Apache-2.0 offline conformance test suite authored for
/// MoonSCXML (`TIMI0821/scxml`), independently testing normative W3C SCXML 1.0
/// sections (§3–§6, §B.2, Appendix D) without redistributing third-party files.

///|
test "spec §3.2: default initial state falls back to first document-order state" {
  let xml =
    #|<scxml version="1.0">
    #|  <state id="first"><transition target="end"/></state>
    #|  <state id="second"/>
    #|  <final id="end"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("end"))
  assert_true(interp.is_final())
}

///|
test "spec §3.8-3.9: sibling onentry and onexit blocks execute in document order and isolate errors" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s1">
    #|  <datamodel><data id="seq" expr="''"/></datamodel>
    #|  <state id="s1">
    #|    <onentry><assign location="seq" expr="seq + 'A'"/></onentry>
    #|    <onentry>
    #|      <send target="not_valid" event="bad"/>
    #|      <assign location="seq" expr="seq + 'SKIP'"/>
    #|    </onentry>
    #|    <onentry><assign location="seq" expr="seq + 'B'"/></onentry>
    #|    <onexit>
    #|      <send target="not_valid" event="bad2"/>
    #|      <assign location="seq" expr="seq + 'SKIP2'"/>
    #|    </onexit>
    #|    <onexit><assign location="seq" expr="seq + 'C'"/></onexit>
    #|    <transition target="s2"/>
    #|  </state>
    #|  <final id="s2"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("s2"))
  assert_eq(interp.get_var("seq"), Some(@scxml.DString("ABC")))
}

///|
test "spec §3.10: history default transition runs before first visit and executes its actions" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="entry">
    #|  <datamodel><data id="flag" expr="0"/></datamodel>
    #|  <state id="entry">
    #|    <transition target="h_default"/>
    #|  </state>
    #|  <state id="parent" initial="p1">
    #|    <history id="h_default" type="shallow">
    #|      <transition target="p2">
    #|        <assign location="flag" expr="7"/>
    #|      </transition>
    #|    </history>
    #|    <state id="p1"/>
    #|    <state id="p2"><transition cond="flag === 7" target="ok"/></state>
    #|  </state>
    #|  <final id="ok"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("ok"))
}

///|
test "spec §4.6: foreach shallow-copies array and aborts on invalid item or body error" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s0">
    #|  <datamodel>
    #|    <data id="arr" expr="[1, 2, 3]"/>
    #|    <data id="iters" expr="0"/>
    #|    <data id="cur" expr="0"/>
    #|    <data id="caught" expr="false"/>
    #|  </datamodel>
    #|  <state id="s0">
    #|    <onentry>
    #|      <foreach array="arr" item="cur">
    #|        <assign location="arr" expr="arr.concat([99])"/>
    #|        <assign location="iters" expr="iters + 1"/>
    #|      </foreach>
    #|      <foreach array="arr" item="continue">
    #|        <assign location="iters" expr="999"/>
    #|      </foreach>
    #|    </onentry>
    #|    <transition event="error.execution" cond="iters === 3" target="ok">
    #|      <assign location="caught" expr="true"/>
    #|    </transition>
    #|  </state>
    #|  <final id="ok"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("ok"))
  assert_eq(interp.get_var("caught"), Some(@scxml.DBool(true)))
}

///|
test "spec §5.7: donedata param evaluation error emits error.execution and undefined event data" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="wrap">
    #|  <state id="wrap" initial="w1">
    #|    <transition event="error.execution" target="after_err"/>
    #|    <state id="w1"><transition target="wfin"/></state>
    #|    <final id="wfin">
    #|      <donedata><param name="bad" location="missing.deep.path"/></donedata>
    #|    </final>
    #|  </state>
    #|  <state id="after_err">
    #|    <transition event="done.state.wrap" cond="typeof _event.data === 'undefined'" target="ok"/>
    #|  </state>
    #|  <final id="ok"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("ok"))
}

///|
test "spec §5.10: _event exposes all seven normative fields for internal and external events" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s0">
    #|  <state id="s0">
    #|    <onentry><raise event="int_ev"/></onentry>
    #|    <transition event="int_ev" cond="'name' in _event &amp;&amp; 'type' in _event &amp;&amp; 'sendid' in _event &amp;&amp; 'origin' in _event &amp;&amp; 'origintype' in _event &amp;&amp; 'invokeid' in _event &amp;&amp; 'data' in _event" target="s1"/>
    #|  </state>
    #|  <state id="s1">
    #|    <onentry><send event="ext_ev"/></onentry>
    #|    <transition event="ext_ev" cond="'name' in _event &amp;&amp; 'type' in _event &amp;&amp; 'sendid' in _event &amp;&amp; 'origin' in _event &amp;&amp; 'origintype' in _event &amp;&amp; 'invokeid' in _event &amp;&amp; 'data' in _event" target="ok"/>
    #|  </state>
    #|  <final id="ok"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("ok"))
}

///|
test "spec §6.2: send error carries idlocation sendid in error.execution" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s0">
    #|  <datamodel>
    #|    <data id="sid1" expr="''"/>
    #|    <data id="sid2" expr="''"/>
    #|  </datamodel>
    #|  <state id="s0">
    #|    <onentry><send target="bad_target" event="ping" idlocation="sid1"/></onentry>
    #|    <transition event="error.execution" target="s1">
    #|      <assign location="sid2" expr="_event.sendid"/>
    #|    </transition>
    #|  </state>
    #|  <state id="s1">
    #|    <transition cond="sid1 !== '' &amp;&amp; sid1 === sid2" target="ok"/>
    #|  </state>
    #|  <final id="ok"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("ok"))
}

///|
test "spec §6.4: invoke overrides only declared child data, runs child final onexit before done.invoke" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="host">
    #|  <datamodel>
    #|    <data id="shared" expr="42"/>
    #|    <data id="extra" expr="99"/>
    #|    <data id="seen_child_exit" expr="false"/>
    #|  </datamodel>
    #|  <state id="host">
    #|    <invoke type="scxml" namelist="shared extra">
    #|      <content>
    #|        <scxml version="1.0" datamodel="ecmascript" initial="c0">
    #|          <datamodel><data id="shared" expr="0"/></datamodel>
    #|          <state id="c0">
    #|            <transition cond="shared === 42 &amp;&amp; typeof extra === 'undefined'" target="cfin"/>
    #|          </state>
    #|          <final id="cfin">
    #|            <onexit><send target="#_parent" event="child.exiting"/></onexit>
    #|          </final>
    #|        </scxml>
    #|      </content>
    #|    </invoke>
    #|    <transition event="child.exiting" target="wait_done">
    #|      <assign location="seen_child_exit" expr="true"/>
    #|    </transition>
    #|  </state>
    #|  <state id="wait_done">
    #|    <transition event="done.invoke" cond="seen_child_exit" target="ok"/>
    #|  </state>
    #|  <final id="ok"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("ok"))
}

///|
test "spec §6.4: invoke autoforward relays parent events and child virtual clock stays isolated from parent cancel" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="host">
    #|  <state id="host">
    #|    <invoke type="scxml" autoforward="true">
    #|      <content>
    #|        <scxml version="1.0" datamodel="ecmascript" initial="c0">
    #|          <state id="c0">
    #|            <onentry>
    #|              <send id="child_timer" event="tick" delay="200ms"/>
    #|              <send target="#_parent" event="echo"/>
    #|            </onentry>
    #|            <transition event="echo" target="c1"/>
    #|          </state>
    #|          <state id="c1">
    #|            <transition event="tick" target="cfin">
    #|              <send target="#_parent" event="child_ok"/>
    #|            </transition>
    #|          </state>
    #|          <final id="cfin"/>
    #|        </scxml>
    #|      </content>
    #|    </invoke>
    #|    <transition event="echo"><cancel sendid="child_timer"/></transition>
    #|    <transition event="child_ok" target="ok"/>
    #|  </state>
    #|  <final id="ok"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  interp.run_delayed_until_done(max_ms=2000L)
  assert_true(interp.is_in("ok"))
}

///|
test "spec Appendix D: internal vs external self-transition preserves vs re-enters compound state" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="box">
    #|  <datamodel><data id="entries" expr="0"/></datamodel>
    #|  <state id="box" initial="a">
    #|    <onentry><assign location="entries" expr="entries + 1"/></onentry>
    #|    <transition event="int_go" type="internal" target="b"/>
    #|    <transition event="ext_go" type="external" target="b"/>
    #|    <state id="a"/>
    #|    <state id="b"/>
    #|  </state>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_eq(interp.get_var("entries"), Some(@scxml.DNumber(1.0)))
  interp.send("int_go")
  assert_true(interp.is_in("b"))
  assert_eq(interp.get_var("entries"), Some(@scxml.DNumber(1.0)))
  interp.send("ext_go")
  assert_eq(interp.get_var("entries"), Some(@scxml.DNumber(2.0)))
}
