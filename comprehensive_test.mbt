///|
/// Comprehensive black-box test suite for MoonSCXML (`TIMI0821/scxml`)
/// covering XML 1.0 edge cases, static validator diagnostics, ECMAScript
/// functions & DOM helpers, W3C Appendix D conflict resolution, history,
/// late binding, timers, `<invoke>`, model checking, XState v5, and visualizers.

///|
test "xml: BOM, CDATA, comments, entities, PI, and round-trip serialization" {
  let raw = "\u{FEFF}<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!-- comment -->\n<?pi data?>\n<root attr=\"a &amp; &lt;b&gt; &quot;c&quot; &#65; &#x42;\"><![CDATA[<raw>&text]]></root>"
  let el = @scxml.parse_xml(raw)
  assert_eq(el.local_name(), "root")
  assert_eq(el.attr("attr"), Some("a & <b> \"c\" A B"))
  assert_eq(el.text_content(), "<raw>&text")
  let serialized = el.to_xml_string()
  assert_true(serialized.contains("<root"))
  assert_true(serialized.contains("&amp;"))
}

///|
test "xml: malformed tags raise XmlError with source span" {
  let res = Ok(@scxml.parse_xml("<scxml><state id=\"a\"></scxml>")) catch {
    e => Err(e)
  }
  match res {
    Err(ScxmlError(kind~, ..)) => assert_eq(kind, @scxml.XmlError)
    Ok(_) => abort("expected XmlError")
  }
}

///|
test "validator: detects duplicate state ids, missing targets, and bad initial" {
  let xml =
    #|<scxml version="1.0" initial="missing_init">
    #|  <state id="dup">
    #|    <transition event="go" target="no_such_state"/>
    #|  </state>
    #|  <state id="dup"/>
    #|</scxml>
  let doc = @scxml.parse(xml)
  assert_false(@scxml.is_valid(doc))
  let diags = @scxml.validate(doc)
  assert_true(diags.length() >= 3)
  let codes : Array[String] = []
  for d in diags {
    codes.push(d.code)
  }
  assert_true(codes.contains("E001"))
  assert_true(codes.contains("E002"))
}

///|
test "validator: accepts valid complex hierarchical parallel statechart" {
  let xml =
    #|<scxml version="1.0" initial="p">
    #|  <parallel id="p">
    #|    <state id="r1" initial="r1a">
    #|      <state id="r1a"><transition event="x" target="r1b"/></state>
    #|      <final id="r1b"/>
    #|    </state>
    #|    <state id="r2" initial="r2a">
    #|      <state id="r2a"><transition event="y" target="r2b"/></state>
    #|      <final id="r2b"/>
    #|    </state>
    #|    <transition event="done.state.p" target="done"/>
    #|  </parallel>
    #|  <final id="done"/>
    #|</scxml>
  let doc = @scxml.parse(xml)
  assert_true(@scxml.is_valid(doc))
}

///|
test "expr: first-class functions, IIFE, constructors, and array concat" {
  let env = @scxml.DataEnv::new()
  @scxml.exec_script(
    "function Counter(v) { this.count = v; } var c = new Counter(41); var add = function(x) { return x + 1; };",
    env,
    fn(_) { false },
  )
  let r1 = @scxml.eval_expr("add(c.count)", env, fn(_) { false })
  assert_eq(r1, @scxml.DNumber(42.0))
  let r2 = @scxml.eval_expr(
    "(function(a, b) { return a.concat(b).length; })([1, 2], [3, 4, 5])",
    env,
    fn(_) { false },
  )
  assert_eq(r2, @scxml.DNumber(5.0))
}

///|
test "expr: read-only system variables reject assignment" {
  let env = @scxml.DataEnv::new()
  env.set_system("_sessionid", @scxml.DString("s-1"))
  let res = Ok(
    @scxml.assign_location("_sessionid", @scxml.DString("hack"), env, fn(_) {
      false
    }),
  ) catch {
    e => Err(e)
  }
  assert_true(res is Err(_))
  assert_eq(env.get("_sessionid"), Some(@scxml.DString("s-1")))
}

///|
test "expr: In() predicate, typeof, in operator, Math, JSON, and string methods" {
  let env = @scxml.DataEnv::new()
  env.declare_var(
    "obj",
    @scxml.DmValue::from_json(Json::object(Map([("k", Json::string("hello"))]))),
  )
  assert_eq(
    @scxml.eval_expr(
      "In('active') && ('k' in obj) && typeof nope === 'undefined'",
      env,
      fn(s) { s == "active" },
    ),
    @scxml.DBool(true),
  )
  assert_eq(
    @scxml.eval_expr("Math.max(3, 9) + 'abc'.toUpperCase().length", env, fn(_) {
      false
    }),
    @scxml.DNumber(12.0),
  )
  assert_eq(
    @scxml.eval_expr("JSON.parse('{\"n\":7}').n", env, fn(_) { false }),
    @scxml.DNumber(7.0),
  )
}

///|
test "engine: event name prefix and wildcard matching per W3C §3.12.1" {
  assert_true(@scxml.event_name_matches(["error"], "error.execution"))
  assert_true(@scxml.event_name_matches(["error.*"], "error.communication"))
  assert_true(@scxml.event_name_matches(["*"], "anything.at.all"))
  assert_false(@scxml.event_name_matches(["err"], "error.execution"))
  assert_false(@scxml.event_name_matches(["foo.bar"], "foo.barbaz"))
}

///|
test "engine: Appendix D transition conflict preemption favors descendant over ancestor" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="outer">
    #|  <datamodel><data id="winner" expr="''"/></datamodel>
    #|  <state id="outer" initial="inner">
    #|    <transition event="go" target="outer_dest">
    #|      <assign location="winner" expr="'outer'"/>
    #|    </transition>
    #|    <state id="inner">
    #|      <transition event="go" target="inner_dest">
    #|        <assign location="winner" expr="'inner'"/>
    #|      </transition>
    #|    </state>
    #|  </state>
    #|  <final id="inner_dest"/>
    #|  <final id="outer_dest"/>
    #|</scxml>
  let interp = @scxml.run_events(xml, ["go"])
  assert_true(interp.is_in("inner_dest"))
  assert_eq(interp.get_var("winner"), Some(@scxml.DString("inner")))
}

///|
test "engine: parallel done.state.<parallel_id> fires only when all regions reach final" {
  let xml =
    #|<scxml version="1.0" initial="p">
    #|  <parallel id="p">
    #|    <state id="a" initial="a1">
    #|      <state id="a1"><transition event="fa" target="af"/></state>
    #|      <final id="af"/>
    #|    </state>
    #|    <state id="b" initial="b1">
    #|      <state id="b1"><transition event="fb" target="bf"/></state>
    #|      <final id="bf"/>
    #|    </state>
    #|    <transition event="done.state.p" target="all_done"/>
    #|  </parallel>
    #|  <final id="all_done"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  interp.send("fa")
  assert_false(interp.is_final())
  assert_true(interp.is_in("af"))
  assert_true(interp.is_in("b1"))
  interp.send("fb")
  assert_true(interp.is_final())
  assert_true(interp.is_in("all_done"))
}

///|
test "engine: shallow vs deep history restoration" {
  let xml =
    #|<scxml version="1.0" initial="outer">
    #|  <state id="outer" initial="a">
    #|    <history id="h_shallow" type="shallow"><transition target="a"/></history>
    #|    <history id="h_deep" type="deep"><transition target="a"/></history>
    #|    <state id="a" initial="a1">
    #|      <state id="a1"><transition event="step" target="a2"/></state>
    #|      <state id="a2"/>
    #|    </state>
    #|    <transition event="leave" target="away"/>
    #|  </state>
    #|  <state id="away">
    #|    <transition event="back_shallow" target="h_shallow"/>
    #|    <transition event="back_deep" target="h_deep"/>
    #|  </state>
    #|</scxml>
  let i_shallow = @scxml.run_events(xml, ["step", "leave", "back_shallow"])
  assert_true(i_shallow.is_in("a1"))
  let i_deep = @scxml.run_events(xml, ["step", "leave", "back_deep"])
  assert_true(i_deep.is_in("a2"))
}

///|
test "engine: late binding defers state datamodel initialization until first entry" {
  let xml =
    #|<scxml version="1.0" binding="late" datamodel="ecmascript" initial="s0">
    #|  <state id="s0">
    #|    <transition event="go" cond="typeof secret === 'undefined'" target="s1"/>
    #|  </state>
    #|  <state id="s1">
    #|    <datamodel><data id="secret" expr="99"/></datamodel>
    #|    <transition cond="secret === 99" target="done"/>
    #|  </state>
    #|  <final id="done"/>
    #|</scxml>
  let interp = @scxml.run_events(xml, ["go"])
  assert_true(interp.is_final())
  assert_eq(interp.get_var("secret"), Some(@scxml.DNumber(99.0)))
}

///|
test "engine: virtual clock delay, cancel, and parse_delay_ms" {
  assert_eq(@scxml.parse_delay_ms("250ms"), Some(250L))
  assert_eq(@scxml.parse_delay_ms("1.5s"), Some(1500L))
  assert_eq(@scxml.parse_delay_ms("2m"), Some(120000L))
  assert_eq(@scxml.parse_delay_ms("bad"), None)
  let xml =
    #|<scxml version="1.0" initial="armed">
    #|  <state id="armed">
    #|    <onentry>
    #|      <send id="t1" event="boom" delay="500ms"/>
    #|      <send id="t2" event="safe" delay="1s"/>
    #|    </onentry>
    #|    <transition event="defuse">
    #|      <cancel sendid="t1"/>
    #|    </transition>
    #|    <transition event="boom" target="exploded"/>
    #|    <transition event="safe" target="disarmed"/>
    #|  </state>
    #|  <final id="exploded"/>
    #|  <final id="disarmed"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_eq(interp.pending_timer_count(), 2)
  interp.advance_time(200L)
  interp.send("defuse")
  assert_eq(interp.pending_timer_count(), 1)
  interp.run_delayed_until_done()
  assert_true(interp.is_in("disarmed"))
}

///|
test "engine: independent onentry blocks isolate errors per W3C §3.8" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s0">
    #|  <datamodel><data id="x" expr="0"/></datamodel>
    #|  <state id="s0">
    #|    <onentry>
    #|      <send target="invalid_target" event="e"/>
    #|      <assign location="x" expr="999"/>
    #|    </onentry>
    #|    <onentry>
    #|      <assign location="x" expr="x + 1"/>
    #|    </onentry>
    #|    <transition cond="x === 1" target="ok"/>
    #|  </state>
    #|  <final id="ok"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("ok"))
}

///|
test "engine: XML DOM event payload and whitespace-normalized text payload" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s0">
    #|  <state id="s0">
    #|    <onentry>
    #|      <send event="dom"><content><items><item id="a"/><item id="b"/></items></content></send>
    #|      <send event="txt"><content>  hello   
    #|  world  </content></send>
    #|    </onentry>
    #|    <transition event="dom" cond="_event.data.getElementsByTagName('item')[1].getAttribute('id') === 'b'" target="s1"/>
    #|  </state>
    #|  <state id="s1">
    #|    <transition event="txt" cond="_event.data === 'hello world'" target="done"/>
    #|  </state>
    #|  <final id="done"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("done"))
}

///|
test "modelcheck: finds shortest path, deadlocks, unreachable states, and safety counterexample" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s0">
    #|  <datamodel><data id="danger" expr="false"/></datamodel>
    #|  <state id="s0">
    #|    <transition event="a" target="s1"/>
    #|  </state>
    #|  <state id="s1">
    #|    <transition event="b" target="s2">
    #|      <assign location="danger" expr="true"/>
    #|    </transition>
    #|    <transition event="ok" target="goal"/>
    #|  </state>
    #|  <state id="s2"/>
    #|  <state id="ghost"/>
    #|  <final id="goal"/>
    #|</scxml>
  let doc = @scxml.parse(xml)
  let path = @scxml.find_shortest_path(doc, "goal")
  assert_eq(path, Some(["a", "ok"]))
  let report = @scxml.model_check(doc, safety_cond=Some("!danger"))
  assert_false(report.is_clean())
  assert_eq(report.legal_config_violations.length(), 0)
  assert_true(report.unreachable_state_ids.contains("ghost"))
  assert_eq(report.deadlocks.length(), 1)
  assert_eq(report.invariant_violations.length(), 1)
  assert_eq(report.invariant_violations[0].event_trace, ["a", "b"])
}

///|
test "xstate & visualizers: start_xstate, to_mermaid, to_dot, to_svg with active states" {
  let xs =
    #|{
    #|  "id": "toggle",
    #|  "initial": "off",
    #|  "states": {
    #|    "off": { "on": { "FLIP": "on" } },
    #|    "on": { "on": { "FLIP": "off" } }
    #|  }
    #|}
  let interp = @scxml.start_xstate(xs)
  assert_true(interp.is_in("off"))
  interp.send("FLIP")
  assert_true(interp.is_in("on"))
  let active = interp.active_leaf_states()
  let mmd = @scxml.to_mermaid(interp.doc, active~)
  let dot = @scxml.to_dot(interp.doc, active~)
  let svg = @scxml.to_svg(interp.doc, active~)
  assert_true(mmd.contains("stateDiagram-v2"))
  assert_true(mmd.contains("class on active"))
  assert_true(dot.contains("digraph"))
  assert_true(svg.contains("<svg"))
  assert_true(svg.contains("</svg>"))
}
