///|
/// W3C SCXML 1.0 Document Parser: transforms an `XmlElement` tree into an indexed `ScxmlDoc`.

///|
priv struct ScxmlBuilder {
  mut next_doc_order : Int32
  mut next_trans_id : Int32
  mut next_anon_id : Int32
}

///|
fn ScxmlBuilder::new() -> ScxmlBuilder {
  { next_doc_order: 1, next_trans_id: 1, next_anon_id: 1, }
}

///|
fn ScxmlBuilder::alloc_doc_order(self : ScxmlBuilder) -> Int32 {
  let v = self.next_doc_order
  self.next_doc_order += 1
  v
}

///|
fn ScxmlBuilder::alloc_trans_id(self : ScxmlBuilder) -> Int32 {
  let v = self.next_trans_id
  self.next_trans_id += 1
  v
}

///|
fn ScxmlBuilder::alloc_anon_id(self : ScxmlBuilder, prefix : String) -> String {
  let v = self.next_anon_id
  self.next_anon_id += 1
  "__\{prefix}_\{v}"
}

///|
/// Parse an SCXML 1.0 XML source string into an `ScxmlDoc`.
pub fn parse_scxml(src : String) -> ScxmlDoc raise ScxmlError {
  let root = parse_xml(src)
  parse_scxml_element(root)
}

///|
/// Parse a pre-parsed `<scxml>` `XmlElement` into an `ScxmlDoc`.
pub fn parse_scxml_element(root : XmlElement) -> ScxmlDoc raise ScxmlError {
  if root.local_name() != "scxml" {
    raise ScxmlError::new(
      ParseError,
      "root element must be <scxml>, got <\{root.tag}>",
      span=Some(root.span),
    )
  }
  let b = ScxmlBuilder::new()
  let name = root.attr("name")
  let version = match root.attr("version") {
    Some(v) => v
    None => "1.0"
  }
  let datamodel_kind : DatamodelKind = match root.attr("datamodel") {
    None | Some("null") => NullDatamodel
    Some("ecmascript") | Some("ecma") => EcmaScriptDatamodel
    Some(other) => CustomDatamodel(other)
  }
  let binding : BindingMode = match root.attr("binding") {
    Some("late") => LateBinding
    _ => EarlyBinding
  }
  let initial = split_ws_tokens(root.attr("initial"))

  let datamodel : Array[DataDecl] = []
  let scripts : Array[String] = []
  let states : Array[StateNode] = []

  for child in root.child_elements() {
    match child.local_name() {
      "datamodel" => parse_datamodel_into(child, datamodel)
      "script" => {
        let code = child.text_content()
        if !code.trim().is_empty() {
          scripts.push(code)
        }
      }
      "state" | "parallel" | "final" =>
        states.push(b.parse_state_node(child, None))
      _ => ()
    }
  }

  {
    name,
    version,
    datamodel_kind,
    binding,
    initial,
    datamodel,
    scripts,
    states,
    span: root.span,
  }
}

///|
fn split_ws_tokens(opt : String?) -> Array[String] {
  match opt {
    None => []
    Some(s) => {
      let out : Array[String] = []
      let cur = StringBuilder()
      for ch in s {
        if is_xml_ws(ch) {
          if !cur.is_empty() {
            out.push(cur.to_string())
            cur.reset()
          }
        } else {
          cur.write_char(ch)
        }
      }
      if !cur.is_empty() {
        out.push(cur.to_string())
      }
      out
    }
  }
}

///|
fn parse_datamodel_into(elem : XmlElement, out : Array[DataDecl]) -> Unit {
  for ch in elem.child_elements() {
    if ch.local_name() == "data" {
      match ch.attr("id") {
        Some(id) => {
          let expr = ch.attr("expr")
          let src = ch.attr("src")
          let content = if expr is None && src is None {
            extract_inline_content(ch)
          } else {
            None
          }
          out.push({ id, expr, src, content, })
        }
        None => ()
      }
    }
  }
}

///|
fn extract_inline_content(elem : XmlElement) -> ContentSpec? {
  let child_elems = elem.child_elements()
  if child_elems.length() == 1 {
    return Some(XmlContent(child_elems[0]))
  }
  let txt = elem.text_content()
  if !txt.trim().is_empty() {
    return Some(TextContent(txt.trim().to_owned()))
  }
  None
}

///|
fn parse_content_elem(elem : XmlElement) -> ContentSpec? {
  match elem.attr("expr") {
    Some(e) => Some(ExprContent(e))
    None => extract_inline_content(elem)
  }
}

///|
fn parse_param_elem(elem : XmlElement) -> Param? {
  match elem.attr("name") {
    Some(name) =>
      Some({ name, expr: elem.attr("expr"), location: elem.attr("location"), })
    None => None
  }
}

///|
fn ScxmlBuilder::parse_state_node(
  self : ScxmlBuilder,
  elem : XmlElement,
  parent_id : String?,
) -> StateNode raise ScxmlError {
  let tag = elem.local_name()
  let doc_order = self.alloc_doc_order()
  let id = match elem.attr("id") {
    Some(s) if !s.is_empty() => s
    _ => self.alloc_anon_id(tag)
  }
  let initial_attr = split_ws_tokens(elem.attr("initial"))
  let mut initial_transition : Transition? = None
  let mut history_default : Transition? = None
  let datamodel : Array[DataDecl] = []
  let onentry : Array[Executable] = []
  let onexit : Array[Executable] = []
  let transitions : Array[Transition] = []
  let invokes : Array[InvokeSpec] = []
  let mut donedata : DoneData? = None
  let children : Array[StateNode] = []

  for ch in elem.child_elements() {
    match ch.local_name() {
      "datamodel" => parse_datamodel_into(ch, datamodel)
      "onentry" => {
        let blk : Array[Executable] = []
        self.parse_executables_into(ch, blk)
        if !blk.is_empty() {
          onentry.push(Block(body=blk))
        }
      }
      "onexit" => {
        let blk : Array[Executable] = []
        self.parse_executables_into(ch, blk)
        if !blk.is_empty() {
          onexit.push(Block(body=blk))
        }
      }
      "transition" => {
        let tr = self.parse_transition(ch, id)
        if tag == "history" {
          history_default = Some(tr)
        } else {
          transitions.push(tr)
        }
      }
      "initial" =>
        for sub in ch.child_elements() {
          if sub.local_name() == "transition" {
            initial_transition = Some(self.parse_transition(sub, id))
          }
        }
      "state" | "parallel" | "final" | "history" =>
        children.push(self.parse_state_node(ch, Some(id)))
      "invoke" => invokes.push(self.parse_invoke(ch))
      "donedata" => {
        let params : Array[Param] = []
        let mut content : ContentSpec? = None
        for sub in ch.child_elements() {
          match sub.local_name() {
            "param" =>
              match parse_param_elem(sub) {
                Some(p) => params.push(p)
                None => ()
              }
            "content" => content = parse_content_elem(sub)
            _ => ()
          }
        }
        donedata = Some({ params, content, })
      }
      _ => ()
    }
  }

  let kind : StateKind = match tag {
    "parallel" => Parallel
    "final" => Final
    "history" => {
      let hk = match elem.attr("type") {
        Some("deep") => Deep
        _ => Shallow
      }
      History(hk)
    }
    _ => {
      // A <state> with any non-history child state is Compound; otherwise Atomic
      let mut has_real_child = false
      for ch in children {
        match ch.kind {
          History(_) => ()
          _ => {
            has_real_child = true
            break
          }
        }
      }
      if has_real_child {
        Compound
      } else {
        Atomic
      }
    }
  }

  {
    id,
    kind,
    doc_order,
    parent_id,
    initial_attr,
    initial_transition,
    history_default,
    datamodel,
    onentry,
    onexit,
    transitions,
    invokes,
    donedata,
    children,
    span: elem.span,
  }
}

///|
fn ScxmlBuilder::parse_transition(
  self : ScxmlBuilder,
  elem : XmlElement,
  source : String,
) -> Transition {
  let id = self.alloc_trans_id()
  let events = split_ws_tokens(elem.attr("event"))
  let cond = elem.attr("cond")
  let targets = split_ws_tokens(elem.attr("target"))
  let trans_type : TransitionType = match elem.attr("type") {
    Some("internal") => Internal
    _ => External
  }
  let actions : Array[Executable] = []
  self.parse_executables_into(elem, actions)
  { id, source, events, cond, targets, trans_type, actions, span: elem.span, }
}

///|
fn ScxmlBuilder::parse_invoke(
  self : ScxmlBuilder,
  elem : XmlElement,
) -> InvokeSpec {
  let invoke_type = match elem.attr("type") {
    Some(t) => t
    None => "http://www.w3.org/TR/scxml/"
  }
  let typeexpr = elem.attr("typeexpr")
  let src = elem.attr("src")
  let srcexpr = elem.attr("srcexpr")
  let id = elem.attr("id")
  let idlocation = elem.attr("idlocation")
  let namelist = split_ws_tokens(elem.attr("namelist"))
  let autoforward = elem.attr("autoforward") == Some("true")
  let params : Array[Param] = []
  let mut content : ContentSpec? = None
  let finalize : Array[Executable] = []

  for ch in elem.child_elements() {
    match ch.local_name() {
      "param" =>
        match parse_param_elem(ch) {
          Some(p) => params.push(p)
          None => ()
        }
      "content" => content = parse_content_elem(ch)
      "finalize" => self.parse_executables_into(ch, finalize)
      _ => ()
    }
  }

  {
    invoke_type,
    typeexpr,
    src,
    srcexpr,
    id,
    idlocation,
    namelist,
    autoforward,
    params,
    content,
    finalize,
    span: elem.span,
  }
}

///|
fn ScxmlBuilder::parse_executables_into(
  self : ScxmlBuilder,
  parent : XmlElement,
  out : Array[Executable],
) -> Unit {
  for ch in parent.child_elements() {
    match ch.local_name() {
      "raise" =>
        match ch.attr("event") {
          Some(ev) => out.push(Raise(event=ev))
          None => ()
        }
      "send" => {
        let params : Array[Param] = []
        let mut content : ContentSpec? = None
        for sub in ch.child_elements() {
          match sub.local_name() {
            "param" =>
              match parse_param_elem(sub) {
                Some(p) => params.push(p)
                None => ()
              }
            "content" => content = parse_content_elem(sub)
            _ => ()
          }
        }
        out.push(
          Send(
            event=ch.attr("event"),
            eventexpr=ch.attr("eventexpr"),
            target=ch.attr("target"),
            targetexpr=ch.attr("targetexpr"),
            send_type=ch.attr("type"),
            typeexpr=ch.attr("typeexpr"),
            id=ch.attr("id"),
            idlocation=ch.attr("idlocation"),
            delay=ch.attr("delay"),
            delayexpr=ch.attr("delayexpr"),
            namelist=split_ws_tokens(ch.attr("namelist")),
            params~,
            content~,
          ),
        )
      }
      "cancel" =>
        out.push(
          Cancel(sendid=ch.attr("sendid"), sendidexpr=ch.attr("sendidexpr")),
        )
      "log" => out.push(Log(label=ch.attr("label"), expr=ch.attr("expr")))
      "assign" =>
        match ch.attr("location") {
          Some(loc) => {
            let expr = ch.attr("expr")
            let content = if expr is None {
              extract_inline_content(ch)
            } else {
              None
            }
            out.push(Assign(location=loc, expr~, content~))
          }
          None => ()
        }
      "if" => out.push(self.parse_if(ch))
      "foreach" => {
        let array_expr = match ch.attr("array") {
          Some(a) => a
          None => ""
        }
        let item = match ch.attr("item") {
          Some(it) => it
          None => ""
        }
        let index = ch.attr("index")
        let body : Array[Executable] = []
        self.parse_executables_into(ch, body)
        out.push(ForEach(array_expr~, item~, index~, body~))
      }
      "script" => {
        let code = ch.text_content()
        if !code.trim().is_empty() {
          out.push(Script(code~))
        }
      }
      _ => ()
    }
  }
}

///|
fn ScxmlBuilder::parse_if(self : ScxmlBuilder, elem : XmlElement) -> Executable {
  let first_cond = match elem.attr("cond") {
    Some(c) => c
    None => "false"
  }
  let branches : Array[(String, Array[Executable])] = []
  let mut cur_cond : String? = Some(first_cond)
  let mut cur_body : Array[Executable] = []
  let else_body : Array[Executable] = []
  let mut in_else = false

  for ch in elem.child_elements() {
    match ch.local_name() {
      "elseif" => {
        match cur_cond {
          Some(c) => branches.push((c, cur_body))
          None => ()
        }
        cur_cond = Some(
          match ch.attr("cond") {
            Some(c) => c
            None => "false"
          },
        )
        cur_body = []
        in_else = false
      }
      "else" => {
        match cur_cond {
          Some(c) => branches.push((c, cur_body))
          None => ()
        }
        cur_cond = None
        cur_body = []
        in_else = true
      }
      _ => {
        let tmp : Array[Executable] = []
        let wrapper : XmlElement = {
          tag: "_wrap",
          attrs: [],
          children: [Elem(ch)],
          span: ch.span,
        }
        self.parse_executables_into(wrapper, tmp)
        for act in tmp {
          if in_else {
            else_body.push(act)
          } else {
            cur_body.push(act)
          }
        }
      }
    }
  }
  match cur_cond {
    Some(c) => branches.push((c, cur_body))
    None => ()
  }
  If(branches~, else_body~)
}
