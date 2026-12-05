///|
/// Comprehensive W3C SCXML 1.0 §B.1 (Null Data Model) & §B.2 (ECMAScript ES5
/// Core Semantics) verification test suite for MoonSCXML (`TIMI0821/scxml`).

///|
test "es5: while, do..while, for, for..in, break, continue, and switch with fallthrough" {
  let env = @scxml.DataEnv::new()
  @scxml.exec_script(
    (
      #|var sum = 0;
      #|for (var i = 0; i < 10; i++) {
      #|  if (i % 2 === 0) continue;
      #|  if (i > 7) break;
      #|  sum += i;
      #|}
      #|var w = 0;
      #|while (w < 5) { w++; }
      #|var dw = 0;
      #|do { dw += 10; } while (dw < 10);
      #|var obj = { a: 1, b: 2, c: 3 };
      #|var keyCount = 0;
      #|for (var k in obj) { keyCount += obj[k]; }
      #|var sw = '';
      #|switch (2) {
      #|  case 1: sw += 'one'; break;
      #|  case 2: sw += 'two';
      #|  case 3: sw += '+three'; break;
      #|  default: sw += 'def';
      #|}
      #|var swDef = '';
      #|switch (99) {
      #|  case 1: swDef = 'a'; break;
      #|  default: swDef = 'fallback';
      #|}
    ),
    env,
    fn(_) { false },
  )
  // odd numbers < 8: 1 + 3 + 5 + 7 = 16
  assert_eq(env.get("sum"), Some(@scxml.DNumber(16.0)))
  assert_eq(env.get("w"), Some(@scxml.DNumber(5.0)))
  assert_eq(env.get("dw"), Some(@scxml.DNumber(10.0)))
  assert_eq(env.get("keyCount"), Some(@scxml.DNumber(6.0)))
  assert_eq(env.get("sw"), Some(@scxml.DString("two+three")))
  assert_eq(env.get("swDef"), Some(@scxml.DString("fallback")))
}

///|
test "es5: try/catch/finally handles both JS throw and runtime errors" {
  let env = @scxml.DataEnv::new()
  @scxml.exec_script(
    (
      #|var log = [];
      #|try {
      #|  log.push('t1');
      #|  throw new Error('boom');
      #|  log.push('unreachable');
      #|} catch (e) {
      #|  log.push('caught:' + e.message);
      #|} finally {
      #|  log.push('f1');
      #|}
      #|try {
      #|  var bad = missingVar + 1;
      #|} catch (err) {
      #|  log.push('ref_caught');
      #|} finally {
      #|  log.push('f2');
      #|}
    ),
    env,
    fn(_) { false },
  )
  assert_eq(
    @scxml.eval_expr("log.join('|')", env, fn(_) { false }),
    @scxml.DString("t1|caught:boom|f1|ref_caught|f2"),
  )
}

///|
test "es5: bitwise operators, shifts, delete, and nested lvalue assignments" {
  let env = @scxml.DataEnv::new()
  @scxml.exec_script(
    (
      #|var bits = ((6 & 3) | 8) ^ 1;
      #|var sh = (1 << 4) + (32 >> 2) + ((-1) >>> 30);
      #|var inv = ~0;
      #|var state = { nested: { vals: [10, 20] }, temp: 99 };
      #|state.nested.vals[1] += 5;
      #|var hadBefore = state.hasOwnProperty('temp');
      #|delete state.temp;
      #|var hadAfter = state.hasOwnProperty('temp');
      #|var x = 15;
      #|x %= 6;
      #|x |= 8;
    ),
    env,
    fn(_) { false },
  )
  // (2 | 8) ^ 1 = 10 ^ 1 = 11
  assert_eq(env.get("bits"), Some(@scxml.DNumber(11.0)))
  // 16 + 8 + 3 = 27
  assert_eq(env.get("sh"), Some(@scxml.DNumber(27.0)))
  assert_eq(env.get("inv"), Some(@scxml.DNumber(-1.0)))
  assert_eq(
    @scxml.eval_expr("state.nested.vals[1]", env, fn(_) { false }),
    @scxml.DNumber(25.0),
  )
  assert_eq(env.get("hadBefore"), Some(@scxml.DBool(true)))
  assert_eq(env.get("hadAfter"), Some(@scxml.DBool(false)))
  assert_eq(env.get("x"), Some(@scxml.DNumber(11.0)))
}

///|
test "es5: this-bound object methods, arrow functions, and higher-order Array methods" {
  let env = @scxml.DataEnv::new()
  @scxml.exec_script(
    (
      #|var acc = {
      #|  base: 10,
      #|  add: function(v) { this.base += v; return this.base; }
      #|};
      #|var r1 = acc.add(5);
      #|var nums = [3, 1, 4, 1, 5];
      #|var doubled = nums.map(x => x * 2);
      #|var big = doubled.filter((v) => v >= 6);
      #|var total = big.reduce((a, b) => a + b, 0);
      #|var sorted = [10, 2, 30, 4].sort((a, b) => a - b);
      #|var spliced = [1, 2, 3, 4];
      #|var removed = spliced.splice(1, 2, 99);
      #|var shifted = sorted.shift();
      #|sorted.unshift(0);
    ),
    env,
    fn(_) { false },
  )
  assert_eq(env.get("r1"), Some(@scxml.DNumber(15.0)))
  // doubled=[6,2,8,2,10], big=[6,8,10], total=24
  assert_eq(env.get("total"), Some(@scxml.DNumber(24.0)))
  assert_eq(
    @scxml.eval_expr("sorted.join(',')", env, fn(_) { false }),
    @scxml.DString("0,4,10,30"),
  )
  assert_eq(env.get("shifted"), Some(@scxml.DNumber(2.0)))
  assert_eq(
    @scxml.eval_expr("spliced.join(',') + '/' + removed.join(',')", env, fn(_) {
      false
    }),
    @scxml.DString("1,99,4/2,3"),
  )
  assert_eq(
    @scxml.eval_expr(
      "[2, 4, 6].every(n => n % 2 === 0) && [1, 3, 4].some(n => n % 2 === 0) && [1, 5, 9].find(n => n > 4) === 5",
      env,
      fn(_) { false },
    ),
    @scxml.DBool(true),
  )
}

///|
test "es5: full String, Object, Math, Number built-ins inside SCXML machine" {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="calc">
    #|  <datamodel>
    #|    <data id="ok" expr="false"/>
    #|  </datamodel>
    #|  <state id="calc">
    #|    <onentry>
    #|      <script>
    #|        var s = 'hello-world'.replace('world', 'scxml');
    #|        var merged = Object.assign({ a: 1 }, { b: 2 });
    #|        var checks = (
    #|          s === 'hello-scxml' &&
    #|          s.charAt(0) === 'h' &&
    #|          s.charCodeAt(0) === 104 &&
    #|          s.lastIndexOf('l') === 10 &&
    #|          s.includes('scxml') &&
    #|          'ab'.repeat(3) === 'ababab' &&
    #|          Object.values(merged).reduce((x, y) => x + y, 0) === 3 &&
    #|          Object.entries(merged).length === 2 &&
    #|          Math.round(2.6) === 3 &&
    #|          Math.pow(2, 8) === 256 &&
    #|          Math.sqrt(81) === 9 &&
    #|          Math.PI > 3.14 &&
    #|          Number.isInteger(42) &&
    #|          isFinite(100)
    #|        );
    #|        ok = checks;
    #|      </script>
    #|    </onentry>
    #|    <transition cond="ok" target="done"/>
    #|  </state>
    #|  <final id="done"/>
    #|</scxml>
  let interp = @scxml.start(xml)
  assert_true(interp.is_in("done"))
}

///|
test "spec §B.1: Null Data Model supports In() predicates and system event lifecycle" {
  let xml =
    #|<scxml version="1.0" datamodel="null" initial="p">
    #|  <parallel id="p">
    #|    <state id="r1" initial="r1a">
    #|      <state id="r1a"><transition event="go" target="r1b"/></state>
    #|      <state id="r1b"/>
    #|    </state>
    #|    <state id="r2" initial="r2a">
    #|      <state id="r2a"><transition event="check" cond="In('r1b')" target="r2b"/></state>
    #|      <state id="r2b"/>
    #|    </state>
    #|    <transition cond="In('r1b') &amp;&amp; In('r2b')" target="done"/>
    #|  </parallel>
    #|  <final id="done"/>
    #|</scxml>
  let interp = @scxml.run_events(xml, ["go", "check"])
  assert_true(interp.is_in("done"))
  assert_true(interp.is_final())
}
