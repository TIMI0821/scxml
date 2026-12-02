///|
/// Bounded State-Space Model Checker & Formal W3C Appendix D Configuration Invariant Verifier.
///
/// Performs exhaustive BFS state-space exploration over `(configuration, datamodel, history)`
/// to automatically discover:
/// 1. Shortest event traces to reach any target state (`find_shortest_path`)
/// 2. Unreachable states (`unreachable_states`)
/// 3. Deadlock states (`deadlocks` — non-final configurations with zero progress under all events)
/// 4. Safety invariant violations (`safety_cond` SCXML expression) with shortest counterexample trace
/// 5. W3C Appendix D legal-configuration invariant verification at every explored state

///|
#derive(Eq, Debug)
pub(all) struct Counterexample {
  reason : String
  event_trace : Array[String]
  leaf_states : Array[String]
  all_active_states : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct ModelCheckReport {
  explored_states : Int32
  explored_edges : Int32
  truncated : Bool
  reachable_state_ids : Array[String]
  unreachable_state_ids : Array[String]
  deadlocks : Array[Counterexample]
  invariant_violations : Array[Counterexample]
  legal_config_violations : Array[String]
}

///|
pub fn ModelCheckReport::is_clean(self : ModelCheckReport) -> Bool {
  self.deadlocks.is_empty() &&
  self.invariant_violations.is_empty() &&
  self.legal_config_violations.is_empty()
}

///|
/// Verify the 4 normative W3C SCXML 1.0 legal-configuration invariants on `active`:
/// 1. No `<history>` pseudo-state is ever in the active configuration.
/// 2. Every active state's parent is also active; exactly 1 top-level state is active (if non-empty).
/// 3. Every active `Compound` state has exactly 1 active non-history child.
/// 4. Every active `Parallel` state has ALL non-history children active.
pub fn verify_legal_configuration(
  doc : ScxmlDoc,
  active : Array[String],
) -> Array[String] {
  let errs : Array[String] = []
  if active.is_empty() {
    return errs
  }
  let by_id : Map[String, StateNode] = Map([])
  for s in doc.all_states() {
    by_id.set(s.id, s)
  }

  let mut top_count = 0
  for sid in active {
    match by_id.get(sid) {
      None => errs.push("unknown state '\{sid}' in active configuration")
      Some(st) => {
        match st.kind {
          History(_) =>
            errs.push(
              "history pseudo-state '\{sid}' must not be in active configuration",
            )
          _ => ()
        }
        match st.parent_id {
          None => top_count += 1
          Some(pid) =>
            if !active.contains(pid) {
              errs.push("active state '\{sid}' missing active parent '\{pid}'")
            }
        }
        match st.kind {
          Compound => {
            let mut active_children = 0
            for ch in st.children {
              match ch.kind {
                History(_) => ()
                _ => if active.contains(ch.id) { active_children += 1 }
              }
            }
            if active_children != 1 {
              errs.push(
                "compound state '\{sid}' must have exactly 1 active child, found \{active_children}",
              )
            }
          }
          Parallel =>
            for ch in st.children {
              match ch.kind {
                History(_) => ()
                _ =>
                  if !active.contains(ch.id) {
                    errs.push(
                      "parallel state '\{sid}' missing active region '\{ch.id}'",
                    )
                  }
              }
            }
          _ => ()
        }
      }
    }
  }
  if top_count != 1 {
    errs.push("expected exactly 1 active top-level state, found \{top_count}")
  }
  errs
}

///|
/// Automatically extract the external event alphabet from all transitions in `doc`.
pub fn extract_event_alphabet(doc : ScxmlDoc) -> Array[String] {
  let out : Array[String] = []
  for st in doc.all_states() {
    for tr in st.transitions {
      for ev in tr.events {
        if ev == "*" ||
          ev.has_prefix("done.") ||
          ev.has_prefix("error.") ||
          ev.is_empty() {
          continue
        }
        let clean = if ev.has_suffix(".*") {
          ev.clamped_view(start=0, end=ev.length() - 2).to_owned()
        } else {
          ev
        }
        if !clean.is_empty() && !out.contains(clean) {
          out.push(clean)
        }
      }
    }
  }
  out
}

///|
fn state_fingerprint(interp : Interpreter) -> String {
  let buf = StringBuilder()
  buf.write_string(if interp.running { "R:" } else { "F:" })
  for i = 0; i < interp.configuration.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    buf.write_string(interp.configuration[i])
  }
  // Include sorted datamodel variables (excluding system vars)
  let keys : Array[String] = []
  for k, _ in interp.env.vars {
    keys.push(k)
  }
  keys.sort()
  buf.write_string("|V:")
  for k in keys {
    match interp.env.vars.get(k) {
      Some(v) => {
        buf.write_string(k)
        buf.write_char('=')
        buf.write_string(v.to_json().stringify())
        buf.write_char(';')
      }
      None => ()
    }
  }
  // Include history snapshot
  let hkeys : Array[String] = []
  for k, _ in interp.history_value {
    hkeys.push(k)
  }
  hkeys.sort()
  if !hkeys.is_empty() {
    buf.write_string("|H:")
    for hk in hkeys {
      buf.write_string(hk)
      buf.write_char('=')
      match interp.history_value.get(hk) {
        Some(hs) =>
          for s in hs {
            buf.write_string(s)
            buf.write_char(',')
          }
        None => ()
      }
      buf.write_char(';')
    }
  }
  buf.to_string()
}

///|
/// Run bounded BFS state-space model checking on `doc`.
///
/// - `events`: external event alphabet (defaults to `extract_event_alphabet(doc)`).
/// - `max_states`: upper bound on explored distinct runtime states (default 500).
/// - `safety_cond`: optional SCXML boolean expression that must hold in EVERY reachable
///   state (e.g. `"!(In('armed') && In('door_open'))"`).
pub fn model_check(
  doc : ScxmlDoc,
  events~ : Array[String] = [],
  max_states~ : Int32 = 500,
  safety_cond~ : String? = None,
) -> ModelCheckReport {
  let alphabet = if events.is_empty() {
    extract_event_alphabet(doc)
  } else {
    events
  }

  let init = Interpreter::new(doc, record_trace=false, max_microsteps=500)
  init.start()

  let visited : Map[String, Bool] = Map([])
  let queue : Array[(Interpreter, Array[String])] = []
  let reachable_set : Map[String, Bool] = Map([])
  let deadlocks : Array[Counterexample] = []
  let violations : Array[Counterexample] = []
  let legal_errs : Array[String] = []

  let init_fp = state_fingerprint(init)
  visited.set(init_fp, true)
  queue.push((init, []))

  let mut explored_states = 0
  let mut explored_edges = 0
  let mut truncated = false

  let mut head = 0
  while head < queue.length() {
    let (cur, trace) = queue[head]
    head += 1
    explored_states += 1

    // Track reachable state IDs
    for sid in cur.active_states() {
      reachable_set.set(sid, true)
    }

    // Check W3C Appendix D legal-configuration invariants
    for err in verify_legal_configuration(doc, cur.active_states()) {
      if !legal_errs.contains(err) {
        legal_errs.push(err)
      }
    }

    // Check optional safety invariant expression
    match safety_cond {
      Some(cond_expr) => {
        let ok_res : Result[DmValue, ScxmlError] = Ok(
          eval_expr(cond_expr, cur.env, fn(id) { cur.is_in(id) }),
        ) catch {
          e => Err(e)
        }
        let holds = match ok_res {
          Ok(v) => v.is_truthy()
          Err(_) => false
        }
        if !holds {
          violations.push({
            reason: "safety invariant '\{cond_expr}' violated",
            event_trace: trace.copy(),
            leaf_states: cur.active_leaf_states(),
            all_active_states: cur.active_states(),
          })
        }
      }
      None => ()
    }

    if !cur.running {
      continue
    }

    // Try every event in alphabet (plus advancing pending delayed timer if any)
    let cur_fp = state_fingerprint(cur)
    let mut any_outgoing_change = false

    for ev_name in alphabet {
      let next_interp = cur.clone_state()
      next_interp.send(ev_name)
      explored_edges += 1
      let next_fp = state_fingerprint(next_interp)
      if next_fp != cur_fp {
        any_outgoing_change = true
        if visited.get(next_fp) is None {
          if visited.length() >= max_states {
            truncated = true
          } else {
            visited.set(next_fp, true)
            let next_trace = trace.copy()
            next_trace.push(ev_name)
            queue.push((next_interp, next_trace))
          }
        }
      }
    }

    // Also explore firing the earliest pending timer if present
    if !cur.delayed_sends.is_empty() {
      let mut min_fire = cur.delayed_sends[0].fire_at_ms
      for ds in cur.delayed_sends {
        if ds.fire_at_ms < min_fire {
          min_fire = ds.fire_at_ms
        }
      }
      let delta = if min_fire > cur.now_ms { min_fire - cur.now_ms } else { 1L }
      let next_interp = cur.clone_state()
      next_interp.advance_time(delta)
      explored_edges += 1
      let next_fp = state_fingerprint(next_interp)
      if next_fp != cur_fp {
        any_outgoing_change = true
        if visited.get(next_fp) is None {
          if visited.length() >= max_states {
            truncated = true
          } else {
            visited.set(next_fp, true)
            let next_trace = trace.copy()
            next_trace.push("@advance(\{delta}ms)")
            queue.push((next_interp, next_trace))
          }
        }
      }
    }

    if !any_outgoing_change {
      deadlocks.push({
        reason: "non-final deadlock: no event produces a state or datamodel transition",
        event_trace: trace.copy(),
        leaf_states: cur.active_leaf_states(),
        all_active_states: cur.active_states(),
      })
    }
  }

  let reachable : Array[String] = []
  let unreached : Array[String] = []
  for st in doc.all_states() {
    match st.kind {
      History(_) => ()
      _ =>
        if reachable_set.get(st.id) is Some(_) {
          reachable.push(st.id)
        } else {
          unreached.push(st.id)
        }
    }
  }

  {
    explored_states,
    explored_edges,
    truncated,
    reachable_state_ids: reachable,
    unreachable_state_ids: unreached,
    deadlocks,
    invariant_violations: violations,
    legal_config_violations: legal_errs,
  }
}

///|
/// Find the shortest sequence of external events to reach `target_state_id`,
/// or `None` if unreachable within `max_states`.
pub fn find_shortest_path(
  doc : ScxmlDoc,
  target_state_id : String,
  events~ : Array[String] = [],
  max_states~ : Int32 = 500,
) -> Array[String]? {
  let alphabet = if events.is_empty() {
    extract_event_alphabet(doc)
  } else {
    events
  }
  let init = Interpreter::new(doc, record_trace=false, max_microsteps=500)
  init.start()
  if init.is_in(target_state_id) {
    return Some([])
  }
  let visited : Map[String, Bool] = Map([])
  visited.set(state_fingerprint(init), true)
  let queue : Array[(Interpreter, Array[String])] = [(init, [])]
  let mut head = 0
  while head < queue.length() {
    let (cur, trace) = queue[head]
    head += 1
    if !cur.running {
      continue
    }
    for ev_name in alphabet {
      let next = cur.clone_state()
      next.send(ev_name)
      let next_trace = trace.copy()
      next_trace.push(ev_name)
      if next.is_in(target_state_id) {
        return Some(next_trace)
      }
      let fp = state_fingerprint(next)
      if visited.get(fp) is None && visited.length() < max_states {
        visited.set(fp, true)
        queue.push((next, next_trace))
      }
    }
  }
  None
}
