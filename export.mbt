///|
/// Canonical SCXML 1.0 XML serializer and visual diagram exporters:
/// - `to_scxml_xml(doc)` — formatted W3C SCXML 1.0 XML round-trip output
/// - `to_mermaid(doc, active?)` — Mermaid `stateDiagram-v2` with parallel regions & active highlights
/// - `to_dot(doc, active?)` — Graphviz DOT with nested clusters & active highlights
/// - `to_svg(doc, active?)` — Pure MoonBit standalone SVG statechart diagram renderer

///|
/// Serialize an `ScxmlDoc` into canonical indented W3C SCXML 1.0 XML.
pub fn to_scxml_xml(doc : ScxmlDoc) -> String {
  let buf = StringBuilder()
  buf.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  buf.write_string(
    "<scxml xmlns=\"http://www.w3.org/2005/07/scxml\" version=\"",
  )
  buf.write_string(escape_xml_attr(doc.version))
  buf.write_char('"')
  match doc.name {
    Some(n) => {
      buf.write_string(" name=\"")
      buf.write_string(escape_xml_attr(n))
      buf.write_char('"')
    }
    None => ()
  }
  match doc.datamodel_kind {
    NullDatamodel => ()
    EcmaScriptDatamodel => buf.write_string(" datamodel=\"ecmascript\"")
    CustomDatamodel(k) => {
      buf.write_string(" datamodel=\"")
      buf.write_string(escape_xml_attr(k))
      buf.write_char('"')
    }
  }
  if doc.binding == LateBinding {
    buf.write_string(" binding=\"late\"")
  }
  if !doc.initial.is_empty() {
    buf.write_string(" initial=\"")
    buf.write_string(join_spaces(doc.initial))
    buf.write_char('"')
  }
  buf.write_string(">\n")
  if !doc.datamodel.is_empty() {
    write_datamodel_xml(doc.datamodel, buf, 1)
  }
  for code in doc.scripts {
    write_indent_xml(buf, 1)
    buf.write_string("<script>")
    buf.write_string(escape_xml_text(code))
    buf.write_string("</script>\n")
  }
  for s in doc.states {
    write_state_xml(s, buf, 1)
  }
  buf.write_string("</scxml>\n")
  buf.to_string()
}

///|
fn escape_xml_text(s : String) -> String {
  let buf = StringBuilder()
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i]
    if c == '&' {
      buf.write_string("&amp;")
    } else if c == '<' {
      buf.write_string("&lt;")
    } else if c == '>' {
      buf.write_string("&gt;")
    } else {
      buf.write_char(c.unsafe_to_char())
    }
  }
  buf.to_string()
}

///|
fn write_executable_xml(
  ex : Executable,
  buf : StringBuilder,
  depth : Int32,
) -> Unit {
  match ex {
    Block(body~) => {
      for step in body {
        write_executable_xml(step, buf, depth)
      }
      return
    }
    _ => ()
  }
  write_indent_xml(buf, depth)
  match ex {
    Raise(event~) => {
      buf.write_string("<raise event=\"")
      buf.write_string(escape_xml_attr(event))
      buf.write_string("\"/>\n")
    }
    Log(label~, expr~) => {
      buf.write_string("<log")
      match label {
        Some(l) => {
          buf.write_string(" label=\"")
          buf.write_string(escape_xml_attr(l))
          buf.write_char('"')
        }
        None => ()
      }
      match expr {
        Some(e) => {
          buf.write_string(" expr=\"")
          buf.write_string(escape_xml_attr(e))
          buf.write_char('"')
        }
        None => ()
      }
      buf.write_string("/>\n")
    }
    Assign(location~, expr~, content~) => {
      buf.write_string("<assign location=\"")
      buf.write_string(escape_xml_attr(location))
      buf.write_char('"')
      match expr {
        Some(e) => {
          buf.write_string(" expr=\"")
          buf.write_string(escape_xml_attr(e))
          buf.write_string("\"/>\n")
        }
        None =>
          match content {
            Some(TextContent(t)) => {
              buf.write_char('>')
              buf.write_string(escape_xml_text(t))
              buf.write_string("</assign>\n")
            }
            Some(XmlContent(el)) => {
              buf.write_string(">\n")
              write_indent_xml(buf, depth + 1)
              buf.write_string(el.to_xml_string())
              buf.write_string("\n")
              write_indent_xml(buf, depth)
              buf.write_string("</assign>\n")
            }
            Some(ExprContent(e)) => {
              buf.write_string(" expr=\"")
              buf.write_string(escape_xml_attr(e))
              buf.write_string("\"/>\n")
            }
            None => buf.write_string("/>\n")
          }
      }
    }
    Cancel(sendid~, sendidexpr~) => {
      buf.write_string("<cancel")
      match sendid {
        Some(id) => {
          buf.write_string(" sendid=\"")
          buf.write_string(escape_xml_attr(id))
          buf.write_char('"')
        }
        None => ()
      }
      match sendidexpr {
        Some(e) => {
          buf.write_string(" sendidexpr=\"")
          buf.write_string(escape_xml_attr(e))
          buf.write_char('"')
        }
        None => ()
      }
      buf.write_string("/>\n")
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
    ) => {
      buf.write_string("<send")
      match event {
        Some(v) => {
          buf.write_string(" event=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match eventexpr {
        Some(v) => {
          buf.write_string(" eventexpr=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match target {
        Some(v) => {
          buf.write_string(" target=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match targetexpr {
        Some(v) => {
          buf.write_string(" targetexpr=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match send_type {
        Some(v) => {
          buf.write_string(" type=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match typeexpr {
        Some(v) => {
          buf.write_string(" typeexpr=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match id {
        Some(v) => {
          buf.write_string(" id=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match idlocation {
        Some(v) => {
          buf.write_string(" idlocation=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match delay {
        Some(v) => {
          buf.write_string(" delay=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      match delayexpr {
        Some(v) => {
          buf.write_string(" delayexpr=\"")
          buf.write_string(escape_xml_attr(v))
          buf.write_char('"')
        }
        None => ()
      }
      if !namelist.is_empty() {
        buf.write_string(" namelist=\"")
        buf.write_string(escape_xml_attr(join_spaces(namelist)))
        buf.write_char('"')
      }
      if params.is_empty() && content is None {
        buf.write_string("/>\n")
      } else {
        buf.write_string(">\n")
        for p in params {
          write_indent_xml(buf, depth + 1)
          buf.write_string("<param name=\"")
          buf.write_string(escape_xml_attr(p.name))
          buf.write_char('"')
          match p.expr {
            Some(e) => {
              buf.write_string(" expr=\"")
              buf.write_string(escape_xml_attr(e))
              buf.write_char('"')
            }
            None => ()
          }
          match p.location {
            Some(l) => {
              buf.write_string(" location=\"")
              buf.write_string(escape_xml_attr(l))
              buf.write_char('"')
            }
            None => ()
          }
          buf.write_string("/>\n")
        }
        match content {
          Some(ExprContent(e)) => {
            write_indent_xml(buf, depth + 1)
            buf.write_string("<content expr=\"")
            buf.write_string(escape_xml_attr(e))
            buf.write_string("\"/>\n")
          }
          Some(TextContent(t)) => {
            write_indent_xml(buf, depth + 1)
            buf.write_string("<content>")
            buf.write_string(escape_xml_text(t))
            buf.write_string("</content>\n")
          }
          Some(XmlContent(el)) => {
            write_indent_xml(buf, depth + 1)
            buf.write_string("<content>")
            buf.write_string(el.to_xml_string())
            buf.write_string("</content>\n")
          }
          None => ()
        }
        write_indent_xml(buf, depth)
        buf.write_string("</send>\n")
      }
    }
    If(branches~, else_body~) =>
      if branches.is_empty() {
        buf.write_string("<if cond=\"false\"/>\n")
      } else {
        let (first_cond, first_body) = branches[0]
        buf.write_string("<if cond=\"")
        buf.write_string(escape_xml_attr(first_cond))
        buf.write_string("\">\n")
        for step in first_body {
          write_executable_xml(step, buf, depth + 1)
        }
        for i = 1; i < branches.length(); i = i + 1 {
          let (c, body) = branches[i]
          write_indent_xml(buf, depth + 1)
          buf.write_string("<elseif cond=\"")
          buf.write_string(escape_xml_attr(c))
          buf.write_string("\"/>\n")
          for step in body {
            write_executable_xml(step, buf, depth + 1)
          }
        }
        if !else_body.is_empty() {
          write_indent_xml(buf, depth + 1)
          buf.write_string("<else/>\n")
          for step in else_body {
            write_executable_xml(step, buf, depth + 1)
          }
        }
        write_indent_xml(buf, depth)
        buf.write_string("</if>\n")
      }
    ForEach(array_expr~, item~, index~, body~) => {
      buf.write_string("<foreach array=\"")
      buf.write_string(escape_xml_attr(array_expr))
      buf.write_string("\" item=\"")
      buf.write_string(escape_xml_attr(item))
      buf.write_char('"')
      match index {
        Some(ix) => {
          buf.write_string(" index=\"")
          buf.write_string(escape_xml_attr(ix))
          buf.write_char('"')
        }
        None => ()
      }
      buf.write_string(">\n")
      for step in body {
        write_executable_xml(step, buf, depth + 1)
      }
      write_indent_xml(buf, depth)
      buf.write_string("</foreach>\n")
    }
    Script(code~) => {
      buf.write_string("<script>")
      buf.write_string(escape_xml_text(code))
      buf.write_string("</script>\n")
    }
    Block(_) => ()
  }
}

///|
fn write_indent_xml(buf : StringBuilder, depth : Int32) -> Unit {
  for _i = 0; _i < depth; _i = _i + 1 {
    buf.write_string("  ")
  }
}

///|
fn join_spaces(items : Array[String]) -> String {
  let buf = StringBuilder()
  for i = 0; i < items.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(' ')
    }
    buf.write_string(items[i])
  }
  buf.to_string()
}

///|
fn write_datamodel_xml(
  decls : Array[DataDecl],
  buf : StringBuilder,
  depth : Int32,
) -> Unit {
  write_indent_xml(buf, depth)
  buf.write_string("<datamodel>\n")
  for d in decls {
    write_indent_xml(buf, depth + 1)
    buf.write_string("<data id=\"")
    buf.write_string(escape_xml_attr(d.id))
    buf.write_char('"')
    match d.expr {
      Some(e) => {
        buf.write_string(" expr=\"")
        buf.write_string(escape_xml_attr(e))
        buf.write_char('"')
      }
      None => ()
    }
    match d.src {
      Some(u) => {
        buf.write_string(" src=\"")
        buf.write_string(escape_xml_attr(u))
        buf.write_char('"')
      }
      None => ()
    }
    match d.content {
      Some(TextContent(t)) => {
        buf.write_char('>')
        buf.write_string(escape_xml_text(t))
        buf.write_string("</data>\n")
      }
      Some(XmlContent(el)) => {
        buf.write_string(">\n")
        write_indent_xml(buf, depth + 2)
        buf.write_string(el.to_xml_string())
        buf.write_string("\n")
        write_indent_xml(buf, depth + 1)
        buf.write_string("</data>\n")
      }
      Some(ExprContent(e)) => {
        buf.write_string(" expr=\"")
        buf.write_string(escape_xml_attr(e))
        buf.write_string("\"/>\n")
      }
      None => buf.write_string("/>\n")
    }
  }
  write_indent_xml(buf, depth)
  buf.write_string("</datamodel>\n")
}

///|
fn write_param_xml(p : Param, buf : StringBuilder, depth : Int32) -> Unit {
  write_indent_xml(buf, depth)
  buf.write_string("<param name=\"")
  buf.write_string(escape_xml_attr(p.name))
  buf.write_char('"')
  match p.expr {
    Some(e) => {
      buf.write_string(" expr=\"")
      buf.write_string(escape_xml_attr(e))
      buf.write_char('"')
    }
    None => ()
  }
  match p.location {
    Some(l) => {
      buf.write_string(" location=\"")
      buf.write_string(escape_xml_attr(l))
      buf.write_char('"')
    }
    None => ()
  }
  buf.write_string("/>\n")
}

///|
fn write_content_xml(
  c : ContentSpec,
  buf : StringBuilder,
  depth : Int32,
) -> Unit {
  write_indent_xml(buf, depth)
  match c {
    ExprContent(e) => {
      buf.write_string("<content expr=\"")
      buf.write_string(escape_xml_attr(e))
      buf.write_string("\"/>\n")
    }
    TextContent(t) => {
      buf.write_string("<content>")
      buf.write_string(escape_xml_text(t))
      buf.write_string("</content>\n")
    }
    XmlContent(el) => {
      buf.write_string("<content>")
      buf.write_string(el.to_xml_string())
      buf.write_string("</content>\n")
    }
  }
}

///|
fn write_invoke_xml(
  inv : InvokeSpec,
  buf : StringBuilder,
  depth : Int32,
) -> Unit {
  write_indent_xml(buf, depth)
  buf.write_string("<invoke")
  if !inv.invoke_type.is_empty() {
    buf.write_string(" type=\"")
    buf.write_string(escape_xml_attr(inv.invoke_type))
    buf.write_char('"')
  }
  match inv.typeexpr {
    Some(v) => {
      buf.write_string(" typeexpr=\"")
      buf.write_string(escape_xml_attr(v))
      buf.write_char('"')
    }
    None => ()
  }
  match inv.src {
    Some(v) => {
      buf.write_string(" src=\"")
      buf.write_string(escape_xml_attr(v))
      buf.write_char('"')
    }
    None => ()
  }
  match inv.srcexpr {
    Some(v) => {
      buf.write_string(" srcexpr=\"")
      buf.write_string(escape_xml_attr(v))
      buf.write_char('"')
    }
    None => ()
  }
  match inv.id {
    Some(v) => {
      buf.write_string(" id=\"")
      buf.write_string(escape_xml_attr(v))
      buf.write_char('"')
    }
    None => ()
  }
  match inv.idlocation {
    Some(v) => {
      buf.write_string(" idlocation=\"")
      buf.write_string(escape_xml_attr(v))
      buf.write_char('"')
    }
    None => ()
  }
  if !inv.namelist.is_empty() {
    buf.write_string(" namelist=\"")
    buf.write_string(escape_xml_attr(join_spaces(inv.namelist)))
    buf.write_char('"')
  }
  if inv.autoforward {
    buf.write_string(" autoforward=\"true\"")
  }
  if inv.params.is_empty() && inv.content is None && inv.finalize.is_empty() {
    buf.write_string("/>\n")
    return
  }
  buf.write_string(">\n")
  for p in inv.params {
    write_param_xml(p, buf, depth + 1)
  }
  match inv.content {
    Some(c) => write_content_xml(c, buf, depth + 1)
    None => ()
  }
  if !inv.finalize.is_empty() {
    write_indent_xml(buf, depth + 1)
    buf.write_string("<finalize>\n")
    for act in inv.finalize {
      write_executable_xml(act, buf, depth + 2)
    }
    write_indent_xml(buf, depth + 1)
    buf.write_string("</finalize>\n")
  }
  write_indent_xml(buf, depth)
  buf.write_string("</invoke>\n")
}

///|
fn write_donedata_xml(
  dd : DoneData,
  buf : StringBuilder,
  depth : Int32,
) -> Unit {
  write_indent_xml(buf, depth)
  if dd.params.is_empty() && dd.content is None {
    buf.write_string("<donedata/>\n")
    return
  }
  buf.write_string("<donedata>\n")
  for p in dd.params {
    write_param_xml(p, buf, depth + 1)
  }
  match dd.content {
    Some(c) => write_content_xml(c, buf, depth + 1)
    None => ()
  }
  write_indent_xml(buf, depth)
  buf.write_string("</donedata>\n")
}

///|
/// Emit one `<onentry>`/`<onexit>` element per `Block(...)` so W3C §3.8/§3.9
/// sibling block error isolation survives `to_scxml_xml` round-trips.
fn write_exec_blocks_xml(
  tag : String,
  acts : Array[Executable],
  buf : StringBuilder,
  depth : Int32,
) -> Unit {
  if acts.is_empty() {
    return
  }
  let mut pending_open = false
  for act in acts {
    match act {
      Block(body~) => {
        if pending_open {
          write_indent_xml(buf, depth)
          buf.write_string("</\{tag}>\n")
          pending_open = false
        }
        write_indent_xml(buf, depth)
        buf.write_string("<\{tag}>\n")
        for step in body {
          write_executable_xml(step, buf, depth + 1)
        }
        write_indent_xml(buf, depth)
        buf.write_string("</\{tag}>\n")
      }
      other => {
        if !pending_open {
          write_indent_xml(buf, depth)
          buf.write_string("<\{tag}>\n")
          pending_open = true
        }
        write_executable_xml(other, buf, depth + 1)
      }
    }
  }
  if pending_open {
    write_indent_xml(buf, depth)
    buf.write_string("</\{tag}>\n")
  }
}

///|
fn write_state_xml(st : StateNode, buf : StringBuilder, depth : Int32) -> Unit {
  let tag = match st.kind {
    Parallel => "parallel"
    Final => "final"
    History(_) => "history"
    Atomic | Compound => "state"
  }
  write_indent_xml(buf, depth)
  buf.write_char('<')
  buf.write_string(tag)
  buf.write_string(" id=\"")
  buf.write_string(escape_xml_attr(st.id))
  buf.write_char('"')
  match st.kind {
    History(Deep) => buf.write_string(" type=\"deep\"")
    History(Shallow) => buf.write_string(" type=\"shallow\"")
    _ => ()
  }
  if !st.initial_attr.is_empty() {
    buf.write_string(" initial=\"")
    buf.write_string(join_spaces(st.initial_attr))
    buf.write_char('"')
  }
  let is_empty = st.datamodel.is_empty() &&
    st.onentry.is_empty() &&
    st.onexit.is_empty() &&
    st.initial_transition is None &&
    st.transitions.is_empty() &&
    st.history_default is None &&
    st.invokes.is_empty() &&
    st.donedata is None &&
    st.children.is_empty()
  if is_empty {
    buf.write_string("/>\n")
    return
  }
  buf.write_string(">\n")
  if !st.datamodel.is_empty() {
    write_datamodel_xml(st.datamodel, buf, depth + 1)
  }
  match st.initial_transition {
    Some(tr) => {
      write_indent_xml(buf, depth + 1)
      buf.write_string("<initial>\n")
      write_transition_xml(tr, buf, depth + 2)
      write_indent_xml(buf, depth + 1)
      buf.write_string("</initial>\n")
    }
    None => ()
  }
  write_exec_blocks_xml("onentry", st.onentry, buf, depth + 1)
  write_exec_blocks_xml("onexit", st.onexit, buf, depth + 1)
  match st.history_default {
    Some(tr) => write_transition_xml(tr, buf, depth + 1)
    None => ()
  }
  for inv in st.invokes {
    write_invoke_xml(inv, buf, depth + 1)
  }
  match st.donedata {
    Some(dd) => write_donedata_xml(dd, buf, depth + 1)
    None => ()
  }
  for tr in st.transitions {
    write_transition_xml(tr, buf, depth + 1)
  }
  for ch in st.children {
    write_state_xml(ch, buf, depth + 1)
  }
  write_indent_xml(buf, depth)
  buf.write_string("</")
  buf.write_string(tag)
  buf.write_string(">\n")
}

///|
fn write_transition_xml(
  tr : Transition,
  buf : StringBuilder,
  depth : Int32,
) -> Unit {
  write_indent_xml(buf, depth)
  buf.write_string("<transition")
  if !tr.events.is_empty() {
    buf.write_string(" event=\"")
    buf.write_string(escape_xml_attr(join_spaces(tr.events)))
    buf.write_char('"')
  }
  match tr.cond {
    Some(c) => {
      buf.write_string(" cond=\"")
      buf.write_string(escape_xml_attr(c))
      buf.write_char('"')
    }
    None => ()
  }
  if !tr.targets.is_empty() {
    buf.write_string(" target=\"")
    buf.write_string(escape_xml_attr(join_spaces(tr.targets)))
    buf.write_char('"')
  }
  if tr.trans_type == Internal {
    buf.write_string(" type=\"internal\"")
  }
  if tr.actions.is_empty() {
    buf.write_string("/>\n")
  } else {
    buf.write_string(">\n")
    for act in tr.actions {
      write_executable_xml(act, buf, depth + 1)
    }
    write_indent_xml(buf, depth)
    buf.write_string("</transition>\n")
  }
}

///|
/// Export an `ScxmlDoc` to Mermaid `stateDiagram-v2` syntax with optional active-state highlighting.
pub fn to_mermaid(doc : ScxmlDoc, active~ : Array[String] = []) -> String {
  let buf = StringBuilder()
  buf.write_string("stateDiagram-v2\n")
  if !active.is_empty() {
    buf.write_string(
      "  classDef active fill:#dcfce7,stroke:#16a34a,stroke-width:2px,color:#14532d\n",
    )
  }
  let init_id : String? = if !doc.initial.is_empty() {
    Some(doc.initial[0])
  } else if !doc.states.is_empty() {
    Some(doc.states[0].id)
  } else {
    None
  }
  match init_id {
    Some(id) => buf.write_string("  [*] --> \{id}\n")
    None => ()
  }
  for s in doc.states {
    write_mermaid_state(s, buf, 1, active)
  }
  for s in doc.all_states() {
    if s.kind == Final && s.parent_id is None {
      buf.write_string("  \{s.id} --> [*]\n")
    }
    for tr in s.transitions {
      let lbl = format_transition_label(tr)
      for t in tr.targets {
        if lbl.is_empty() {
          buf.write_string("  \{s.id} --> \{t}\n")
        } else {
          buf.write_string("  \{s.id} --> \{t} : \{lbl}\n")
        }
      }
    }
  }
  for sid in active {
    buf.write_string("  class \{sid} active\n")
  }
  buf.to_string()
}

///|
fn write_mermaid_state(
  st : StateNode,
  buf : StringBuilder,
  depth : Int32,
  active : Array[String],
) -> Unit {
  match st.kind {
    Compound => {
      write_indent_xml(buf, depth)
      buf.write_string("state \{st.id} {\n")
      if !st.initial_attr.is_empty() {
        write_indent_xml(buf, depth + 1)
        buf.write_string("[*] --> \{st.initial_attr[0]}\n")
      }
      for ch in st.children {
        write_mermaid_state(ch, buf, depth + 1, active)
      }
      write_indent_xml(buf, depth)
      buf.write_string("}\n")
    }
    Parallel => {
      write_indent_xml(buf, depth)
      buf.write_string("state \{st.id} {\n")
      for i = 0; i < st.children.length(); i = i + 1 {
        if i > 0 {
          write_indent_xml(buf, depth + 1)
          buf.write_string("--\n")
        }
        write_mermaid_state(st.children[i], buf, depth + 1, active)
      }
      write_indent_xml(buf, depth)
      buf.write_string("}\n")
    }
    History(Deep) => {
      write_indent_xml(buf, depth)
      buf.write_string("state \"H*\" as \{st.id}\n")
    }
    History(Shallow) => {
      write_indent_xml(buf, depth)
      buf.write_string("state \"H\" as \{st.id}\n")
    }
    Final | Atomic => ()
  }
}

///|
fn format_transition_label(tr : Transition) -> String {
  let buf = StringBuilder()
  if !tr.events.is_empty() {
    buf.write_string(join_spaces(tr.events))
  }
  match tr.cond {
    Some(c) => {
      if !buf.is_empty() {
        buf.write_char(' ')
      }
      buf.write_char('[')
      buf.write_string(c)
      buf.write_char(']')
    }
    None => ()
  }
  buf.to_string()
}

///|
/// Export an `ScxmlDoc` to Graphviz DOT format with nested clusters & active highlights.
pub fn to_dot(doc : ScxmlDoc, active~ : Array[String] = []) -> String {
  let buf = StringBuilder()
  let title = match doc.name {
    Some(n) => n
    None => "scxml"
  }
  buf.write_string("digraph \"\{title}\" {\n")
  buf.write_string("  compound=true;\n")
  buf.write_string(
    "  node [shape=box, style=\"rounded,filled\", fillcolor=\"#f8fafc\", fontname=\"sans-serif\"];\n",
  )
  for s in doc.states {
    write_dot_state(s, buf, 1, active)
  }
  for s in doc.all_states() {
    for tr in s.transitions {
      let lbl = format_transition_label(tr)
      for t in tr.targets {
        buf.write_string("  \"\{s.id}\" -> \"\{t}\"")
        if !lbl.is_empty() {
          buf.write_string(" [label=\"\{escape_xml_attr(lbl)}\"]")
        }
        buf.write_string(";\n")
      }
    }
  }
  buf.write_string("}\n")
  buf.to_string()
}

///|
fn write_dot_state(
  st : StateNode,
  buf : StringBuilder,
  depth : Int32,
  active : Array[String],
) -> Unit {
  let is_act = active.contains(st.id)
  match st.kind {
    Compound | Parallel => {
      write_indent_xml(buf, depth)
      buf.write_string("subgraph \"cluster_\{st.id}\" {\n")
      write_indent_xml(buf, depth + 1)
      let tag = if st.kind == Parallel { " (parallel)" } else { "" }
      buf.write_string("label=\"\{st.id}\{tag}\";\n")
      write_indent_xml(buf, depth + 1)
      let style = if st.kind == Parallel { "dashed" } else { "rounded" }
      let color = if is_act { "#16a34a" } else { "#64748b" }
      buf.write_string("style=\"\{style}\"; color=\"\{color}\";\n")
      for ch in st.children {
        write_dot_state(ch, buf, depth + 1, active)
      }
      write_indent_xml(buf, depth)
      buf.write_string("}\n")
    }
    Final => {
      write_indent_xml(buf, depth)
      let fill = if is_act { "#dcfce7" } else { "#fee2e2" }
      buf.write_string(
        "\"\{st.id}\" [shape=doublecircle, fillcolor=\"\{fill}\"];\n",
      )
    }
    History(hk) => {
      write_indent_xml(buf, depth)
      let lbl = if hk == Deep { "H*" } else { "H" }
      buf.write_string(
        "\"\{st.id}\" [shape=circle, label=\"\{lbl}\", fillcolor=\"#fef3c7\"];\n",
      )
    }
    Atomic => {
      write_indent_xml(buf, depth)
      if is_act {
        buf.write_string(
          "\"\{st.id}\" [fillcolor=\"#dcfce7\", color=\"#16a34a\", penwidth=2];\n",
        )
      } else {
        buf.write_string("\"\{st.id}\";\n")
      }
    }
  }
}

///|
/// Render a standalone, zero-dependency SVG statechart diagram for `doc`
/// with optional active-state highlighting.
pub fn to_svg(doc : ScxmlDoc, active~ : Array[String] = []) -> String {
  let all = doc.all_states()
  let box_w = 150
  let box_h = 46
  let col_gap = 60
  let row_gap = 44
  let cols = if all.length() <= 3 {
    if all.is_empty() {
      1
    } else {
      all.length()
    }
  } else {
    3
  }
  let rows = (all.length() + cols - 1) / cols
  let width = 40 + cols * (box_w + col_gap)
  let height = 70 + rows * (box_h + row_gap)

  let coords : Map[String, (Int32, Int32)] = Map([])
  for i = 0; i < all.length(); i = i + 1 {
    let col = i % cols
    let row = i / cols
    let x = 30 + col * (box_w + col_gap)
    let y = 50 + row * (box_h + row_gap)
    coords.set(all[i].id, (x, y))
  }

  let buf = StringBuilder()
  buf.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\{width}\" height=\"\{height}\" viewBox=\"0 0 \{width} \{height}\">\n",
  )
  buf.write_string(
    "  <defs><marker id=\"arrow\" viewBox=\"0 0 10 10\" refX=\"9\" refY=\"5\" markerWidth=\"6\" markerHeight=\"6\" orient=\"auto-start-reverse\"><path d=\"M 0 0 L 10 5 L 0 10 z\" fill=\"#475569\"/></marker></defs>\n",
  )
  buf.write_string(
    "  <rect width=\"100%\" height=\"100%\" fill=\"#ffffff\"/>\n",
  )
  let title = match doc.name {
    Some(n) => "MoonSCXML: \{n}"
    None => "MoonSCXML Statechart"
  }
  buf.write_string(
    "  <text x=\"20\" y=\"28\" font-family=\"sans-serif\" font-size=\"15\" font-weight=\"bold\" fill=\"#0f172a\">\{escape_xml_attr(title)}</text>\n",
  )

  // Draw transition edges
  for st in all {
    match coords.get(st.id) {
      Some((sx, sy)) =>
        for tr in st.transitions {
          let lbl = format_transition_label(tr)
          for tid in tr.targets {
            match coords.get(tid) {
              Some((tx, ty)) => {
                let x1 = sx + box_w / 2
                let y1 = sy + box_h / 2
                let x2 = tx + box_w / 2
                let y2 = ty + box_h / 2
                let mx = (x1 + x2) / 2
                let my = (y1 + y2) / 2 - 8
                buf.write_string(
                  "  <line x1=\"\{x1}\" y1=\"\{y1}\" x2=\"\{x2}\" y2=\"\{y2}\" stroke=\"#64748b\" stroke-width=\"1.5\" marker-end=\"url(#arrow)\"/>\n",
                )
                if !lbl.is_empty() {
                  buf.write_string(
                    "  <text x=\"\{mx}\" y=\"\{my}\" font-family=\"sans-serif\" font-size=\"10\" fill=\"#334155\" text-anchor=\"middle\">\{escape_xml_attr(lbl)}</text>\n",
                  )
                }
              }
              None => ()
            }
          }
        }
      None => ()
    }
  }

  // Draw state nodes
  for st in all {
    match coords.get(st.id) {
      Some((x, y)) => {
        let is_act = active.contains(st.id)
        let (fill, stroke) = if is_act {
          ("#dcfce7", "#16a34a")
        } else {
          match st.kind {
            Parallel => ("#eff6ff", "#2563eb")
            Final => ("#fef2f2", "#dc2626")
            History(_) => ("#fef9c3", "#ca8a04")
            Compound => ("#f1f5f9", "#475569")
            Atomic => ("#ffffff", "#334155")
          }
        }
        let dash = if st.kind == Parallel {
          " stroke-dasharray=\"5,3\""
        } else {
          ""
        }
        buf.write_string(
          "  <rect x=\"\{x}\" y=\"\{y}\" width=\"\{box_w}\" height=\"\{box_h}\" rx=\"8\" fill=\"\{fill}\" stroke=\"\{stroke}\" stroke-width=\"2\"\{dash}/>\n",
        )
        let cx = x + box_w / 2
        let cy = y + 28
        buf.write_string(
          "  <text x=\"\{cx}\" y=\"\{cy}\" font-family=\"sans-serif\" font-size=\"12\" font-weight=\"600\" fill=\"#0f172a\" text-anchor=\"middle\">\{escape_xml_attr(st.id)}</text>\n",
        )
      }
      None => ()
    }
  }
  buf.write_string("</svg>\n")
  buf.to_string()
}
