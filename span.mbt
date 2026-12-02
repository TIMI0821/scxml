///|
/// Source location and structured diagnostics for MoonSCXML (`TIMI0821/scxml`).

///|
#derive(Eq, Debug)
pub(all) struct Position {
  offset : Int32
  line : Int32
  column : Int32
}

///|
pub fn Position::new(offset : Int32, line : Int32, column : Int32) -> Position {
  { offset, line, column, }
}

///|
pub fn Position::zero() -> Position {
  { offset: 0, line: 1, column: 1, }
}

///|
pub impl Show for Position with fn output(self, logger) {
  logger.write_string("\{self.line}:\{self.column}")
}

///|
#derive(Eq, Debug)
pub(all) struct Span {
  start : Position
  end : Position
}

///|
pub fn Span::new(start : Position, end : Position) -> Span {
  { start, end, }
}

///|
pub fn Span::zero() -> Span {
  { start: Position::zero(), end: Position::zero(), }
}

///|
pub impl Show for Span with fn output(self, logger) {
  logger.write_string("\{self.start}-\{self.end}")
}

///|
#derive(Eq, Debug)
pub(all) enum ScxmlErrorKind {
  XmlError
  ParseError
  ValidationError
  ExprError
  RuntimeError
  XStateError
}

///|
pub impl Show for ScxmlErrorKind with fn output(self, logger) {
  let s = match self {
    XmlError => "xml error"
    ParseError => "parse error"
    ValidationError => "validation error"
    ExprError => "expression error"
    RuntimeError => "runtime error"
    XStateError => "xstate error"
  }
  logger.write_string(s)
}

///|
#derive(Eq, Debug)
pub(all) suberror ScxmlError {
  ScxmlError(kind~ : ScxmlErrorKind, message~ : String, span~ : Span?)
}

///|
pub fn ScxmlError::new(
  kind : ScxmlErrorKind,
  message : String,
  span~ : Span? = None,
) -> ScxmlError {
  ScxmlError(kind~, message~, span~)
}

///|
pub impl Show for ScxmlError with fn output(self, logger) {
  match self {
    ScxmlError(kind~, message~, span~) => {
      logger.write_string("\{kind}: \{message}")
      match span {
        Some(sp) => logger.write_string(" (at \{sp.start})")
        None => ()
      }
    }
  }
}

///|
pub fn ScxmlError::to_string(self : ScxmlError) -> String {
  Show::to_string(self)
}

///|
#derive(Eq, Debug)
pub(all) enum Severity {
  Error
  Warning
}

///|
#derive(Eq, Debug)
pub(all) struct ValidationDiagnostic {
  severity : Severity
  code : String
  state_id : String?
  message : String
  span : Span?
}

///|
pub impl Show for ValidationDiagnostic with fn output(self, logger) {
  let sev = match self.severity {
    Error => "error"
    Warning => "warning"
  }
  logger.write_string("[\{sev}:\{self.code}] ")
  match self.state_id {
    Some(id) => logger.write_string("state '\{id}': ")
    None => ()
  }
  logger.write_string(self.message)
  match self.span {
    Some(sp) => logger.write_string(" (at \{sp.start})")
    None => ()
  }
}
