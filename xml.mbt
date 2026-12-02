///|
/// Pure MoonBit XML 1.0 parser and serializer tailored for W3C SCXML 1.0 documents.
/// Supports XML declarations, comments, CDATA, processing instructions, DOCTYPE,
/// namespaces, standard & numeric character entities, and exact source spans.

///|
#derive(Eq, Debug)
pub(all) enum XmlNode {
  Elem(XmlElement)
  Text(String)
}

///|
#derive(Eq, Debug)
pub(all) struct XmlAttr {
  name : String
  value : String
}

///|
#derive(Eq, Debug)
pub(all) struct XmlElement {
  tag : String
  attrs : Array[XmlAttr]
  children : Array[XmlNode]
  span : Span
}

///|
pub fn XmlElement::local_name(self : XmlElement) -> String {
  match self.tag.find(":") {
    Some(idx) => self.tag.clamped_view(start=idx + 1).to_owned()
    None => self.tag
  }
}

///|
pub fn XmlElement::attr(self : XmlElement, name : String) -> String? {
  for a in self.attrs {
    if a.name == name {
      return Some(a.value)
    }
  }
  None
}

///|
pub fn XmlElement::child_elements(self : XmlElement) -> Array[XmlElement] {
  let out : Array[XmlElement] = []
  for ch in self.children {
    match ch {
      Elem(e) => out.push(e)
      Text(_) => ()
    }
  }
  out
}

///|
pub fn XmlElement::text_content(self : XmlElement) -> String {
  let buf = StringBuilder()
  for ch in self.children {
    match ch {
      Text(t) => buf.write_string(t)
      Elem(e) => buf.write_string(e.text_content())
    }
  }
  buf.to_string()
}

///|
priv struct XmlParser {
  chars : Array[Char]
  mut pos : Int32
  mut line : Int32
  mut col : Int32
}

///|
fn XmlParser::new(src : String) -> XmlParser {
  let chars = src.to_array()
  // Skip UTF-8 BOM if present
  let start_pos = if !chars.is_empty() && chars[0] == '\u{FEFF}' {
    1
  } else {
    0
  }
  { chars, pos: start_pos, line: 1, col: 1, }
}

///|
fn XmlParser::position(self : XmlParser) -> Position {
  Position::new(self.pos, self.line, self.col)
}

///|
fn XmlParser::eof(self : XmlParser) -> Bool {
  self.pos >= self.chars.length()
}

///|
fn XmlParser::peek(self : XmlParser) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

///|
fn XmlParser::advance(self : XmlParser) -> Char? {
  if self.pos >= self.chars.length() {
    return None
  }
  let ch = self.chars[self.pos]
  self.pos += 1
  if ch == '\n' {
    self.line += 1
    self.col = 1
  } else {
    self.col += 1
  }
  Some(ch)
}

///|
fn XmlParser::starts_with(self : XmlParser, s : String) -> Bool {
  let pat = s.to_array()
  if self.pos + pat.length() > self.chars.length() {
    return false
  }
  for i = 0; i < pat.length(); i = i + 1 {
    if self.chars[self.pos + i] != pat[i] {
      return false
    }
  }
  true
}

///|
fn XmlParser::consume_str(self : XmlParser, s : String) -> Unit {
  let n = s.to_array().length()
  for _i = 0; _i < n; _i = _i + 1 {
    ignore(self.advance())
  }
}

///|
fn is_xml_ws(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r' || c == '\n'
}

///|
fn is_xml_name_char(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '_' ||
  c == '-' ||
  c == ':' ||
  c == '.'
}

///|
fn XmlParser::skip_ws(self : XmlParser) -> Unit {
  while !self.eof() {
    match self.peek() {
      Some(c) if is_xml_ws(c) => ignore(self.advance())
      _ => break
    }
  }
}

///|
fn XmlParser::skip_prolog_misc(self : XmlParser) -> Unit raise ScxmlError {
  while !self.eof() {
    self.skip_ws()
    if self.starts_with("<!--") {
      self.skip_comment()
    } else if self.starts_with("<?") {
      self.skip_pi()
    } else if self.starts_with("<!DOCTYPE") || self.starts_with("<!doctype") {
      self.skip_doctype()
    } else {
      break
    }
  }
}

///|
fn XmlParser::skip_comment(self : XmlParser) -> Unit raise ScxmlError {
  let start = self.position()
  self.consume_str("<!--")
  while !self.eof() {
    if self.starts_with("-->") {
      self.consume_str("-->")
      return
    }
    ignore(self.advance())
  }
  raise ScxmlError::new(
    XmlError,
    "unterminated XML comment",
    span=Some(Span::new(start, self.position())),
  )
}

///|
fn XmlParser::skip_pi(self : XmlParser) -> Unit raise ScxmlError {
  let start = self.position()
  self.consume_str("<?")
  while !self.eof() {
    if self.starts_with("?>") {
      self.consume_str("?>")
      return
    }
    ignore(self.advance())
  }
  raise ScxmlError::new(
    XmlError,
    "unterminated XML processing instruction",
    span=Some(Span::new(start, self.position())),
  )
}

///|
fn XmlParser::skip_doctype(self : XmlParser) -> Unit raise ScxmlError {
  let start = self.position()
  self.consume_str("<!")
  let mut depth = 1
  while !self.eof() && depth > 0 {
    match self.advance() {
      Some('<') => depth += 1
      Some('>') => depth -= 1
      Some('"') =>
        while !self.eof() && self.advance() != Some('"') {
          ()
        }
      Some('\'') =>
        while !self.eof() && self.advance() != Some('\'') {
          ()
        }
      _ => ()
    }
  }
  if depth != 0 {
    raise ScxmlError::new(
      XmlError,
      "unterminated DOCTYPE declaration",
      span=Some(Span::new(start, self.position())),
    )
  }
}

///|
fn XmlParser::parse_name(self : XmlParser) -> String raise ScxmlError {
  let start = self.position()
  let buf = StringBuilder()
  while !self.eof() {
    match self.peek() {
      Some(c) if is_xml_name_char(c) => {
        buf.write_char(c)
        ignore(self.advance())
      }
      _ => break
    }
  }
  let name = buf.to_string()
  if name.is_empty() {
    raise ScxmlError::new(
      XmlError,
      "expected XML identifier",
      span=Some(Span::new(start, self.position())),
    )
  }
  name
}

///|
fn XmlParser::parse_attr_value(self : XmlParser) -> String raise ScxmlError {
  let start = self.position()
  let quote = match self.advance() {
    Some('"') => '"'
    Some('\'') => '\''
    _ =>
      raise ScxmlError::new(
        XmlError,
        "expected '\"' or '\\'' for XML attribute value",
        span=Some(Span::new(start, self.position())),
      )
  }
  let buf = StringBuilder()
  while !self.eof() {
    let ch = self.advance().unwrap()
    if ch == quote {
      return decode_xml_entities(buf.to_string())
    }
    buf.write_char(ch)
  }
  raise ScxmlError::new(
    XmlError,
    "unterminated XML attribute value",
    span=Some(Span::new(start, self.position())),
  )
}

///|
fn XmlParser::parse_cdata(self : XmlParser) -> String raise ScxmlError {
  let start = self.position()
  self.consume_str("<![CDATA[")
  let buf = StringBuilder()
  while !self.eof() {
    if self.starts_with("]]>") {
      self.consume_str("]]>")
      return buf.to_string()
    }
    buf.write_char(self.advance().unwrap())
  }
  raise ScxmlError::new(
    XmlError,
    "unterminated CDATA section",
    span=Some(Span::new(start, self.position())),
  )
}

///|
fn XmlParser::parse_element(self : XmlParser) -> XmlElement raise ScxmlError {
  let start = self.position()
  if self.advance() != Some('<') {
    raise ScxmlError::new(
      XmlError,
      "expected '<' to start XML element",
      span=Some(Span::new(start, self.position())),
    )
  }
  let tag = self.parse_name()
  let attrs : Array[XmlAttr] = []
  while !self.eof() {
    self.skip_ws()
    if self.starts_with("/>") {
      self.consume_str("/>")
      return {
        tag,
        attrs,
        children: [],
        span: Span::new(start, self.position()),
      }
    }
    if self.peek() == Some('>') {
      ignore(self.advance())
      break
    }
    let attr_name = self.parse_name()
    self.skip_ws()
    if self.advance() != Some('=') {
      raise ScxmlError::new(
        XmlError,
        "expected '=' after attribute '\{attr_name}'",
        span=Some(Span::new(start, self.position())),
      )
    }
    self.skip_ws()
    let attr_val = self.parse_attr_value()
    attrs.push({ name: attr_name, value: attr_val, })
  }

  let children : Array[XmlNode] = []
  while !self.eof() {
    if self.starts_with("</") {
      self.consume_str("</")
      let close_tag = self.parse_name()
      self.skip_ws()
      if self.advance() != Some('>') {
        raise ScxmlError::new(
          XmlError,
          "expected '>' in closing tag '</\{close_tag}>'",
          span=Some(Span::new(start, self.position())),
        )
      }
      if close_tag != tag {
        raise ScxmlError::new(
          XmlError,
          "mismatched XML closing tag: expected '</\{tag}>', got '</\{close_tag}>'",
          span=Some(Span::new(start, self.position())),
        )
      }
      return { tag, attrs, children, span: Span::new(start, self.position()), }
    } else if self.starts_with("<!--") {
      self.skip_comment()
    } else if self.starts_with("<![CDATA[") {
      children.push(Text(self.parse_cdata()))
    } else if self.starts_with("<?") {
      self.skip_pi()
    } else if self.peek() == Some('<') {
      children.push(Elem(self.parse_element()))
    } else {
      let buf = StringBuilder()
      while !self.eof() && self.peek() != Some('<') {
        buf.write_char(self.advance().unwrap())
      }
      let decoded = decode_xml_entities(buf.to_string())
      if !decoded.is_empty() {
        children.push(Text(decoded))
      }
    }
  }
  raise ScxmlError::new(
    XmlError,
    "unclosed XML element '<\{tag}>'",
    span=Some(Span::new(start, self.position())),
  )
}

///|
/// Parse an XML 1.0 document string and return its root `XmlElement`.
pub fn parse_xml(src : String) -> XmlElement raise ScxmlError {
  let p = XmlParser::new(src)
  p.skip_prolog_misc()
  if p.eof() {
    raise ScxmlError::new(XmlError, "empty XML document")
  }
  p.parse_element()
}

///|
fn decode_xml_entities(s : String) -> String {
  if !s.contains("&") {
    return s
  }
  let chars = s.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '&' {
      let mut semi = -1
      let limit = if i + 12 < chars.length() { i + 12 } else { chars.length() }
      for j = i + 1; j < limit; j = j + 1 {
        if chars[j] == ';' {
          semi = j
          break
        }
      }
      if semi > i + 1 {
        let ent = s.clamped_view(start=i + 1, end=semi).to_owned()
        let decoded : String? = match ent {
          "amp" => Some("&")
          "lt" => Some("<")
          "gt" => Some(">")
          "quot" => Some("\"")
          "apos" => Some("'")
          _ =>
            if ent.has_prefix("#x") || ent.has_prefix("#X") {
              let hex = ent.clamped_view(start=2).to_owned()
              let parsed : Result[Int32, Error] = Ok(
                @string.parse_int(hex, radix=16),
              ) catch {
                e => Err(e)
              }
              match parsed {
                Ok(cp) if cp > 0 && cp <= 0x10FFFF => {
                  let b = StringBuilder()
                  b.write_char(Int32::unsafe_to_char(cp))
                  Some(b.to_string())
                }
                _ => None
              }
            } else if ent.has_prefix("#") {
              let dec = ent.clamped_view(start=1).to_owned()
              let parsed : Result[Int32, Error] = Ok(
                @string.parse_int(dec, radix=10),
              ) catch {
                e => Err(e)
              }
              match parsed {
                Ok(cp) if cp > 0 && cp <= 0x10FFFF => {
                  let b = StringBuilder()
                  b.write_char(Int32::unsafe_to_char(cp))
                  Some(b.to_string())
                }
                _ => None
              }
            } else {
              None
            }
        }
        match decoded {
          Some(rep) => {
            buf.write_string(rep)
            i = semi + 1
            continue
          }
          None => ()
        }
      }
    }
    buf.write_char(chars[i])
    i += 1
  }
  buf.to_string()
}

///|
/// Escape XML text/attribute content cleanly.
pub fn escape_xml_attr(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    match ch {
      '&' => buf.write_string("&amp;")
      '<' => buf.write_string("&lt;")
      '>' => buf.write_string("&gt;")
      '"' => buf.write_string("&quot;")
      '\'' => buf.write_string("&apos;")
      c => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// Serialize an `XmlElement` back into XML text.
pub fn XmlElement::to_xml_string(self : XmlElement) -> String {
  let buf = StringBuilder()
  write_xml_elem(self, buf)
  buf.to_string()
}

///|
fn write_xml_elem(elem : XmlElement, buf : StringBuilder) -> Unit {
  buf.write_char('<')
  buf.write_string(elem.tag)
  for a in elem.attrs {
    buf.write_char(' ')
    buf.write_string(a.name)
    buf.write_string("=\"")
    buf.write_string(escape_xml_attr(a.value))
    buf.write_char('"')
  }
  if elem.children.is_empty() {
    buf.write_string("/>")
    return
  }
  buf.write_char('>')
  for ch in elem.children {
    match ch {
      Text(t) => buf.write_string(escape_xml_attr(t))
      Elem(e) => write_xml_elem(e, buf)
    }
  }
  buf.write_string("</")
  buf.write_string(elem.tag)
  buf.write_char('>')
}
