///|
/// Bidirectional XState v5 Machine Config JSON interoperability:
/// - `to_xstate_json(doc)` exports W3C SCXML 1.0 statecharts to XState v5 JSON
/// - `from_xstate_json(j)` / `parse_xstate_json(src)` imports XState v5 JSON into
///   executable W3C SCXML 1.0 `ScxmlDoc` (enabling model checking & SCXML export!)

///|
/// Export an `ScxmlDoc` into an XState v5 compatible machine configuration `Json`.
pub fn to_xstate_json(doc : ScxmlDoc) -> Json {
  let root : Map[String, Json] = Map([])
  root.set(
    "id",
    Json::string(
      match doc.name {
        Some(n) => n
        None => "machine"
      },
    ),
  )
  if !doc.initial.is_empty() {
    root.set("initial", Json::string(doc.initial[0]))
  } else if !doc.states.is_empty() {
    root.set("initial", Json::string(doc.states[0].id))
  }
  if !doc.datamodel.is_empty() {
    let ctx : Map[String, Json] = Map([])
    let env = DataEnv::new()
    for d in doc.datamodel {
      match d.expr {
        Some(e) => {
          let r : Result[DmValue, ScxmlError] = Ok(
            eval_expr(e, env, fn(_) { false }),
          ) catch {
            er => Err(er)
          }
          match r {
            Ok(v) => ctx.set(d.id, v.to_json())
            Err(_) => ctx.set(d.id, Json::string(e))
          }
        }
        None => ctx.set(d.id, Json::null())
      }
    }
    root.set("context", Json::object(ctx))
  }
  let states_obj : Map[String, Json] = Map([])
  for s in doc.states {
    states_obj.set(s.id, state_to_xstate_json(s))
  }
  root.set("states", Json::object(states_obj))
  Json::object(root)
}

///|
fn state_to_xstate_json(st : StateNode) -> Json {
  let obj : Map[String, Json] = Map([])
  match st.kind {
    Parallel => obj.set("type", Json::string("parallel"))
    Final => obj.set("type", Json::string("final"))
    History(Shallow) => {
      obj.set("type", Json::string("history"))
      obj.set("history", Json::string("shallow"))
    }
    History(Deep) => {
      obj.set("type", Json::string("history"))
      obj.set("history", Json::string("deep"))
    }
    Compound =>
      if !st.initial_attr.is_empty() {
        obj.set("initial", Json::string(st.initial_attr[0]))
      } else {
        match st.initial_transition {
          Some(itr) if !itr.targets.is_empty() =>
            obj.set("initial", Json::string(itr.targets[0]))
          _ =>
            for ch in st.children {
              match ch.kind {
                History(_) => ()
                _ => {
                  obj.set("initial", Json::string(ch.id))
                  break
                }
              }
            }
        }
      }
    Atomic => ()
  }

  // History default target
  match st.history_default {
    Some(tr) if !tr.targets.is_empty() =>
      obj.set("target", Json::string("#\{tr.targets[0]}"))
    _ => ()
  }

  // Transitions -> `on` (evented) and `always` (eventless)
  let on_map : Map[String, Array[Json]] = Map([])
  let always_arr : Array[Json] = []
  for tr in st.transitions {
    let t_obj : Map[String, Json] = Map([])
    if tr.targets.length() == 1 {
      t_obj.set("target", Json::string("#\{tr.targets[0]}"))
    } else if tr.targets.length() > 1 {
      let ts : Array[Json] = []
      for t in tr.targets {
        ts.push(Json::string("#\{t}"))
      }
      t_obj.set("target", Json::array(ts))
    }
    match tr.cond {
      Some(c) => t_obj.set("guard", Json::string(c))
      None => ()
    }
    if tr.trans_type == Internal {
      t_obj.set("reenter", Json::boolean(false))
    }
    let tj = Json::object(t_obj)
    if tr.events.is_empty() {
      always_arr.push(tj)
    } else {
      for ev in tr.events {
        match on_map.get(ev) {
          Some(arr) => arr.push(tj)
          None => on_map.set(ev, [tj])
        }
      }
    }
  }
  if !always_arr.is_empty() {
    obj.set("always", Json::array(always_arr))
  }
  if !on_map.is_empty() {
    let on_obj : Map[String, Json] = Map([])
    for ev, arr in on_map {
      if arr.length() == 1 {
        on_obj.set(ev, arr[0])
      } else {
        on_obj.set(ev, Json::array(arr))
      }
    }
    obj.set("on", Json::object(on_obj))
  }

  // Child states
  if !st.children.is_empty() {
    let ch_obj : Map[String, Json] = Map([])
    for ch in st.children {
      ch_obj.set(ch.id, state_to_xstate_json(ch))
    }
    obj.set("states", Json::object(ch_obj))
  }

  Json::object(obj)
}

///|
/// Parse an XState v5 Machine Config JSON string directly into an executable `ScxmlDoc`.
pub fn parse_xstate_json(src : String) -> ScxmlDoc raise ScxmlError {
  let parsed : Result[Json, Error] = Ok(@json.parse(src)) catch { e => Err(e) }
  match parsed {
    Ok(j) => from_xstate_json(j)
    Err(e) => raise ScxmlError::new(XStateError, "invalid XState JSON: \{e}")
  }
}

///|
/// Convert an XState v5 Machine Config `Json` object into an executable `ScxmlDoc`.
pub fn from_xstate_json(j : Json) -> ScxmlDoc raise ScxmlError {
  let obj = match j {
    Object(m) => m
    _ =>
      raise ScxmlError::new(
        XStateError,
        "XState machine config must be a JSON object",
      )
  }
  let b = ScxmlBuilder::new()
  let name : String? = match obj.get("id") {
    Some(String(s)) => Some(s)
    _ => None
  }
  let initial : Array[String] = match obj.get("initial") {
    Some(String(s)) => [strip_xstate_hash(s)]
    _ => []
  }
  let datamodel : Array[DataDecl] = []
  match obj.get("context") {
    Some(Object(ctx)) =>
      for k, v in ctx {
        datamodel.push({
          id: k,
          expr: Some(v.stringify()),
          src: None,
          content: None,
        })
      }
    _ => ()
  }
  let root_is_parallel = match obj.get("type") {
    Some(String("parallel")) => true
    _ => false
  }
  let states : Array[StateNode] = []
  if root_is_parallel {
    let root_id = name.unwrap_or("root_parallel")
    let doc_order = b.alloc_doc_order()
    let children : Array[StateNode] = []
    match obj.get("states") {
      Some(Object(st_map)) =>
        for st_id, st_json in st_map {
          children.push(parse_xstate_state(b, st_id, st_json, Some(root_id)))
        }
      _ => ()
    }
    states.push({
      id: root_id,
      kind: Parallel,
      doc_order,
      parent_id: None,
      initial_attr: [],
      initial_transition: None,
      history_default: None,
      datamodel: [],
      onentry: [],
      onexit: [],
      transitions: [],
      invokes: [],
      donedata: None,
      children,
      span: Span::zero(),
    })
  } else {
    match obj.get("states") {
      Some(Object(st_map)) =>
        for st_id, st_json in st_map {
          states.push(parse_xstate_state(b, st_id, st_json, None))
        }
      _ => ()
    }
  }
  let eff_initial = if root_is_parallel && !states.is_empty() {
    [states[0].id]
  } else {
    initial
  }
  {
    name,
    version: "1.0",
    datamodel_kind: EcmaScriptDatamodel,
    binding: EarlyBinding,
    initial: eff_initial,
    datamodel,
    scripts: [],
    states,
    span: Span::zero(),
  }
}

///|
fn strip_xstate_hash(s : String) -> String {
  if s.has_prefix("#") {
    let rest = s.clamped_view(start=1).to_owned()
    // Handle `#machine.state` by taking last segment if dot-qualified
    let parts = rest.split(".").collect()
    if parts.is_empty() {
      rest
    } else {
      parts[parts.length() - 1].to_owned()
    }
  } else {
    s
  }
}

///|
fn parse_xstate_state(
  b : ScxmlBuilder,
  id : String,
  j : Json,
  parent_id : String?,
) -> StateNode raise ScxmlError {
  let obj = match j {
    Object(m) => m
    _ =>
      raise ScxmlError::new(
        XStateError,
        "XState state '\{id}' must be a JSON object",
      )
  }
  let doc_order = b.alloc_doc_order()
  let initial_attr : Array[String] = match obj.get("initial") {
    Some(String(s)) => [strip_xstate_hash(s)]
    _ => []
  }
  let children : Array[StateNode] = []
  match obj.get("states") {
    Some(Object(ch_map)) =>
      for cid, cj in ch_map {
        children.push(parse_xstate_state(b, cid, cj, Some(id)))
      }
    _ => ()
  }

  let kind : StateKind = match obj.get("type") {
    Some(String("parallel")) => Parallel
    Some(String("final")) => Final
    Some(String("history")) =>
      match obj.get("history") {
        Some(String("deep")) => History(Deep)
        _ => History(Shallow)
      }
    _ => if children.is_empty() { Atomic } else { Compound }
  }

  let history_default : Transition? = match (kind, obj.get("target")) {
    (History(_), Some(String(t))) =>
      Some({
        id: b.alloc_trans_id(),
        source: id,
        events: [],
        cond: None,
        targets: [strip_xstate_hash(t)],
        trans_type: External,
        actions: [],
        span: Span::zero(),
      })
    _ => None
  }

  let transitions : Array[Transition] = []
  // `always` -> eventless transitions
  match obj.get("always") {
    Some(aj) => parse_xstate_transition_spec(b, id, [], aj, transitions)
    None => ()
  }
  // `on` -> evented transitions
  match obj.get("on") {
    Some(Object(on_map)) =>
      for ev_name, spec in on_map {
        parse_xstate_transition_spec(b, id, [ev_name], spec, transitions)
      }
    _ => ()
  }

  {
    id,
    kind,
    doc_order,
    parent_id,
    initial_attr,
    initial_transition: None,
    history_default,
    datamodel: [],
    onentry: [],
    onexit: [],
    transitions,
    invokes: [],
    donedata: None,
    children,
    span: Span::zero(),
  }
}

///|
fn parse_xstate_transition_spec(
  b : ScxmlBuilder,
  source : String,
  events : Array[String],
  spec : Json,
  out : Array[Transition],
) -> Unit {
  match spec {
    String(t) =>
      out.push({
        id: b.alloc_trans_id(),
        source,
        events,
        cond: None,
        targets: [strip_xstate_hash(t)],
        trans_type: External,
        actions: [],
        span: Span::zero(),
      })
    Array(items) =>
      for item in items {
        parse_xstate_transition_spec(b, source, events, item, out)
      }
    Object(m) => {
      let targets : Array[String] = match m.get("target") {
        Some(String(t)) => [strip_xstate_hash(t)]
        Some(Array(ts)) => {
          let acc : Array[String] = []
          for t in ts {
            match t {
              String(s) => acc.push(strip_xstate_hash(s))
              _ => ()
            }
          }
          acc
        }
        _ => []
      }
      let cond : String? = match m.get("guard") {
        Some(String(g)) => Some(g)
        _ =>
          match m.get("cond") {
            Some(String(g)) => Some(g)
            _ => None
          }
      }
      let trans_type : TransitionType = match m.get("reenter") {
        Some(False) => Internal
        _ => External
      }
      out.push({
        id: b.alloc_trans_id(),
        source,
        events,
        cond,
        targets,
        trans_type,
        actions: [],
        span: Span::zero(),
      })
    }
    _ => ()
  }
}
