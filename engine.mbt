///|
/// W3C SCXML 1.0 Appendix D Formal Execution Engine.
///
/// Implements the normative W3C SCXML 1.0 algorithm:
/// - Document-order / exit-order state entry and exit
/// - Optimal enablement and conflict preemption (`removeConflictingTransitions`)
/// - Exact LCCA & transition domain calculation (internal vs external transitions)
/// - Orthogonal `<parallel>` regions with `done.state.<id>` synthesis
/// - Shallow & deep `<history>` recording and restoration
/// - Internal & external event queues, prefix/wildcard event matching
/// - Deterministic virtual clock for `<send delay="...">` and `<cancel>`
/// - Nested `<invoke type="scxml">` sub-machines with `<finalize>` and `done.invoke.<id>`
/// - W3C `error.execution` / `error.communication` internal event handling
/// - Full microstep execution trace and structured log capture

///|
#derive(Eq, Debug)
pub(all) struct Event {
  name : String
  event_type : String // "internal" | "external" | "platform"
  sendid : String?
  origin : String?
  origintype : String?
  invokeid : String?
  data : DmValue
}

///|
pub fn Event::external(name : String, data~ : DmValue = DUndefined) -> Event {
  {
    name,
    event_type: "external",
    sendid: None,
    origin: None,
    origintype: None,
    invokeid: None,
    data,
  }
}

///|
pub fn Event::internal(name : String, data~ : DmValue = DUndefined) -> Event {
  {
    name,
    event_type: "internal",
    sendid: None,
    origin: None,
    origintype: None,
    invokeid: None,
    data,
  }
}

///|
pub fn Event::platform(name : String, data~ : DmValue = DUndefined) -> Event {
  {
    name,
    event_type: "platform",
    sendid: None,
    origin: None,
    origintype: None,
    invokeid: None,
    data,
  }
}

///|
pub fn Event::to_dm_value(self : Event) -> DmValue {
  let m : Map[String, DmValue] = Map([])
  m.set("name", DString(self.name))
  m.set("type", DString(self.event_type))
  match self.sendid {
    Some(s) => m.set("sendid", DString(s))
    None => m.set("sendid", DUndefined)
  }
  match self.origin {
    Some(s) => m.set("origin", DString(s))
    None => m.set("origin", DUndefined)
  }
  match self.origintype {
    Some(s) => m.set("origintype", DString(s))
    None => m.set("origintype", DUndefined)
  }
  match self.invokeid {
    Some(s) => m.set("invokeid", DString(s))
    None => m.set("invokeid", DUndefined)
  }
  m.set("data", self.data)
  DObject(m)
}

///|
#derive(Eq, Debug)
pub(all) struct TraceStep {
  step_index : Int32
  trigger_event : String?
  exited : Array[String]
  entered : Array[String]
  fired_transitions : Array[Int32]
  config_after : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct LogEntry {
  label : String?
  message : String
}

///|
priv struct DelayedSend {
  id : String
  fire_at_ms : Int64
  event : Event
  target : String?
}

///|
/// Stateful W3C SCXML 1.0 Interpreter instance.
pub struct Interpreter {
  doc : ScxmlDoc
  session_id : String
  priv state_map : Map[String, StateNode]
  priv configuration : Array[String]
  priv states_to_invoke : Array[String]
  priv history_value : Map[String, Array[String]]
  priv initialized_states : Map[String, Bool]
  priv internal_queue : Array[Event]
  priv external_queue : Array[Event]
  priv delayed_sends : Array[DelayedSend]
  priv invoked_children : Map[String, Interpreter]
  priv invoke_owners : Map[String, String] // invoke_id -> owning state_id
  priv invoke_specs : Map[String, InvokeSpec]
  priv invoke_spec_indices : Map[String, Int32] // invoke_id -> index in owner_state.invokes
  env : DataEnv
  logs : Array[LogEntry]
  trace : Array[TraceStep]
  mut running : Bool
  mut now_ms : Int64
  mut step_count : Int32
  max_microsteps : Int32
  record_trace : Bool
  priv mut next_gen_id : Int32
  priv mut error_counter : Int32
  priv mut exited_final : Bool
  priv parent_outbox : Array[Event]
  priv resolver : ((String) -> String?)?
}

///|
/// Create a new SCXML 1.0 interpreter from a parsed `ScxmlDoc`.
/// Call `.start()` to enter initial states and execute the initial macrostep.
/// Optionally provide a pure Sans-I/O `resolver` callback to resolve `<data src>`
/// and `<invoke src/srcexpr>` URIs without coupling the engine to host I/O.
pub fn Interpreter::new(
  doc : ScxmlDoc,
  session_id~ : String = "scxml-session-1",
  record_trace~ : Bool = true,
  max_microsteps~ : Int32 = 2000,
  resolver~ : ((String) -> String?)? = None,
) -> Interpreter {
  let state_map : Map[String, StateNode] = Map([])
  for s in doc.all_states() {
    state_map.set(s.id, s)
  }
  {
    doc,
    session_id,
    state_map,
    configuration: [],
    states_to_invoke: [],
    history_value: Map([]),
    initialized_states: Map([]),
    internal_queue: [],
    external_queue: [],
    delayed_sends: [],
    invoked_children: Map([]),
    invoke_owners: Map([]),
    invoke_specs: Map([]),
    invoke_spec_indices: Map([]),
    env: DataEnv::new(),
    logs: [],
    trace: [],
    running: false,
    now_ms: 0L,
    step_count: 0,
    max_microsteps,
    record_trace,
    next_gen_id: 1,
    error_counter: 0,
    exited_final: false,
    parent_outbox: [],
    resolver,
  }
}

///|
/// Deep-clone the interpreter state (configuration, datamodel, history, queues, clock)
/// for deterministic branching in the state-space model checker.
pub fn Interpreter::clone_state(self : Interpreter) -> Interpreter {
  let hv : Map[String, Array[String]] = Map([])
  for k, v in self.history_value {
    hv.set(k, v.copy())
  }
  let init_s : Map[String, Bool] = Map([])
  for k, v in self.initialized_states {
    init_s.set(k, v)
  }
  let ds : Array[DelayedSend] = []
  for item in self.delayed_sends {
    ds.push({
      id: item.id,
      fire_at_ms: item.fire_at_ms,
      event: { ..item.event, data: item.event.data.clone_val(), },
      target: item.target,
    })
  }
  let cloned_children : Map[String, Interpreter] = Map([])
  for k, ch in self.invoked_children {
    cloned_children.set(k, ch.clone_state())
  }
  let cloned_owners : Map[String, String] = Map([])
  for k, v in self.invoke_owners {
    cloned_owners.set(k, v)
  }
  let cloned_specs : Map[String, InvokeSpec] = Map([])
  for k, v in self.invoke_specs {
    cloned_specs.set(k, v)
  }
  let cloned_indices : Map[String, Int32] = Map([])
  for k, v in self.invoke_spec_indices {
    cloned_indices.set(k, v)
  }
  let cloned_int_q : Array[Event] = []
  for ev in self.internal_queue {
    cloned_int_q.push({ ..ev, data: ev.data.clone_val(), })
  }
  let cloned_ext_q : Array[Event] = []
  for ev in self.external_queue {
    cloned_ext_q.push({ ..ev, data: ev.data.clone_val(), })
  }
  let cloned_outbox : Array[Event] = []
  for ev in self.parent_outbox {
    cloned_outbox.push({ ..ev, data: ev.data.clone_val(), })
  }
  {
    doc: self.doc,
    session_id: self.session_id,
    state_map: self.state_map,
    configuration: self.configuration.copy(),
    states_to_invoke: self.states_to_invoke.copy(),
    history_value: hv,
    initialized_states: init_s,
    internal_queue: cloned_int_q,
    external_queue: cloned_ext_q,
    delayed_sends: ds,
    invoked_children: cloned_children,
    invoke_owners: cloned_owners,
    invoke_specs: cloned_specs,
    invoke_spec_indices: cloned_indices,
    env: self.env.clone_env(),
    logs: self.logs.copy(),
    trace: [],
    running: self.running,
    now_ms: self.now_ms,
    step_count: self.step_count,
    max_microsteps: self.max_microsteps,
    record_trace: false,
    next_gen_id: self.next_gen_id,
    error_counter: self.error_counter,
    exited_final: self.exited_final,
    parent_outbox: cloned_outbox,
    resolver: self.resolver,
  }
}

///|
/// Return sorted IDs of currently running invoked child sessions.
pub fn Interpreter::active_invoke_ids(self : Interpreter) -> Array[String] {
  let out : Array[String] = []
  for k, _ in self.invoked_children {
    out.push(k)
  }
  out.sort()
  out
}

///|
fn Interpreter::gen_id(self : Interpreter, prefix : String) -> String {
  let id = "\{prefix}_\{self.next_gen_id}"
  self.next_gen_id += 1
  id
}

///|
/// Return the currently active state IDs (in document order).
pub fn Interpreter::active_states(self : Interpreter) -> Array[String] {
  self.configuration.copy()
}

///|
/// Return only currently active atomic / final leaf state IDs (in document order).
pub fn Interpreter::active_leaf_states(self : Interpreter) -> Array[String] {
  let out : Array[String] = []
  for id in self.configuration {
    match self.state_map.get(id) {
      Some(st) =>
        match st.kind {
          Atomic | Final => out.push(id)
          _ => ()
        }
      None => ()
    }
  }
  out
}

///|
/// W3C `In(stateId)` predicate: true iff `state_id` is in the active configuration.
pub fn Interpreter::is_in(self : Interpreter, state_id : String) -> Bool {
  self.configuration.contains(state_id)
}

///|
/// Returns true iff the statechart has terminated in a top-level `<final>` state.
pub fn Interpreter::is_final(self : Interpreter) -> Bool {
  !self.running
}

///|
/// Read a variable from the SCXML datamodel.
pub fn Interpreter::get_var(self : Interpreter, name : String) -> DmValue? {
  self.env.get(name)
}

///|
/// Start the interpreter: initialize system vars & datamodel, enter initial states,
/// and run the initial macrostep until quiescent (or top-level `<final>`).
pub fn Interpreter::start(self : Interpreter) -> Unit {
  self.start_with_params(Map([]))
}

///|
fn Interpreter::start_with_params(
  self : Interpreter,
  passed_params : Map[String, DmValue],
) -> Unit {
  self.running = true
  self.exited_final = false
  self.init_system_vars()
  self.init_datamodel_on_start()

  // W3C SCXML 1.0 §6.4.4: override only variables declared in child's top-level <datamodel>
  let top_declared : Map[String, Bool] = Map([])
  for d in self.doc.datamodel {
    top_declared.set(d.id, true)
  }
  for k, v in passed_params {
    if top_declared.get(k) == Some(true) {
      self.env.declare_var(k, v.clone_val())
    }
  }

  // Execute global <script> elements
  for code in self.doc.scripts {
    self.run_script(code)
  }

  // Construct synthetic root initial transition per W3C Appendix D
  let init_targets : Array[String] = if !self.doc.initial.is_empty() {
    self.doc.initial.copy()
  } else {
    match self.first_non_history_top_state() {
      Some(s) => [s.id]
      None => []
    }
  }

  if init_targets.is_empty() {
    self.running = false
    return
  }

  let root_init_tr : Transition = {
    id: 0,
    source: "__scxml__",
    events: [],
    cond: None,
    targets: init_targets,
    trans_type: External,
    actions: [],
    span: self.doc.span,
  }
  ignore(self.enter_states([root_init_tr], None))
  self.run_macrostep_and_drain()
  if !self.running {
    self.exit_interpreter()
  }
}

///|
/// W3C SCXML 1.0 Appendix D `exitInterpreter()`: run `<onexit>` handlers of all
/// remaining active states in reverse document order before final termination.
fn Interpreter::exit_interpreter(self : Interpreter) -> Unit {
  if self.exited_final {
    return
  }
  self.exited_final = true
  let states_to_exit = self.configuration.copy()
  self.sort_exit_order(states_to_exit)
  for sid in states_to_exit {
    self.cancel_invokes_for_state(sid)
    match self.state_map.get(sid) {
      Some(st) => self.execute_actions(st.onexit)
      None => ()
    }
  }
}

///|
fn Interpreter::init_system_vars(self : Interpreter) -> Unit {
  self.env.set_system("_sessionid", DString(self.session_id))
  let doc_name = match self.doc.name {
    Some(n) => n
    None => ""
  }
  self.env.set_system("_name", DString(doc_name))
  self.env.set_system("_event", DUndefined)
  self.env.set_system("_x", DObject(Map([])))

  // W3C SCXML Event I/O Processor entry (`_ioprocessors`)
  let scxml_io : Map[String, DmValue] = Map([])
  scxml_io.set("location", DString("#_scxml_\{self.session_id}"))
  let ioprocs : Map[String, DmValue] = Map([])
  ioprocs.set(
    "http://www.w3.org/TR/scxml/#SCXMLEventProcessor",
    DObject(scxml_io),
  )
  ioprocs.set("scxml", DObject(scxml_io))
  self.env.set_system("_ioprocessors", DObject(ioprocs))
}

///|
fn Interpreter::init_datamodel_on_start(self : Interpreter) -> Unit {
  // Always initialize root <datamodel>
  self.init_data_decls(self.doc.datamodel)
  // For early binding (default in SCXML), declare and evaluate all state <datamodel>s upfront
  if self.doc.binding == EarlyBinding {
    for st in self.doc.all_states() {
      if !st.datamodel.is_empty() {
        self.init_data_decls(st.datamodel)
        self.initialized_states.set(st.id, true)
      }
    }
  } else {
    // For late binding, declare variables as undefined upfront? Per W3C SCXML 5.3.1,
    // late binding declares variables only when entering their owning state!
    ()
  }
}

///|
fn Interpreter::resolve_resource(self : Interpreter, uri : String) -> String? {
  match self.resolver {
    Some(f) => f(uri)
    None => None
  }
}

///|
fn Interpreter::eval_external_data_text(
  _self : Interpreter,
  raw : String,
) -> DmValue {
  let trimmed = raw.trim().to_owned()
  // 1. Try JSON literal first (W3C SCXML 1.0 §B.2.8)
  let jres : Result[Json, Error] = Ok(@json.parse(trimmed)) catch {
    er => Err(er)
  }
  match jres {
    Ok(j) => return DmValue::from_json(j)
    Err(_) => ()
  }
  // 2. Try XML document -> DOM value (W3C SCXML 1.0 §B.2.8)
  if trimmed.has_prefix("<") {
    let xres : Result[XmlElement, ScxmlError] = Ok(parse_xml(raw)) catch {
      er => Err(er)
    }
    match xres {
      Ok(el) => return xml_element_to_dom_value(el)
      Err(_) => ()
    }
  }
  // 3. Fallback: space-normalized string
  DString(normalize_scxml_space(raw))
}

///|
fn Interpreter::init_data_decls(
  self : Interpreter,
  decls : Array[DataDecl],
) -> Unit {
  // W3C SCXML 1.0 §B.1: Null Data Model ignores <datamodel>/<data> declarations
  if self.doc.datamodel_kind == NullDatamodel {
    return
  }
  for d in decls {
    if is_system_var(d.id) {
      self.raise_execution_error("cannot declare system variable '\{d.id}'")
      continue
    }
    // Pre-declare so later expressions or error fallback still see the binding
    if self.env.vars.get(d.id) is None {
      self.env.declare_var(d.id, DUndefined)
    }
    match d.expr {
      Some(expr_str) => {
        let res : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(expr_str)) catch {
          e => Err(e)
        }
        match res {
          Ok(v) => self.env.declare_var(d.id, v)
          Err(e) => {
            self.env.declare_var(d.id, DUndefined)
            self.raise_execution_error(e.to_string())
          }
        }
      }
      None =>
        match d.content {
          Some(c) => {
            let v = self.eval_content_spec(c)
            self.env.declare_var(d.id, v)
          }
          None =>
            match d.src {
              Some(uri) =>
                match self.resolve_resource(uri) {
                  Some(raw) => {
                    let v = self.eval_external_data_text(raw)
                    self.env.declare_var(d.id, v)
                  }
                  None => {
                    self.env.declare_var(d.id, DUndefined)
                    self.raise_execution_error(
                      "unable to resolve <data src='\{uri}'>",
                    )
                  }
                }
              None => ()
            }
        }
    }
  }
}

///|
/// Enqueue an external event and process all resulting macrosteps until quiescent.
pub fn Interpreter::send_event(self : Interpreter, ev : Event) -> Unit {
  if !self.running {
    return
  }
  self.external_queue.push(ev)
  self.run_macrostep_and_drain()
}

///|
/// Convenience helper: send an external event by name with optional payload.
pub fn Interpreter::send(
  self : Interpreter,
  name : String,
  data~ : DmValue = DUndefined,
) -> Unit {
  self.send_event(Event::external(name, data~))
}

///|
fn Interpreter::earliest_timer_ms(self : Interpreter, limit : Int64) -> Int64? {
  let mut best : Int64? = None
  for ds in self.delayed_sends {
    if ds.fire_at_ms <= limit {
      match best {
        None => best = Some(ds.fire_at_ms)
        Some(b) if ds.fire_at_ms < b => best = Some(ds.fire_at_ms)
        _ => ()
      }
    }
  }
  for _, child in self.invoked_children {
    if child.running {
      match child.earliest_timer_ms(limit) {
        Some(ct) =>
          match best {
            None => best = Some(ct)
            Some(b) if ct < b => best = Some(ct)
            _ => ()
          }
        None => ()
      }
    }
  }
  best
}

///|
fn Interpreter::fire_timers_at(self : Interpreter, target_ms : Int64) -> Unit {
  self.now_ms = target_ms
  // 1. Fire due timers on self
  let due : Array[DelayedSend] = []
  let kept : Array[DelayedSend] = []
  for ds in self.delayed_sends {
    if ds.fire_at_ms <= target_ms {
      due.push(ds)
    } else {
      kept.push(ds)
    }
  }
  self.delayed_sends.clear()
  for ds in kept {
    self.delayed_sends.push(ds)
  }
  for ds in due {
    self.deliver_send_event(ds.target, ds.event)
  }
  // 2. Fire due timers on active invoked children
  let child_ids : Array[String] = []
  for k, _ in self.invoked_children {
    child_ids.push(k)
  }
  for cid in child_ids {
    match self.invoked_children.get(cid) {
      Some(child) if child.running => {
        child.fire_timers_at(target_ms)
        self.collect_child_output(cid, child)
      }
      _ => ()
    }
  }
  self.run_macrostep_and_drain()
}

///|
/// Advance the deterministic virtual clock by `delta_ms` milliseconds,
/// delivering all due delayed `<send delay="...">` events in chronological order
/// across both this interpreter and any active invoked child sessions.
pub fn Interpreter::advance_time(self : Interpreter, delta_ms : Int64) -> Unit {
  if delta_ms < 0L {
    return
  }
  let target_time = self.now_ms + delta_ms
  while self.running {
    match self.earliest_timer_ms(target_time) {
      None => break
      Some(next_t) => self.fire_timers_at(next_t)
    }
  }
  self.now_ms = target_time
}

///|
/// Advance virtual time automatically to fire all pending delayed sends
/// up to `max_ms` (useful for running W3C IRP tests with `<send delay="1s"/>`).
pub fn Interpreter::run_delayed_until_done(
  self : Interpreter,
  max_ms~ : Int64 = 10000L,
) -> Unit {
  let limit = self.now_ms + max_ms
  while self.running {
    match self.earliest_timer_ms(limit) {
      None => break
      Some(next_t) => self.fire_timers_at(next_t)
    }
  }
}

///|
/// Returns the number of pending delayed `<send>` timers.
pub fn Interpreter::pending_timer_count(self : Interpreter) -> Int32 {
  self.delayed_sends.length()
}

///|
fn Interpreter::run_macrostep_and_drain(self : Interpreter) -> Unit {
  let mut guard_steps = 0
  while self.running && guard_steps < self.max_microsteps {
    guard_steps += 1
    // 1. Run eventless transitions + internal event queue to completion (macrostep)
    self.run_inner_macrostep()
    if !self.running {
      break
    }

    // 2. Start pending `<invoke>` sessions for states entered during this macrostep
    self.start_pending_invokes()

    // 3. Drain child outboxes into external queue (if any child finished/sent to #_parent)
    self.drain_child_outboxes()

    // 4. Re-check internal queue if invokes raised errors
    if !self.internal_queue.is_empty() {
      continue
    }

    // 5. Pop next external event if available
    if self.external_queue.is_empty() {
      break
    }
    let ext_ev = self.external_queue.remove(0)

    self.env.set_system("_event", ext_ev.to_dm_value())

    // Handle W3C `cancel.invoke` / child finalize & autoforward
    self.handle_external_event_for_invokes(ext_ev)

    let enabled = self.select_transitions(ext_ev)
    if !enabled.is_empty() {
      self.microstep(enabled, Some(ext_ev.name))
    }
  }
  if !self.running {
    self.exit_interpreter()
  }
}

///|
fn Interpreter::run_inner_macrostep(self : Interpreter) -> Unit {
  let mut guard_steps = 0
  while self.running && guard_steps < self.max_microsteps {
    guard_steps += 1
    let mut enabled = self.select_eventless_transitions()
    let mut trigger : String? = None
    if enabled.is_empty() {
      if self.internal_queue.is_empty() {
        break
      }
      let int_ev = self.internal_queue.remove(0)
      self.env.set_system("_event", int_ev.to_dm_value())
      trigger = Some(int_ev.name)
      enabled = self.select_transitions(int_ev)
    }
    if !enabled.is_empty() {
      self.microstep(enabled, trigger)
    }
  }
}

///|
fn Interpreter::start_pending_invokes(self : Interpreter) -> Unit {
  if self.states_to_invoke.is_empty() {
    return
  }
  let to_invoke = self.states_to_invoke.copy()
  self.states_to_invoke.clear()
  // Sort in document order
  self.sort_entry_order(to_invoke)
  for st_id in to_invoke {
    if !self.is_in(st_id) {
      continue
    }
    match self.state_map.get(st_id) {
      Some(st) =>
        for idx = 0; idx < st.invokes.length(); idx = idx + 1 {
          self.launch_invoke(st_id, st.invokes[idx], idx)
        }
      None => ()
    }
  }
}

///|
fn Interpreter::launch_invoke(
  self : Interpreter,
  owner_state : String,
  inv : InvokeSpec,
  spec_index : Int32,
) -> Unit {
  let inv_id = match inv.id {
    Some(explicit) => explicit
    None => {
      let generated = self.gen_id("\{owner_state}.inv")
      match inv.idlocation {
        Some(loc) => self.do_assign_location(loc, DString(generated))
        None => ()
      }
      generated
    }
  }
  // Evaluate invoke type
  let eff_type = match inv.typeexpr {
    Some(te) => {
      let r : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(te)) catch {
        e => Err(e)
      }
      match r {
        Ok(v) => v.to_js_string()
        Err(e) => {
          self.raise_execution_error(e.to_string())
          return
        }
      }
    }
    None => inv.invoke_type
  }
  if eff_type != "scxml" &&
    eff_type != "http://www.w3.org/TR/scxml/" &&
    eff_type != "http://www.w3.org/TR/scxml" {
    self.raise_execution_error("unsupported invoke type '\{eff_type}'")
    return
  }
  // Extract inline SCXML child document from <content> OR Sans-I/O `src`/`srcexpr`
  let child_doc_res : Result[ScxmlDoc, ScxmlError] = match inv.content {
    Some(XmlContent(el)) => Ok(parse_scxml_element(el)) catch { e => Err(e) }
    Some(TextContent(s)) => Ok(parse_scxml(s)) catch { e => Err(e) }
    Some(ExprContent(e)) => {
      let r : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(e)) catch {
        er => Err(er)
      }
      match r {
        Ok(DObject(m)) =>
          match m.get("__xml_raw__") {
            Some(DString(xml_s)) =>
              Ok(parse_scxml(xml_s)) catch {
                er => Err(er)
              }
            _ =>
              Ok(parse_scxml(DObject(m).to_js_string())) catch {
                er => Err(er)
              }
          }
        Ok(v) => Ok(parse_scxml(v.to_js_string())) catch { er => Err(er) }
        Err(er) => Err(er)
      }
    }
    None => {
      let uri_res : Result[String, ScxmlError] = match inv.src {
        Some(u) => Ok(u)
        None =>
          match inv.srcexpr {
            Some(se) => {
              let r : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(se)) catch {
                er => Err(er)
              }
              match r {
                Ok(v) => Ok(v.to_js_string())
                Err(er) => Err(er)
              }
            }
            None =>
              Err(
                ScxmlError::new(
                  RuntimeError,
                  "invoke requires <content>, src, or srcexpr",
                ),
              )
          }
      }
      match uri_res {
        Err(er) => Err(er)
        Ok(uri) =>
          match self.resolve_resource(uri) {
            Some(raw_xml) => Ok(parse_scxml(raw_xml)) catch { er => Err(er) }
            None =>
              Err(
                ScxmlError::new(
                  RuntimeError,
                  "unable to resolve <invoke src='\{uri}'>",
                ),
              )
          }
      }
    }
  }
  match child_doc_res {
    Err(e) => {
      self.raise_execution_error(e.to_string())
      return
    }
    Ok(child_doc) => {
      // W3C SCXML 1.0 §6.4.4: evaluate namelist & params BEFORE starting child;
      // any evaluation error cancels the invocation.
      let passed : Map[String, DmValue] = Map([])
      for name in inv.namelist {
        if !is_valid_ecma_var_name(name) {
          self.raise_execution_error("invalid invoke namelist entry '\{name}'")
          return
        }
        match self.env.get(name) {
          Some(v) => passed.set(name, v.clone_val())
          None => {
            self.raise_execution_error(
              "invoke namelist variable '\{name}' not found",
            )
            return
          }
        }
      }
      for p in inv.params {
        match self.eval_param(p) {
          Some(v) => passed.set(p.name, v.clone_val())
          None => return
        }
      }
      let child = Interpreter::new(
        child_doc,
        session_id=inv_id,
        record_trace=false,
        max_microsteps=self.max_microsteps,
        resolver=self.resolver,
      )
      child.now_ms = self.now_ms
      self.invoked_children.set(inv_id, child)
      self.invoke_owners.set(inv_id, owner_state)
      self.invoke_specs.set(inv_id, inv)
      self.invoke_spec_indices.set(inv_id, spec_index)
      child.start_with_params(passed)
      // Forward any messages child sent to #_parent during start
      self.collect_child_output(inv_id, child)
    }
  }
}

///|
fn Interpreter::collect_child_output(
  self : Interpreter,
  inv_id : String,
  child : Interpreter,
) -> Unit {
  while !child.parent_outbox.is_empty() {
    let ev = child.parent_outbox.remove(0)
    self.external_queue.push({ ..ev, invokeid: Some(inv_id), })
  }
  if !child.running {
    // Child reached top-level <final>: synthesize `done.invoke.<id>`
    let done_data = child.extract_final_donedata()
    let done_ev : Event = {
      name: "done.invoke.\{inv_id}",
      event_type: "platform",
      sendid: None,
      origin: Some("#_\{inv_id}"),
      origintype: Some("http://www.w3.org/TR/scxml/"),
      invokeid: Some(inv_id),
      data: done_data,
    }
    self.external_queue.push(done_ev)
    self.invoked_children.remove(inv_id)
    self.invoke_owners.remove(inv_id)
    self.invoke_spec_indices.remove(inv_id)
  }
}

///|
fn Interpreter::drain_child_outboxes(self : Interpreter) -> Unit {
  let ids : Array[String] = []
  for k, _ in self.invoked_children {
    ids.push(k)
  }
  for inv_id in ids {
    match self.invoked_children.get(inv_id) {
      Some(child) => self.collect_child_output(inv_id, child)
      None => ()
    }
  }
}

///|
fn Interpreter::handle_external_event_for_invokes(
  self : Interpreter,
  ev : Event,
) -> Unit {
  // 1. Run `<finalize>` if this event originated from an invoked session
  //    (including `done.invoke.<id>` after the child has already terminated).
  match ev.invokeid {
    Some(src_inv_id) =>
      match self.invoke_specs.get(src_inv_id) {
        Some(spec) => {
          if !spec.finalize.is_empty() {
            self.execute_actions(spec.finalize)
          }
          if ev.name == "done.invoke.\{src_inv_id}" {
            self.invoke_specs.remove(src_inv_id)
          }
        }
        None => ()
      }
    None => ()
  }
  // 2. Autoforward external events to currently running invoked children
  let ids : Array[String] = []
  for k, _ in self.invoked_children {
    ids.push(k)
  }
  for inv_id in ids {
    match self.invoke_specs.get(inv_id) {
      Some(spec) =>
        if spec.autoforward && ev.name != "done.invoke.\{inv_id}" {
          match self.invoked_children.get(inv_id) {
            Some(child) => {
              child.send_event(ev)
              self.collect_child_output(inv_id, child)
            }
            None => ()
          }
        }
      None => ()
    }
  }
}

///|
fn Interpreter::cancel_invokes_for_state(
  self : Interpreter,
  state_id : String,
) -> Unit {
  let to_remove : Array[String] = []
  for inv_id, owner in self.invoke_owners {
    if owner == state_id {
      to_remove.push(inv_id)
    }
  }
  for inv_id in to_remove {
    self.invoked_children.remove(inv_id)
    self.invoke_owners.remove(inv_id)
    self.invoke_specs.remove(inv_id)
    self.invoke_spec_indices.remove(inv_id)
  }
}

///|
fn Interpreter::extract_final_donedata(self : Interpreter) -> DmValue {
  for id in self.configuration {
    match self.state_map.get(id) {
      Some(st) if st.kind == Final && st.parent_id is None =>
        match st.donedata {
          Some(dd) => return self.eval_donedata(dd)
          None => ()
        }
      _ => ()
    }
  }
  DUndefined
}

///|
/// W3C Appendix D `nameMatch(eventDescriptors, eventName)`.
pub fn event_name_matches(
  descriptors : Array[String],
  event_name : String,
) -> Bool {
  for raw_desc in descriptors {
    if raw_desc == "*" {
      return true
    }
    let desc = if raw_desc.has_suffix(".*") {
      raw_desc.clamped_view(start=0, end=raw_desc.length() - 2).to_owned()
    } else if raw_desc.has_suffix(".") {
      raw_desc.clamped_view(start=0, end=raw_desc.length() - 1).to_owned()
    } else {
      raw_desc
    }
    if desc == event_name {
      return true
    }
    if event_name.has_prefix(desc + ".") {
      return true
    }
  }
  false
}

///|
fn Interpreter::select_eventless_transitions(
  self : Interpreter,
) -> Array[Transition] {
  let enabled : Array[Transition] = []
  let leaves = self.active_leaf_states()
  self.sort_entry_order(leaves)
  for state_id in leaves {
    let chain = self.self_and_ancestors(state_id)
    let mut found = false
    for s_id in chain {
      if found {
        break
      }
      match self.state_map.get(s_id) {
        Some(st) =>
          for tr in st.transitions {
            if tr.events.is_empty() && self.eval_condition(tr.cond) {
              if !contains_transition(enabled, tr.id) {
                enabled.push(tr)
              }
              found = true
              break
            }
          }
        None => ()
      }
    }
  }
  self.remove_conflicting_transitions(enabled)
}

///|
fn Interpreter::select_transitions(
  self : Interpreter,
  ev : Event,
) -> Array[Transition] {
  let enabled : Array[Transition] = []
  let leaves = self.active_leaf_states()
  self.sort_entry_order(leaves)
  for state_id in leaves {
    let chain = self.self_and_ancestors(state_id)
    let mut found = false
    for s_id in chain {
      if found {
        break
      }
      match self.state_map.get(s_id) {
        Some(st) =>
          for tr in st.transitions {
            if !tr.events.is_empty() &&
              event_name_matches(tr.events, ev.name) &&
              self.eval_condition(tr.cond) {
              if !contains_transition(enabled, tr.id) {
                enabled.push(tr)
              }
              found = true
              break
            }
          }
        None => ()
      }
    }
  }
  self.remove_conflicting_transitions(enabled)
}

///|
/// Exact W3C Appendix D `removeConflictingTransitions(enabledTransitions)`.
fn Interpreter::remove_conflicting_transitions(
  self : Interpreter,
  enabled : Array[Transition],
) -> Array[Transition] {
  let filtered : Array[Transition] = []
  for t1 in enabled {
    let mut t1_preempted = false
    let to_remove : Array[Int32] = []
    let exit_t1 = self.compute_exit_set([t1])
    for t2 in filtered {
      let exit_t2 = self.compute_exit_set([t2])
      if has_intersection(exit_t1, exit_t2) {
        if self.is_descendant_id(t1.source, t2.source) {
          to_remove.push(t2.id)
        } else {
          t1_preempted = true
          break
        }
      }
    }
    if !t1_preempted {
      let kept : Array[Transition] = []
      for t3 in filtered {
        if !to_remove.contains(t3.id) {
          kept.push(t3)
        }
      }
      filtered.clear()
      for t3 in kept {
        filtered.push(t3)
      }
      filtered.push(t1)
    }
  }
  filtered
}

///|
/// Exact W3C Appendix D `microstep(enabledTransitions)`.
fn Interpreter::microstep(
  self : Interpreter,
  enabled : Array[Transition],
  trigger : String?,
) -> Unit {
  let exited = self.exit_states(enabled)
  for tr in enabled {
    self.execute_actions(tr.actions)
  }
  let entered = self.enter_states(enabled, trigger)
  self.step_count += 1
  if self.record_trace {
    let tids : Array[Int32] = []
    for tr in enabled {
      tids.push(tr.id)
    }
    self.trace.push({
      step_index: self.step_count,
      trigger_event: trigger,
      exited,
      entered,
      fired_transitions: tids,
      config_after: self.configuration.copy(),
    })
  }
}

///|
fn Interpreter::exit_states(
  self : Interpreter,
  enabled : Array[Transition],
) -> Array[String] {
  let states_to_exit = self.compute_exit_set(enabled)
  // Remove exited states from states_to_invoke
  let remaining_invoke : Array[String] = []
  for sid in self.states_to_invoke {
    if !states_to_exit.contains(sid) {
      remaining_invoke.push(sid)
    }
  }
  self.states_to_invoke.clear()
  for sid in remaining_invoke {
    self.states_to_invoke.push(sid)
  }

  self.sort_exit_order(states_to_exit)

  // Save shallow / deep history values BEFORE exiting states
  for sid in states_to_exit {
    match self.state_map.get(sid) {
      Some(st) =>
        for ch in st.children {
          match ch.kind {
            History(Deep) => {
              let saved : Array[String] = []
              for act in self.configuration {
                if self.is_descendant_id(act, sid) {
                  match self.state_map.get(act) {
                    Some(ast) if ast.kind == Atomic || ast.kind == Final =>
                      saved.push(act)
                    _ => ()
                  }
                }
              }
              self.history_value.set(ch.id, saved)
            }
            History(Shallow) => {
              let saved : Array[String] = []
              for act in self.configuration {
                match self.state_map.get(act) {
                  Some(ast) if ast.parent_id == Some(sid) => saved.push(act)
                  _ => ()
                }
              }
              self.history_value.set(ch.id, saved)
            }
            _ => ()
          }
        }
      None => ()
    }
  }

  // Exit each state in exit order
  for sid in states_to_exit {
    match self.state_map.get(sid) {
      Some(st) => {
        self.execute_actions(st.onexit)
        self.cancel_invokes_for_state(sid)
      }
      None => ()
    }
    remove_string(self.configuration, sid)
  }
  states_to_exit
}

///|
fn Interpreter::compute_exit_set(
  self : Interpreter,
  transitions : Array[Transition],
) -> Array[String] {
  let out : Array[String] = []
  for tr in transitions {
    if !tr.targets.is_empty() {
      let domain = self.get_transition_domain(tr)
      for sid in self.configuration {
        let should_exit = match domain {
          None => true // root <scxml> domain exits all active states
          Some(dom_id) => self.is_descendant_id(sid, dom_id)
        }
        if should_exit && !out.contains(sid) {
          out.push(sid)
        }
      }
    }
  }
  out
}

///|
fn Interpreter::get_transition_domain(
  self : Interpreter,
  tr : Transition,
) -> String? {
  let tstates = self.get_effective_target_states(tr)
  if tstates.is_empty() {
    return Some(tr.source)
  }
  if tr.trans_type == Internal {
    match self.state_map.get(tr.source) {
      Some(src) if src.kind == Compound => {
        let mut all_desc = true
        for tid in tstates {
          if !self.is_descendant_id(tid, tr.source) {
            all_desc = false
            break
          }
        }
        if all_desc {
          return Some(tr.source)
        }
      }
      _ => ()
    }
  }
  let combined : Array[String] = [tr.source]
  for tid in tstates {
    combined.push(tid)
  }
  self.find_lcca(combined)
}

///|
fn Interpreter::find_lcca(
  self : Interpreter,
  state_ids : Array[String],
) -> String? {
  if state_ids.is_empty() {
    return None
  }
  let first = state_ids[0]
  let ancs = self.proper_ancestors(first, None)
  for anc in ancs {
    match self.state_map.get(anc) {
      Some(st) if st.kind == Compound => {
        let mut all_desc = true
        for i = 1; i < state_ids.length(); i = i + 1 {
          if !self.is_descendant_id(state_ids[i], anc) {
            all_desc = false
            break
          }
        }
        if all_desc {
          return Some(anc)
        }
      }
      _ => ()
    }
  }
  None // <scxml> root
}

///|
fn Interpreter::get_effective_target_states(
  self : Interpreter,
  tr : Transition,
) -> Array[String] {
  let out : Array[String] = []
  for tid in tr.targets {
    self.collect_effective_targets(tid, out)
  }
  out
}

///|
fn Interpreter::collect_effective_targets(
  self : Interpreter,
  state_id : String,
  out : Array[String],
) -> Unit {
  match self.state_map.get(state_id) {
    Some(st) =>
      match st.kind {
        History(_) =>
          match self.history_value.get(state_id) {
            Some(saved) if !saved.is_empty() =>
              for s in saved {
                if !out.contains(s) {
                  out.push(s)
                }
              }
            _ =>
              match st.history_default {
                Some(def_tr) =>
                  for dt in def_tr.targets {
                    self.collect_effective_targets(dt, out)
                  }
                None =>
                  // Default to parent's initial state if history has no explicit default transition
                  match st.parent_id {
                    Some(pid) =>
                      match self.state_map.get(pid) {
                        Some(par) =>
                          for init_t in self.get_initial_targets(par) {
                            self.collect_effective_targets(init_t, out)
                          }
                        None => ()
                      }
                    None => ()
                  }
              }
          }
        _ => if !out.contains(state_id) { out.push(state_id) }
      }
    None => ()
  }
}

///|
fn Interpreter::enter_states(
  self : Interpreter,
  enabled : Array[Transition],
  _trigger : String?,
) -> Array[String] {
  let states_to_enter : Array[String] = []
  let states_for_default_entry : Array[String] = []
  let default_history_content : Map[String, Array[Executable]] = Map([])

  self.compute_entry_set(
    enabled, states_to_enter, states_for_default_entry, default_history_content,
  )
  self.sort_entry_order(states_to_enter)

  for sid in states_to_enter {
    if !self.configuration.contains(sid) {
      self.configuration.push(sid)
    }
    if !self.states_to_invoke.contains(sid) {
      self.states_to_invoke.push(sid)
    }
    match self.state_map.get(sid) {
      Some(st) => {
        // Late binding: initialize state datamodel on first entry
        if self.doc.binding == LateBinding &&
          !st.datamodel.is_empty() &&
          self.initialized_states.get(sid) is None {
          self.init_data_decls(st.datamodel)
          self.initialized_states.set(sid, true)
        }
        self.execute_actions(st.onentry)
        if states_for_default_entry.contains(sid) {
          match st.initial_transition {
            Some(itr) => self.execute_actions(itr.actions)
            None => ()
          }
        }
        match default_history_content.get(sid) {
          Some(acts) => self.execute_actions(acts)
          None => ()
        }
        // Check final state completion!
        if st.kind == Final {
          match st.parent_id {
            None => self.running = false
            Some(pid) => {
              let done_data = match st.donedata {
                Some(dd) => self.eval_donedata(dd)
                None => DUndefined
              }
              self.internal_queue.push(
                Event::platform("done.state.\{pid}", data=done_data),
              )
              match self.state_map.get(pid) {
                Some(par) =>
                  match par.parent_id {
                    Some(gpid) =>
                      match self.state_map.get(gpid) {
                        Some(gp) if gp.kind == Parallel =>
                          if self.is_in_final_state(gpid) {
                            self.internal_queue.push(
                              Event::platform("done.state.\{gpid}"),
                            )
                          }
                        _ => ()
                      }
                    None => ()
                  }
                None => ()
              }
            }
          }
        }
      }
      None => ()
    }
  }
  self.sort_entry_order(self.configuration)
  states_to_enter
}

///|
fn Interpreter::compute_entry_set(
  self : Interpreter,
  transitions : Array[Transition],
  states_to_enter : Array[String],
  states_for_default_entry : Array[String],
  default_history_content : Map[String, Array[Executable]],
) -> Unit {
  for tr in transitions {
    for tid in tr.targets {
      self.add_descendant_states_to_enter(
        tid, states_to_enter, states_for_default_entry, default_history_content,
      )
    }
    let ancestor = self.get_transition_domain(tr)
    for s in self.get_effective_target_states(tr) {
      self.add_ancestor_states_to_enter(
        s, ancestor, states_to_enter, states_for_default_entry, default_history_content,
      )
    }
  }
}

///|
fn Interpreter::add_descendant_states_to_enter(
  self : Interpreter,
  state_id : String,
  states_to_enter : Array[String],
  states_for_default_entry : Array[String],
  default_history_content : Map[String, Array[Executable]],
) -> Unit {
  match self.state_map.get(state_id) {
    None => ()
    Some(st) =>
      match st.kind {
        History(_) =>
          match self.history_value.get(state_id) {
            Some(saved) if !saved.is_empty() => {
              for s in saved {
                self.add_descendant_states_to_enter(
                  s, states_to_enter, states_for_default_entry, default_history_content,
                )
              }
              for s in saved {
                self.add_ancestor_states_to_enter(
                  s,
                  st.parent_id,
                  states_to_enter,
                  states_for_default_entry,
                  default_history_content,
                )
              }
            }
            _ =>
              match st.history_default {
                Some(def_tr) => {
                  match st.parent_id {
                    Some(pid) =>
                      default_history_content.set(pid, def_tr.actions)
                    None => ()
                  }
                  for s in def_tr.targets {
                    self.add_descendant_states_to_enter(
                      s, states_to_enter, states_for_default_entry, default_history_content,
                    )
                  }
                  for s in def_tr.targets {
                    self.add_ancestor_states_to_enter(
                      s,
                      st.parent_id,
                      states_to_enter,
                      states_for_default_entry,
                      default_history_content,
                    )
                  }
                }
                None =>
                  match st.parent_id {
                    Some(pid) =>
                      match self.state_map.get(pid) {
                        Some(par) =>
                          for init_t in self.get_initial_targets(par) {
                            self.add_descendant_states_to_enter(
                              init_t, states_to_enter, states_for_default_entry,
                              default_history_content,
                            )
                          }
                        None => ()
                      }
                    None => ()
                  }
              }
          }
        Compound => {
          if !states_to_enter.contains(state_id) {
            states_to_enter.push(state_id)
          }
          if !states_for_default_entry.contains(state_id) {
            states_for_default_entry.push(state_id)
          }
          let init_targets = self.get_initial_targets(st)
          for s in init_targets {
            self.add_descendant_states_to_enter(
              s, states_to_enter, states_for_default_entry, default_history_content,
            )
          }
          for s in init_targets {
            self.add_ancestor_states_to_enter(
              s,
              Some(state_id),
              states_to_enter,
              states_for_default_entry,
              default_history_content,
            )
          }
        }
        Parallel => {
          if !states_to_enter.contains(state_id) {
            states_to_enter.push(state_id)
          }
          for ch in st.children {
            match ch.kind {
              History(_) => ()
              _ => {
                let mut already_has_desc = false
                for ste in states_to_enter {
                  if ste == ch.id || self.is_descendant_id(ste, ch.id) {
                    already_has_desc = true
                    break
                  }
                }
                if !already_has_desc {
                  self.add_descendant_states_to_enter(
                    ch.id,
                    states_to_enter,
                    states_for_default_entry,
                    default_history_content,
                  )
                }
              }
            }
          }
        }
        Atomic | Final =>
          if !states_to_enter.contains(state_id) {
            states_to_enter.push(state_id)
          }
      }
  }
}

///|
fn Interpreter::add_ancestor_states_to_enter(
  self : Interpreter,
  state_id : String,
  ancestor : String?,
  states_to_enter : Array[String],
  states_for_default_entry : Array[String],
  default_history_content : Map[String, Array[Executable]],
) -> Unit {
  for anc in self.proper_ancestors(state_id, ancestor) {
    if !states_to_enter.contains(anc) {
      states_to_enter.push(anc)
    }
    match self.state_map.get(anc) {
      Some(ast) if ast.kind == Parallel =>
        for ch in ast.children {
          match ch.kind {
            History(_) => ()
            _ => {
              let mut already = false
              for ste in states_to_enter {
                if ste == ch.id || self.is_descendant_id(ste, ch.id) {
                  already = true
                  break
                }
              }
              if !already {
                self.add_descendant_states_to_enter(
                  ch.id,
                  states_to_enter,
                  states_for_default_entry,
                  default_history_content,
                )
              }
            }
          }
        }
      _ => ()
    }
  }
}

///|
fn Interpreter::get_initial_targets(
  _self : Interpreter,
  st : StateNode,
) -> Array[String] {
  if !st.initial_attr.is_empty() {
    return st.initial_attr.copy()
  }
  match st.initial_transition {
    Some(itr) => return itr.targets.copy()
    None => ()
  }
  for ch in st.children {
    match ch.kind {
      History(_) => ()
      _ => return [ch.id]
    }
  }
  []
}

///|
fn Interpreter::is_in_final_state(
  self : Interpreter,
  state_id : String,
) -> Bool {
  match self.state_map.get(state_id) {
    None => false
    Some(st) =>
      match st.kind {
        Compound => {
          for ch in st.children {
            if ch.kind == Final && self.is_in(ch.id) {
              return true
            }
          }
          false
        }
        Parallel => {
          let mut any_child = false
          for ch in st.children {
            match ch.kind {
              History(_) => ()
              _ => {
                any_child = true
                if !self.is_in_final_state(ch.id) {
                  return false
                }
              }
            }
          }
          any_child
        }
        _ => false
      }
  }
}

///|
fn Interpreter::first_non_history_top_state(self : Interpreter) -> StateNode? {
  for s in self.doc.states {
    match s.kind {
      History(_) => ()
      _ => return Some(s)
    }
  }
  None
}

///|
fn Interpreter::self_and_ancestors(
  self : Interpreter,
  state_id : String,
) -> Array[String] {
  let out : Array[String] = [state_id]
  for a in self.proper_ancestors(state_id, None) {
    out.push(a)
  }
  out
}

///|
fn Interpreter::proper_ancestors(
  self : Interpreter,
  state_id : String,
  stop_at : String?,
) -> Array[String] {
  let out : Array[String] = []
  let mut cur = state_id
  while true {
    match self.state_map.get(cur) {
      Some(st) =>
        match st.parent_id {
          Some(pid) => {
            if stop_at == Some(pid) {
              break
            }
            out.push(pid)
            cur = pid
          }
          None => break
        }
      None => break
    }
  }
  out
}

///|
fn Interpreter::is_descendant_id(
  self : Interpreter,
  state_id : String,
  ancestor_id : String,
) -> Bool {
  self.proper_ancestors(state_id, None).contains(ancestor_id)
}

///|
fn Interpreter::doc_order_of(self : Interpreter, state_id : String) -> Int32 {
  match self.state_map.get(state_id) {
    Some(st) => st.doc_order
    None => 0
  }
}

///|
fn Interpreter::sort_entry_order(
  self : Interpreter,
  ids : Array[String],
) -> Unit {
  ids.sort_by(fn(a, b) { self.doc_order_of(a) - self.doc_order_of(b) })
}

///|
fn Interpreter::sort_exit_order(
  self : Interpreter,
  ids : Array[String],
) -> Unit {
  ids.sort_by(fn(a, b) { self.doc_order_of(b) - self.doc_order_of(a) })
}

///|
fn Interpreter::eval_dm_expr(
  self : Interpreter,
  src : String,
) -> DmValue raise ScxmlError {
  eval_expr(src, self.env, fn(id) { self.is_in(id) })
}

///|
fn Interpreter::eval_condition(self : Interpreter, cond : String?) -> Bool {
  match cond {
    None => true
    Some(c) => {
      let res : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(c)) catch {
        e => Err(e)
      }
      match res {
        Ok(v) => v.is_truthy()
        Err(e) => {
          self.raise_execution_error(e.to_string())
          false
        }
      }
    }
  }
}

///|
fn Interpreter::run_script(self : Interpreter, code : String) -> Unit {
  // W3C SCXML 1.0 §B.1: Null Data Model does not execute <script>
  if self.doc.datamodel_kind == NullDatamodel {
    return
  }
  let res : Result[Unit, ScxmlError] = Ok(
    exec_script(code, self.env, fn(id) { self.is_in(id) }),
  ) catch {
    e => Err(e)
  }
  match res {
    Ok(_) => ()
    Err(e) => self.raise_execution_error(e.to_string())
  }
}

///|
fn Interpreter::do_assign_location(
  self : Interpreter,
  location : String,
  val : DmValue,
) -> Unit {
  // W3C SCXML 1.0 §B.1: Null Data Model does not support <assign>
  if self.doc.datamodel_kind == NullDatamodel {
    self.raise_execution_error("Null data model does not support <assign>")
    return
  }
  let res : Result[Unit, ScxmlError] = Ok(
    assign_location(location, val, self.env, fn(id) { self.is_in(id) }),
  ) catch {
    e => Err(e)
  }
  match res {
    Ok(_) => ()
    Err(e) => self.raise_execution_error(e.to_string())
  }
}

///|
fn Interpreter::raise_execution_error(
  self : Interpreter,
  msg : String,
  sendid~ : String? = None,
) -> Unit {
  self.error_counter += 1
  let ev = Event::platform("error.execution", data=DString(msg))
  self.internal_queue.push({ ..ev, sendid, })
}

///|
fn Interpreter::raise_comm_error(
  self : Interpreter,
  msg : String,
  sendid~ : String? = None,
) -> Unit {
  self.error_counter += 1
  let ev = Event::platform("error.communication", data=DString(msg))
  self.internal_queue.push({ ..ev, sendid, })
}

///|
fn Interpreter::eval_param(self : Interpreter, p : Param) -> DmValue? {
  match p.expr {
    Some(e) => {
      let res : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(e)) catch {
        er => Err(er)
      }
      match res {
        Ok(v) => Some(v)
        Err(er) => {
          self.raise_execution_error(er.to_string())
          None
        }
      }
    }
    None =>
      match p.location {
        Some(loc) => {
          let res : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(loc)) catch {
            er => Err(er)
          }
          match res {
            Ok(v) => Some(v)
            Err(er) => {
              self.raise_execution_error(er.to_string())
              None
            }
          }
        }
        None => None
      }
  }
}

///|
fn normalize_scxml_space(s : String) -> String {
  let buf = StringBuilder()
  let mut in_space = false
  let mut started = false
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i]
    let is_ws = c == ' ' || c == '\t' || c == '\n' || c == '\r'
    if is_ws {
      if started {
        in_space = true
      }
    } else {
      if in_space {
        buf.write_char(' ')
        in_space = false
      }
      started = true
      buf.write_char(c.unsafe_to_char())
    }
  }
  buf.to_string()
}

///|
fn xml_element_to_dom_value(el : XmlElement) -> DmValue {
  let obj : Map[String, DmValue] = Map([])
  obj.set("__xml_tag__", DString(el.local_name()))
  obj.set("__xml_raw__", DString(el.to_xml_string()))
  obj.set("tagName", DString(el.local_name()))
  let attrs : Map[String, DmValue] = Map([])
  for a in el.attrs {
    attrs.set(a.name, DString(a.value))
  }
  obj.set("__xml_attrs__", DObject(attrs))
  let children : Array[DmValue] = []
  for ch in el.child_elements() {
    children.push(xml_element_to_dom_value(ch))
  }
  obj.set("__xml_children__", DArray(children))
  obj.set("childNodes", DArray(children))
  obj.set("textContent", DString(el.text_content()))
  DObject(obj)
}

///|
fn Interpreter::eval_content_spec(
  self : Interpreter,
  c : ContentSpec,
) -> DmValue {
  match c {
    ExprContent(e) => {
      let res : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(e)) catch {
        er => Err(er)
      }
      match res {
        Ok(v) => v
        Err(er) => {
          self.raise_execution_error(er.to_string())
          DUndefined
        }
      }
    }
    TextContent(s) => {
      // If text looks like JSON literal (number/bool/array/object), parse it; else W3C space-normalized string
      let jres : Result[Json, Error] = Ok(@json.parse(s)) catch {
        er => Err(er)
      }
      match jres {
        Ok(j) => DmValue::from_json(j)
        Err(_) => DString(normalize_scxml_space(s))
      }
    }
    XmlContent(el) => xml_element_to_dom_value(el)
  }
}

///|
fn Interpreter::eval_donedata(self : Interpreter, dd : DoneData) -> DmValue {
  let err_before = self.error_counter
  match dd.content {
    Some(c) => {
      let v = self.eval_content_spec(c)
      if self.error_counter != err_before {
        DUndefined
      } else {
        v
      }
    }
    None =>
      if !dd.params.is_empty() {
        let obj : Map[String, DmValue] = Map([])
        for p in dd.params {
          match self.eval_param(p) {
            Some(v) => obj.set(p.name, v)
            None => return DUndefined
          }
        }
        DObject(obj)
      } else {
        DUndefined
      }
  }
}

///|
fn is_valid_ecma_var_name(raw : String) -> Bool {
  let s = raw.trim().to_owned()
  if s.is_empty() {
    return false
  }
  let c0 = s[0]
  let ok0 = (c0 >= 'a' && c0 <= 'z') ||
    (c0 >= 'A' && c0 <= 'Z') ||
    c0 == '_' ||
    c0 == '$'
  if !ok0 {
    return false
  }
  for i = 1; i < s.length(); i = i + 1 {
    let c = s[i]
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_' ||
      c == '$'
    if !ok {
      return false
    }
  }
  match s {
    "break"
    | "case"
    | "catch"
    | "class"
    | "const"
    | "continue"
    | "debugger"
    | "default"
    | "delete"
    | "do"
    | "else"
    | "export"
    | "extends"
    | "false"
    | "finally"
    | "for"
    | "function"
    | "if"
    | "import"
    | "in"
    | "instanceof"
    | "new"
    | "null"
    | "return"
    | "super"
    | "switch"
    | "this"
    | "throw"
    | "true"
    | "try"
    | "typeof"
    | "var"
    | "void"
    | "while"
    | "with" => false
    _ => true
  }
}

///|
fn Interpreter::execute_actions(
  self : Interpreter,
  actions : Array[Executable],
) -> Unit {
  for act in actions {
    match act {
      Block(body~) => {
        // W3C SCXML 1.0 §3.8 & §3.9: each <onentry>/<onexit> is an independent block
        self.execute_actions(body)
        continue
      }
      _ => ()
    }
    let err_before = self.error_counter
    match act {
      Raise(event~) => self.internal_queue.push(Event::internal(event))
      Log(label~, expr~) => {
        let msg = match expr {
          Some(e) => {
            let res : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(e)) catch {
              er => Err(er)
            }
            match res {
              Ok(v) => v.to_js_string()
              Err(er) => {
                self.raise_execution_error(er.to_string())
                ""
              }
            }
          }
          None => ""
        }
        if self.error_counter == err_before {
          self.logs.push({ label, message: msg, })
        }
      }
      Assign(location~, expr~, content~) => {
        let val_opt : DmValue? = match expr {
          Some(e) => {
            let res : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(e)) catch {
              er => Err(er)
            }
            match res {
              Ok(v) => Some(v)
              Err(er) => {
                self.raise_execution_error(er.to_string())
                None
              }
            }
          }
          None =>
            match content {
              Some(c) => Some(self.eval_content_spec(c))
              None => Some(DUndefined)
            }
        }
        match val_opt {
          Some(v) =>
            if self.error_counter == err_before {
              self.do_assign_location(location, v)
            }
          None => ()
        }
      }
      If(branches~, else_body~) => {
        let mut matched = false
        for br in branches {
          let (cond_str, body) = br
          let cond_err_before = self.error_counter
          let c = self.eval_condition(Some(cond_str))
          if self.error_counter != cond_err_before {
            return
          }
          if c {
            self.execute_actions(body)
            matched = true
            break
          }
        }
        if !matched && self.error_counter == err_before {
          self.execute_actions(else_body)
        }
      }
      ForEach(array_expr~, item~, index~, body~) => {
        let index_bad = match index {
          Some(ix) => is_system_var(ix) || !is_valid_ecma_var_name(ix)
          None => false
        }
        if is_system_var(item) || !is_valid_ecma_var_name(item) || index_bad {
          self.raise_execution_error(
            "invalid foreach item/index identifier '\{item}'",
          )
          return
        }
        let arr_res : Result[DmValue, ScxmlError] = Ok(
          self.eval_dm_expr(array_expr),
        ) catch {
          er => Err(er)
        }
        match arr_res {
          Err(er) => {
            self.raise_execution_error(er.to_string())
            return
          }
          Ok(DArray(elems)) => {
            let shallow_copy = elems.copy()
            for i = 0; i < shallow_copy.length(); i = i + 1 {
              self.env.declare_var(item, shallow_copy[i])
              match index {
                Some(ix) => self.env.declare_var(ix, DNumber(i.to_double()))
                None => ()
              }
              let iter_err = self.error_counter
              self.execute_actions(body)
              if self.error_counter != iter_err {
                return
              }
            }
          }
          Ok(_) => {
            self.raise_execution_error("foreach target is not an array")
            return
          }
        }
      }
      Script(code~) => self.run_script(code)
      Block(_) => ()
      Cancel(sendid~, sendidexpr~) => {
        let sid_opt : String? = match sendid {
          Some(s) => Some(s)
          None =>
            match sendidexpr {
              Some(e) => {
                let res : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(e)) catch {
                  er => Err(er)
                }
                match res {
                  Ok(v) => Some(v.to_js_string())
                  Err(er) => {
                    self.raise_execution_error(er.to_string())
                    None
                  }
                }
              }
              None => None
            }
        }
        match sid_opt {
          Some(sid) => {
            let kept : Array[DelayedSend] = []
            for ds in self.delayed_sends {
              if ds.id != sid {
                kept.push(ds)
              }
            }
            self.delayed_sends.clear()
            for ds in kept {
              self.delayed_sends.push(ds)
            }
          }
          None => ()
        }
      }
      Send(
        event~,
        eventexpr~,
        target~,
        targetexpr~,
        send_type~,
        typeexpr~,
        id~,
        idlocation~,
        delay~,
        delayexpr~,
        namelist~,
        params~,
        content~,
      ) =>
        self.exec_send(
          event, eventexpr, target, targetexpr, send_type, typeexpr, id, idlocation,
          delay, delayexpr, namelist, params, content,
        )
    }
    // W3C SCXML 1.0 §4.9: abort remaining actions in this executable block upon error
    if self.error_counter != err_before {
      return
    }
  }
}

///|
fn Interpreter::exec_send(
  self : Interpreter,
  event : String?,
  eventexpr : String?,
  target : String?,
  targetexpr : String?,
  send_type : String?,
  typeexpr : String?,
  id : String?,
  idlocation : String?,
  delay : String?,
  delayexpr : String?,
  namelist : Array[String],
  params : Array[Param],
  content : ContentSpec?,
) -> Unit {
  // 1. Validate send type
  let eff_type : String = match typeexpr {
    Some(te) => {
      let r : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(te)) catch {
        e => Err(e)
      }
      match r {
        Ok(v) => v.to_js_string()
        Err(e) => {
          self.raise_execution_error(e.to_string())
          return
        }
      }
    }
    None =>
      match send_type {
        Some(t) => t
        None => "http://www.w3.org/TR/scxml/#SCXMLEventProcessor"
      }
  }
  if eff_type != "scxml" &&
    eff_type != "http://www.w3.org/TR/scxml/#SCXMLEventProcessor" {
    self.raise_execution_error("unsupported <send> type '\{eff_type}'")
    return
  }

  // 2. Evaluate event name
  let ev_name : String = match event {
    Some(n) => n
    None =>
      match eventexpr {
        Some(ee) => {
          let r : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(ee)) catch {
            e => Err(e)
          }
          match r {
            Ok(v) => v.to_js_string()
            Err(e) => {
              self.raise_execution_error(e.to_string())
              return
            }
          }
        }
        None => ""
      }
  }

  // 3. Evaluate target
  let eff_target : String? = match target {
    Some(t) => Some(t)
    None =>
      match targetexpr {
        Some(te) => {
          let r : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(te)) catch {
            e => Err(e)
          }
          match r {
            Ok(v) => Some(v.to_js_string())
            Err(e) => {
              self.raise_execution_error(e.to_string())
              return
            }
          }
        }
        None => None
      }
  }

  // 4. Evaluate sendid / idlocation
  let send_id : String = match id {
    Some(s) => s
    None => {
      let gen = self.gen_id("send")
      match idlocation {
        Some(loc) => self.do_assign_location(loc, DString(gen))
        None => ()
      }
      gen
    }
  }

  // 5. Evaluate delay
  let delay_ms : Int64 = match delay {
    Some(d) =>
      match parse_delay_ms(d) {
        Some(ms) => ms
        None => {
          self.raise_execution_error("invalid send delay '\{d}'")
          return
        }
      }
    None =>
      match delayexpr {
        Some(de) => {
          let r : Result[DmValue, ScxmlError] = Ok(self.eval_dm_expr(de)) catch {
            e => Err(e)
          }
          match r {
            Ok(v) =>
              match parse_delay_ms(v.to_js_string()) {
                Some(ms) => ms
                None => {
                  self.raise_execution_error(
                    "invalid send delayexpr '\{v.to_js_string()}'",
                  )
                  return
                }
              }
            Err(e) => {
              self.raise_execution_error(e.to_string())
              return
            }
          }
        }
        None => 0L
      }
  }

  // 6. Build event data payload from content OR namelist + params
  let ev_data : DmValue = match content {
    Some(c) => self.eval_content_spec(c)
    None =>
      if !namelist.is_empty() || !params.is_empty() {
        let obj : Map[String, DmValue] = Map([])
        for n in namelist {
          match self.env.get(n) {
            Some(v) => obj.set(n, v.clone_val())
            None => {
              self.raise_execution_error("namelist variable '\{n}' not found")
              return
            }
          }
        }
        for p in params {
          match self.eval_param(p) {
            Some(v) => obj.set(p.name, v.clone_val())
            None => return
          }
        }
        DObject(obj)
      } else {
        DUndefined
      }
  }

  let ev_type = if eff_target == Some("#_internal") {
    "internal"
  } else {
    "external"
  }
  let out_ev : Event = {
    name: ev_name,
    event_type: ev_type,
    sendid: if id is Some(_) || idlocation is Some(_) {
      Some(send_id)
    } else {
      None
    },
    origin: Some("#_scxml_\{self.session_id}"),
    origintype: Some("http://www.w3.org/TR/scxml/#SCXMLEventProcessor"),
    invokeid: None,
    data: ev_data,
  }

  if delay_ms > 0L {
    self.delayed_sends.push({
      id: send_id,
      fire_at_ms: self.now_ms + delay_ms,
      event: out_ev,
      target: eff_target,
    })
  } else {
    self.deliver_send_event(eff_target, out_ev)
  }
}

///|
fn Interpreter::deliver_send_event(
  self : Interpreter,
  target : String?,
  ev : Event,
) -> Unit {
  match target {
    None => self.external_queue.push(ev)
    Some("#_internal") =>
      self.internal_queue.push({ ..ev, event_type: "internal", })
    Some("#_parent") => self.parent_outbox.push(ev)
    Some(t) =>
      if t == "#_scxml_\{self.session_id}" {
        self.external_queue.push(ev)
      } else if t.has_prefix("#_") {
        let child_id = t.clamped_view(start=2).to_owned()
        match self.invoked_children.get(child_id) {
          Some(child) => {
            child.send_event(ev)
            self.collect_child_output(child_id, child)
          }
          None =>
            self.raise_comm_error(
              "unknown send target '\{t}'",
              sendid=ev.sendid,
            )
        }
      } else {
        // W3C SCXML 1.0 §6.2.2: syntactically invalid SCXML Event I/O target raises error.execution
        self.raise_execution_error(
          "invalid SCXML send target '\{t}'",
          sendid=ev.sendid,
        )
      }
  }
}

///|
/// Parse a CSS2 / SCXML duration string (`"500ms"`, `"1.5s"`, `"2m"`) into milliseconds.
pub fn parse_delay_ms(raw : String) -> Int64? {
  let s = raw.trim().to_owned()
  if s.is_empty() {
    return None
  }
  let (num_part, scale) : (String, Double) = if s.has_suffix("ms") {
    (s.clamped_view(start=0, end=s.length() - 2).to_owned(), 1.0)
  } else if s.has_suffix("s") {
    (s.clamped_view(start=0, end=s.length() - 1).to_owned(), 1000.0)
  } else if s.has_suffix("m") {
    (s.clamped_view(start=0, end=s.length() - 1).to_owned(), 60000.0)
  } else {
    return None
  }
  let res : Result[Double, Error] = Ok(
    @string.parse_double(num_part.trim().to_owned()),
  ) catch {
    e => Err(e)
  }
  match res {
    Ok(v) if v >= 0.0 => Some((v * scale).to_int64())
    _ => None
  }
}

///|
fn contains_transition(arr : Array[Transition], tid : Int32) -> Bool {
  for t in arr {
    if t.id == tid {
      return true
    }
  }
  false
}

///|
fn has_intersection(a : Array[String], b : Array[String]) -> Bool {
  for x in a {
    if b.contains(x) {
      return true
    }
  }
  false
}

///|
fn remove_string(arr : Array[String], target : String) -> Unit {
  let mut idx = -1
  for i = 0; i < arr.length(); i = i + 1 {
    if arr[i] == target {
      idx = i
      break
    }
  }
  if idx >= 0 {
    ignore(arr.remove(idx))
  }
}
