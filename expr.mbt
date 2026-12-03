///|
/// Embedded ECMAScript-subset expression & statement engine for W3C SCXML 1.0 datamodel.
///
/// Supports SCXML `In('state')` predicate, `typeof`, `in`, member/index access,
/// array/object/string methods, arithmetic/logical/comparison/ternary operators,
/// `<script>` statements (`var`, assignments, `++`, `+=`, `if`, `for`),
/// JSON conversion, and W3C read-only system variable protection (`_sessionid`,
/// `_name`, `_ioprocessors`, `_event`, `_x`).

///|
#derive(Eq, Debug)
pub(all) enum DmValue {
  DUndefined
  DNull
  DBool(Bool)
  DNumber(Double)
  DString(String)
  DArray(Array[DmValue])
  DObject(Map[String, DmValue])
  DFunc(Array[String], String)
}

///|
pub fn DmValue::is_truthy(self : DmValue) -> Bool {
  match self {
    DUndefined | DNull => false
    DBool(b) => b
    DNumber(n) => n != 0.0 && !n.is_nan()
    DString(s) => !s.is_empty()
    DArray(_) | DObject(_) | DFunc(_, _) => true
  }
}

///|
pub fn DmValue::typeof_str(self : DmValue) -> String {
  match self {
    DUndefined => "undefined"
    DNull => "object"
    DBool(_) => "boolean"
    DNumber(_) => "number"
    DString(_) => "string"
    DArray(_) | DObject(_) => "object"
    DFunc(_, _) => "function"
  }
}

///|
pub fn DmValue::to_js_string(self : DmValue) -> String {
  match self {
    DUndefined => "undefined"
    DNull => "null"
    DBool(b) => if b { "true" } else { "false" }
    DNumber(n) => {
      if n.is_nan() {
        return "NaN"
      }
      let i = n.to_int64()
      if i.to_double() == n &&
        n >= -9007199254740991.0 &&
        n <= 9007199254740991.0 {
        "\{i}"
      } else {
        "\{n}"
      }
    }
    DString(s) => s
    DArray(items) => {
      let buf = StringBuilder()
      for i = 0; i < items.length(); i = i + 1 {
        if i > 0 {
          buf.write_char(',')
        }
        buf.write_string(items[i].to_js_string())
      }
      buf.to_string()
    }
    DObject(_) => "[object Object]"
    DFunc(_, _) => "[Function]"
  }
}

///|
pub fn DmValue::to_number(self : DmValue) -> Double {
  match self {
    DUndefined => 0.0 / 0.0
    DNull => 0.0
    DBool(b) => if b { 1.0 } else { 0.0 }
    DNumber(n) => n
    DString(s) => {
      let t = s.trim().to_owned()
      if t.is_empty() {
        return 0.0
      }
      let res : Result[Double, Error] = Ok(@string.parse_double(t)) catch {
        e => Err(e)
      }
      match res {
        Ok(d) => d
        Err(_) => 0.0 / 0.0
      }
    }
    DArray([]) => 0.0
    DArray([single]) => single.to_number()
    DArray(_) | DObject(_) | DFunc(_, _) => 0.0 / 0.0
  }
}

///|
pub fn DmValue::to_json(self : DmValue) -> Json {
  match self {
    DUndefined | DNull => Json::null()
    DBool(b) => Json::boolean(b)
    DNumber(n) => {
      let i = n.to_int64()
      if i.to_double() == n &&
        n >= -9007199254740991.0 &&
        n <= 9007199254740991.0 {
        Json::number(n, repr="\{i}")
      } else {
        Json::number(n)
      }
    }
    DString(s) => Json::string(s)
    DArray(items) => {
      let out : Array[Json] = []
      for it in items {
        out.push(it.to_json())
      }
      Json::array(out)
    }
    DObject(map) => {
      let obj : Map[String, Json] = Map([])
      for k, v in map {
        if !(v is DUndefined) {
          obj.set(k, v.to_json())
        }
      }
      Json::object(obj)
    }
    DFunc(_, _) => Json::null()
  }
}

///|
pub fn DmValue::from_json(j : Json) -> DmValue {
  match j {
    Null => DNull
    True => DBool(true)
    False => DBool(false)
    Number(d, ..) => DNumber(d)
    String(s) => DString(s)
    Array(items) => {
      let out : Array[DmValue] = []
      for it in items {
        out.push(DmValue::from_json(it))
      }
      DArray(out)
    }
    Object(map) => {
      let out : Map[String, DmValue] = Map([])
      for k, v in map {
        out.set(k, DmValue::from_json(v))
      }
      DObject(out)
    }
  }
}

///|
/// Deep-clone a `DmValue` (used for state-space model-checker snapshots).
pub fn DmValue::clone_val(self : DmValue) -> DmValue {
  match self {
    DUndefined | DNull | DBool(_) | DNumber(_) | DString(_) | DFunc(_, _) =>
      self
    DArray(items) => {
      let out : Array[DmValue] = []
      for it in items {
        out.push(it.clone_val())
      }
      DArray(out)
    }
    DObject(map) => {
      let out : Map[String, DmValue] = Map([])
      for k, v in map {
        out.set(k, v.clone_val())
      }
      DObject(out)
    }
  }
}

///|
pub impl Show for DmValue with fn output(self, logger) {
  logger.write_string(self.to_js_string())
}

///|
/// Runtime datamodel environment holding variables + `In(state)` callback.
pub struct DataEnv {
  vars : Map[String, DmValue]
  system_vars : Map[String, DmValue]
}

///|
pub fn DataEnv::new() -> DataEnv {
  { vars: Map([]), system_vars: Map([]), }
}

///|
pub fn DataEnv::clone_env(self : DataEnv) -> DataEnv {
  let v : Map[String, DmValue] = Map([])
  for k, val in self.vars {
    v.set(k, val.clone_val())
  }
  let sv : Map[String, DmValue] = Map([])
  for k, val in self.system_vars {
    sv.set(k, val.clone_val())
  }
  { vars: v, system_vars: sv, }
}

///|
pub fn is_system_var(name : String) -> Bool {
  name == "_sessionid" ||
  name == "_name" ||
  name == "_ioprocessors" ||
  name == "_event" ||
  name == "_x"
}

///|
pub fn DataEnv::get(self : DataEnv, name : String) -> DmValue? {
  match self.system_vars.get(name) {
    Some(v) => Some(v)
    None => self.vars.get(name)
  }
}

///|
pub fn DataEnv::declare_var(
  self : DataEnv,
  name : String,
  val : DmValue,
) -> Unit {
  if !is_system_var(name) {
    self.vars.set(name, val)
  }
}

///|
pub fn DataEnv::set_system(
  self : DataEnv,
  name : String,
  val : DmValue,
) -> Unit {
  self.system_vars.set(name, val)
}

///|
/// Lexer tokens for embedded ECMAScript-subset expressions & scripts.
#derive(Eq)
priv enum JsTok {
  Eof
  Ident(String)
  Num(Double)
  Str(String)
  Plus
  Minus
  Star
  Slash
  Percent
  PlusPlus
  MinusMinus
  PlusEq
  MinusEq
  StarEq
  SlashEq
  Eq
  EqEq
  EqEqEq
  Neq
  NeqEq
  Lt
  Lte
  Gt
  Gte
  AndAnd
  OrOr
  Bang
  Question
  Colon
  Semi
  Comma
  Dot
  LParen
  RParen
  LBrack
  RBrack
  LBrace
  RBrace
}

///|
fn tokenize_js(src : String) -> Array[JsTok] raise ScxmlError {
  let chars = src.to_array()
  let out : Array[JsTok] = []
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if is_xml_ws(c) {
      i += 1
      continue
    }
    // Line comment `//`
    if c == '/' && i + 1 < chars.length() && chars[i + 1] == '/' {
      i += 2
      while i < chars.length() && chars[i] != '\n' {
        i += 1
      }
      continue
    }
    // Block comment `/* ... */`
    if c == '/' && i + 1 < chars.length() && chars[i + 1] == '*' {
      i += 2
      while i + 1 < chars.length() && !(chars[i] == '*' && chars[i + 1] == '/') {
        i += 1
      }
      i += 2
      continue
    }
    // String literal
    if c == '\'' || c == '"' {
      let quote = c
      i += 1
      let buf = StringBuilder()
      while i < chars.length() && chars[i] != quote {
        if chars[i] == '\\' && i + 1 < chars.length() {
          i += 1
          match chars[i] {
            'n' => buf.write_char('\n')
            'r' => buf.write_char('\r')
            't' => buf.write_char('\t')
            '\\' => buf.write_char('\\')
            '\'' => buf.write_char('\'')
            '"' => buf.write_char('"')
            other => buf.write_char(other)
          }
          i += 1
        } else {
          buf.write_char(chars[i])
          i += 1
        }
      }
      if i >= chars.length() {
        raise ScxmlError::new(
          ExprError,
          "unterminated string literal in expression",
        )
      }
      i += 1
      out.push(Str(buf.to_string()))
      continue
    }
    // Number literal
    if (c >= '0' && c <= '9') ||
      (
        c == '.' &&
        i + 1 < chars.length() &&
        chars[i + 1] >= '0' &&
        chars[i + 1] <= '9'
      ) {
      let start = i
      if c == '0' &&
        i + 1 < chars.length() &&
        (chars[i + 1] == 'x' || chars[i + 1] == 'X') {
        i += 2
        let mut v : Int64 = 0L
        while i < chars.length() {
          let hc = chars[i]
          if hc >= '0' && hc <= '9' {
            v = v * 16L + (hc.to_int() - '0'.to_int()).to_int64()
            i += 1
          } else if hc >= 'a' && hc <= 'f' {
            v = v * 16L + (hc.to_int() - 'a'.to_int() + 10).to_int64()
            i += 1
          } else if hc >= 'A' && hc <= 'F' {
            v = v * 16L + (hc.to_int() - 'A'.to_int() + 10).to_int64()
            i += 1
          } else {
            break
          }
        }
        out.push(Num(v.to_double()))
        continue
      }
      while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
        i += 1
      }
      if i < chars.length() && chars[i] == '.' {
        i += 1
        while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
          i += 1
        }
      }
      if i < chars.length() && (chars[i] == 'e' || chars[i] == 'E') {
        i += 1
        if i < chars.length() && (chars[i] == '+' || chars[i] == '-') {
          i += 1
        }
        while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
          i += 1
        }
      }
      let num_s = src.clamped_view(start~, end=i).to_owned()
      let parsed : Result[Double, Error] = Ok(@string.parse_double(num_s)) catch {
        e => Err(e)
      }
      match parsed {
        Ok(d) => out.push(Num(d))
        Err(_) => raise ScxmlError::new(ExprError, "invalid number '\{num_s}'")
      }
      continue
    }
    // Identifier / keyword
    if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '$' {
      let start = i
      i += 1
      while i < chars.length() {
        let nc = chars[i]
        if (nc >= 'a' && nc <= 'z') ||
          (nc >= 'A' && nc <= 'Z') ||
          (nc >= '0' && nc <= '9') ||
          nc == '_' ||
          nc == '$' {
          i += 1
        } else {
          break
        }
      }
      out.push(Ident(src.clamped_view(start~, end=i).to_owned()))
      continue
    }
    // Multi-char operators
    let next : Char? = if i + 1 < chars.length() {
      Some(chars[i + 1])
    } else {
      None
    }
    let next2 : Char? = if i + 2 < chars.length() {
      Some(chars[i + 2])
    } else {
      None
    }
    match (c, next, next2) {
      ('=', Some('='), Some('=')) => {
        out.push(EqEqEq)
        i += 3
      }
      ('!', Some('='), Some('=')) => {
        out.push(NeqEq)
        i += 3
      }
      ('=', Some('='), _) => {
        out.push(EqEq)
        i += 2
      }
      ('!', Some('='), _) => {
        out.push(Neq)
        i += 2
      }
      ('<', Some('='), _) => {
        out.push(Lte)
        i += 2
      }
      ('>', Some('='), _) => {
        out.push(Gte)
        i += 2
      }
      ('&', Some('&'), _) => {
        out.push(AndAnd)
        i += 2
      }
      ('|', Some('|'), _) => {
        out.push(OrOr)
        i += 2
      }
      ('+', Some('+'), _) => {
        out.push(PlusPlus)
        i += 2
      }
      ('-', Some('-'), _) => {
        out.push(MinusMinus)
        i += 2
      }
      ('+', Some('='), _) => {
        out.push(PlusEq)
        i += 2
      }
      ('-', Some('='), _) => {
        out.push(MinusEq)
        i += 2
      }
      ('*', Some('='), _) => {
        out.push(StarEq)
        i += 2
      }
      ('/', Some('='), _) => {
        out.push(SlashEq)
        i += 2
      }
      _ => {
        let tok : JsTok = match c {
          '+' => Plus
          '-' => Minus
          '*' => Star
          '/' => Slash
          '%' => Percent
          '=' => Eq
          '<' => Lt
          '>' => Gt
          '!' => Bang
          '?' => Question
          ':' => Colon
          ';' => Semi
          ',' => Comma
          '.' => Dot
          '(' => LParen
          ')' => RParen
          '[' => LBrack
          ']' => RBrack
          '{' => LBrace
          '}' => RBrace
          _ =>
            raise ScxmlError::new(
              ExprError,
              "unexpected character '\{c}' in expression",
            )
        }
        out.push(tok)
        i += 1
      }
    }
  }
  out.push(Eof)
  out
}

///|
priv struct JsEval {
  toks : Array[JsTok]
  mut pos : Int32
  env : DataEnv
  in_fn : (String) -> Bool
  mut returned : DmValue?
}

///|
fn JsEval::peek(self : JsEval) -> JsTok {
  if self.pos < self.toks.length() {
    self.toks[self.pos]
  } else {
    Eof
  }
}

///|
fn JsEval::advance(self : JsEval) -> JsTok {
  let t = self.peek()
  if self.pos < self.toks.length() - 1 {
    self.pos += 1
  }
  t
}

///|
fn JsEval::expect(self : JsEval, expected : JsTok) -> Unit raise ScxmlError {
  if self.peek() == expected {
    ignore(self.advance())
  } else {
    raise ScxmlError::new(ExprError, "unexpected token in expression")
  }
}

///|
/// Evaluate an SCXML expression string (`expr` or `cond`) in `env`.
pub fn eval_expr(
  src : String,
  env : DataEnv,
  in_fn : (String) -> Bool,
) -> DmValue raise ScxmlError {
  let trimmed = src.trim().to_owned()
  if trimmed.is_empty() {
    raise ScxmlError::new(ExprError, "empty expression")
  }
  let toks = tokenize_js(trimmed)
  let ev : JsEval = { toks, pos: 0, env, in_fn, returned: None, }
  let val = ev.parse_assign()
  while ev.peek() == Semi {
    ignore(ev.advance())
  }
  if ev.peek() != Eof {
    raise ScxmlError::new(
      ExprError,
      "trailing tokens in expression '\{trimmed}'",
    )
  }
  val
}

///|
/// Execute a `<script>` block (sequence of statements: `var`, assignments, `if`, calls).
pub fn exec_script(
  code : String,
  env : DataEnv,
  in_fn : (String) -> Bool,
) -> Unit raise ScxmlError {
  let toks = tokenize_js(code)
  let ev : JsEval = { toks, pos: 0, env, in_fn, returned: None, }
  while ev.peek() != Eof && ev.returned is None {
    ev.exec_stmt()
  }
}

///|
/// Assign a value to a datamodel location expression (`x`, `obj.prop`, `arr[i]`).
pub fn assign_location(
  location : String,
  val : DmValue,
  env : DataEnv,
  in_fn : (String) -> Bool,
) -> Unit raise ScxmlError {
  let trimmed = location.trim().to_owned()
  if trimmed.is_empty() {
    raise ScxmlError::new(ExprError, "empty assign location")
  }
  let toks = tokenize_js(trimmed)
  // Validate root identifier
  let root_name = match toks[0] {
    Ident(n) => n
    _ =>
      raise ScxmlError::new(ExprError, "invalid assign location '\{trimmed}'")
  }
  if is_system_var(root_name) {
    raise ScxmlError::new(
      ExprError,
      "cannot assign to read-only system variable '\{root_name}'",
    )
  }
  // Simple variable assignment: `Var1`
  if toks.length() == 2 && toks[1] == Eof {
    if env.vars.get(root_name) is None {
      raise ScxmlError::new(
        ExprError,
        "cannot assign to undeclared variable '\{root_name}'",
      )
    }
    env.vars.set(root_name, val)
    return
  }
  // Compound location: `obj.a.b` or `arr[i]`
  let mut cur : DmValue = match env.vars.get(root_name) {
    Some(v) => v
    None =>
      raise ScxmlError::new(
        ExprError,
        "cannot assign to property of undeclared variable '\{root_name}'",
      )
  }
  let ev : JsEval = { toks, pos: 1, env, in_fn, returned: None, }
  while ev.peek() != Eof {
    match ev.peek() {
      Dot => {
        ignore(ev.advance())
        let prop = match ev.advance() {
          Ident(p) => p
          _ =>
            raise ScxmlError::new(ExprError, "expected property name after '.'")
        }
        if ev.peek() == Eof {
          match cur {
            DObject(map) => {
              map.set(prop, val)
              return
            }
            _ =>
              raise ScxmlError::new(
                ExprError,
                "cannot set property '\{prop}' on non-object",
              )
          }
        } else {
          cur = get_member(cur, prop)
        }
      }
      LBrack => {
        ignore(ev.advance())
        let key_val = ev.parse_assign()
        ev.expect(RBrack)
        if ev.peek() == Eof {
          match (cur, key_val) {
            (DObject(map), DString(k)) => {
              map.set(k, val)
              return
            }
            (DArray(arr), DNumber(idx_d)) => {
              let idx = idx_d.to_int()
              if idx < 0 {
                raise ScxmlError::new(ExprError, "negative array index")
              }
              while arr.length() <= idx {
                arr.push(DUndefined)
              }
              arr[idx] = val
              return
            }
            (DObject(map), other) => {
              map.set(other.to_js_string(), val)
              return
            }
            _ =>
              raise ScxmlError::new(
                ExprError,
                "invalid indexed assignment on '\{trimmed}'",
              )
          }
        } else {
          cur = get_index(cur, key_val)
        }
      }
      _ =>
        raise ScxmlError::new(
          ExprError,
          "invalid assign location syntax '\{trimmed}'",
        )
    }
  }
}

///|
fn tokens_to_js_src(toks : Array[JsTok]) -> String {
  let buf = StringBuilder()
  for i = 0; i < toks.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(' ')
    }
    match toks[i] {
      Eof => ()
      Ident(s) => buf.write_string(s)
      Num(n) => buf.write_string(DNumber(n).to_js_string())
      Str(s) => buf.write_string(Json::string(s).stringify())
      Plus => buf.write_string("+")
      Minus => buf.write_string("-")
      Star => buf.write_string("*")
      Slash => buf.write_string("/")
      Percent => buf.write_string("%")
      PlusPlus => buf.write_string("++")
      MinusMinus => buf.write_string("--")
      PlusEq => buf.write_string("+=")
      MinusEq => buf.write_string("-=")
      StarEq => buf.write_string("*=")
      SlashEq => buf.write_string("/=")
      Eq => buf.write_string("=")
      EqEq => buf.write_string("==")
      EqEqEq => buf.write_string("===")
      Neq => buf.write_string("!=")
      NeqEq => buf.write_string("!==")
      Lt => buf.write_string("<")
      Lte => buf.write_string("<=")
      Gt => buf.write_string(">")
      Gte => buf.write_string(">=")
      AndAnd => buf.write_string("&&")
      OrOr => buf.write_string("||")
      Bang => buf.write_string("!")
      Question => buf.write_string("?")
      Colon => buf.write_string(":")
      Semi => buf.write_string(";")
      Comma => buf.write_string(",")
      Dot => buf.write_string(".")
      LParen => buf.write_string("(")
      RParen => buf.write_string(")")
      LBrack => buf.write_string("[")
      RBrack => buf.write_string("]")
      LBrace => buf.write_string("{")
      RBrace => buf.write_string("}")
    }
  }
  buf.to_string()
}

///|
fn JsEval::parse_function_after_kw(
  self : JsEval,
) -> (String?, DmValue) raise ScxmlError {
  let opt_name : String? = match self.peek() {
    Ident(n) => {
      ignore(self.advance())
      Some(n)
    }
    _ => None
  }
  self.expect(LParen)
  let params : Array[String] = []
  while self.peek() != RParen && self.peek() != Eof {
    match self.advance() {
      Ident(p) => params.push(p)
      _ => raise ScxmlError::new(ExprError, "expected parameter name")
    }
    if self.peek() == Comma {
      ignore(self.advance())
    } else {
      break
    }
  }
  self.expect(RParen)
  self.expect(LBrace)
  let body_toks : Array[JsTok] = []
  let mut depth = 1
  while self.peek() != Eof && depth > 0 {
    let t = self.advance()
    match t {
      LBrace => {
        depth += 1
        body_toks.push(t)
      }
      RBrace => {
        depth -= 1
        if depth > 0 {
          body_toks.push(t)
        }
      }
      _ => body_toks.push(t)
    }
  }
  if depth != 0 {
    raise ScxmlError::new(ExprError, "unterminated function body")
  }
  (opt_name, DFunc(params, tokens_to_js_src(body_toks)))
}

///|
fn JsEval::invoke_dfunc(
  self : JsEval,
  params : Array[String],
  body_src : String,
  args : Array[DmValue],
  this_val : DmValue?,
) -> DmValue raise ScxmlError {
  let local_vars : Map[String, DmValue] = Map([])
  for k, v in self.env.vars {
    local_vars.set(k, v)
  }
  let local_sys : Map[String, DmValue] = Map([])
  for k, v in self.env.system_vars {
    local_sys.set(k, v)
  }
  let shadowed : Map[String, Bool] = Map([])
  for i = 0; i < params.length(); i = i + 1 {
    let p = params[i]
    let v = if i < args.length() { args[i] } else { DUndefined }
    local_vars.set(p, v)
    shadowed.set(p, true)
  }
  match this_val {
    Some(tv) => {
      local_vars.set("this", tv)
      shadowed.set("this", true)
    }
    None => ()
  }
  let call_env : DataEnv = { vars: local_vars, system_vars: local_sys, }
  let toks = tokenize_js(body_src)
  let ev : JsEval = {
    toks,
    pos: 0,
    env: call_env,
    in_fn: self.in_fn,
    returned: None,
  }
  while ev.peek() != Eof && ev.returned is None {
    ev.exec_stmt()
  }
  // Propagate mutations to non-shadowed outer variables back to caller scope
  for k, v in call_env.vars {
    if shadowed.get(k) is None && self.env.vars.get(k) is Some(_) {
      self.env.vars.set(k, v)
    }
  }
  ev.returned.unwrap_or(DUndefined)
}

///|
fn JsEval::exec_stmt(self : JsEval) -> Unit raise ScxmlError {
  if self.returned is Some(_) {
    return
  }
  while self.peek() == Semi {
    ignore(self.advance())
  }
  if self.peek() == Eof {
    return
  }
  match self.peek() {
    Ident("function") => {
      ignore(self.advance())
      let (opt_name, fn_val) = self.parse_function_after_kw()
      match opt_name {
        Some(fname) => self.env.declare_var(fname, fn_val)
        None => ()
      }
    }
    Ident("return") => {
      ignore(self.advance())
      let ret_val = if self.peek() == Semi ||
        self.peek() == RBrace ||
        self.peek() == Eof {
        DUndefined
      } else {
        self.parse_assign()
      }
      if self.peek() == Semi {
        ignore(self.advance())
      }
      self.returned = Some(ret_val)
    }
    Ident("var") | Ident("let") | Ident("const") => {
      ignore(self.advance())
      while true {
        let name = match self.advance() {
          Ident(n) => n
          _ =>
            raise ScxmlError::new(ExprError, "expected variable name after var")
        }
        let val : DmValue = if self.peek() == Eq {
          ignore(self.advance())
          self.parse_assign()
        } else {
          DUndefined
        }
        self.env.declare_var(name, val)
        if self.peek() == Comma {
          ignore(self.advance())
        } else {
          break
        }
      }
      if self.peek() == Semi {
        ignore(self.advance())
      }
    }
    Ident("if") => {
      ignore(self.advance())
      self.expect(LParen)
      let cond = self.parse_assign()
      self.expect(RParen)
      if cond.is_truthy() {
        self.exec_stmt_or_block()
        if self.peek() == Ident("else") {
          ignore(self.advance())
          self.skip_stmt_or_block()
        }
      } else {
        self.skip_stmt_or_block()
        if self.peek() == Ident("else") {
          ignore(self.advance())
          self.exec_stmt_or_block()
        }
      }
    }
    LBrace => {
      ignore(self.advance())
      while self.peek() != RBrace && self.peek() != Eof && self.returned is None {
        self.exec_stmt()
      }
      if self.returned is None {
        self.expect(RBrace)
      }
    }
    _ => {
      ignore(self.parse_assign())
      if self.peek() == Semi {
        ignore(self.advance())
      }
    }
  }
}

///|
fn JsEval::exec_stmt_or_block(self : JsEval) -> Unit raise ScxmlError {
  if self.peek() == LBrace {
    ignore(self.advance())
    while self.peek() != RBrace && self.peek() != Eof && self.returned is None {
      self.exec_stmt()
    }
    if self.returned is None {
      self.expect(RBrace)
    }
  } else {
    self.exec_stmt()
  }
}

///|
fn JsEval::skip_stmt_or_block(self : JsEval) -> Unit {
  if self.peek() == LBrace {
    let mut depth = 0
    while self.peek() != Eof {
      match self.advance() {
        LBrace => depth += 1
        RBrace => {
          depth -= 1
          if depth == 0 {
            return
          }
        }
        _ => ()
      }
    }
  } else {
    while self.peek() != Semi && self.peek() != Eof && self.peek() != RBrace {
      ignore(self.advance())
    }
    if self.peek() == Semi {
      ignore(self.advance())
    }
  }
}

///|
fn JsEval::parse_assign(self : JsEval) -> DmValue raise ScxmlError {
  let saved = self.pos
  // Detect property assignment `obj.prop = expr` (e.g. `this.bar = 0`)
  match self.peek() {
    Ident(obj_name) =>
      if self.pos + 3 < self.toks.length() && self.toks[self.pos + 1] == Dot {
        match (self.toks[self.pos + 2], self.toks[self.pos + 3]) {
          (Ident(prop), Eq) => {
            if is_system_var(obj_name) {
              raise ScxmlError::new(
                ExprError,
                "cannot mutate system variable '\{obj_name}'",
              )
            }
            ignore(self.advance())
            ignore(self.advance())
            ignore(self.advance())
            ignore(self.advance())
            let rhs = self.parse_assign()
            match self.env.get(obj_name) {
              Some(DObject(map)) => {
                map.set(prop, rhs)
                return rhs
              }
              _ =>
                raise ScxmlError::new(
                  ExprError,
                  "cannot assign property '\{prop}' on '\{obj_name}'",
                )
            }
          }
          _ => ()
        }
      }
    _ => ()
  }
  // Detect simple assignment `ident = expr` or `ident += expr`
  match self.peek() {
    Ident(name) => {
      let op = if self.pos + 1 < self.toks.length() {
        self.toks[self.pos + 1]
      } else {
        Eof
      }
      match op {
        Eq | PlusEq | MinusEq | StarEq | SlashEq => {
          if is_system_var(name) {
            raise ScxmlError::new(
              ExprError,
              "cannot assign to system variable '\{name}'",
            )
          }
          ignore(self.advance())
          ignore(self.advance())
          let rhs = self.parse_assign()
          let next_val : DmValue = match op {
            Eq => rhs
            PlusEq => {
              let cur = self.env.get(name).unwrap_or(DUndefined)
              js_add(cur, rhs)
            }
            MinusEq => {
              let cur = self.env.get(name).unwrap_or(DUndefined)
              DNumber(cur.to_number() - rhs.to_number())
            }
            StarEq => {
              let cur = self.env.get(name).unwrap_or(DUndefined)
              DNumber(cur.to_number() * rhs.to_number())
            }
            SlashEq => {
              let cur = self.env.get(name).unwrap_or(DUndefined)
              DNumber(cur.to_number() / rhs.to_number())
            }
            _ => rhs
          }
          self.env.vars.set(name, next_val)
          return next_val
        }
        _ => self.pos = saved
      }
    }
    _ => ()
  }
  self.parse_ternary()
}

///|
fn JsEval::parse_ternary(self : JsEval) -> DmValue raise ScxmlError {
  let cond = self.parse_or()
  if self.peek() == Question {
    ignore(self.advance())
    let then_val = self.parse_assign()
    self.expect(Colon)
    let else_val = self.parse_assign()
    if cond.is_truthy() {
      then_val
    } else {
      else_val
    }
  } else {
    cond
  }
}

///|
fn JsEval::parse_or(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_and()
  while self.peek() == OrOr {
    ignore(self.advance())
    let right = self.parse_and()
    left = if left.is_truthy() { left } else { right }
  }
  left
}

///|
fn JsEval::parse_and(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_equality()
  while self.peek() == AndAnd {
    ignore(self.advance())
    let right = self.parse_equality()
    left = if left.is_truthy() { right } else { left }
  }
  left
}

///|
fn JsEval::parse_equality(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_relational()
  while true {
    match self.peek() {
      EqEq => {
        ignore(self.advance())
        let right = self.parse_relational()
        left = DBool(js_loose_eq(left, right))
      }
      Neq => {
        ignore(self.advance())
        let right = self.parse_relational()
        left = DBool(!js_loose_eq(left, right))
      }
      EqEqEq => {
        ignore(self.advance())
        let right = self.parse_relational()
        left = DBool(js_strict_eq(left, right))
      }
      NeqEq => {
        ignore(self.advance())
        let right = self.parse_relational()
        left = DBool(!js_strict_eq(left, right))
      }
      _ => break
    }
  }
  left
}

///|
fn JsEval::parse_relational(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_additive()
  while true {
    match self.peek() {
      Lt => {
        ignore(self.advance())
        let right = self.parse_additive()
        left = DBool(js_lt(left, right))
      }
      Lte => {
        ignore(self.advance())
        let right = self.parse_additive()
        left = DBool(js_lte(left, right))
      }
      Gt => {
        ignore(self.advance())
        let right = self.parse_additive()
        left = DBool(js_lt(right, left))
      }
      Gte => {
        ignore(self.advance())
        let right = self.parse_additive()
        left = DBool(js_lte(right, left))
      }
      Ident("in") => {
        ignore(self.advance())
        let right = self.parse_additive()
        let key = left.to_js_string()
        let found = match right {
          DObject(map) => map.get(key) is Some(_)
          DArray(arr) => {
            let idx_res : Result[Int32, Error] = Ok(@string.parse_int(key)) catch {
              e => Err(e)
            }
            match idx_res {
              Ok(idx) => idx >= 0 && idx < arr.length()
              Err(_) => key == "length"
            }
          }
          _ =>
            raise ScxmlError::new(
              ExprError,
              "right-hand side of 'in' must be an object or array",
            )
        }
        left = DBool(found)
      }
      Ident("instanceof") => {
        ignore(self.advance())
        let ctor = match self.advance() {
          Ident(c) => c
          _ =>
            raise ScxmlError::new(
              ExprError,
              "expected constructor name after 'instanceof'",
            )
        }
        let ok = match (left, ctor) {
          (DArray(_), "Array") => true
          (DObject(_) | DArray(_) | DFunc(_, _), "Object") => true
          (DFunc(_, _), "Function") => true
          _ => false
        }
        left = DBool(ok)
      }
      _ => break
    }
  }
  left
}

///|
fn JsEval::parse_additive(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_multiplicative()
  while true {
    match self.peek() {
      Plus => {
        ignore(self.advance())
        let right = self.parse_multiplicative()
        left = js_add(left, right)
      }
      Minus => {
        ignore(self.advance())
        let right = self.parse_multiplicative()
        left = DNumber(left.to_number() - right.to_number())
      }
      _ => break
    }
  }
  left
}

///|
fn JsEval::parse_multiplicative(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_unary()
  while true {
    match self.peek() {
      Star => {
        ignore(self.advance())
        let right = self.parse_unary()
        left = DNumber(left.to_number() * right.to_number())
      }
      Slash => {
        ignore(self.advance())
        let right = self.parse_unary()
        left = DNumber(left.to_number() / right.to_number())
      }
      Percent => {
        ignore(self.advance())
        let right = self.parse_unary()
        let a = left.to_number()
        let b = right.to_number()
        left = DNumber(a - (a / b).trunc() * b)
      }
      _ => break
    }
  }
  left
}

///|
fn JsEval::parse_unary(self : JsEval) -> DmValue raise ScxmlError {
  match self.peek() {
    Bang => {
      ignore(self.advance())
      DBool(!self.parse_unary().is_truthy())
    }
    Minus => {
      ignore(self.advance())
      DNumber(-self.parse_unary().to_number())
    }
    Plus => {
      ignore(self.advance())
      DNumber(self.parse_unary().to_number())
    }
    Ident("typeof") => {
      ignore(self.advance())
      // In JS, `typeof undeclaredVar` returns "undefined" without throwing!
      match self.peek() {
        Ident(name) => {
          let next_tok = if self.pos + 1 < self.toks.length() {
            self.toks[self.pos + 1]
          } else {
            Eof
          }
          if next_tok != Dot && next_tok != LBrack && next_tok != LParen {
            ignore(self.advance())
            match self.env.get(name) {
              Some(v) => return DString(v.typeof_str())
              None =>
                match name {
                  "undefined" => return DString("undefined")
                  "true" | "false" => return DString("boolean")
                  "null" => return DString("object")
                  "In" => return DString("function")
                  _ => return DString("undefined")
                }
            }
          }
        }
        _ => ()
      }
      let v : DmValue = self.parse_unary() catch { _ => DUndefined }
      DString(v.typeof_str())
    }
    Ident("void") => {
      ignore(self.advance())
      ignore(self.parse_unary())
      DUndefined
    }
    Ident("new") => {
      ignore(self.advance())
      let ctor = match self.advance() {
        Ident(c) => c
        _ =>
          raise ScxmlError::new(ExprError, "expected constructor after 'new'")
      }
      let args : Array[DmValue] = []
      if self.peek() == LParen {
        ignore(self.advance())
        while self.peek() != RParen && self.peek() != Eof {
          args.push(self.parse_assign())
          if self.peek() == Comma {
            ignore(self.advance())
          } else {
            break
          }
        }
        self.expect(RParen)
      }
      match ctor {
        "Array" =>
          match args {
            [] => DArray([])
            [DNumber(n)] => {
              let arr : Array[DmValue] = []
              let count = n.to_int()
              for _i = 0; _i < count; _i = _i + 1 {
                arr.push(DUndefined)
              }
              DArray(arr)
            }
            _ => DArray(args)
          }
        "Object" => DObject(Map([]))
        _ =>
          match self.env.get(ctor) {
            Some(DFunc(params, body_src)) => {
              let instance = DObject(Map([]))
              let ret = self.invoke_dfunc(
                params,
                body_src,
                args,
                Some(instance),
              )
              match ret {
                DObject(_) => ret
                _ => instance
              }
            }
            _ => DObject(Map([]))
          }
      }
    }
    PlusPlus => {
      ignore(self.advance())
      match self.advance() {
        Ident(name) => {
          let cur = self.env.get(name).unwrap_or(DNumber(0.0))
          let next = DNumber(cur.to_number() + 1.0)
          self.env.vars.set(name, next)
          next
        }
        _ => raise ScxmlError::new(ExprError, "expected identifier after '++'")
      }
    }
    MinusMinus => {
      ignore(self.advance())
      match self.advance() {
        Ident(name) => {
          let cur = self.env.get(name).unwrap_or(DNumber(0.0))
          let next = DNumber(cur.to_number() - 1.0)
          self.env.vars.set(name, next)
          next
        }
        _ => raise ScxmlError::new(ExprError, "expected identifier after '--'")
      }
    }
    _ => self.parse_postfix()
  }
}

///|
fn JsEval::parse_postfix(self : JsEval) -> DmValue raise ScxmlError {
  // Handle direct function calls (`In('s1')`, `String(x)`, `Number(x)`, `parseInt(x)`, etc.)
  // and `Math.*` / `JSON.*` / `Array.*` / `Object.*` static calls.
  let mut root_ident : String? = None
  let mut val : DmValue = match self.peek() {
    Ident(name) => {
      let next_tok = if self.pos + 1 < self.toks.length() {
        self.toks[self.pos + 1]
      } else {
        Eof
      }
      if name != "function" && next_tok == LParen {
        ignore(self.advance())
        let args = self.parse_call_args()
        self.eval_global_call(name, args)
      } else if (
          name == "Math" ||
          name == "JSON" ||
          name == "Array" ||
          name == "Object"
        ) &&
        next_tok == Dot {
        ignore(self.advance())
        ignore(self.advance())
        let method_name = match self.advance() {
          Ident(m) => m
          _ =>
            raise ScxmlError::new(
              ExprError,
              "expected method name after '\{name}.'",
            )
        }
        let args = self.parse_call_args()
        eval_static_method(name, method_name, args)
      } else {
        root_ident = Some(name)
        self.parse_primary()
      }
    }
    _ => self.parse_primary()
  }

  // Postfix `++` / `--` on variable
  match (root_ident, self.peek()) {
    (Some(name), PlusPlus) => {
      ignore(self.advance())
      let next = DNumber(val.to_number() + 1.0)
      self.env.vars.set(name, next)
      return val
    }
    (Some(name), MinusMinus) => {
      ignore(self.advance())
      let next = DNumber(val.to_number() - 1.0)
      self.env.vars.set(name, next)
      return val
    }
    _ => ()
  }

  // Chained `.prop`, `.method(...)`, `[idx]`
  while true {
    match self.peek() {
      Dot => {
        ignore(self.advance())
        let prop = match self.advance() {
          Ident(p) => p
          _ =>
            raise ScxmlError::new(ExprError, "expected property name after '.'")
        }
        if self.peek() == LParen {
          let args = self.parse_call_args()
          val = eval_method_call(val, prop, args)
        } else {
          val = get_member(val, prop)
        }
      }
      LBrack => {
        ignore(self.advance())
        let key = self.parse_assign()
        self.expect(RBrack)
        val = get_index(val, key)
      }
      LParen => {
        let args = self.parse_call_args()
        match val {
          DFunc(params, body_src) =>
            val = self.invoke_dfunc(params, body_src, args, None)
          _ =>
            raise ScxmlError::new(
              ExprError,
              "TypeError: value is not a function",
            )
        }
      }
      _ => break
    }
  }
  val
}

///|
fn JsEval::parse_call_args(self : JsEval) -> Array[DmValue] raise ScxmlError {
  self.expect(LParen)
  let args : Array[DmValue] = []
  while self.peek() != RParen && self.peek() != Eof {
    args.push(self.parse_assign())
    if self.peek() == Comma {
      ignore(self.advance())
    } else {
      break
    }
  }
  self.expect(RParen)
  args
}

///|
fn JsEval::parse_primary(self : JsEval) -> DmValue raise ScxmlError {
  match self.advance() {
    Num(n) => DNumber(n)
    Str(s) => DString(s)
    Ident("true") => DBool(true)
    Ident("false") => DBool(false)
    Ident("null") => DNull
    Ident("undefined") => DUndefined
    Ident("NaN") => DNumber(0.0 / 0.0)
    Ident("Infinity") => DNumber(1.0 / 0.0)
    Ident("function") => {
      let (_, fn_val) = self.parse_function_after_kw()
      fn_val
    }
    Ident(name) =>
      match self.env.get(name) {
        Some(v) => v
        None =>
          raise ScxmlError::new(
            ExprError,
            "ReferenceError: '\{name}' is not defined",
          )
      }
    LParen => {
      let inner = self.parse_assign()
      self.expect(RParen)
      inner
    }
    LBrack => {
      let elems : Array[DmValue] = []
      while self.peek() != RBrack && self.peek() != Eof {
        elems.push(self.parse_assign())
        if self.peek() == Comma {
          ignore(self.advance())
        } else {
          break
        }
      }
      self.expect(RBrack)
      DArray(elems)
    }
    LBrace => {
      let map : Map[String, DmValue] = Map([])
      while self.peek() != RBrace && self.peek() != Eof {
        let key = match self.advance() {
          Ident(k) => k
          Str(k) => k
          Num(n) => DNumber(n).to_js_string()
          _ => raise ScxmlError::new(ExprError, "expected object property key")
        }
        self.expect(Colon)
        let v = self.parse_assign()
        map.set(key, v)
        if self.peek() == Comma {
          ignore(self.advance())
        } else {
          break
        }
      }
      self.expect(RBrace)
      DObject(map)
    }
    _ =>
      raise ScxmlError::new(ExprError, "unexpected token in primary expression")
  }
}

///|
fn JsEval::eval_global_call(
  self : JsEval,
  name : String,
  args : Array[DmValue],
) -> DmValue raise ScxmlError {
  match name {
    "In" =>
      match args {
        [DString(st_id)] => DBool((self.in_fn)(st_id))
        _ => raise ScxmlError::new(ExprError, "In() expects 1 string state id")
      }
    "String" =>
      match args {
        [] => DString("")
        [a] => DString(a.to_js_string())
        _ => DString(args[0].to_js_string())
      }
    "Number" =>
      match args {
        [] => DNumber(0.0)
        [a] => DNumber(a.to_number())
        _ => DNumber(args[0].to_number())
      }
    "Boolean" =>
      match args {
        [] => DBool(false)
        [a] => DBool(a.is_truthy())
        _ => DBool(args[0].is_truthy())
      }
    "parseInt" =>
      match args {
        [a, ..] => {
          let s = a.to_js_string().trim().to_owned()
          let res : Result[Int64, Error] = Ok(@string.parse_int64(s)) catch {
            e => Err(e)
          }
          match res {
            Ok(i) => DNumber(i.to_double())
            Err(_) => DNumber(0.0 / 0.0)
          }
        }
        [] => DNumber(0.0 / 0.0)
      }
    "parseFloat" =>
      match args {
        [a, ..] => DNumber(a.to_number())
        [] => DNumber(0.0 / 0.0)
      }
    "isNaN" =>
      match args {
        [a, ..] => DBool(a.to_number().is_nan())
        [] => DBool(true)
      }
    _ =>
      match self.env.get(name) {
        Some(DFunc(params, body_src)) =>
          self.invoke_dfunc(params, body_src, args, None)
        _ => raise ScxmlError::new(ExprError, "unknown function '\{name}'")
      }
  }
}

///|
fn eval_static_method(
  recv : String,
  meth : String,
  args : Array[DmValue],
) -> DmValue raise ScxmlError {
  match (recv, meth) {
    ("Math", "floor") => DNumber(args[0].to_number().floor())
    ("Math", "ceil") => DNumber(args[0].to_number().ceil())
    ("Math", "abs") => {
      let n = args[0].to_number()
      DNumber(if n < 0.0 { -n } else { n })
    }
    ("Math", "min") => {
      let a = args[0].to_number()
      let b = args[1].to_number()
      DNumber(if a < b { a } else { b })
    }
    ("Math", "max") => {
      let a = args[0].to_number()
      let b = args[1].to_number()
      DNumber(if a > b { a } else { b })
    }
    ("Array", "isArray") =>
      match args {
        [DArray(_)] => DBool(true)
        _ => DBool(false)
      }
    ("Object", "keys") =>
      match args {
        [DObject(map)] => {
          let ks : Array[DmValue] = []
          for k, _ in map {
            ks.push(DString(k))
          }
          DArray(ks)
        }
        _ => DArray([])
      }
    ("JSON", "stringify") =>
      match args {
        [a, ..] => DString(a.to_json().stringify())
        [] => DUndefined
      }
    ("JSON", "parse") =>
      match args {
        [DString(s), ..] => {
          let parsed : Result[Json, Error] = Ok(@json.parse(s)) catch {
            e => Err(e)
          }
          match parsed {
            Ok(j) => DmValue::from_json(j)
            Err(_) => raise ScxmlError::new(ExprError, "JSON.parse failed")
          }
        }
        _ => raise ScxmlError::new(ExprError, "JSON.parse expects string")
      }
    _ =>
      raise ScxmlError::new(ExprError, "unknown static method \{recv}.\{meth}")
  }
}

///|
fn eval_method_call(
  recv : DmValue,
  meth : String,
  args : Array[DmValue],
) -> DmValue raise ScxmlError {
  match (recv, meth) {
    (DArray(arr), "push") => {
      for a in args {
        arr.push(a)
      }
      DNumber(arr.length().to_double())
    }
    (DArray(arr), "concat") => {
      let out : Array[DmValue] = []
      for item in arr {
        out.push(item.clone_val())
      }
      for a in args {
        match a {
          DArray(sub) =>
            for item in sub {
              out.push(item.clone_val())
            }
          other => out.push(other.clone_val())
        }
      }
      DArray(out)
    }
    (DArray(arr), "pop") =>
      match arr.pop() {
        Some(v) => v
        None => DUndefined
      }
    (DArray(arr), "join") => {
      let sep = if args.is_empty() { "," } else { args[0].to_js_string() }
      let buf = StringBuilder()
      for i = 0; i < arr.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(sep)
        }
        buf.write_string(arr[i].to_js_string())
      }
      DString(buf.to_string())
    }
    (DArray(arr), "indexOf") => {
      let target = if args.is_empty() { DUndefined } else { args[0] }
      for i = 0; i < arr.length(); i = i + 1 {
        if js_strict_eq(arr[i], target) {
          return DNumber(i.to_double())
        }
      }
      DNumber(-1.0)
    }
    (DArray(arr), "includes") => {
      let target = if args.is_empty() { DUndefined } else { args[0] }
      for item in arr {
        if js_strict_eq(item, target) {
          return DBool(true)
        }
      }
      DBool(false)
    }
    (DString(s), "indexOf") => {
      let sub = if args.is_empty() { "" } else { args[0].to_js_string() }
      match s.find(sub) {
        Some(idx) => DNumber(idx.to_double())
        None => DNumber(-1.0)
      }
    }
    (DString(s), "startsWith") => {
      let p = if args.is_empty() { "" } else { args[0].to_js_string() }
      DBool(s.has_prefix(p))
    }
    (DString(s), "endsWith") => {
      let p = if args.is_empty() { "" } else { args[0].to_js_string() }
      DBool(s.has_suffix(p))
    }
    (DString(s), "toLowerCase") => DString(s.to_lower())
    (DString(s), "toUpperCase") => DString(s.to_upper())
    (DString(s), "trim") => DString(s.trim().to_owned())
    (DString(s), "split") => {
      let sep = if args.is_empty() { "" } else { args[0].to_js_string() }
      let out : Array[DmValue] = []
      for part in s.split(sep) {
        out.push(DString(part.to_owned()))
      }
      DArray(out)
    }
    (DString(s), "slice") | (DString(s), "substring") => {
      let lo = if args.is_empty() { 0 } else { args[0].to_number().to_int() }
      let hi = if args.length() >= 2 {
        args[1].to_number().to_int()
      } else {
        s.length()
      }
      DString(s.clamped_view(start=lo, end=hi).to_owned())
    }
    (DObject(map), "getAttribute") => {
      let attr_name = if args.is_empty() { "" } else { args[0].to_js_string() }
      match map.get("__xml_attrs__") {
        Some(DObject(attrs)) => attrs.get(attr_name).unwrap_or(DNull)
        _ => DNull
      }
    }
    (DObject(map), "getElementsByTagName") => {
      let target_tag = if args.is_empty() { "" } else { args[0].to_js_string() }
      let out : Array[DmValue] = []
      collect_xml_by_tag(map, target_tag, out)
      DArray(out)
    }
    (v, "toString") => DString(v.to_js_string())
    _ => raise ScxmlError::new(ExprError, "unsupported method '\{meth}'")
  }
}

///|
fn collect_xml_by_tag(
  node : Map[String, DmValue],
  tag : String,
  out : Array[DmValue],
) -> Unit {
  match node.get("__xml_children__") {
    Some(DArray(children)) =>
      for ch in children {
        match ch {
          DObject(ch_map) => {
            match ch_map.get("__xml_tag__") {
              Some(DString(t)) if tag == "*" || t == tag => out.push(ch)
              _ => ()
            }
            collect_xml_by_tag(ch_map, tag, out)
          }
          _ => ()
        }
      }
    _ => ()
  }
}

///|
fn get_member(recv : DmValue, prop : String) -> DmValue raise ScxmlError {
  match recv {
    DObject(map) => map.get(prop).unwrap_or(DUndefined)
    DArray(arr) =>
      if prop == "length" {
        DNumber(arr.length().to_double())
      } else {
        DUndefined
      }
    DString(s) =>
      if prop == "length" {
        DNumber(s.to_array().length().to_double())
      } else {
        DUndefined
      }
    DUndefined | DNull =>
      raise ScxmlError::new(
        ExprError,
        "TypeError: cannot read property '\{prop}' of null/undefined",
      )
    _ => DUndefined
  }
}

///|
fn get_index(recv : DmValue, key : DmValue) -> DmValue raise ScxmlError {
  match (recv, key) {
    (DObject(map), _) => map.get(key.to_js_string()).unwrap_or(DUndefined)
    (DArray(arr), DNumber(d)) => {
      let idx = d.to_int()
      if idx >= 0 && idx < arr.length() {
        arr[idx]
      } else {
        DUndefined
      }
    }
    (DArray(arr), DString("length")) => DNumber(arr.length().to_double())
    (DString(s), DNumber(d)) => {
      let chars = s.to_array()
      let idx = d.to_int()
      if idx >= 0 && idx < chars.length() {
        let b = StringBuilder()
        b.write_char(chars[idx])
        DString(b.to_string())
      } else {
        DUndefined
      }
    }
    (DUndefined | DNull, _) =>
      raise ScxmlError::new(ExprError, "TypeError: cannot index null/undefined")
    _ => DUndefined
  }
}

///|
fn js_add(a : DmValue, b : DmValue) -> DmValue {
  match (a, b) {
    (DString(_), _) | (_, DString(_)) =>
      DString(a.to_js_string() + b.to_js_string())
    _ => DNumber(a.to_number() + b.to_number())
  }
}

///|
fn js_strict_eq(a : DmValue, b : DmValue) -> Bool {
  match (a, b) {
    (DUndefined, DUndefined) | (DNull, DNull) => true
    (DBool(x), DBool(y)) => x == y
    (DNumber(x), DNumber(y)) => !x.is_nan() && !y.is_nan() && x == y
    (DString(x), DString(y)) => x == y
    (DArray(x), DArray(y)) => x == y
    (DObject(x), DObject(y)) => x == y
    _ => false
  }
}

///|
fn js_loose_eq(a : DmValue, b : DmValue) -> Bool {
  match (a, b) {
    (DNull, DUndefined) | (DUndefined, DNull) => true
    (DNumber(x), DString(y)) => x == DString(y).to_number()
    (DString(x), DNumber(y)) => DString(x).to_number() == y
    (DBool(x), DNumber(y)) => (if x { 1.0 } else { 0.0 }) == y
    (DNumber(x), DBool(y)) => x == (if y { 1.0 } else { 0.0 })
    _ => js_strict_eq(a, b)
  }
}

///|
fn js_lt(a : DmValue, b : DmValue) -> Bool {
  match (a, b) {
    (DString(x), DString(y)) => x.compare(y) < 0
    _ => a.to_number() < b.to_number()
  }
}

///|
fn js_lte(a : DmValue, b : DmValue) -> Bool {
  match (a, b) {
    (DString(x), DString(y)) => x.compare(y) <= 0
    _ => a.to_number() <= b.to_number()
  }
}
