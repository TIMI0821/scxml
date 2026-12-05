///|
/// Production JSON Snapshot Persistence, Lossless Active Sub-Machine Crash-Recovery
/// Restoration, and Structured Microstep Trace Export for MoonSCXML (`TIMI0821/scxml`).
///
/// Snapshot schema v2 (backwards-compatible with v1) recursively persists:
/// - Active configuration, shallow/deep history memory, late-binding markers
/// - Datamodel variables (including explicit undefined declarations) & system `_event`
/// - Pending virtual-clock `<send delay="...">` timers and queues
/// - All active `<invoke type="scxml">` child sub-machines (recursive child XML,
///   owning state, invoke spec index, and recursive child snapshots)
///
/// Restoring validates schema version, state existence, parent-child ownership,
/// and all 4 W3C Appendix D legal-configuration invariants on parent and children.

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
/// Lossless snapshot JSON encoder for `DmValue` preserving `DUndefined`,
/// `DFunc`, `DClosure` (with captured lexical scope), and `DRegExp` even when
/// nested inside arrays or objects.
fn dm_to_snap_json(v : DmValue) -> Json {
  match v {
    DUndefined => {
      let m : Map[String, Json] = Map([])
      m.set("__scxml_type__", Json::string("undefined"))
      Json::object(m)
    }
    DNull => Json::null()
    DBool(b) => Json::boolean(b)
    DNumber(_) => v.to_json()
    DString(s) => Json::string(s)
    DArray(items) => {
      let out : Array[Json] = []
      for it in items {
        out.push(dm_to_snap_json(it))
      }
      Json::array(out)
    }
    DObject(map) => {
      let obj : Map[String, Json] = Map([])
      for k, val in map {
        obj.set(k, dm_to_snap_json(val))
      }
      Json::object(obj)
    }
    DFunc(params, body_src) => {
      let m : Map[String, Json] = Map([])
      m.set("__scxml_type__", Json::string("func"))
      m.set("params", snap_str_arr(params))
      m.set("body", Json::string(body_src))
      Json::object(m)
    }
    DClosure(params, body_src, captured) => {
      let m : Map[String, Json] = Map([])
      m.set("__scxml_type__", Json::string("closure"))
      m.set("params", snap_str_arr(params))
      m.set("body", Json::string(body_src))
      let cap_obj : Map[String, Json] = Map([])
      for k, val in captured {
        cap_obj.set(k, dm_to_snap_json(val))
      }
      m.set("captured", Json::object(cap_obj))
      Json::object(m)
    }
    DRegExp(pat, flags) => {
      let m : Map[String, Json] = Map([])
      m.set("__scxml_type__", Json::string("regexp"))
      m.set("pattern", Json::string(pat))
      m.set("flags", Json::string(flags))
      Json::object(m)
    }
  }
}

///|
/// Lossless snapshot JSON decoder matching `dm_to_snap_json`.
fn dm_from_snap_json(j : Json) -> DmValue {
  match j {
    Null => DNull
    True => DBool(true)
    False => DBool(false)
    Number(d, ..) => DNumber(d)
    String(s) => DString(s)
    Array(items) => {
      let out : Array[DmValue] = []
      for it in items {
        out.push(dm_from_snap_json(it))
      }
      DArray(out)
    }
    Object(map) =>
      match map.get("__scxml_type__") {
        Some(String("undefined")) => DUndefined
        Some(String("func")) => {
          let params : Array[String] = []
          match map.get("params") {
            Some(Array(arr)) =>
              for it in arr {
                match it {
                  String(s) => params.push(s)
                  _ => ()
                }
              }
            _ => ()
          }
          let body = match map.get("body") {
            Some(String(s)) => s
            _ => ""
          }
          DFunc(params, body)
        }
        Some(String("closure")) => {
          let params : Array[String] = []
          match map.get("params") {
            Some(Array(arr)) =>
              for it in arr {
                match it {
                  String(s) => params.push(s)
                  _ => ()
                }
              }
            _ => ()
          }
          let body = match map.get("body") {
            Some(String(s)) => s
            _ => ""
          }
          let cap : Map[String, DmValue] = Map([])
          match map.get("captured") {
            Some(Object(cmap)) =>
              for k, v in cmap {
                cap.set(k, dm_from_snap_json(v))
              }
            _ => ()
          }
          DClosure(params, body, cap)
        }
        Some(String("regexp")) => {
          let pat = match map.get("pattern") {
            Some(String(s)) => s
            _ => ""
          }
          let flags = match map.get("flags") {
            Some(String(s)) => s
            _ => ""
          }
          DRegExp(pat, flags)
        }
        _ => {
          let out : Map[String, DmValue] = Map([])
          for k, v in map {
            out.set(k, dm_from_snap_json(v))
          }
          DObject(out)
        }
      }
  }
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
    m.set("data", dm_to_snap_json(ev.data))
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
          raise ScxmlError::new(RuntimeError, "snapshot event missing 'name'")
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
        Some(dj) => dm_from_snap_json(dj)
        None => DUndefined
      }
      { name, event_type, sendid, origin, origintype, invokeid, data, }
    }
    _ => raise ScxmlError::new(RuntimeError, "snapshot event must be an object")
  }
}

///|
fn event_array_to_snap_json(events : Array[Event]) -> Json {
  let out : Array[Json] = []
  for ev in events {
    out.push(event_to_snap_json(ev))
  }
  Json::array(out)
}

///|
fn restore_event_array(j : Json?, dst : Array[Event]) -> Unit raise ScxmlError {
  match j {
    Some(Array(items)) =>
      for it in items {
        dst.push(event_from_snap_json(it))
      }
    _ => ()
  }
}

///|
/// Serialize the complete live state of an `Interpreter` (configuration,
/// shallow/deep history memory, datamodel variables, pending virtual-clock
/// timers, queues, and recursively all active invoked child sub-machines)
/// to a versioned JSON value (schema v2).
pub fn Interpreter::export_snapshot(self : Interpreter) -> Json {
  let root : Map[String, Json] = Map([])
  root.set("version", Json::number(2.0, repr="2"))
  root.set("session_id", Json::string(self.session_id))
  root.set("running", Json::boolean(self.running))
  root.set("exited_final", Json::boolean(self.exited_final))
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
  init_ids.sort()
  root.set("initialized_states", snap_str_arr(init_ids))

  // Datamodel variables (preserve declared undefined, functions, closures, and RegExp losslessly)
  let vars_obj : Map[String, Json] = Map([])
  let undef_vars : Array[String] = []
  for k, v in self.env.vars {
    if v is DUndefined {
      undef_vars.push(k)
    } else {
      vars_obj.set(k, dm_to_snap_json(v))
    }
  }
  undef_vars.sort()
  root.set("vars", Json::object(vars_obj))
  root.set("undefined_vars", snap_str_arr(undef_vars))
  match self.env.system_vars.get("_event") {
    Some(ev_val) if !(ev_val is DUndefined) =>
      root.set("system_event", dm_to_snap_json(ev_val))
    _ => ()
  }

  // Queues (normally empty at quiescent macrostep boundary, preserved for full fidelity)
  if !self.internal_queue.is_empty() {
    root.set("internal_queue", event_array_to_snap_json(self.internal_queue))
  }
  if !self.external_queue.is_empty() {
    root.set("external_queue", event_array_to_snap_json(self.external_queue))
  }
  if !self.parent_outbox.is_empty() {
    root.set("parent_outbox", event_array_to_snap_json(self.parent_outbox))
  }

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

  // Active invoked child sub-machines (recursive lossless persistence)
  let inv_ids = self.active_invoke_ids()
  let children_arr : Array[Json] = []
  for inv_id in inv_ids {
    match self.invoked_children.get(inv_id) {
      Some(child) => {
        let cm : Map[String, Json] = Map([])
        cm.set("invoke_id", Json::string(inv_id))
        let owner = self.invoke_owners.get(inv_id).unwrap_or("")
        cm.set("owner_state", Json::string(owner))
        let spec_idx = self.invoke_spec_indices.get(inv_id).unwrap_or(0)
        cm.set(
          "spec_index",
          Json::number(spec_idx.to_double(), repr="\{spec_idx}"),
        )
        cm.set("child_xml", Json::string(to_scxml_xml(child.doc)))
        cm.set("child_snapshot", child.export_snapshot())
        children_arr.push(Json::object(cm))
      }
      None => ()
    }
  }
  root.set("invoked_children", Json::array(children_arr))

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
/// Restore an `Interpreter` from a previously exported JSON snapshot (v1 or v2).
/// Validates snapshot schema version, verifies every restored state ID exists
/// in `doc`, verifies W3C Appendix D legal-configuration invariants, and
/// recursively restores all active `<invoke>` child sub-machines with their
/// owning states, invoke specs (`<finalize>`, `autoforward`), datamodels,
/// history memory, and pending virtual-clock timers.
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
  if version != 1 && version != 2 {
    raise ScxmlError::new(
      RuntimeError,
      "unsupported SCXML snapshot version \{version} (expected 1 or 2)",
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
  interp.exited_final = match root.get("exited_final") {
    Some(True) => true
    _ => !interp.running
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
        interp.env.declare_var(k, dm_from_snap_json(vj))
      }
    _ => ()
  }
  match root.get("system_event") {
    Some(evj) => interp.env.set_system("_event", dm_from_snap_json(evj))
    None => ()
  }

  // Restore event queues if present
  restore_event_array(root.get("internal_queue"), interp.internal_queue)
  restore_event_array(root.get("external_queue"), interp.external_queue)
  restore_event_array(root.get("parent_outbox"), interp.parent_outbox)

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

  // Recursively restore active invoked child sub-machines (v2)
  match root.get("invoked_children") {
    Some(Array(children_arr)) =>
      for cj in children_arr {
        match cj {
          Object(cm) => {
            let inv_id = match cm.get("invoke_id") {
              Some(String(s)) => s
              _ =>
                raise ScxmlError::new(
                  RuntimeError,
                  "snapshot invoked child missing 'invoke_id'",
                )
            }
            let owner_state = match cm.get("owner_state") {
              Some(String(s)) => s
              _ =>
                raise ScxmlError::new(
                  RuntimeError,
                  "snapshot invoked child '\{inv_id}' missing 'owner_state'",
                )
            }
            if !interp.configuration.contains(owner_state) {
              raise ScxmlError::new(
                RuntimeError,
                "snapshot invoked child '\{inv_id}' references inactive owner state '\{owner_state}'",
              )
            }
            let spec_idx = match cm.get("spec_index") {
              Some(Number(n, ..)) => n.to_int()
              _ => 0
            }
            let spec = match interp.state_map.get(owner_state) {
              Some(st) if spec_idx >= 0 && spec_idx < st.invokes.length() =>
                st.invokes[spec_idx]
              _ =>
                raise ScxmlError::new(
                  RuntimeError,
                  "snapshot invoked child '\{inv_id}' has invalid spec_index \{spec_idx} for state '\{owner_state}'",
                )
            }
            let child_xml = match cm.get("child_xml") {
              Some(String(s)) => s
              _ =>
                raise ScxmlError::new(
                  RuntimeError,
                  "snapshot invoked child '\{inv_id}' missing 'child_xml'",
                )
            }
            let child_snap = match cm.get("child_snapshot") {
              Some(s) => s
              None =>
                raise ScxmlError::new(
                  RuntimeError,
                  "snapshot invoked child '\{inv_id}' missing 'child_snapshot'",
                )
            }
            let child_doc = parse_scxml(child_xml)
            let child = Interpreter::restore_snapshot(
              child_doc,
              child_snap,
              record_trace=false,
              max_microsteps~,
              resolver~,
            )
            interp.invoked_children.set(inv_id, child)
            interp.invoke_owners.set(inv_id, owner_state)
            interp.invoke_specs.set(inv_id, spec)
            interp.invoke_spec_indices.set(inv_id, spec_idx)
          }
          _ =>
            raise ScxmlError::new(
              RuntimeError,
              "snapshot invoked_children entry must be an object",
            )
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
