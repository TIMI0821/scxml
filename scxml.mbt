///|
/// High-level public API facade for MoonSCXML (`TIMI0821/scxml`) —
/// Pure MoonBit W3C SCXML 1.0 Statechart Engine, Bounded Model Checker,
/// XState v5 Interop & Visual Statechart Toolkit.

///|
/// Parse a W3C SCXML 1.0 XML string into an `ScxmlDoc`.
pub fn parse(src : String) -> ScxmlDoc raise ScxmlError {
  parse_scxml(src)
}

///|
/// Parse an SCXML 1.0 document and immediately start an `Interpreter`.
pub fn start(
  src : String,
  session_id~ : String = "scxml-session-1",
  record_trace~ : Bool = true,
  resolver~ : ((String) -> String?)? = None,
) -> Interpreter raise ScxmlError {
  let doc = parse_scxml(src)
  let interp = Interpreter::new(doc, session_id~, record_trace~, resolver~)
  interp.start()
  interp
}

///|
/// Parse, start, feed an ordered list of external event names, and return the `Interpreter`.
pub fn run_events(
  src : String,
  events : Array[String],
) -> Interpreter raise ScxmlError {
  let interp = start(src)
  for ev in events {
    interp.send(ev)
  }
  interp
}

///|
/// Parse an XState v5 JSON string and immediately start an `Interpreter`.
pub fn start_xstate(
  xstate_json : String,
  session_id~ : String = "xstate-session-1",
) -> Interpreter raise ScxmlError {
  let doc = parse_xstate_json(xstate_json)
  let interp = Interpreter::new(doc, session_id~)
  interp.start()
  interp
}
