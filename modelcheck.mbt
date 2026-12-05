///|
/// Bounded State-Space Model Checker & Formal W3C Appendix D Configuration Invariant Verifier.
///
/// Performs exhaustive BFS state-space exploration over `(configuration, datamodel, history, pending timers, active invoked children)`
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
fn collect_alphabet_from_doc(doc : ScxmlDoc, out : Array[String]) -> Unit {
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
    for inv in st.invokes {
      match inv.content {
        Some(XmlContent(el)) => {
          let r : Result[ScxmlDoc, ScxmlError] = Ok(parse_scxml_element(el)) catch {
            e => Err(e)
          }
          match r {
            Ok(cdoc) => collect_alphabet_from_doc(cdoc, out)
            Err(_) => ()
          }
        }
        Some(TextContent(s)) => {
          let r : Result[ScxmlDoc, ScxmlError] = Ok(parse_scxml(s)) catch {
            e => Err(e)
          }
          match r {
            Ok(cdoc) => collect_alphabet_from_doc(cdoc, out)
            Err(_) => ()
          }
        }
        _ => ()
      }
    }
  }
}

///|
/// Automatically extract the external event alphabet from all transitions
/// in `doc` (including inline `<invoke>` child statecharts).
pub fn extract_event_alphabet(doc : ScxmlDoc) -> Array[String] {
  let out : Array[String] = []
  collect_alphabet_from_doc(doc, out)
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
  // Include canonical sorted pending timers (relative remaining delay so timer-only
  // transitions and cancellations are distinguished while periodic resets converge)
  if !interp.delayed_sends.is_empty() {
    let tkeys : Array[String] = []
    for ds in interp.delayed_sends {
      let rem = if ds.fire_at_ms > interp.now_ms {
        ds.fire_at_ms - interp.now_ms
      } else {
        0L
      }
      let tgt = ds.target.unwrap_or("")
      let data_s = if ds.event.data is DUndefined {
        ""
      } else {
        ds.event.data.to_json().stringify()
      }
      let entry = "\{ds.id}@\{rem}:\{ds.event.name}:\{tgt}:\{data_s}"
      if !tkeys.contains(entry) {
        tkeys.push(entry)
      }
    }
    tkeys.sort()
    buf.write_string("|T:")
    for tk in tkeys {
      buf.write_string(tk)
      buf.write_char(';')
    }
  }
  // Include recursive fingerprints of active invoked child sessions
  let cids = interp.active_invoke_ids()
  if !cids.is_empty() {
    buf.write_string("|C:")
    for cid in cids {
      match interp.invoked_children.get(cid) {
        Some(ch) => {
          buf.write_string(cid)
          buf.write_string("={")
          buf.write_string(state_fingerprint(ch))
          buf.write_string("};")
        }
        None => ()
      }
    }
  }
  buf.to_string()
}

///|
/// Expand all outgoing transitions from `cur`: every external event in
/// `alphabet` PLUS advancing virtual time to the earliest pending timer across
/// both `cur` and any active invoked child sessions.
fn expand_transitions(
  cur : Interpreter,
  alphabet : Array[String],
) -> Array[(String, Interpreter)] {
  let out : Array[(String, Interpreter)] = []
  if !cur.running {
    return out
  }
  for ev_name in alphabet {
    let next = cur.clone_state()
    next.send(ev_name)
    out.push((ev_name, next))
  }
  match cur.earliest_timer_ms(9223372036854775807L) {
    Some(min_fire) => {
      let delta = if min_fire > cur.now_ms { min_fire - cur.now_ms } else { 1L }
      let next = cur.clone_state()
      next.advance_time(delta)
      out.push(("@advance(\{delta}ms)", next))
    }
    None => ()
  }
  out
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

    // Try every event in alphabet + advancing earliest pending parent/child timer
    let cur_fp = state_fingerprint(cur)
    let mut any_outgoing_change = false

    for step in expand_transitions(cur, alphabet) {
      let (label, next_interp) = step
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
            next_trace.push(label)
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
    for step in expand_transitions(cur, alphabet) {
      let (label, next) = step
      let next_trace = trace.copy()
      next_trace.push(label)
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

///|
/// Result of CTL `AG EF (goal)` liveness & livelock-freedom verification.
#derive(Eq, Debug)
pub(all) struct LivenessReport {
  explored_states : Int32
  goal_states : Int32
  truncated : Bool
  trap_states : Array[Counterexample]
}

///|
pub fn LivenessReport::is_live(self : LivenessReport) -> Bool {
  self.trap_states.is_empty() && !self.truncated
}

///|
/// Verify CTL liveness `AG EF (goal)` via reverse-BFS over the explored state
/// graph: checks that EVERY reachable state can still reach a state satisfying
/// `goal_cond` (or any top-level `<final>` state if `goal_cond` is `None`).
///
/// Any state trapped in a livelock cycle or dead-end with no path to the goal
/// is returned in `trap_states` along with its shortest event trace from start.
pub fn check_liveness(
  doc : ScxmlDoc,
  goal_cond~ : String? = None,
  events~ : Array[String] = [],
  max_states~ : Int32 = 500,
) -> LivenessReport {
  let alphabet = if events.is_empty() {
    extract_event_alphabet(doc)
  } else {
    events
  }
  let init = Interpreter::new(doc, record_trace=false, max_microsteps=500)
  init.start()

  let fp_to_idx : Map[String, Int32] = Map([])
  let nodes : Array[(Interpreter, Array[String])] = []
  let rev_adj : Array[Array[Int32]] = []
  let init_fp = state_fingerprint(init)
  fp_to_idx.set(init_fp, 0)
  nodes.push((init, []))
  rev_adj.push([])

  let mut truncated = false
  let mut head = 0
  while head < nodes.length() {
    let cur_idx = head
    let (cur, trace) = nodes[head]
    head += 1
    if !cur.running {
      continue
    }
    for step in expand_transitions(cur, alphabet) {
      let (label, next_interp) = step
      let next_fp = state_fingerprint(next_interp)
      match fp_to_idx.get(next_fp) {
        Some(dst_idx) =>
          if !rev_adj[dst_idx].contains(cur_idx) {
            rev_adj[dst_idx].push(cur_idx)
          }
        None =>
          if nodes.length() >= max_states {
            truncated = true
          } else {
            let dst_idx = nodes.length()
            fp_to_idx.set(next_fp, dst_idx)
            let next_trace = trace.copy()
            next_trace.push(label)
            nodes.push((next_interp, next_trace))
            rev_adj.push([cur_idx])
          }
      }
    }
  }

  // Identify goal nodes and run reverse BFS to find all states that can reach a goal
  let can_reach_goal : Array[Bool] = Array::make(nodes.length(), false)
  let rqueue : Array[Int32] = []
  let mut goal_states = 0
  for i = 0; i < nodes.length(); i = i + 1 {
    let (st, _) = nodes[i]
    let is_goal = match goal_cond {
      None => !st.running
      Some(expr) => {
        let r : Result[DmValue, ScxmlError] = Ok(
          eval_expr(expr, st.env, fn(id) { st.is_in(id) }),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(v) => v.is_truthy()
          Err(_) => false
        }
      }
    }
    if is_goal {
      goal_states += 1
      can_reach_goal[i] = true
      rqueue.push(i)
    }
  }

  let mut rhead = 0
  while rhead < rqueue.length() {
    let u = rqueue[rhead]
    rhead += 1
    for prev in rev_adj[u] {
      if !can_reach_goal[prev] {
        can_reach_goal[prev] = true
        rqueue.push(prev)
      }
    }
  }

  let traps : Array[Counterexample] = []
  let goal_desc = match goal_cond {
    Some(g) => g
    None => "<final>"
  }
  for i = 0; i < nodes.length(); i = i + 1 {
    if !can_reach_goal[i] {
      let (st, trace) = nodes[i]
      traps.push({
        reason: "liveness violation: no path from this state to goal '\{goal_desc}'",
        event_trace: trace.copy(),
        leaf_states: st.active_leaf_states(),
        all_active_states: st.active_states(),
      })
    }
  }
  {
    explored_states: nodes.length(),
    goal_states,
    truncated,
    trap_states: traps,
  }
}

///|
/// Verify multiple named safety invariants `(name, expr)` in a single bounded BFS pass.
pub fn check_invariants(
  doc : ScxmlDoc,
  invariants : Array[(String, String)],
  events~ : Array[String] = [],
  max_states~ : Int32 = 500,
) -> Array[Counterexample] {
  let alphabet = if events.is_empty() {
    extract_event_alphabet(doc)
  } else {
    events
  }
  let init = Interpreter::new(doc, record_trace=false, max_microsteps=500)
  init.start()
  let visited : Map[String, Bool] = Map([])
  visited.set(state_fingerprint(init), true)
  let queue : Array[(Interpreter, Array[String])] = [(init, [])]
  let violations : Array[Counterexample] = []
  let mut head = 0
  while head < queue.length() {
    let (cur, trace) = queue[head]
    head += 1
    for inv in invariants {
      let (label, cond_expr) = inv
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
          reason: "invariant '\{label}' (\{cond_expr}) violated",
          event_trace: trace.copy(),
          leaf_states: cur.active_leaf_states(),
          all_active_states: cur.active_states(),
        })
      }
    }
    if !cur.running {
      continue
    }
    for step in expand_transitions(cur, alphabet) {
      let (label, next) = step
      let fp = state_fingerprint(next)
      if visited.get(fp) is None && visited.length() < max_states {
        visited.set(fp, true)
        let next_trace = trace.copy()
        next_trace.push(label)
        queue.push((next, next_trace))
      }
    }
  }
  violations
}

///|
/// Export the explored bounded state-space reachability graph as a Mermaid
/// `flowchart LR` diagram, highlighting final states in green and deadlocks in red.
pub fn to_reachability_mermaid(
  doc : ScxmlDoc,
  events~ : Array[String] = [],
  max_states~ : Int32 = 64,
) -> String {
  let alphabet = if events.is_empty() {
    extract_event_alphabet(doc)
  } else {
    events
  }
  let init = Interpreter::new(doc, record_trace=false, max_microsteps=500)
  init.start()

  let fp_to_idx : Map[String, Int32] = Map([])
  let nodes : Array[Interpreter] = [init]
  let edges : Array[(Int32, Int32, String)] = []
  fp_to_idx.set(state_fingerprint(init), 0)

  let mut head = 0
  while head < nodes.length() {
    let cur_idx = head
    let cur = nodes[head]
    head += 1
    if !cur.running {
      continue
    }
    let cur_fp = state_fingerprint(cur)
    for step in expand_transitions(cur, alphabet) {
      let (label, next) = step
      let next_fp = state_fingerprint(next)
      if next_fp == cur_fp {
        continue
      }
      let dst_idx = match fp_to_idx.get(next_fp) {
        Some(i) => i
        None =>
          if nodes.length() < max_states {
            let i = nodes.length()
            fp_to_idx.set(next_fp, i)
            nodes.push(next)
            i
          } else {
            -1
          }
      }
      if dst_idx >= 0 {
        edges.push((cur_idx, dst_idx, label))
      }
    }
  }

  let has_out : Array[Bool] = Array::make(nodes.length(), false)
  for e in edges {
    let (src, _, _) = e
    has_out[src] = true
  }

  let buf = StringBuilder()
  buf.write_string("flowchart LR\n")
  buf.write_string(
    "  classDef finalState fill:#dcfce7,stroke:#16a34a,stroke-width:2px\n",
  )
  buf.write_string(
    "  classDef deadlockState fill:#fee2e2,stroke:#dc2626,stroke-width:2px\n",
  )
  for i = 0; i < nodes.length(); i = i + 1 {
    let leaves = nodes[i].active_leaf_states()
    let lbl = StringBuilder()
    for j = 0; j < leaves.length(); j = j + 1 {
      if j > 0 {
        lbl.write_string(" + ")
      }
      lbl.write_string(leaves[j])
    }
    buf.write_string("  S\{i}[\"\{lbl.to_string()}\"]\n")
    if !nodes[i].running {
      buf.write_string("  class S\{i} finalState\n")
    } else if !has_out[i] {
      buf.write_string("  class S\{i} deadlockState\n")
    }
  }
  for e in edges {
    let (src, dst, ev) = e
    buf.write_string("  S\{src} -->|\"\{ev}\"| S\{dst}\n")
  }
  buf.to_string()
}
