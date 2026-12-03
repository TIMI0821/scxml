///|
/// Production JSON Snapshot Persistence, Crash-Recovery Restoration, and
/// Structured Microstep Trace Export for MoonSCXML (`TIMI0821/scxml`).
///
/// Enables persisting any running hierarchical/parallel/history/timer SCXML
/// interpreter to JSON (DB, KV store, localStorage, checkpoint log) and
/// deterministically restoring it in another process or WebAssembly isolate
/// with full W3C Appendix D legal-configuration verification.

///|
fn snap_str_arr(items : Array[String]) -> Json {
  let out : Array[Json] = []
  for s in items {
    out.push(Json::string(s))
  }
  Json::array(out)
}

///|
fn snap_int_arr(items : Array[Int32]) -> Json {
  let out : Array[Json] = []
  for n in items {
    out.push(Json::number(n.to_double(), repr="\{n}"))
  }
  Json::array(out)
}

///|
fn event_to_snap_json(ev : Event) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("name", Json::string(ev.name))
  m.set("event_type", Json::string(ev.event_type))
  match ev.sendid {
    Some(s) => m.set("sendid", Json::string(s))
    None => ()
  }
  match ev.origin {
    Some(s) => m.set("origin", Json::string(s))
    None => ()
  }
  match ev.origintype {
    Some(s) => m.set("origintype", Json::string(s))
    None => ()
  }
  match ev.invokeid {
    Some(s) => m.set("invokeid", Json::string(s))
    None => ()
  }
  if !(ev.data is DUndefined) {
    m.set("data", ev.data.to_json())
  }
  Json::object(m)
}

///|
fn event_from_snap_json(j : Json) -> Event raise ScxmlError {
  match j {
    Object(m) => {
      let name = match m.get("name") {
        Some(String(s)) => s
        _ =>
          raise ScxmlError::new(
            RuntimeError,
            "snapshot delayed event missing 'name'",
          )
      }
      let event_type = match m.get("event_type") {
        Some(String(s)) => s
        _ => "external"
      }
      let sendid = match m.get("sendid") {
        Some(String(s)) => Some(s)
        _ => None
      }
      let origin = match m.get("origin") {
        Some(String(s)) => Some(s)
        _ => None
      }
      let origintype = match m.get("origintype") {
        Some(String(s)) => Some(s)
        _ => None
      }
      let invokeid = match m.get("invokeid") {
        Some(String(s)) => Some(s)
        _ => None
      }
      let data = match m.get("data") {
        Some(dj) => DmValue::from_json(dj)
        None => DUndefined
      }
      { name, event_type, sendid, origin, origintype, invokeid, data, }
    }
    _ => raise ScxmlError::new(RuntimeError, "snapshot event must be an object")
  }
}

///|
/// Serialize the complete live state of an `Interpreter` (configuration,
/// shallow/deep history memory, datamodel variables, pending virtual-clock
/// timers, clock timestamp, and running status) to a versioned JSON value.
pub fn Interpreter::export_snapshot(self : Interpreter) -> Json {
  let root : Map[String, Json] = Map([])
  root.set("version", Json::number(1.0, repr="1"))
  root.set("session_id", Json::string(self.session_id))
  root.set("running", Json::boolean(self.running))
  root.set(
    "now_ms",
    Json::number(self.now_ms.to_double(), repr="\{self.now_ms}"),
  )
  root.set(
    "step_count",
    Json::number(self.step_count.to_double(), repr="\{self.step_count}"),
  )
  root.set(
    "next_gen_id",
    Json::number(self.next_gen_id.to_double(), repr="\{self.next_gen_id}"),
  )
  root.set("configuration", snap_str_arr(self.configuration))

  // History memory
  let hist : Map[String, Json] = Map([])
  for hid, saved in self.history_value {
    hist.set(hid, snap_str_arr(saved))
  }
  root.set("history", Json::object(hist))

  // Initialized states (for late binding)
  let init_ids : Array[String] = []
  for sid, flag in self.initialized_states {
    if flag {
      init_ids.push(sid)
    }
  }
  root.set("initialized_states", snap_str_arr(init_ids))

  // Datamodel variables (preserve declared undefined variables explicitly)
  let vars_obj : Map[String, Json] = Map([])
  let undef_vars : Array[String] = []
  for k, v in self.env.vars {
    if v is DUndefined {
      undef_vars.push(k)
    } else {
      vars_obj.set(k, v.to_json())
    }
  }
  root.set("vars", Json::object(vars_obj))
  root.set("undefined_vars", snap_str_arr(undef_vars))

  // Pending delayed sends (virtual clock timers)
  let timers : Array[Json] = []
  for ds in self.delayed_sends {
    let tm : Map[String, Json] = Map([])
    tm.set("id", Json::string(ds.id))
    tm.set(
      "fire_at_ms",
      Json::number(ds.fire_at_ms.to_double(), repr="\{ds.fire_at_ms}"),
    )
    tm.set("event", event_to_snap_json(ds.event))
    match ds.target {
      Some(t) => tm.set("target", Json::string(t))
      None => ()
    }
    timers.push(Json::object(tm))
  }
  root.set("delayed_sends", Json::array(timers))
  Json::object(root)
}

///|
/// Serialize the live interpreter snapshot as a JSON string.
pub fn Interpreter::export_snapshot_string(
  self : Interpreter,
  indent~ : Int32 = 2,
) -> String {
  if indent <= 0 {
    self.export_snapshot().stringify()
  } else {
    self.export_snapshot().stringify(indent~)
  }
}

///|
/// Restore an `Interpreter` from a previously exported JSON snapshot.
/// Validates snapshot schema version, verifies every restored state ID exists
/// in `doc`, and verifies W3C Appendix D legal-configuration invariants before
/// returning the live resumable interpreter.
pub fn Interpreter::restore_snapshot(
  doc : ScxmlDoc,
  snapshot : Json,
  record_trace~ : Bool = true,
  max_microsteps~ : Int32 = 2000,
  resolver~ : ((String) -> String?)? = None,
) -> Interpreter raise ScxmlError {
  let root = match snapshot {
    Object(m) => m
    _ =>
      raise ScxmlError::new(
        RuntimeError,
        "SCXML snapshot root must be a JSON object",
      )
  }
  let version = match root.get("version") {
    Some(Number(v, ..)) => v.to_int()
    _ => raise ScxmlError::new(RuntimeError, "SCXML snapshot missing 'version'")
  }
  if version != 1 {
    raise ScxmlError::new(
      RuntimeError,
      "unsupported SCXML snapshot version \{version} (expected 1)",
    )
  }
  let session_id = match root.get("session_id") {
    Some(String(s)) => s
    _ => "scxml-restored-1"
  }
  let interp = Interpreter::new(
    doc,
    session_id~,
    record_trace~,
    max_microsteps~,
    resolver~,
  )
  interp.init_system_vars()

  interp.running = match root.get("running") {
    Some(True) => true
    Some(False) => false
    _ => true
  }
  interp.now_ms = match root.get("now_ms") {
    Some(Number(n, ..)) => n.to_int64()
    _ => 0L
  }
  interp.step_count = match root.get("step_count") {
    Some(Number(n, ..)) => n.to_int()
    _ => 0
  }
  interp.next_gen_id = match root.get("next_gen_id") {
    Some(Number(n, ..)) => n.to_int()
    _ => 1
  }

  // Restore configuration and validate against `doc` + Appendix D invariants
  match root.get("configuration") {
    Some(Array(items)) =>
      for it in items {
        match it {
          String(sid) => {
            if interp.state_map.get(sid) is None {
              raise ScxmlError::new(
                RuntimeError,
                "snapshot references unknown state id '\{sid}'",
              )
            }
            if !interp.configuration.contains(sid) {
              interp.configuration.push(sid)
            }
          }
          _ =>
            raise ScxmlError::new(
              RuntimeError,
              "snapshot configuration entries must be strings",
            )
        }
      }
    _ =>
      raise ScxmlError::new(
        RuntimeError,
        "SCXML snapshot missing 'configuration' array",
      )
  }
  interp.sort_entry_order(interp.configuration)
  let legal_errs = verify_legal_configuration(doc, interp.configuration)
  if !legal_errs.is_empty() {
    raise ScxmlError::new(
      RuntimeError,
      "snapshot configuration violates Appendix D invariants: \{legal_errs[0]}",
    )
  }

  // Restore history memory
  match root.get("history") {
    Some(Object(hmap)) =>
      for hid, jarr in hmap {
        match jarr {
          Array(arr) => {
            let saved : Array[String] = []
            for it in arr {
              match it {
                String(s) => saved.push(s)
                _ => ()
              }
            }
            interp.history_value.set(hid, saved)
          }
          _ => ()
        }
      }
    _ => ()
  }

  // Restore initialized state markers
  match root.get("initialized_states") {
    Some(Array(arr)) =>
      for it in arr {
        match it {
          String(sid) => interp.initialized_states.set(sid, true)
          _ => ()
        }
      }
    _ => ()
  }

  // Restore datamodel variables
  match root.get("undefined_vars") {
    Some(Array(arr)) =>
      for it in arr {
        match it {
          String(k) => interp.env.declare_var(k, DUndefined)
          _ => ()
        }
      }
    _ => ()
  }
  match root.get("vars") {
    Some(Object(vmap)) =>
      for k, vj in vmap {
        interp.env.declare_var(k, DmValue::from_json(vj))
      }
    _ => ()
  }

  // Restore pending virtual-clock delayed sends
  match root.get("delayed_sends") {
    Some(Array(timers)) =>
      for tj in timers {
        match tj {
          Object(tm) => {
            let id = match tm.get("id") {
              Some(String(s)) => s
              _ => interp.gen_id("send")
            }
            let fire_at_ms = match tm.get("fire_at_ms") {
              Some(Number(n, ..)) => n.to_int64()
              _ => interp.now_ms
            }
            let event = match tm.get("event") {
              Some(ej) => event_from_snap_json(ej)
              None =>
                raise ScxmlError::new(
                  RuntimeError,
                  "snapshot delayed send missing 'event'",
                )
            }
            let target = match tm.get("target") {
              Some(String(t)) => Some(t)
              _ => None
            }
            interp.delayed_sends.push({ id, fire_at_ms, event, target, })
          }
          _ => ()
        }
      }
    _ => ()
  }
  interp
}

///|
/// Parse a JSON snapshot string and restore a live `Interpreter`.
pub fn Interpreter::restore_snapshot_string(
  doc : ScxmlDoc,
  raw_json : String,
  record_trace~ : Bool = true,
  max_microsteps~ : Int32 = 2000,
  resolver~ : ((String) -> String?)? = None,
) -> Interpreter raise ScxmlError {
  let j : Json = @json.parse(raw_json) catch {
    e =>
      raise ScxmlError::new(
        RuntimeError,
        "invalid snapshot JSON: \{e.to_string()}",
      )
  }
  Interpreter::restore_snapshot(
    doc,
    j,
    record_trace~,
    max_microsteps~,
    resolver~,
  )
}

///|
/// Export the interpreter's microstep execution trace as structured JSON
/// for deterministic replay auditing, time-travel inspection, or cross-target
/// differential comparison.
pub fn Interpreter::export_trace_json(self : Interpreter) -> Json {
  let steps : Array[Json] = []
  for st in self.trace {
    let m : Map[String, Json] = Map([])
    m.set(
      "step_index",
      Json::number(st.step_index.to_double(), repr="\{st.step_index}"),
    )
    match st.trigger_event {
      Some(ev) => m.set("trigger_event", Json::string(ev))
      None => m.set("trigger_event", Json::null())
    }
    m.set("exited", snap_str_arr(st.exited))
    m.set("entered", snap_str_arr(st.entered))
    m.set("fired_transitions", snap_int_arr(st.fired_transitions))
    m.set("config_after", snap_str_arr(st.config_after))
    steps.push(Json::object(m))
  }
  Json::array(steps)
}
