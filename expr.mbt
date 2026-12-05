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
  PercentEq
  AmpEq
  PipeEq
  CaretEq
  Eq
  EqEq
  EqEqEq
  Neq
  NeqEq
  Lt
  Lte
  Gt
  Gte
  Shl
  Shr
  UShr
  Amp
  Pipe
  Caret
  Tilde
  AndAnd
  OrOr
  Bang
  Arrow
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
      ('>', Some('>'), Some('>')) => {
        out.push(UShr)
        i += 3
      }
      ('<', Some('<'), _) => {
        out.push(Shl)
        i += 2
      }
      ('>', Some('>'), _) => {
        out.push(Shr)
        i += 2
      }
      ('=', Some('>'), _) => {
        out.push(Arrow)
        i += 2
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
      ('%', Some('='), _) => {
        out.push(PercentEq)
        i += 2
      }
      ('&', Some('='), _) => {
        out.push(AmpEq)
        i += 2
      }
      ('|', Some('='), _) => {
        out.push(PipeEq)
        i += 2
      }
      ('^', Some('='), _) => {
        out.push(CaretEq)
        i += 2
      }
      _ => {
        let tok : JsTok = match c {
          '+' => Plus
          '-' => Minus
          '*' => Star
          '/' => Slash
          '%' => Percent
          '&' => Amp
          '|' => Pipe
          '^' => Caret
          '~' => Tilde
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
  mut break_flag : Bool
  mut continue_flag : Bool
  mut thrown : DmValue?
}

///|
fn JsEval::new(
  toks : Array[JsTok],
  env : DataEnv,
  in_fn : (String) -> Bool,
  pos~ : Int32 = 0,
) -> JsEval {
  {
    toks,
    pos,
    env,
    in_fn,
    returned: None,
    break_flag: false,
    continue_flag: false,
    thrown: None,
  }
}

///|
fn JsEval::is_abrupt(self : JsEval) -> Bool {
  self.returned is Some(_) ||
  self.thrown is Some(_) ||
  self.break_flag ||
  self.continue_flag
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
  let ev = JsEval::new(toks, env, in_fn)
  let val = ev.parse_comma()
  match ev.thrown {
    Some(tv) =>
      raise ScxmlError::new(
        ExprError,
        "Uncaught exception: \{tv.to_js_string()}",
      )
    None => ()
  }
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
/// Execute a `<script>` block (full ES5 statement engine: `var`, `function`,
/// `if`/`else`, `while`, `do..while`, `for`, `for..in`, `switch`, `try`/`catch`/`finally`,
/// `throw`, `break`, `continue`, `return`, assignments, and calls).
pub fn exec_script(
  code : String,
  env : DataEnv,
  in_fn : (String) -> Bool,
) -> Unit raise ScxmlError {
  let toks = tokenize_js(code)
  let ev = JsEval::new(toks, env, in_fn)
  while ev.peek() != Eof && !ev.is_abrupt() {
    ev.exec_stmt()
  }
  match ev.thrown {
    Some(tv) =>
      raise ScxmlError::new(
        ExprError,
        "Uncaught exception: \{tv.to_js_string()}",
      )
    None => ()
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
  let ev = JsEval::new(toks, env, in_fn, pos=1)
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
      PercentEq => buf.write_string("%=")
      AmpEq => buf.write_string("&=")
      PipeEq => buf.write_string("|=")
      CaretEq => buf.write_string("^=")
      Eq => buf.write_string("=")
      EqEq => buf.write_string("==")
      EqEqEq => buf.write_string("===")
      Neq => buf.write_string("!=")
      NeqEq => buf.write_string("!==")
      Lt => buf.write_string("<")
      Lte => buf.write_string("<=")
      Gt => buf.write_string(">")
      Gte => buf.write_string(">=")
      Shl => buf.write_string("<<")
      Shr => buf.write_string(">>")
      UShr => buf.write_string(">>>")
      Amp => buf.write_string("&")
      Pipe => buf.write_string("|")
      Caret => buf.write_string("^")
      Tilde => buf.write_string("~")
      AndAnd => buf.write_string("&&")
      OrOr => buf.write_string("||")
      Bang => buf.write_string("!")
      Arrow => buf.write_string("=>")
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
  let ev = JsEval::new(toks, call_env, self.in_fn)
  while ev.peek() != Eof && !ev.is_abrupt() {
    ev.exec_stmt()
  }
  // Propagate mutations to non-shadowed outer variables back to caller scope
  for k, v in call_env.vars {
    if shadowed.get(k) is None && self.env.vars.get(k) is Some(_) {
      self.env.vars.set(k, v)
    }
  }
  match ev.thrown {
    Some(tv) => {
      self.thrown = Some(tv)
      DUndefined
    }
    None => ev.returned.unwrap_or(DUndefined)
  }
}

///|
fn make_error_obj(msg : String) -> DmValue {
  let m : Map[String, DmValue] = Map([])
  m.set("name", DString("Error"))
  m.set("message", DString(msg))
  DObject(m)
}

///|
fn JsEval::exec_stmt(self : JsEval) -> Unit raise ScxmlError {
  if self.is_abrupt() {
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
        self.parse_comma()
      }
      if self.peek() == Semi {
        ignore(self.advance())
      }
      self.returned = Some(ret_val)
    }
    Ident("throw") => {
      ignore(self.advance())
      let tv = self.parse_comma()
      if self.peek() == Semi {
        ignore(self.advance())
      }
      self.thrown = Some(tv)
    }
    Ident("break") => {
      ignore(self.advance())
      if self.peek() == Semi {
        ignore(self.advance())
      }
      self.break_flag = true
    }
    Ident("continue") => {
      ignore(self.advance())
      if self.peek() == Semi {
        ignore(self.advance())
      }
      self.continue_flag = true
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
      let cond = self.parse_comma()
      self.expect(RParen)
      if self.is_abrupt() {
        return
      }
      if cond.is_truthy() {
        self.exec_stmt_or_block()
        if !self.is_abrupt() && self.peek() == Ident("else") {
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
    Ident("while") => {
      ignore(self.advance())
      self.expect(LParen)
      let cond_pos = self.pos
      let mut depth = 1
      while self.peek() != Eof && depth > 0 {
        match self.advance() {
          LParen => depth += 1
          RParen => depth -= 1
          _ => ()
        }
      }
      let body_pos = self.pos
      self.skip_stmt_or_block()
      let after_pos = self.pos
      let mut iters = 0
      while iters < 10000 {
        iters += 1
        self.pos = cond_pos
        let c = self.parse_comma()
        if self.is_abrupt() {
          self.pos = after_pos
          return
        }
        if !c.is_truthy() {
          break
        }
        self.pos = body_pos
        self.exec_stmt_or_block()
        if self.break_flag {
          self.break_flag = false
          break
        }
        if self.continue_flag {
          self.continue_flag = false
          continue
        }
        if self.returned is Some(_) || self.thrown is Some(_) {
          self.pos = after_pos
          return
        }
      }
      self.pos = after_pos
    }
    Ident("do") => {
      ignore(self.advance())
      let body_pos = self.pos
      self.skip_stmt_or_block()
      if self.peek() != Ident("while") {
        raise ScxmlError::new(ExprError, "expected 'while' after do body")
      }
      ignore(self.advance())
      self.expect(LParen)
      let cond_pos = self.pos
      let mut depth = 1
      while self.peek() != Eof && depth > 0 {
        match self.advance() {
          LParen => depth += 1
          RParen => depth -= 1
          _ => ()
        }
      }
      if self.peek() == Semi {
        ignore(self.advance())
      }
      let after_pos = self.pos
      let mut iters = 0
      while iters < 10000 {
        iters += 1
        self.pos = body_pos
        self.exec_stmt_or_block()
        if self.break_flag {
          self.break_flag = false
          break
        }
        if self.continue_flag {
          self.continue_flag = false
        }
        if self.returned is Some(_) || self.thrown is Some(_) {
          self.pos = after_pos
          return
        }
        self.pos = cond_pos
        let c = self.parse_comma()
        if self.is_abrupt() || !c.is_truthy() {
          break
        }
      }
      self.pos = after_pos
    }
    Ident("for") => self.exec_for_stmt()
    Ident("switch") => self.exec_switch_stmt()
    Ident("try") => self.exec_try_stmt()
    LBrace => {
      ignore(self.advance())
      while self.peek() != RBrace && self.peek() != Eof && !self.is_abrupt() {
        self.exec_stmt()
      }
      if !self.is_abrupt() {
        self.expect(RBrace)
      }
    }
    _ => {
      ignore(self.parse_comma())
      if self.peek() == Semi {
        ignore(self.advance())
      }
    }
  }
}

///|
fn JsEval::exec_for_stmt(self : JsEval) -> Unit raise ScxmlError {
  ignore(self.advance()) // 'for'
  self.expect(LParen)
  // Detect `for ([var|let|const] ident in expr) body`
  let saved = self.pos
  let mut is_for_in = false
  let mut for_in_var = ""
  if self.peek() == Ident("var") ||
    self.peek() == Ident("let") ||
    self.peek() == Ident("const") {
    ignore(self.advance())
  }
  match self.peek() {
    Ident(name) => {
      ignore(self.advance())
      if self.peek() == Ident("in") {
        is_for_in = true
        for_in_var = name
        ignore(self.advance())
      }
    }
    _ => ()
  }
  if is_for_in {
    let target_val = self.parse_comma()
    self.expect(RParen)
    let body_pos = self.pos
    self.skip_stmt_or_block()
    let after_pos = self.pos
    let keys : Array[String] = []
    match target_val {
      DObject(map) =>
        for k, _ in map {
          if !k.has_prefix("__xml_") {
            keys.push(k)
          }
        }
      DArray(arr) =>
        for i = 0; i < arr.length(); i = i + 1 {
          keys.push("\{i}")
        }
      _ => ()
    }
    for k in keys {
      self.env.declare_var(for_in_var, DString(k))
      self.pos = body_pos
      self.exec_stmt_or_block()
      if self.break_flag {
        self.break_flag = false
        break
      }
      if self.continue_flag {
        self.continue_flag = false
        continue
      }
      if self.returned is Some(_) || self.thrown is Some(_) {
        self.pos = after_pos
        return
      }
    }
    self.pos = after_pos
    return
  }
  // C-style `for (init; cond; update) body`
  self.pos = saved
  if self.peek() == Semi {
    ignore(self.advance())
  } else {
    self.exec_stmt()
  }
  let cond_pos = self.pos
  let has_cond = self.peek() != Semi
  while self.peek() != Semi && self.peek() != Eof {
    ignore(self.advance())
  }
  self.expect(Semi)
  let update_pos = self.pos
  let has_update = self.peek() != RParen
  let mut pdepth = 1
  while self.peek() != Eof && pdepth > 0 {
    match self.advance() {
      LParen => pdepth += 1
      RParen => pdepth -= 1
      _ => ()
    }
  }
  let body_pos = self.pos
  self.skip_stmt_or_block()
  let after_pos = self.pos
  let mut iters = 0
  while iters < 10000 {
    iters += 1
    if has_cond {
      self.pos = cond_pos
      let c = self.parse_comma()
      if self.is_abrupt() || !c.is_truthy() {
        break
      }
    }
    self.pos = body_pos
    self.exec_stmt_or_block()
    if self.break_flag {
      self.break_flag = false
      break
    }
    if self.continue_flag {
      self.continue_flag = false
    }
    if self.returned is Some(_) || self.thrown is Some(_) {
      self.pos = after_pos
      return
    }
    if has_update {
      self.pos = update_pos
      ignore(self.parse_comma())
      if self.is_abrupt() {
        break
      }
    }
  }
  self.pos = after_pos
}

///|
fn JsEval::exec_switch_stmt(self : JsEval) -> Unit raise ScxmlError {
  ignore(self.advance()) // 'switch'
  self.expect(LParen)
  let disc = self.parse_comma()
  self.expect(RParen)
  self.expect(LBrace)
  let switch_body_start = self.pos
  let mut depth = 1
  while self.peek() != Eof && depth > 0 {
    match self.advance() {
      LBrace => depth += 1
      RBrace => depth -= 1
      _ => ()
    }
  }
  let after_pos = self.pos
  self.pos = switch_body_start
  let mut matched = false
  let mut default_pos : Int32? = None
  // First pass: look for matching `case`
  while self.pos < after_pos - 1 {
    if self.peek() == Ident("case") {
      ignore(self.advance())
      let cv = self.parse_assign()
      self.expect(Colon)
      if !matched && js_strict_eq(disc, cv) {
        matched = true
      }
      if matched {
        while self.pos < after_pos - 1 &&
              self.peek() != Ident("case") &&
              self.peek() != Ident("default") &&
              !self.is_abrupt() {
          self.exec_stmt()
        }
        if self.break_flag {
          self.break_flag = false
          self.pos = after_pos
          return
        }
        if self.is_abrupt() {
          self.pos = after_pos
          return
        }
      } else {
        while self.pos < after_pos - 1 &&
              self.peek() != Ident("case") &&
              self.peek() != Ident("default") {
          self.skip_stmt_or_block()
        }
      }
    } else if self.peek() == Ident("default") {
      ignore(self.advance())
      self.expect(Colon)
      default_pos = Some(self.pos)
      if matched {
        while self.pos < after_pos - 1 &&
              self.peek() != Ident("case") &&
              self.peek() != Ident("default") &&
              !self.is_abrupt() {
          self.exec_stmt()
        }
        if self.break_flag {
          self.break_flag = false
        }
        self.pos = after_pos
        return
      } else {
        while self.pos < after_pos - 1 &&
              self.peek() != Ident("case") &&
              self.peek() != Ident("default") {
          self.skip_stmt_or_block()
        }
      }
    } else {
      ignore(self.advance())
    }
  }
  if !matched {
    match default_pos {
      Some(dp) => {
        self.pos = dp
        while self.pos < after_pos - 1 &&
              self.peek() != Ident("case") &&
              !self.is_abrupt() {
          self.exec_stmt()
        }
        if self.break_flag {
          self.break_flag = false
        }
      }
      None => ()
    }
  }
  self.pos = after_pos
}

///|
fn JsEval::exec_try_stmt(self : JsEval) -> Unit raise ScxmlError {
  ignore(self.advance()) // 'try'
  let try_pos = self.pos
  self.skip_stmt_or_block()
  let mut catch_var : String? = None
  let mut catch_pos : Int32? = None
  if self.peek() == Ident("catch") {
    ignore(self.advance())
    if self.peek() == LParen {
      ignore(self.advance())
      match self.advance() {
        Ident(cn) => catch_var = Some(cn)
        _ => raise ScxmlError::new(ExprError, "expected catch variable name")
      }
      self.expect(RParen)
    }
    catch_pos = Some(self.pos)
    self.skip_stmt_or_block()
  }
  let mut finally_pos : Int32? = None
  if self.peek() == Ident("finally") {
    ignore(self.advance())
    finally_pos = Some(self.pos)
    self.skip_stmt_or_block()
  }
  let after_pos = self.pos

  // Execute try block (catching both JS `throw` and runtime `ScxmlError`)
  self.pos = try_pos
  let try_res : Result[Unit, ScxmlError] = Ok(self.exec_stmt_or_block()) catch {
    e => Err(e)
  }
  let caught_val : DmValue? = match try_res {
    Err(e) => Some(make_error_obj(e.to_string()))
    Ok(_) =>
      match self.thrown {
        Some(tv) => {
          self.thrown = None
          Some(tv)
        }
        None => None
      }
  }

  // Execute catch block if error occurred
  match (caught_val, catch_pos) {
    (Some(err_v), Some(cp)) => {
      match catch_var {
        Some(cn) => self.env.declare_var(cn, err_v)
        None => ()
      }
      self.pos = cp
      self.exec_stmt_or_block()
    }
    (Some(err_v), None) => self.thrown = Some(err_v)
    (None, _) => ()
  }

  // Always execute finally block (preserving prior return/throw unless finally overrides)
  match finally_pos {
    Some(fp) => {
      let saved_ret = self.returned
      let saved_thr = self.thrown
      let saved_brk = self.break_flag
      let saved_cnt = self.continue_flag
      self.returned = None
      self.thrown = None
      self.break_flag = false
      self.continue_flag = false
      self.pos = fp
      self.exec_stmt_or_block()
      if self.returned is None &&
        self.thrown is None &&
        !self.break_flag &&
        !self.continue_flag {
        self.returned = saved_ret
        self.thrown = saved_thr
        self.break_flag = saved_brk
        self.continue_flag = saved_cnt
      }
    }
    None => ()
  }
  self.pos = after_pos
}

///|
fn JsEval::exec_stmt_or_block(self : JsEval) -> Unit raise ScxmlError {
  if self.peek() == LBrace {
    ignore(self.advance())
    while self.peek() != RBrace && self.peek() != Eof && !self.is_abrupt() {
      self.exec_stmt()
    }
    if !self.is_abrupt() {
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
    let mut pdepth = 0
    let mut bdepth = 0
    while self.peek() != Eof {
      let t = self.peek()
      if pdepth == 0 && bdepth == 0 && (t == Semi || t == RBrace) {
        if t == Semi {
          ignore(self.advance())
        }
        return
      }
      match self.advance() {
        LParen => pdepth += 1
        RParen => if pdepth > 0 { pdepth -= 1 }
        LBrace => bdepth += 1
        RBrace =>
          if bdepth > 0 {
            bdepth -= 1
            if bdepth == 0 && pdepth == 0 {
              return
            }
          }
        _ => ()
      }
    }
  }
}

///|
fn JsEval::parse_comma(self : JsEval) -> DmValue raise ScxmlError {
  let mut val = self.parse_assign()
  while self.peek() == Comma {
    ignore(self.advance())
    val = self.parse_assign()
  }
  val
}

///|
fn apply_compound_op(op : JsTok, cur : DmValue, rhs : DmValue) -> DmValue {
  match op {
    Eq => rhs
    PlusEq => js_add(cur, rhs)
    MinusEq => DNumber(cur.to_number() - rhs.to_number())
    StarEq => DNumber(cur.to_number() * rhs.to_number())
    SlashEq => DNumber(cur.to_number() / rhs.to_number())
    PercentEq => {
      let a = cur.to_number()
      let b = rhs.to_number()
      DNumber(a - (a / b).trunc() * b)
    }
    AmpEq =>
      DNumber((cur.to_number().to_int() & rhs.to_number().to_int()).to_double())
    PipeEq =>
      DNumber((cur.to_number().to_int() | rhs.to_number().to_int()).to_double())
    CaretEq =>
      DNumber((cur.to_number().to_int() ^ rhs.to_number().to_int()).to_double())
    _ => rhs
  }
}

///|
fn is_assign_op(t : JsTok) -> Bool {
  match t {
    Eq
    | PlusEq
    | MinusEq
    | StarEq
    | SlashEq
    | PercentEq
    | AmpEq
    | PipeEq
    | CaretEq => true
    _ => false
  }
}

///|
fn JsEval::parse_arrow_body(self : JsEval) -> String {
  if self.peek() == LBrace {
    ignore(self.advance())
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
    tokens_to_js_src(body_toks)
  } else {
    // Expression-bodied arrow function: collect tokens until unnested `,`, `)`, `]`, `}`, `;`, or `Eof`
    let expr_toks : Array[JsTok] = [Ident("return")]
    let mut pdepth = 0
    let mut bdepth = 0
    let mut kdepth = 0
    while self.peek() != Eof {
      let t = self.peek()
      if pdepth == 0 &&
        bdepth == 0 &&
        kdepth == 0 &&
        (t == Comma || t == RParen || t == RBrack || t == RBrace || t == Semi) {
        break
      }
      let adv = self.advance()
      match adv {
        LParen => pdepth += 1
        RParen => if pdepth > 0 { pdepth -= 1 }
        LBrace => bdepth += 1
        RBrace => if bdepth > 0 { bdepth -= 1 }
        LBrack => kdepth += 1
        RBrack => if kdepth > 0 { kdepth -= 1 }
        _ => ()
      }
      expr_toks.push(adv)
    }
    tokens_to_js_src(expr_toks)
  }
}

///|
fn JsEval::parse_assign(self : JsEval) -> DmValue raise ScxmlError {
  let saved = self.pos
  // 1. Detect single-parameter arrow function `x => ...`
  match self.peek() {
    Ident(param_name) =>
      if self.pos + 1 < self.toks.length() && self.toks[self.pos + 1] == Arrow {
        ignore(self.advance())
        ignore(self.advance())
        let body = self.parse_arrow_body()
        return DFunc([param_name], body)
      }
    LParen => {
      // Detect `(p1, p2, ...) => ...`
      let mut idx = self.pos + 1
      let params : Array[String] = []
      let mut valid = true
      while idx < self.toks.length() && self.toks[idx] != RParen {
        match self.toks[idx] {
          Ident(p) => {
            params.push(p)
            idx += 1
            if idx < self.toks.length() && self.toks[idx] == Comma {
              idx += 1
            } else if idx < self.toks.length() && self.toks[idx] == RParen {
              break
            } else {
              valid = false
              break
            }
          }
          _ => {
            valid = false
            break
          }
        }
      }
      if valid &&
        idx + 1 < self.toks.length() &&
        self.toks[idx] == RParen &&
        self.toks[idx + 1] == Arrow {
        self.pos = idx + 2
        let body = self.parse_arrow_body()
        return DFunc(params, body)
      }
    }
    _ => ()
  }
  // 2. Detect compound/indexed lvalue assignment (`obj.a.b = rhs`, `arr[i] += rhs`)
  match self.peek() {
    Ident(root_name) =>
      if self.pos + 1 < self.toks.length() &&
        (self.toks[self.pos + 1] == Dot || self.toks[self.pos + 1] == LBrack) {
        // Scan member/index chain to check if immediately followed by an assignment operator
        let mut scan = self.pos + 1
        let mut ok_chain = true
        while scan < self.toks.length() {
          if self.toks[scan] == Dot {
            if scan + 1 < self.toks.length() {
              match self.toks[scan + 1] {
                Ident(_) => scan += 2
                _ => {
                  ok_chain = false
                  break
                }
              }
            } else {
              ok_chain = false
              break
            }
          } else if self.toks[scan] == LBrack {
            scan += 1
            let mut kdepth = 1
            while scan < self.toks.length() && kdepth > 0 {
              match self.toks[scan] {
                LBrack => kdepth += 1
                RBrack => kdepth -= 1
                _ => ()
              }
              scan += 1
            }
            if kdepth != 0 {
              ok_chain = false
              break
            }
          } else {
            break
          }
        }
        if ok_chain &&
          scan < self.toks.length() &&
          is_assign_op(self.toks[scan]) {
          if is_system_var(root_name) {
            raise ScxmlError::new(
              ExprError,
              "cannot mutate system variable '\{root_name}'",
            )
          }
          ignore(self.advance()) // root_name
          let mut container = match self.env.get(root_name) {
            Some(v) => v
            None =>
              raise ScxmlError::new(
                ExprError,
                "ReferenceError: '\{root_name}' is not defined",
              )
          }
          // Walk chain up to final segment
          while true {
            match self.peek() {
              Dot => {
                ignore(self.advance())
                let prop = match self.advance() {
                  Ident(p) => p
                  _ =>
                    raise ScxmlError::new(
                      ExprError,
                      "expected property name after '.'",
                    )
                }
                if is_assign_op(self.peek()) {
                  let op = self.advance()
                  let rhs = self.parse_assign()
                  match container {
                    DObject(map) => {
                      let cur = map.get(prop).unwrap_or(DUndefined)
                      let nv = apply_compound_op(op, cur, rhs)
                      map.set(prop, nv)
                      return nv
                    }
                    _ =>
                      raise ScxmlError::new(
                        ExprError,
                        "cannot assign property '\{prop}' on non-object",
                      )
                  }
                } else {
                  container = get_member(container, prop)
                }
              }
              LBrack => {
                ignore(self.advance())
                let key = self.parse_assign()
                self.expect(RBrack)
                if is_assign_op(self.peek()) {
                  let op = self.advance()
                  let rhs = self.parse_assign()
                  match (container, key) {
                    (DObject(map), k) => {
                      let ks = k.to_js_string()
                      let cur = map.get(ks).unwrap_or(DUndefined)
                      let nv = apply_compound_op(op, cur, rhs)
                      map.set(ks, nv)
                      return nv
                    }
                    (DArray(arr), DNumber(idx_d)) => {
                      let idx = idx_d.to_int()
                      if idx < 0 {
                        raise ScxmlError::new(ExprError, "negative array index")
                      }
                      while arr.length() <= idx {
                        arr.push(DUndefined)
                      }
                      let nv = apply_compound_op(op, arr[idx], rhs)
                      arr[idx] = nv
                      return nv
                    }
                    _ =>
                      raise ScxmlError::new(
                        ExprError,
                        "invalid indexed assignment",
                      )
                  }
                } else {
                  container = get_index(container, key)
                }
              }
              _ => break
            }
          }
        }
        self.pos = saved
      }
    _ => ()
  }
  // 3. Detect simple assignment `ident = expr` or `ident += expr` etc.
  match self.peek() {
    Ident(name) => {
      let op = if self.pos + 1 < self.toks.length() {
        self.toks[self.pos + 1]
      } else {
        Eof
      }
      if is_assign_op(op) {
        if is_system_var(name) {
          raise ScxmlError::new(
            ExprError,
            "cannot assign to system variable '\{name}'",
          )
        }
        ignore(self.advance())
        ignore(self.advance())
        let rhs = self.parse_assign()
        let cur = self.env.get(name).unwrap_or(DUndefined)
        let next_val = apply_compound_op(op, cur, rhs)
        self.env.vars.set(name, next_val)
        return next_val
      } else {
        self.pos = saved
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
  let mut left = self.parse_bit_or()
  while self.peek() == AndAnd {
    ignore(self.advance())
    let right = self.parse_bit_or()
    left = if left.is_truthy() { right } else { left }
  }
  left
}

///|
fn JsEval::parse_bit_or(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_bit_xor()
  while self.peek() == Pipe {
    ignore(self.advance())
    let right = self.parse_bit_xor()
    left = DNumber(
      (left.to_number().to_int() | right.to_number().to_int()).to_double(),
    )
  }
  left
}

///|
fn JsEval::parse_bit_xor(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_bit_and()
  while self.peek() == Caret {
    ignore(self.advance())
    let right = self.parse_bit_and()
    left = DNumber(
      (left.to_number().to_int() ^ right.to_number().to_int()).to_double(),
    )
  }
  left
}

///|
fn JsEval::parse_bit_and(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_equality()
  while self.peek() == Amp {
    ignore(self.advance())
    let right = self.parse_equality()
    left = DNumber(
      (left.to_number().to_int() & right.to_number().to_int()).to_double(),
    )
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
  let mut left = self.parse_shift()
  while true {
    match self.peek() {
      Lt => {
        ignore(self.advance())
        let right = self.parse_shift()
        left = DBool(js_lt(left, right))
      }
      Lte => {
        ignore(self.advance())
        let right = self.parse_shift()
        left = DBool(js_lte(left, right))
      }
      Gt => {
        ignore(self.advance())
        let right = self.parse_shift()
        left = DBool(js_lt(right, left))
      }
      Gte => {
        ignore(self.advance())
        let right = self.parse_shift()
        left = DBool(js_lte(right, left))
      }
      Ident("in") => {
        ignore(self.advance())
        let right = self.parse_shift()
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
fn JsEval::parse_shift(self : JsEval) -> DmValue raise ScxmlError {
  let mut left = self.parse_additive()
  while true {
    match self.peek() {
      Shl => {
        ignore(self.advance())
        let right = self.parse_additive()
        let amt = right.to_number().to_int() & 31
        left = DNumber((left.to_number().to_int() << amt).to_double())
      }
      Shr => {
        ignore(self.advance())
        let right = self.parse_additive()
        let amt = right.to_number().to_int() & 31
        left = DNumber((left.to_number().to_int() >> amt).to_double())
      }
      UShr => {
        ignore(self.advance())
        let right = self.parse_additive()
        let amt = right.to_number().to_int() & 31
        let u = left.to_number().to_int().reinterpret_as_uint() >> amt
        left = DNumber(u.to_double())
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
    Tilde => {
      ignore(self.advance())
      DNumber(self.parse_unary().to_number().to_int().lnot().to_double())
    }
    Ident("delete") => {
      ignore(self.advance())
      match self.peek() {
        Ident(root_name) => {
          if is_system_var(root_name) {
            return DBool(false)
          }
          ignore(self.advance())
          let mut cur = match self.env.get(root_name) {
            Some(v) => v
            None => return DBool(true)
          }
          while self.peek() == Dot || self.peek() == LBrack {
            if self.peek() == Dot {
              ignore(self.advance())
              let prop = match self.advance() {
                Ident(p) => p
                _ =>
                  raise ScxmlError::new(
                    ExprError,
                    "expected property after '.' in delete",
                  )
              }
              if self.peek() != Dot && self.peek() != LBrack {
                match cur {
                  DObject(map) => {
                    map.remove(prop)
                    return DBool(true)
                  }
                  _ => return DBool(true)
                }
              } else {
                cur = get_member(cur, prop)
              }
            } else {
              ignore(self.advance())
              let key = self.parse_assign()
              self.expect(RBrack)
              if self.peek() != Dot && self.peek() != LBrack {
                match cur {
                  DObject(map) => {
                    map.remove(key.to_js_string())
                    return DBool(true)
                  }
                  DArray(arr) => {
                    let ix = key.to_number().to_int()
                    if ix >= 0 && ix < arr.length() {
                      arr[ix] = DUndefined
                    }
                    return DBool(true)
                  }
                  _ => return DBool(true)
                }
              } else {
                cur = get_index(cur, key)
              }
            }
          }
          DBool(false)
        }
        _ => {
          ignore(self.parse_unary())
          DBool(true)
        }
      }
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
        "Error" => {
          let msg = if args.is_empty() { "" } else { args[0].to_js_string() }
          make_error_obj(msg)
        }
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
          name == "Object" ||
          name == "Number"
        ) &&
        next_tok == Dot {
        ignore(self.advance())
        ignore(self.advance())
        let member_name = match self.advance() {
          Ident(m) => m
          _ =>
            raise ScxmlError::new(
              ExprError,
              "expected property or method name after '\{name}.'",
            )
        }
        if self.peek() == LParen {
          let args = self.parse_call_args()
          eval_static_method(name, member_name, args)
        } else {
          eval_static_prop(name, member_name)
        }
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
          val = self.eval_method_call(val, prop, args)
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
    "isFinite" =>
      match args {
        [a, ..] => {
          let n = a.to_number()
          DBool(!n.is_nan() && !n.is_inf())
        }
        [] => DBool(false)
      }
    "Error" => {
      let msg = if args.is_empty() { "" } else { args[0].to_js_string() }
      make_error_obj(msg)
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
fn eval_static_prop(recv : String, prop : String) -> DmValue {
  match (recv, prop) {
    ("Math", "PI") => DNumber(3.141592653589793)
    ("Math", "E") => DNumber(2.718281828459045)
    ("Math", "LN2") => DNumber(0.6931471805599453)
    ("Math", "SQRT2") => DNumber(1.4142135623730951)
    ("Number", "NaN") => DNumber(0.0 / 0.0)
    ("Number", "POSITIVE_INFINITY") => DNumber(1.0 / 0.0)
    ("Number", "NEGATIVE_INFINITY") => DNumber(-1.0 / 0.0)
    ("Number", "MAX_SAFE_INTEGER") => DNumber(9007199254740991.0)
    _ => DUndefined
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
    ("Math", "round") => DNumber((args[0].to_number() + 0.5).floor())
    ("Math", "trunc") => DNumber(args[0].to_number().trunc())
    ("Math", "abs") => {
      let n = args[0].to_number()
      DNumber(if n < 0.0 { -n } else { n })
    }
    ("Math", "sqrt") => DNumber(args[0].to_number().sqrt())
    ("Math", "sign") => {
      let n = args[0].to_number()
      if n.is_nan() {
        DNumber(0.0 / 0.0)
      } else if n > 0.0 {
        DNumber(1.0)
      } else if n < 0.0 {
        DNumber(-1.0)
      } else {
        DNumber(0.0)
      }
    }
    ("Math", "pow") => {
      let base = args[0].to_number()
      let exp = args[1].to_number()
      DNumber(@math.pow(base, exp))
    }
    ("Math", "min") => {
      if args.is_empty() {
        return DNumber(1.0 / 0.0)
      }
      let mut best = args[0].to_number()
      for i = 1; i < args.length(); i = i + 1 {
        let v = args[i].to_number()
        if v.is_nan() || v < best {
          best = v
        }
      }
      DNumber(best)
    }
    ("Math", "max") => {
      if args.is_empty() {
        return DNumber(-1.0 / 0.0)
      }
      let mut best = args[0].to_number()
      for i = 1; i < args.length(); i = i + 1 {
        let v = args[i].to_number()
        if v.is_nan() || v > best {
          best = v
        }
      }
      DNumber(best)
    }
    ("Number", "isNaN") =>
      match args {
        [DNumber(n)] => DBool(n.is_nan())
        _ => DBool(false)
      }
    ("Number", "isFinite") =>
      match args {
        [DNumber(n)] => DBool(!n.is_nan() && !n.is_inf())
        _ => DBool(false)
      }
    ("Number", "isInteger") =>
      match args {
        [DNumber(n)] => DBool(!n.is_nan() && !n.is_inf() && n.trunc() == n)
        _ => DBool(false)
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
            if !k.has_prefix("__xml_") {
              ks.push(DString(k))
            }
          }
          DArray(ks)
        }
        _ => DArray([])
      }
    ("Object", "values") =>
      match args {
        [DObject(map)] => {
          let vs : Array[DmValue] = []
          for k, v in map {
            if !k.has_prefix("__xml_") {
              vs.push(v)
            }
          }
          DArray(vs)
        }
        _ => DArray([])
      }
    ("Object", "entries") =>
      match args {
        [DObject(map)] => {
          let es : Array[DmValue] = []
          for k, v in map {
            if !k.has_prefix("__xml_") {
              es.push(DArray([DString(k), v]))
            }
          }
          DArray(es)
        }
        _ => DArray([])
      }
    ("Object", "assign") =>
      match args {
        [DObject(target), ..] => {
          for i = 1; i < args.length(); i = i + 1 {
            match args[i] {
              DObject(src) =>
                for k, v in src {
                  target.set(k, v)
                }
              _ => ()
            }
          }
          DObject(target)
        }
        _ => DObject(Map([]))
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
fn JsEval::eval_method_call(
  self : JsEval,
  recv : DmValue,
  meth : String,
  args : Array[DmValue],
) -> DmValue raise ScxmlError {
  // 1. User-defined object method (`obj.fn(...)`) with `this` bound to `recv`
  match recv {
    DObject(map) =>
      match map.get(meth) {
        Some(DFunc(params, body_src)) =>
          return self.invoke_dfunc(params, body_src, args, Some(recv))
        _ => ()
      }
    _ => ()
  }
  match (recv, meth) {
    (DArray(arr), "push") => {
      for a in args {
        arr.push(a)
      }
      DNumber(arr.length().to_double())
    }
    (DArray(arr), "pop") =>
      match arr.pop() {
        Some(v) => v
        None => DUndefined
      }
    (DArray(arr), "shift") =>
      if arr.is_empty() {
        DUndefined
      } else {
        arr.remove(0)
      }
    (DArray(arr), "unshift") => {
      let old = arr.copy()
      arr.clear()
      for a in args {
        arr.push(a)
      }
      for item in old {
        arr.push(item)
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
    (DArray(arr), "slice") => {
      let len = arr.length()
      let raw_lo = if args.is_empty() {
        0
      } else {
        args[0].to_number().to_int()
      }
      let raw_hi = if args.length() >= 2 {
        args[1].to_number().to_int()
      } else {
        len
      }
      let lo = if raw_lo < 0 {
        let v = len + raw_lo
        if v < 0 {
          0
        } else {
          v
        }
      } else if raw_lo > len {
        len
      } else {
        raw_lo
      }
      let hi = if raw_hi < 0 {
        let v = len + raw_hi
        if v < 0 {
          0
        } else {
          v
        }
      } else if raw_hi > len {
        len
      } else {
        raw_hi
      }
      let out : Array[DmValue] = []
      for i = lo; i < hi; i = i + 1 {
        out.push(arr[i])
      }
      DArray(out)
    }
    (DArray(arr), "splice") => {
      let len = arr.length()
      let raw_start = if args.is_empty() {
        0
      } else {
        args[0].to_number().to_int()
      }
      let start = if raw_start < 0 {
        let v = len + raw_start
        if v < 0 {
          0
        } else {
          v
        }
      } else if raw_start > len {
        len
      } else {
        raw_start
      }
      let del_count = if args.length() >= 2 {
        let d = args[1].to_number().to_int()
        if d < 0 {
          0
        } else if start + d > len {
          len - start
        } else {
          d
        }
      } else {
        len - start
      }
      let removed : Array[DmValue] = []
      for _i = 0; _i < del_count; _i = _i + 1 {
        removed.push(arr.remove(start))
      }
      if args.length() > 2 {
        let tail : Array[DmValue] = []
        while arr.length() > start {
          tail.push(arr.remove(start))
        }
        for i = 2; i < args.length(); i = i + 1 {
          arr.push(args[i])
        }
        for it in tail {
          arr.push(it)
        }
      }
      DArray(removed)
    }
    (DArray(arr), "reverse") => {
      let mut l = 0
      let mut r = arr.length() - 1
      while l < r {
        let tmp = arr[l]
        arr[l] = arr[r]
        arr[r] = tmp
        l += 1
        r -= 1
      }
      DArray(arr)
    }
    (DArray(arr), "sort") => {
      // Insertion sort (deterministic, supports optional JS comparator callback)
      let cmp_opt : (Array[String], String)? = match args {
        [DFunc(p, b), ..] => Some((p, b))
        _ => None
      }
      for i = 1; i < arr.length(); i = i + 1 {
        let key = arr[i]
        let mut j = i - 1
        while j >= 0 {
          let gt = match cmp_opt {
            Some((p, b)) =>
              self.invoke_dfunc(p, b, [arr[j], key], None).to_number() > 0.0
            None => arr[j].to_js_string() > key.to_js_string()
          }
          if gt {
            arr[j + 1] = arr[j]
            j -= 1
          } else {
            break
          }
        }
        arr[j + 1] = key
      }
      DArray(arr)
    }
    (DArray(arr), "map") =>
      match args {
        [DFunc(p, b), ..] => {
          let out : Array[DmValue] = []
          for i = 0; i < arr.length(); i = i + 1 {
            out.push(
              self.invoke_dfunc(
                p,
                b,
                [arr[i], DNumber(i.to_double()), DArray(arr)],
                None,
              ),
            )
          }
          DArray(out)
        }
        _ => raise ScxmlError::new(ExprError, "Array.map expects a function")
      }
    (DArray(arr), "filter") =>
      match args {
        [DFunc(p, b), ..] => {
          let out : Array[DmValue] = []
          for i = 0; i < arr.length(); i = i + 1 {
            let keep = self
              .invoke_dfunc(
                p,
                b,
                [arr[i], DNumber(i.to_double()), DArray(arr)],
                None,
              )
              .is_truthy()
            if keep {
              out.push(arr[i])
            }
          }
          DArray(out)
        }
        _ => raise ScxmlError::new(ExprError, "Array.filter expects a function")
      }
    (DArray(arr), "reduce") =>
      match args {
        [DFunc(p, b), ..] => {
          let (init_acc, start_idx) = if args.length() >= 2 {
            (args[1], 0)
          } else if !arr.is_empty() {
            (arr[0], 1)
          } else {
            raise ScxmlError::new(
              ExprError,
              "Reduce of empty array with no initial value",
            )
          }
          let mut acc = init_acc
          for i = start_idx; i < arr.length(); i = i + 1 {
            acc = self.invoke_dfunc(
              p,
              b,
              [acc, arr[i], DNumber(i.to_double()), DArray(arr)],
              None,
            )
          }
          acc
        }
        _ => raise ScxmlError::new(ExprError, "Array.reduce expects a function")
      }
    (DArray(arr), "forEach") =>
      match args {
        [DFunc(p, b), ..] => {
          for i = 0; i < arr.length(); i = i + 1 {
            ignore(
              self.invoke_dfunc(
                p,
                b,
                [arr[i], DNumber(i.to_double()), DArray(arr)],
                None,
              ),
            )
          }
          DUndefined
        }
        _ =>
          raise ScxmlError::new(ExprError, "Array.forEach expects a function")
      }
    (DArray(arr), "some") =>
      match args {
        [DFunc(p, b), ..] => {
          for i = 0; i < arr.length(); i = i + 1 {
            if self
              .invoke_dfunc(
                p,
                b,
                [arr[i], DNumber(i.to_double()), DArray(arr)],
                None,
              )
              .is_truthy() {
              return DBool(true)
            }
          }
          DBool(false)
        }
        _ => raise ScxmlError::new(ExprError, "Array.some expects a function")
      }
    (DArray(arr), "every") =>
      match args {
        [DFunc(p, b), ..] => {
          for i = 0; i < arr.length(); i = i + 1 {
            if !self
              .invoke_dfunc(
                p,
                b,
                [arr[i], DNumber(i.to_double()), DArray(arr)],
                None,
              )
              .is_truthy() {
              return DBool(false)
            }
          }
          DBool(true)
        }
        _ => raise ScxmlError::new(ExprError, "Array.every expects a function")
      }
    (DArray(arr), "find") =>
      match args {
        [DFunc(p, b), ..] => {
          for i = 0; i < arr.length(); i = i + 1 {
            if self
              .invoke_dfunc(
                p,
                b,
                [arr[i], DNumber(i.to_double()), DArray(arr)],
                None,
              )
              .is_truthy() {
              return arr[i]
            }
          }
          DUndefined
        }
        _ => raise ScxmlError::new(ExprError, "Array.find expects a function")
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
    (DArray(arr), "lastIndexOf") => {
      let target = if args.is_empty() { DUndefined } else { args[0] }
      for i = arr.length() - 1; i >= 0; i = i - 1 {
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
    (DString(s), "charAt") => {
      let idx = if args.is_empty() { 0 } else { args[0].to_number().to_int() }
      let chars = s.to_array()
      if idx >= 0 && idx < chars.length() {
        let b = StringBuilder()
        b.write_char(chars[idx])
        DString(b.to_string())
      } else {
        DString("")
      }
    }
    (DString(s), "charCodeAt") => {
      let idx = if args.is_empty() { 0 } else { args[0].to_number().to_int() }
      let chars = s.to_array()
      if idx >= 0 && idx < chars.length() {
        DNumber(chars[idx].to_int().to_double())
      } else {
        DNumber(0.0 / 0.0)
      }
    }
    (DString(s), "indexOf") => {
      let sub = if args.is_empty() { "" } else { args[0].to_js_string() }
      match s.find(sub) {
        Some(idx) => DNumber(idx.to_double())
        None => DNumber(-1.0)
      }
    }
    (DString(s), "lastIndexOf") => {
      let sub = if args.is_empty() { "" } else { args[0].to_js_string() }
      match s.rev_find(sub) {
        Some(idx) => DNumber(idx.to_double())
        None => DNumber(-1.0)
      }
    }
    (DString(s), "includes") => {
      let sub = if args.is_empty() { "" } else { args[0].to_js_string() }
      DBool(s.contains(sub))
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
    (DString(s), "replace") => {
      let pat = if args.is_empty() { "" } else { args[0].to_js_string() }
      let rep = if args.length() >= 2 { args[1].to_js_string() } else { "" }
      DString(s.replace(old=pat, new=rep))
    }
    (DString(s), "repeat") => {
      let n = if args.is_empty() { 0 } else { args[0].to_number().to_int() }
      let buf = StringBuilder()
      for _i = 0; _i < n; _i = _i + 1 {
        buf.write_string(s)
      }
      DString(buf.to_string())
    }
    (DString(s), "concat") => {
      let buf = StringBuilder()
      buf.write_string(s)
      for a in args {
        buf.write_string(a.to_js_string())
      }
      DString(buf.to_string())
    }
    (DString(s), "split") => {
      let sep = if args.is_empty() { "" } else { args[0].to_js_string() }
      let out : Array[DmValue] = []
      for part in s.split(sep) {
        out.push(DString(part.to_owned()))
      }
      DArray(out)
    }
    (DString(s), "slice") | (DString(s), "substring") => {
      let len = s.length()
      let raw_lo = if args.is_empty() {
        0
      } else {
        args[0].to_number().to_int()
      }
      let raw_hi = if args.length() >= 2 {
        args[1].to_number().to_int()
      } else {
        len
      }
      let lo = if meth == "slice" && raw_lo < 0 {
        let v = len + raw_lo
        if v < 0 {
          0
        } else {
          v
        }
      } else if raw_lo < 0 {
        0
      } else {
        raw_lo
      }
      let hi = if meth == "slice" && raw_hi < 0 {
        let v = len + raw_hi
        if v < 0 {
          0
        } else {
          v
        }
      } else if raw_hi < 0 {
        0
      } else {
        raw_hi
      }
      DString(s.clamped_view(start=lo, end=hi).to_owned())
    }
    (DString(s), "substr") => {
      let len = s.length()
      let raw_lo = if args.is_empty() {
        0
      } else {
        args[0].to_number().to_int()
      }
      let lo = if raw_lo < 0 {
        let v = len + raw_lo
        if v < 0 {
          0
        } else {
          v
        }
      } else {
        raw_lo
      }
      let hi = if args.length() >= 2 {
        lo + args[1].to_number().to_int()
      } else {
        len
      }
      DString(s.clamped_view(start=lo, end=hi).to_owned())
    }
    (DObject(map), "hasOwnProperty") => {
      let key = if args.is_empty() { "" } else { args[0].to_js_string() }
      DBool(map.get(key) is Some(_))
    }
    (DObject(map), "hasAttribute") => {
      let attr_name = if args.is_empty() { "" } else { args[0].to_js_string() }
      match map.get("__xml_attrs__") {
        Some(DObject(attrs)) => DBool(attrs.get(attr_name) is Some(_))
        _ => DBool(false)
      }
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
