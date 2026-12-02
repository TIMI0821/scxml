///|
test "expr: In(), typeof, in, member/index access, scripts, and read-only system vars" {
  let env = DataEnv::new()
  env.declare_var("count", DNumber(1.0))
  env.declare_var("items", DArray([DString("a"), DString("b")]))
  let ev_obj : Map[String, DmValue] = Map([])
  ev_obj.set("name", DString("order.paid"))
  let data_obj : Map[String, DmValue] = Map([])
  data_obj.set("amount", DNumber(99.5))
  ev_obj.set("data", DObject(data_obj))
  env.set_system("_event", DObject(ev_obj))

  let in_fn = fn(id : String) { id == "active" || id == "root" }

  assert_eq(eval_expr("In('active') && !In('idle')", env, in_fn), DBool(true))
  assert_eq(
    eval_expr("typeof undeclaredVar === 'undefined'", env, in_fn),
    DBool(true),
  )
  assert_eq(eval_expr("'amount' in _event.data", env, in_fn), DBool(true))
  assert_eq(eval_expr("_event.data.amount + count", env, in_fn), DNumber(100.5))
  assert_eq(eval_expr("items.length === 2", env, in_fn), DBool(true))

  exec_script(
    "var total = 0; count += 4; items.push('c'); total = count * 2;", env, in_fn,
  )
  assert_eq(env.get("count"), Some(DNumber(5.0)))
  assert_eq(env.get("total"), Some(DNumber(10.0)))
  assert_eq(eval_expr("items.join('-')", env, in_fn), DString("a-b-c"))

  // Assigning to read-only system variable `_event` must raise ExprError
  let bad : Result[Unit, ScxmlError] = Ok(
    assign_location("_event", DNumber(1.0), env, in_fn),
  ) catch {
    e => Err(e)
  }
  assert_true(bad is Err(_))
}
