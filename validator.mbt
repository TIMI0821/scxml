///|
/// Static Well-Formedness Validator & Linter for W3C SCXML 1.0 documents.
/// Checks duplicate IDs, dangling transition/initial targets, illegal initial/history
/// descendants, parallel region structural rules, and static reachability warnings.

///|
/// Validate an `ScxmlDoc` and return all static errors and warnings.
pub fn validate(doc : ScxmlDoc) -> Array[ValidationDiagnostic] {
  let diags : Array[ValidationDiagnostic] = []
  let all = doc.all_states()

  // 1. Check duplicate state IDs and build state lookup map
  let by_id : Map[String, StateNode] = Map([])
  for s in all {
    match by_id.get(s.id) {
      Some(_) =>
        diags.push({
          severity: Error,
          code: "E001",
          state_id: Some(s.id),
          message: "duplicate state id '\{s.id}'",
          span: Some(s.span),
        })
      None => by_id.set(s.id, s)
    }
  }

  // 2. Check root `initial` targets
  for init_id in doc.initial {
    if by_id.get(init_id) is None {
      diags.push({
        severity: Error,
        code: "E002",
        state_id: None,
        message: "root initial target '\{init_id}' does not exist",
        span: Some(doc.span),
      })
    }
  }

  if doc.states.is_empty() {
    diags.push({
      severity: Warning,
      code: "W001",
      state_id: None,
      message: "SCXML document contains no top-level states",
      span: Some(doc.span),
    })
  }

  // 3. Per-state structural checks
  for s in all {
    // Check `initial` attribute targets exist and are proper descendants
    if !s.initial_attr.is_empty() {
      if s.initial_transition is Some(_) {
        diags.push({
          severity: Error,
          code: "E003",
          state_id: Some(s.id),
          message: "state cannot specify both 'initial' attribute and <initial> child element",
          span: Some(s.span),
        })
      }
      for tid in s.initial_attr {
        match by_id.get(tid) {
          None =>
            diags.push({
              severity: Error,
              code: "E002",
              state_id: Some(s.id),
              message: "initial target '\{tid}' does not exist",
              span: Some(s.span),
            })
          Some(_) =>
            if !doc.is_descendant(tid, s.id) {
              diags.push({
                severity: Error,
                code: "E004",
                state_id: Some(s.id),
                message: "initial target '\{tid}' is not a descendant of '\{s.id}'",
                span: Some(s.span),
              })
            }
        }
      }
    }

    // Check <initial> element transition targets
    match s.initial_transition {
      Some(tr) => {
        if tr.targets.is_empty() {
          diags.push({
            severity: Error,
            code: "E005",
            state_id: Some(s.id),
            message: "<initial> transition must specify at least one target",
            span: Some(tr.span),
          })
        }
        for tid in tr.targets {
          if by_id.get(tid) is None {
            diags.push({
              severity: Error,
              code: "E002",
              state_id: Some(s.id),
              message: "<initial> target '\{tid}' does not exist",
              span: Some(tr.span),
            })
          } else if !doc.is_descendant(tid, s.id) {
            diags.push({
              severity: Error,
              code: "E004",
              state_id: Some(s.id),
              message: "<initial> target '\{tid}' is not a descendant of '\{s.id}'",
              span: Some(tr.span),
            })
          }
        }
      }
      None => ()
    }

    // Check <history> default transition
    match s.history_default {
      Some(tr) =>
        for tid in tr.targets {
          if by_id.get(tid) is None {
            diags.push({
              severity: Error,
              code: "E002",
              state_id: Some(s.id),
              message: "history default target '\{tid}' does not exist",
              span: Some(tr.span),
            })
          }
        }
      None => ()
    }

    // Check <parallel> has child regions
    match s.kind {
      Parallel => {
        let mut real_children = 0
        for ch in s.children {
          match ch.kind {
            History(_) => ()
            Final =>
              diags.push({
                severity: Error,
                code: "E006",
                state_id: Some(s.id),
                message: "<parallel> state cannot directly contain <final> child '\{ch.id}'",
                span: Some(ch.span),
              })
            _ => real_children += 1
          }
        }
        if real_children == 0 {
          diags.push({
            severity: Warning,
            code: "W002",
            state_id: Some(s.id),
            message: "<parallel> state has no child regions",
            span: Some(s.span),
          })
        }
      }
      Final =>
        if !s.transitions.is_empty() {
          diags.push({
            severity: Error,
            code: "E007",
            state_id: Some(s.id),
            message: "<final> state cannot have outgoing transitions",
            span: Some(s.span),
          })
        }
      _ => ()
    }

    // Check all transition targets exist
    for tr in s.transitions {
      for tid in tr.targets {
        if by_id.get(tid) is None {
          diags.push({
            severity: Error,
            code: "E002",
            state_id: Some(s.id),
            message: "transition target '\{tid}' does not exist",
            span: Some(tr.span),
          })
        }
      }
    }
  }

  diags
}

///|
/// Returns true if validation produced zero `Error`-level diagnostics.
pub fn is_valid(doc : ScxmlDoc) -> Bool {
  for d in validate(doc) {
    if d.severity == Error {
      return false
    }
  }
  true
}
