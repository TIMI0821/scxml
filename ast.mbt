///|
/// W3C SCXML 1.0 Recommendation Abstract Syntax Tree (AST).

///|
#derive(Eq, Debug)
pub(all) enum DatamodelKind {
  NullDatamodel
  EcmaScriptDatamodel
  CustomDatamodel(String)
}

///|
#derive(Eq, Debug)
pub(all) enum BindingMode {
  EarlyBinding
  LateBinding
}

///|
#derive(Eq, Debug)
pub(all) enum HistoryKind {
  Shallow
  Deep
}

///|
#derive(Eq, Debug)
pub(all) enum StateKind {
  Atomic
  Compound
  Parallel
  Final
  History(HistoryKind)
}

///|
#derive(Eq, Debug)
pub(all) enum TransitionType {
  External
  Internal
}

///|
#derive(Eq, Debug)
pub(all) struct Param {
  name : String
  expr : String?
  location : String?
}

///|
#derive(Eq, Debug)
pub(all) enum ContentSpec {
  ExprContent(String)
  TextContent(String)
  XmlContent(XmlElement)
}

///|
#derive(Eq, Debug)
pub(all) struct DoneData {
  params : Array[Param]
  content : ContentSpec?
}

///|
#derive(Eq, Debug)
pub(all) struct DataDecl {
  id : String
  expr : String?
  src : String?
  content : ContentSpec?
}

///|
#derive(Eq, Debug)
pub(all) enum Executable {
  Raise(event~ : String)
  Send(
    event~ : String?,
    eventexpr~ : String?,
    target~ : String?,
    targetexpr~ : String?,
    send_type~ : String?,
    typeexpr~ : String?,
    id~ : String?,
    idlocation~ : String?,
    delay~ : String?,
    delayexpr~ : String?,
    namelist~ : Array[String],
    params~ : Array[Param],
    content~ : ContentSpec?,
  )
  Cancel(sendid~ : String?, sendidexpr~ : String?)
  Log(label~ : String?, expr~ : String?)
  Assign(location~ : String, expr~ : String?, content~ : ContentSpec?)
  If(
    branches~ : Array[(String, Array[Executable])],
    else_body~ : Array[Executable],
  )
  ForEach(
    array_expr~ : String,
    item~ : String,
    index~ : String?,
    body~ : Array[Executable],
  )
  Script(code~ : String)
  Block(body~ : Array[Executable])
}

///|
#derive(Eq, Debug)
pub(all) struct Transition {
  id : Int32 // unique document-order transition ID
  source : String // owning state ID (or "__scxml__" for root initial)
  events : Array[String] // empty => eventless (NULL) transition
  cond : String?
  targets : Array[String] // empty => targetless transition
  trans_type : TransitionType
  actions : Array[Executable]
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct InvokeSpec {
  invoke_type : String
  typeexpr : String?
  src : String?
  srcexpr : String?
  id : String?
  idlocation : String?
  namelist : Array[String]
  autoforward : Bool
  params : Array[Param]
  content : ContentSpec?
  finalize : Array[Executable]
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct StateNode {
  id : String
  kind : StateKind
  doc_order : Int32
  parent_id : String? // None for top-level states under <scxml>
  initial_attr : Array[String]
  initial_transition : Transition?
  history_default : Transition?
  datamodel : Array[DataDecl]
  onentry : Array[Executable]
  onexit : Array[Executable]
  transitions : Array[Transition]
  invokes : Array[InvokeSpec]
  donedata : DoneData?
  children : Array[StateNode]
  span : Span
}

///|
#derive(Eq, Debug)
pub(all) struct ScxmlDoc {
  name : String?
  version : String
  datamodel_kind : DatamodelKind
  binding : BindingMode
  initial : Array[String]
  datamodel : Array[DataDecl]
  scripts : Array[String]
  states : Array[StateNode]
  span : Span
}

///|
/// Collect all states in document order (pre-order traversal).
pub fn ScxmlDoc::all_states(self : ScxmlDoc) -> Array[StateNode] {
  let out : Array[StateNode] = []
  for s in self.states {
    collect_states_preorder(s, out)
  }
  out
}

///|
fn collect_states_preorder(node : StateNode, out : Array[StateNode]) -> Unit {
  out.push(node)
  for ch in node.children {
    collect_states_preorder(ch, out)
  }
}

///|
/// Look up a state by ID in the document.
pub fn ScxmlDoc::find_state(self : ScxmlDoc, id : String) -> StateNode? {
  for s in self.all_states() {
    if s.id == id {
      return Some(s)
    }
  }
  None
}

///|
/// Return the list of ancestor state IDs from immediate parent up to top-level state.
pub fn ScxmlDoc::ancestors(self : ScxmlDoc, state_id : String) -> Array[String] {
  let map : Map[String, StateNode] = Map([])
  for s in self.all_states() {
    map.set(s.id, s)
  }
  let out : Array[String] = []
  let mut cur = state_id
  while true {
    match map.get(cur) {
      Some(st) =>
        match st.parent_id {
          Some(pid) => {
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
/// Returns true iff `state_id` is a proper descendant of `ancestor_id`.
pub fn ScxmlDoc::is_descendant(
  self : ScxmlDoc,
  state_id : String,
  ancestor_id : String,
) -> Bool {
  self.ancestors(state_id).contains(ancestor_id)
}
