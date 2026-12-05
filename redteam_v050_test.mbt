///|
/// Red-team verification test suite for v0.5.0:
/// - True short-circuit evaluation (`&&`, `||`, `?:`)
/// - Lexical closures (including stateful counters & nested arrow/HOF captures)
/// - ES5 function hoisting, `arguments`, `instanceof UserCtor`
/// - ES5 `RegExp` literals, `new RegExp`, `.test`, `.exec`, `String.match`/`search`/`replace`/`split`
/// - Lossless v2 snapshot persistence of closures, functions, `RegExp`, `_event`, and 2-level nested `<invoke>`
/// - Sibling `<onentry>`/`<onexit>` block isolation across `to_scxml_xml` round-trip
/// - W3C SCXML 1.0 §B.1 `NullDatamodel` enforcement
/// - Unbounded virtual-clock horizon in `model_check`

///|
test "redteam: true short-circuit evaluation for &&, ||, and ?:" {
  let env = @scxml.DataEnv::new()
  env.declare_var("obj", @scxml.DNull)
  env.declare_var("arr", @scxml.DArray([]))
  env.declare_var("side", @scxml.DNumber(0.0))
  let never_in = fn(_s : String) { false }

  // `&&` must NOT evaluate RHS when LHS is falsy (no TypeError, no side effect)
  let r1 = @scxml.eval_expr(
    "obj && obj.nested && obj.nested.id === 1", env, never_in,
  )
  assert_true(!r1.is_truthy())

  let r2 = @scxml.eval_expr("false && (side = 99)", env, never_in)
  assert_eq(r2, @scxml.DBool(false))
  assert_eq(env.get("side"), Some(@scxml.DNumber(0.0)))

  // `||` must NOT evaluate RHS when LHS is truthy
  let r3 = @scxml.eval_expr(
    "true || nonexistentFn() || (side = 77)", env, never_in,
  )
  assert_eq(r3, @scxml.DBool(true))
  assert_eq(env.get("side"), Some(@scxml.DNumber(0.0)))

  // `?:` must ONLY evaluate the taken branch
  let r4 = @scxml.eval_expr(
    "arr.length > 0 ? arr[0].id : 'fallback'", env, never_in,
  )
  assert_eq(r4, @scxml.DString("fallback"))

  let r5 = @scxml.eval_expr(
    "arr.length === 0 ? 'empty' : missingVar.boom()", env, never_in,
  )
  assert_eq(r5, @scxml.DString("empty"))
}

///|
test "redteam: lexical closures (adder, stateful counter, 3-level, HOF)" {
  let env = @scxml.DataEnv::new()
  let never_in = fn(_s : String) { false }
  @scxml.exec_script(
    (
      #|function makeAdder(x) {
      #|  return function(y) { return x + y; };
      #|}
      #|function makeCounter(start) {
      #|  var n = start;
      #|  return function() {
      #|    n += 1;
      #|    return n;
      #|  };
      #|}
      #|function scale(list, factor) {
      #|  return list.map(function(v) { return v * factor; });
      #|}
      #|var add5 = makeAdder(5);
      #|var r_add = add5(7);
      #|var c = makeCounter(10);
      #|var c1 = c();
      #|var c2 = c();
      #|var c3 = c();
      #|var curried = function(a) { return function(b) { return function(d) { return a + b + d; }; }; };
      #|var r_curry = curried(1)(2)(3);
      #|var scaled = scale([2, 3, 4], 10);
    ),
    env,
    never_in,
  )
  assert_eq(env.get("r_add"), Some(@scxml.DNumber(12.0)))
  assert_eq(env.get("c1"), Some(@scxml.DNumber(11.0)))
  assert_eq(env.get("c2"), Some(@scxml.DNumber(12.0)))
  assert_eq(env.get("c3"), Some(@scxml.DNumber(13.0)))
  assert_eq(env.get("r_curry"), Some(@scxml.DNumber(6.0)))
  assert_eq(
    env.get("scaled"),
    Some(
      @scxml.DArray([
        @scxml.DNumber(20.0),
        @scxml.DNumber(30.0),
        @scxml.DNumber(40.0),
      ]),
    ),
  )
}

///|
test "redteam: function hoisting, arguments object, and instanceof UserCtor" {
  let env = @scxml.DataEnv::new()
  let never_in = fn(_s : String) { false }
  @scxml.exec_script(
    (
      #|var hoisted_res = sumAll(2, 4, 6, 8);
      #|function sumAll() {
      #|  var total = 0;
      #|  for (var i = 0; i < arguments.length; i++) {
      #|    total += arguments[i];
      #|  }
      #|  return total;
      #|}
      #|function Point(x, y) {
      #|  this.x = x;
      #|  this.y = y;
      #|}
      #|var p = new Point(3, 4);
      #|var is_pt = p instanceof Point;
      #|var is_obj = p instanceof Object;
      #|var is_arr = p instanceof Array;
      #|var key_cnt = Object.keys(p).length;
    ),
    env,
    never_in,
  )
  assert_eq(env.get("hoisted_res"), Some(@scxml.DNumber(20.0)))
  assert_eq(env.get("is_pt"), Some(@scxml.DBool(true)))
  assert_eq(env.get("is_obj"), Some(@scxml.DBool(true)))
  assert_eq(env.get("is_arr"), Some(@scxml.DBool(false)))
  assert_eq(env.get("key_cnt"), Some(@scxml.DNumber(2.0)))
}

///|
test "redteam: ES5 RegExp literals, new RegExp, and String regex methods" {
  let env = @scxml.DataEnv::new()
  let never_in = fn(_s : String) { false }
  @scxml.exec_script(
    (
      #|var re = /^err-\d+$/i;
      #|var t1 = re.test("ERR-42");
      #|var t2 = re.test("OK-42");
      #|var is_re = re instanceof RegExp;
      #|var re_src = re.source;
      #|var re_ic = re.ignoreCase;
      #|var nums = "a12 b345 c6".match(/\d+/g);
      #|var pos = "hello world".search(/wo[a-z]+/);
      #|var rep = "Foo bar FOO".replace(/foo/gi, "baz");
      #|var parts = "alpha, beta;  gamma".split(/[,;\s]+/);
      #|var dyn = new RegExp("\\bcat\\b", "i");
      #|var b1 = dyn.test("the CAT sat");
      #|var b2 = dyn.test("concatenate");
      #|var exec_res = /a+?b/.exec("aaab")[0];
      #|// Division vs regex disambiguation
      #|var x = 20;
      #|x /= 2;
      #|var ratio = (x / 2) + (12 / 4);
      #|var slash_re = /a\/b/i;
      #|var slash_ok = slash_re.test("A/B");
    ),
    env,
    never_in,
  )
  assert_eq(env.get("t1"), Some(@scxml.DBool(true)))
  assert_eq(env.get("t2"), Some(@scxml.DBool(false)))
  assert_eq(env.get("is_re"), Some(@scxml.DBool(true)))
  assert_eq(env.get("re_src"), Some(@scxml.DString("^err-\\d+$")))
  assert_eq(env.get("re_ic"), Some(@scxml.DBool(true)))
  assert_eq(
    env.get("nums"),
    Some(
      @scxml.DArray([
        @scxml.DString("12"),
        @scxml.DString("345"),
        @scxml.DString("6"),
      ]),
    ),
  )
  assert_eq(env.get("pos"), Some(@scxml.DNumber(6.0)))
  assert_eq(env.get("rep"), Some(@scxml.DString("baz bar baz")))
  assert_eq(
    env.get("parts"),
    Some(
      @scxml.DArray([
        @scxml.DString("alpha"),
        @scxml.DString("beta"),
        @scxml.DString("gamma"),
      ]),
    ),
  )
  assert_eq(env.get("b1"), Some(@scxml.DBool(true)))
  assert_eq(env.get("b2"), Some(@scxml.DBool(false)))
  assert_eq(env.get("exec_res"), Some(@scxml.DString("aaab")))
  assert_eq(env.get("ratio"), Some(@scxml.DNumber(8.0)))
  assert_eq(env.get("slash_ok"), Some(@scxml.DBool(true)))
}

///|
test "redteam: lossless v2 snapshot preserves closures, functions, RegExp, and _event" {
  let src =
    #|<scxml version="1.0" datamodel="ecmascript" initial="ready">
    #|  <datamodel>
    #|    <data id="counter" expr="null"/>
    #|    <data id="matcher" expr="null"/>
    #|    <data id="last_val" expr="0"/>
    #|    <data id="matched" expr="false"/>
    #|  </datamodel>
    #|  <script>
    #|    function makeCounter(seed) {
    #|      var n = seed;
    #|      return function() { n += 1; return n; };
    #|    }
    #|  </script>
    #|  <state id="ready">
    #|    <onentry>
    #|      <script>
    #|        counter = makeCounter(10);
    #|        matcher = /^ok-\d+$/i;
    #|        last_val = counter();
    #|      </script>
    #|    </onentry>
    #|    <transition event="tick" target="ready2">
    #|      <script>
    #|        last_val = counter();
    #|      </script>
    #|    </transition>
    #|  </state>
    #|  <state id="ready2">
    #|    <transition event="verify" target="done">
    #|      <script>
    #|        last_val = counter();
    #|        matched = matcher.test(_event.data);
    #|      </script>
    #|    </transition>
    #|  </state>
    #|  <final id="done"/>
    #|</scxml>
  let doc = @scxml.parse_scxml(src)
  let interp = @scxml.Interpreter::new(doc)
  interp.start()
  assert_eq(interp.get_var("last_val"), Some(@scxml.DNumber(11.0)))
  interp.send("tick")
  assert_eq(interp.get_var("last_val"), Some(@scxml.DNumber(12.0)))

  // Crash-recovery snapshot -> JSON string -> restore
  let snap_str = interp.export_snapshot_string()
  let restored = @scxml.Interpreter::restore_snapshot_string(doc, snap_str)
  assert_true(restored.is_in("ready2"))
  assert_eq(restored.get_var("last_val"), Some(@scxml.DNumber(12.0)))

  // Closure state (`n == 12`) AND RegExp MUST work identically after restore!
  restored.send("verify", data=@scxml.DString("OK-99"))
  assert_true(restored.is_in("done"))
  assert_true(restored.is_final())
  assert_eq(restored.get_var("last_val"), Some(@scxml.DNumber(13.0)))
  assert_eq(restored.get_var("matched"), Some(@scxml.DBool(true)))
}

///|
test "redteam: 2-level nested active <invoke> (parent -> child -> grandchild) snapshot restore" {
  let src =
    #|<scxml version="1.0" datamodel="ecmascript" initial="orchestrating">
    #|  <datamodel>
    #|    <data id="result" expr="''"/>
    #|  </datamodel>
    #|  <state id="orchestrating">
    #|    <invoke type="scxml" id="child1">
    #|      <content>
    #|        <scxml version="1.0" datamodel="ecmascript" initial="sub_run">
    #|          <datamodel>
    #|            <data id="grand_out" expr="''"/>
    #|          </datamodel>
    #|          <state id="sub_run">
    #|            <invoke type="scxml" id="grand1">
    #|              <content>
    #|                <scxml version="1.0" datamodel="ecmascript" initial="g_wait">
    #|                  <state id="g_wait">
    #|                    <onentry>
    #|                      <send event="g_ready" delay="250ms"/>
    #|                    </onentry>
    #|                    <transition event="g_ready" target="g_done"/>
    #|                  </state>
    #|                  <final id="g_done">
    #|                    <donedata>
    #|                      <content expr="'deep_ok'"/>
    #|                    </donedata>
    #|                  </final>
    #|                </scxml>
    #|              </content>
    #|            </invoke>
    #|            <transition event="done.invoke.grand1" target="sub_done">
    #|              <assign location="grand_out" expr="_event.data"/>
    #|            </transition>
    #|          </state>
    #|          <final id="sub_done">
    #|            <donedata>
    #|              <content expr="grand_out + ':via_child'"/>
    #|            </donedata>
    #|          </final>
    #|        </scxml>
    #|      </content>
    #|    </invoke>
    #|    <transition event="done.invoke.child1" target="all_done">
    #|      <assign location="result" expr="_event.data"/>
    #|    </transition>
    #|  </state>
    #|  <final id="all_done"/>
    #|</scxml>
  let doc = @scxml.parse_scxml(src)
  let interp = @scxml.Interpreter::new(doc)
  interp.start()
  assert_true(interp.is_in("orchestrating"))
  assert_eq(interp.active_invoke_ids(), ["child1"])

  // Advance 100ms (grandchild timer still has 150ms remaining), then snapshot & restore
  interp.advance_time(100L)
  assert_true(interp.is_in("orchestrating"))
  let snap_str = interp.export_snapshot_string()
  let restored = @scxml.Interpreter::restore_snapshot_string(doc, snap_str)
  assert_true(restored.is_in("orchestrating"))
  assert_eq(restored.active_invoke_ids(), ["child1"])

  // Advance remaining 150ms -> grandchild finishes -> child finishes -> parent finishes!
  restored.advance_time(150L)
  assert_true(restored.is_in("all_done"))
  assert_true(restored.is_final())
  assert_eq(
    restored.get_var("result"),
    Some(@scxml.DString("deep_ok:via_child")),
  )
}

///|
test "redteam: to_scxml_xml preserves sibling <onentry> error-block isolation" {
  let src =
    #|<scxml version="1.0" datamodel="ecmascript" initial="s0">
    #|  <datamodel>
    #|    <data id="b1_after" expr="0"/>
    #|    <data id="b2_ran" expr="0"/>
    #|  </datamodel>
    #|  <state id="s0">
    #|    <onentry>
    #|      <assign location="undeclared_var" expr="1"/>
    #|      <assign location="b1_after" expr="1"/>
    #|    </onentry>
    #|    <onentry>
    #|      <assign location="b2_ran" expr="1"/>
    #|    </onentry>
    #|    <transition event="error.execution" target="done"/>
    #|  </state>
    #|  <final id="done"/>
    #|</scxml>
  let doc1 = @scxml.parse_scxml(src)
  let xml = @scxml.to_scxml_xml(doc1)
  let doc2 = @scxml.parse_scxml(xml)
  let interp = @scxml.Interpreter::new(doc2)
  interp.start()
  assert_true(interp.is_in("done"))
  // Block 1 aborted before `b1_after`, while sibling Block 2 still executed!
  assert_eq(interp.get_var("b1_after"), Some(@scxml.DNumber(0.0)))
  assert_eq(interp.get_var("b2_ran"), Some(@scxml.DNumber(1.0)))
}

///|
test "redteam: W3C §B.1 NullDatamodel enforces no <assign>/<script> while allowing In()" {
  let src =
    #|<scxml version="1.0" datamodel="null" initial="p">
    #|  <datamodel>
    #|    <data id="x" expr="1"/>
    #|  </datamodel>
    #|  <parallel id="p">
    #|    <state id="r1" initial="a">
    #|      <state id="a">
    #|        <onentry>
    #|          <script>var ignored = 42;</script>
    #|          <assign location="x" expr="2"/>
    #|        </onentry>
    #|        <transition event="error.execution" cond="In('b')" target="a_ok"/>
    #|      </state>
    #|      <final id="a_ok"/>
    #|    </state>
    #|    <state id="r2" initial="b">
    #|      <state id="b">
    #|        <transition cond="In('a_ok')" target="b_ok"/>
    #|      </state>
    #|      <final id="b_ok"/>
    #|    </state>
    #|    <transition event="done.state.p" target="pass"/>
    #|  </parallel>
    #|  <final id="pass"/>
    #|</scxml>
  let doc = @scxml.parse_scxml(src)
  let interp = @scxml.Interpreter::new(doc)
  interp.start()
  assert_true(interp.is_in("pass"))
  assert_true(interp.is_final())
  assert_eq(interp.get_var("x"), None)
  assert_eq(interp.get_var("ignored"), None)
}

///|
test "redteam: model_check explores long-horizon timers (>24h)" {
  let src =
    #|<scxml version="1.0" datamodel="ecmascript" initial="active">
    #|  <state id="active">
    #|    <onentry>
    #|      <send event="week_expired" delay="604800000ms"/>
    #|    </onentry>
    #|    <transition event="week_expired" target="expired"/>
    #|  </state>
    #|  <final id="expired"/>
    #|</scxml>
  let doc = @scxml.parse_scxml(src)
  let report = @scxml.model_check(doc, events=["noop"])
  assert_true(report.reachable_state_ids.contains("expired"))
  let path = @scxml.find_shortest_path(doc, "expired", events=["noop"])
  assert_eq(path, Some(["@advance(604800000ms)"]))
}
