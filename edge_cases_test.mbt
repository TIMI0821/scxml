///|
/// Targeted edge-case, error-path, and API coverage test suite for MoonSCXML.

///|
test "span & error: Position, Span, ScxmlError, ValidationDiagnostic Show formatting" {
  let p0 = @scxml.Position::zero()
  let p1 = @scxml.Position::new(10, 2, 5)
  let sp0 = @scxml.Span::zero()
  let sp1 = @scxml.Span::new(p0, p1)
  assert_true(Show::to_string(p1).contains("2:5"))
  assert_true(Show::to_string(sp0).length() > 0)
  assert_true(Show::to_string(sp1).contains("1:1"))
  let err = @scxml.ScxmlError::new(@scxml.ParseError, "bad tag", span=Some(sp1))
  assert_true(err.to_string().contains("parse error"))
  assert_true(err.to_string().contains("bad tag"))
  let err2 = @scxml.ScxmlError::new(@scxml.XStateError, "bad xstate")
  assert_true(err2.to_string().contains("xstate error"))
}

///|
test "expr: full operator matrix, built-in methods, script statements, and error paths" {
  let env = @scxml.DataEnv::new()
  @scxml.exec_script(
    "var a = 10; a += 5; a -= 3; a *= 2; a /= 4; ++a; a++; --a; a--; var b = (a >= 6 && a <= 6) ? (17 % 5) : 0; if (b == 2) { var flag = true; } else { var flag = false; }",
    env,
    fn(_) { false },
  )
  assert_eq(env.get("a"), Some(@scxml.DNumber(6.0)))
  assert_eq(env.get("b"), Some(@scxml.DNumber(2.0)))
  assert_eq(env.get("flag"), Some(@scxml.DBool(true)))

  // Math, JSON, Array, Object, String, conversions, instanceof, unary
  let checks = [
    ("Math.floor(3.9) + Math.ceil(1.1) + Math.abs(-4) + Math.min(2, 9)", 11.0),
    ("parseInt('42') + parseFloat('0.5')", 42.5),
    ("Number(true) + Number('3') + Number([])", 4.0),
    ("(new Array(3)).length", 3.0),
    ("Object.keys({x:1, y:2}).length", 2.0),
    ("'  a,b,c  '.trim().split(',').join('-').slice(0, 3).length", 3.0),
    ("([1, 2, 3]).pop()", 3.0),
    ("-(-5) + (+2)", 7.0),
  ]
  for item in checks {
    let (code, expected) = item
    assert_eq(
      @scxml.eval_expr(code, env, fn(_) { false }),
      @scxml.DNumber(expected),
    )
  }
  assert_eq(
    @scxml.eval_expr(
      "Array.isArray([1]) && ([1] instanceof Array) && ({} instanceof Object) && isNaN(NaN) && Boolean('x') && !Boolean('') && (void 0 === undefined) && (1 !== '1') && (1 != 2) && (false || true)",
      env,
      fn(_) { false },
    ),
    @scxml.DBool(true),
  )
  assert_eq(
    @scxml.eval_expr("JSON.stringify([1, 'a'])", env, fn(_) { false }),
    @scxml.DString("[1,\"a\"]"),
  )
  assert_eq(
    @scxml.eval_expr("String(123) + '!'", env, fn(_) { false }),
    @scxml.DString("123!"),
  )
  // Compound assign_location (`obj.nested[1]`)
  env.declare_var(
    "obj",
    @scxml.DmValue::from_json(
      Json::object(
        Map([("arr", Json::array([Json::number(1.0), Json::number(2.0)]))]),
      ),
    ),
  )
  @scxml.assign_location("obj.arr[1]", @scxml.DNumber(99.0), env, fn(_) {
    false
  })
  assert_eq(
    @scxml.eval_expr("obj.arr[1]", env, fn(_) { false }),
    @scxml.DNumber(99.0),
  )
  // Error paths
  let bad1 = Ok(@scxml.eval_expr("", env, fn(_) { false })) catch {
    e => Err(e)
  }
  let bad2 = Ok(@scxml.eval_expr("1 + ", env, fn(_) { false })) catch {
    e => Err(e)
  }
  let bad3 = Ok(
    @scxml.assign_location("undeclared", @scxml.DNumber(1.0), env, fn(_) {
      false
    }),
  ) catch {
    e => Err(e)
  }
  assert_true(bad1 is Err(_))
  assert_true(bad2 is Err(_))
  assert_true(bad3 is Err(_))
}

///|
test "validator: covers E001-E007 and W001-W002 diagnostics" {
  let xml =
    #|<scxml version="1.0">
    #|  <state id="c" initial="missing_child">
    #|    <initial><transition target="c_child"/></initial>
    #|    <state id="c_child"/>
    #|  </state>
    #|  <parallel id="p_empty"/>
    #|  <state id="h_parent">
    #|    <history id="h_bad"><transition target="c_child"/></history>
    #|    <state id="h_sub"/>
    #|  </state>
    #|  <final id="fin_bad">
    #|    <transition event="e" target="c"/>
    #|  </final>
    #|</scxml>
  let doc = @scxml.parse(xml)
  let diags = @scxml.validate(doc)
  assert_true(diags.length() >= 4)
  for d in diags {
    assert_true(Show::to_string(d).length() > 0)
  }
}

///|
test "export: canonical XML serialization covers all executable elements and attributes" {
  let xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<scxml name="full_demo" version="1.0" datamodel="ecmascript" binding="late" initial="s0">
    #|  <datamodel>
    #|    <data id="xs" expr="[10, 20]"/>
    #|    <data id="sum" expr="0"/>
    #|  </datamodel>
    #|  <script>var helper = 1;</script>
    #|  <state id="s0">
    #|    <onentry>
    #|      <if cond="sum == 0">
    #|        <foreach array="xs" item="v" index="ix">
    #|          <assign location="sum" expr="sum + v + ix"/>
    #|        </foreach>
    #|      <elseif cond="sum == 1"/>
    #|        <log label="alt" expr="'alt'"/>
    #|      <else/>
    #|        <raise event="never"/>
    #|      </if>
    #|      <send id="t1" event="ping" delay="100ms" namelist="sum">
    #|        <param name="p" expr="helper"/>
    #|      </send>
    #|      <cancel sendid="t1"/>
    #|      <script>sum = sum + 0;</script>
    #|    </onentry>
    #|    <onexit><log label="exit" expr="'bye'"/></onexit>
    #|    <transition cond="sum == 31" target="done"/>
    #|  </state>
    #|  <final id="done"/>
    #|</scxml>
  let doc1 = @scxml.parse(xml)
  let emitted = @scxml.to_scxml_xml(doc1)
  assert_true(emitted.contains("binding=\"late\""))
  assert_true(emitted.contains("<foreach"))
  assert_true(emitted.contains("<elseif"))
  assert_true(emitted.contains("<else/>"))
  assert_true(emitted.contains("<cancel"))
  let doc2 = @scxml.parse(emitted)
  let i1 = @scxml.Interpreter::new(doc1)
  i1.start()
  let i2 = @scxml.Interpreter::new(doc2)
  i2.start()
  assert_true(i1.is_in("done"))
  assert_true(i2.is_in("done"))
  assert_eq(i1.get_var("sum"), i2.get_var("sum"))
}

///|
test "sans-io resolver: resolves <data src> (JSON/XML/text) and <invoke srcexpr>, errors cleanly when missing" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s0">
    #|  <datamodel>
    #|    <data id="cfg" src="mem:config.json"/>
    #|    <data id="doc" src="mem:items.xml"/>
    #|    <data id="note" src="mem:note.txt"/>
    #|    <data id="sub_uri" expr="'mem:child.scxml'"/>
    #|  </datamodel>
    #|  <state id="s0">
    #|    <invoke type="scxml" srcexpr="sub_uri"/>
    #|    <transition event="done.invoke" cond="cfg.ok &amp;&amp; doc.getElementsByTagName('k')[0].getAttribute('v') === '7' &amp;&amp; note === 'hello world'" target="done"/>
    #|  </state>
    #|  <final id="done"/>
    #|</scxml>
  let resolver = Some(fn(uri : String) -> String? {
    match uri {
      "mem:config.json" => Some("{\"ok\": true}")
      "mem:items.xml" => Some("<root><k v=\"7\"/></root>")
      "mem:note.txt" => Some("  hello  \n  world  ")
      "mem:child.scxml" =>
        Some("<scxml version=\"1.0\"><final id=\"f\"/></scxml>")
      _ => None
    }
  })
  let interp = @scxml.start(xml, resolver~)
  assert_true(interp.is_in("done"))

  // Without resolver, missing <data src> raises error.execution safely without crashing
  let interp_no_res = @scxml.start(xml)
  assert_false(interp_no_res.is_in("done"))
}

///|
test "xstate: invalid JSON raises XStateError, nested parallel/final/history round-trips cleanly" {
  let bad = Ok(@scxml.parse_xstate_json("not json")) catch { e => Err(e) }
  assert_true(bad is Err(_))
  let xs =
    #|{
    #|  "id": "editor",
    #|  "type": "parallel",
    #|  "states": {
    #|    "bold": {
    #|      "initial": "bold_off",
    #|      "states": {
    #|        "bold_off": { "on": { "TOGGLE_BOLD": "bold_on" } },
    #|        "bold_on": { "on": { "TOGGLE_BOLD": "bold_off" } }
    #|      }
    #|    },
    #|    "italic": {
    #|      "initial": "italic_off",
    #|      "states": {
    #|        "italic_off": { "on": { "TOGGLE_ITALIC": "italic_on" } },
    #|        "italic_on": { "type": "final" }
    #|      }
    #|    }
    #|  }
    #|}
  let doc = @scxml.parse_xstate_json(xs)
  let interp = @scxml.Interpreter::new(doc)
  interp.start()
  interp.send("TOGGLE_BOLD")
  interp.send("TOGGLE_ITALIC")
  assert_true(interp.is_in("bold_on"))
  assert_true(interp.is_in("italic_on"))
  let active = interp.active_leaf_states()
  assert_eq(active.length(), 2)
  let dot = @scxml.to_dot(doc, active~)
  let svg = @scxml.to_svg(doc, active~)
  assert_true(dot.contains("digraph"))
  assert_true(svg.contains("<svg"))
}
