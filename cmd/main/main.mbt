///|
/// MoonSCXML CLI & Conformance Runner (`TIMI0821/scxml/cmd/main`).
///
/// Modes:
/// - No arguments: executes 4 real-world statechart scenarios
///   (Autonomous Drone parallel+history+timers, E-Commerce Order `<invoke>`,
///   Smart-Lock Bounded Model Checking, and XState v5 Interop + Mermaid/DOT/SVG).
/// - `--run-env`: reads SCXML source from `SCXML_SRC` env var, runs to
///   completion (advancing virtual clock up to `SCXML_MAX_DELAY_MS` default
///   60000ms), and prints a machine-readable JSON result for W3C IRP testing.
/// - `--validate-env`: validates `SCXML_SRC` and prints JSON diagnostics.
/// - `--modelcheck-env`: runs bounded BFS model checking on `SCXML_SRC`
///   (optional `SCXML_SAFETY_COND` and `SCXML_MAX_STATES`).
/// - `--mermaid-env` / `--svg-env` / `--xstate-env`: exports `SCXML_SRC`.
fn json_str_array(items : Array[String]) -> @json.Json {
  let arr : Array[@json.Json] = []
  for s in items {
    arr.push(@json.Json::string(s))
  }
  @json.Json::array(arr)
}

///|
fn join_csv(items : Array[String]) -> String {
  let sb = StringBuilder()
  sb.write_string("[")
  for i = 0; i < items.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(items[i])
  }
  sb.write_string("]")
  sb.to_string()
}

///|
fn parse_pos_int64(s : String, fallback : Int64) -> Int64 {
  if s.length() == 0 {
    return fallback
  }
  let mut acc = 0L
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i]
    if c >= '0' && c <= '9' {
      acc = acc * 10L + (c.to_int() - 48).to_int64()
    } else {
      return fallback
    }
  }
  acc
}

///|
fn build_env_resolver(env_vars : Map[String, String]) -> ((String) -> String?)? {
  match env_vars.get("SCXML_FILES_JSON") {
    None => None
    Some(raw) => {
      let parsed : Result[@json.Json, Error] = Ok(@json.parse(raw)) catch {
        e => Err(e)
      }
      match parsed {
        Ok(Object(map)) => {
          let files : Map[String, String] = Map([])
          for k, v in map {
            match v {
              String(content) => files.set(k, content)
              _ => ()
            }
          }
          Some(fn(uri : String) -> String? {
            match files.get(uri) {
              Some(s) => Some(s)
              None => {
                let stripped = if uri.has_prefix("file://") {
                  uri.clamped_view(start=7).to_owned()
                } else if uri.has_prefix("file:") {
                  uri.clamped_view(start=5).to_owned()
                } else {
                  uri
                }
                files.get(stripped)
              }
            }
          })
        }
        _ => None
      }
    }
  }
}

///|
fn run_env_mode(env_vars : Map[String, String]) -> Unit {
  let src = match env_vars.get("SCXML_SRC") {
    Some(s) => s
    None => {
      println("{\"error\":\"missing SCXML_SRC environment variable\"}")
      return
    }
  }
  let max_ms : Int64 = match env_vars.get("SCXML_MAX_DELAY_MS") {
    Some(s) => parse_pos_int64(s, 60000L)
    None => 60000L
  }
  let max_micro : Int32 = match env_vars.get("SCXML_MAX_MICROSTEPS") {
    Some(s) => parse_pos_int64(s, 500L).to_int()
    None => 500
  }
  let resolver = build_env_resolver(env_vars)
  let parsed = Ok(@scxml.parse_scxml(src)) catch { e => Err(e.to_string()) }
  match parsed {
    Err(msg) => {
      let obj : Map[String, @json.Json] = Map([])
      obj.set("ok", @json.Json::boolean(false))
      obj.set("stage", @json.Json::string("parse"))
      obj.set("error", @json.Json::string(msg))
      println(@json.Json::object(obj).stringify())
    }
    Ok(doc) => {
      let interp = @scxml.Interpreter::new(
        doc,
        record_trace=false,
        max_microsteps=max_micro,
        resolver~,
      )
      interp.start()
      interp.run_delayed_until_done(max_ms~)
      let active = interp.active_states()
      let leaves = interp.active_leaf_states()
      let passed = interp.is_in("pass")
      let failed = interp.is_in("fail")
      let legal_errors = @scxml.verify_legal_configuration(doc, active)
      let log_items : Array[@json.Json] = []
      for entry in interp.logs {
        let lobj : Map[String, @json.Json] = Map([])
        match entry.label {
          Some(l) => lobj.set("label", @json.Json::string(l))
          None => ()
        }
        lobj.set("message", @json.Json::string(entry.message))
        log_items.push(@json.Json::object(lobj))
      }
      let obj : Map[String, @json.Json] = Map([])
      obj.set("ok", @json.Json::boolean(true))
      obj.set("final", @json.Json::boolean(interp.is_final()))
      obj.set("passed", @json.Json::boolean(passed))
      obj.set("failed", @json.Json::boolean(failed))
      obj.set("active", json_str_array(active))
      obj.set("leaves", json_str_array(leaves))
      obj.set("steps", @json.Json::number(interp.step_count.to_double()))
      obj.set("now_ms", @json.Json::number(interp.now_ms.to_double()))
      obj.set(
        "pending_timers",
        @json.Json::number(interp.pending_timer_count().to_double()),
      )
      obj.set("legal_errors", json_str_array(legal_errors))
      obj.set("logs", @json.Json::array(log_items))
      println(@json.Json::object(obj).stringify())
    }
  }
}

///|
fn validate_env_mode(env_vars : Map[String, String]) -> Unit {
  let src = match env_vars.get("SCXML_SRC") {
    Some(s) => s
    None => {
      println("{\"error\":\"missing SCXML_SRC\"}")
      return
    }
  }
  let parsed = Ok(@scxml.parse_scxml(src)) catch { e => Err(e.to_string()) }
  match parsed {
    Err(msg) => {
      let obj : Map[String, @json.Json] = Map([])
      obj.set("valid", @json.Json::boolean(false))
      obj.set("parse_error", @json.Json::string(msg))
      println(@json.Json::object(obj).stringify())
    }
    Ok(doc) => {
      let diags = @scxml.validate(doc)
      let items : Array[@json.Json] = []
      for d in diags {
        let dobj : Map[String, @json.Json] = Map([])
        dobj.set("code", @json.Json::string(d.code))
        dobj.set("message", @json.Json::string(d.message))
        dobj.set(
          "severity",
          @json.Json::string(
            match d.severity {
              @scxml.Error => "error"
              @scxml.Warning => "warning"
            },
          ),
        )
        items.push(@json.Json::object(dobj))
      }
      let obj : Map[String, @json.Json] = Map([])
      obj.set("valid", @json.Json::boolean(@scxml.is_valid(doc)))
      obj.set("diagnostics", @json.Json::array(items))
      println(@json.Json::object(obj).stringify())
    }
  }
}

///|
fn modelcheck_env_mode(env_vars : Map[String, String]) -> Unit {
  let src = match env_vars.get("SCXML_SRC") {
    Some(s) => s
    None => {
      println("{\"error\":\"missing SCXML_SRC\"}")
      return
    }
  }
  let safety_cond = env_vars.get("SCXML_SAFETY_COND")
  let max_states : Int32 = match env_vars.get("SCXML_MAX_STATES") {
    Some(s) => parse_pos_int64(s, 1024L).to_int()
    None => 1024
  }
  let parsed = Ok(@scxml.parse_scxml(src)) catch { e => Err(e.to_string()) }
  match parsed {
    Err(msg) => println("{\"error\":\"" + msg + "\"}")
    Ok(doc) => {
      let report = @scxml.model_check(doc, max_states~, safety_cond~)
      let obj : Map[String, @json.Json] = Map([])
      obj.set("clean", @json.Json::boolean(report.is_clean()))
      obj.set(
        "explored_states",
        @json.Json::number(report.explored_states.to_double()),
      )
      obj.set(
        "explored_edges",
        @json.Json::number(report.explored_edges.to_double()),
      )
      obj.set("truncated", @json.Json::boolean(report.truncated))
      obj.set("reachable", json_str_array(report.reachable_state_ids))
      obj.set("unreachable", json_str_array(report.unreachable_state_ids))
      obj.set(
        "deadlock_count",
        @json.Json::number(report.deadlocks.length().to_double()),
      )
      obj.set(
        "invariant_violation_count",
        @json.Json::number(report.invariant_violations.length().to_double()),
      )
      obj.set(
        "legal_config_violations",
        json_str_array(report.legal_config_violations),
      )
      println(@json.Json::object(obj).stringify())
    }
  }
}

///|
fn export_env_mode(mode : String, env_vars : Map[String, String]) -> Unit {
  let src = match env_vars.get("SCXML_SRC") {
    Some(s) => s
    None => {
      println("error: missing SCXML_SRC")
      return
    }
  }
  let parsed = Ok(@scxml.parse_scxml(src)) catch { e => Err(e.to_string()) }
  match parsed {
    Err(msg) => println("error: " + msg)
    Ok(doc) =>
      if mode == "--mermaid-env" {
        println(@scxml.to_mermaid(doc))
      } else if mode == "--svg-env" {
        println(@scxml.to_svg(doc))
      } else if mode == "--xstate-env" {
        println(@scxml.to_xstate_json(doc).stringify(indent=2))
      } else {
        println(@scxml.to_scxml_xml(doc))
      }
  }
}

///|
fn run_demo_scenarios() -> Unit {
  println("================================================================")
  println("  MoonSCXML — W3C SCXML 1.0 Engine & Bounded Model Checker Demo")
  println("================================================================")
  println("")

  // Scenario 1: Autonomous Drone (Parallel + Deep History + Virtual-Clock Watchdog)
  println(
    "[1/4] Autonomous Drone Controller (Parallel + Deep History + Timers)",
  )
  let drone_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<scxml xmlns="http://www.w3.org/2005/07/scxml" version="1.0" datamodel="ecmascript" initial="mission">
    #|  <datamodel>
    #|    <data id="battery" expr="100"/>
    #|    <data id="waypoints" expr="0"/>
    #|  </datamodel>
    #|  <parallel id="mission">
    #|    <state id="nav" initial="takeoff">
    #|      <history id="nav_hist" type="deep"><transition target="takeoff"/></history>
    #|      <state id="takeoff">
    #|        <transition event="airborne" target="cruise"/>
    #|      </state>
    #|      <state id="cruise">
    #|        <onentry>
    #|          <assign location="waypoints" expr="waypoints + 1"/>
    #|          <send id="watchdog" event="link.lost" delay="500ms"/>
    #|        </onentry>
    #|        <onexit><cancel sendid="watchdog"/></onexit>
    #|        <transition event="heartbeat" target="cruise"/>
    #|        <transition event="link.lost" target="rtl"/>
    #|      </state>
    #|    </state>
    #|    <state id="telemetry" initial="streaming">
    #|      <state id="streaming">
    #|        <transition event="battery.drain">
    #|          <assign location="battery" expr="battery - 15"/>
    #|        </transition>
    #|      </state>
    #|    </state>
    #|    <transition event="emergency" target="rtl"/>
    #|  </parallel>
    #|  <state id="rtl">
    #|    <onentry><log label="drone" expr="'Returning to launch; battery=' + battery"/></onentry>
    #|    <transition event="resume" target="nav_hist"/>
    #|    <transition event="landed" target="docked"/>
    #|  </state>
    #|  <final id="docked"/>
    #|</scxml>
  match (Ok(@scxml.start(drone_xml)) catch { e => Err(e.to_string()) }) {
    Err(e) => println("  error: " + e)
    Ok(interp) => {
      interp.send("airborne")
      interp.send("battery.drain")
      interp.advance_time(300L)
      interp.send("heartbeat")
      interp.advance_time(600L) // triggers watchdog link.lost -> rtl
      let in_rtl = interp.is_in("rtl")
      interp.send("resume") // deep history restores nav/cruise + telemetry/streaming
      let restored = interp.is_in("cruise") && interp.is_in("streaming")
      interp.send("emergency")
      interp.send("landed")
      println(
        "  in_rtl_after_watchdog=" +
        in_rtl.to_string() +
        ", restored_via_deep_history=" +
        restored.to_string() +
        ", final_docked=" +
        interp.is_final().to_string() +
        ", trace_steps=" +
        interp.trace.length().to_string(),
      )
    }
  }
  println("")

  // Scenario 2: E-Commerce Order Orchestrator with nested `<invoke type="scxml">`
  println(
    "[2/4] Order & Payment Orchestrator (<invoke> Sub-Machine + <donedata>)",
  )
  let order_xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="charging">
    #|  <datamodel>
    #|    <data id="receipt" expr="''"/>
    #|  </datamodel>
    #|  <state id="charging">
    #|    <invoke type="scxml" id="pay">
    #|      <content>
    #|        <scxml version="1.0" datamodel="ecmascript" initial="authorize">
    #|          <state id="authorize">
    #|            <transition target="captured"/>
    #|          </state>
    #|          <final id="captured">
    #|            <donedata><param name="txId" expr="'TX-9001'"/></donedata>
    #|          </final>
    #|        </scxml>
    #|      </content>
    #|      <finalize>
    #|        <assign location="receipt" expr="_event.data.txId"/>
    #|      </finalize>
    #|    </invoke>
    #|    <transition event="done.invoke.pay" target="fulfilled"/>
    #|  </state>
    #|  <final id="fulfilled"/>
    #|</scxml>
  match (Ok(@scxml.start(order_xml)) catch { e => Err(e.to_string()) }) {
    Err(e) => println("  error: " + e)
    Ok(interp) => {
      let receipt = match interp.get_var("receipt") {
        Some(v) => v.to_js_string()
        None => ""
      }
      println(
        "  order_fulfilled=" +
        interp.is_final().to_string() +
        ", captured_receipt=" +
        receipt,
      )
    }
  }
  println("")

  // Scenario 3: Formal Verification with Bounded BFS Model Checker
  println(
    "[3/4] Smart-Lock Protocol Formal Verification (Bounded Model Checker)",
  )
  let lock_xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="locked_armed">
    #|  <datamodel>
    #|    <data id="door_open" expr="false"/>
    #|    <data id="alarm_armed" expr="true"/>
    #|  </datamodel>
    #|  <state id="locked_armed">
    #|    <transition event="disarm" target="locked_disarmed">
    #|      <assign location="alarm_armed" expr="false"/>
    #|    </transition>
    #|    <transition event="override_open" target="breach_state">
    #|      <assign location="door_open" expr="true"/>
    #|    </transition>
    #|  </state>
    #|  <state id="locked_disarmed">
    #|    <transition event="open" target="open_safe">
    #|      <assign location="door_open" expr="true"/>
    #|    </transition>
    #|  </state>
    #|  <state id="open_safe">
    #|    <transition event="close" target="locked_disarmed">
    #|      <assign location="door_open" expr="false"/>
    #|    </transition>
    #|  </state>
    #|  <state id="breach_state"/>
    #|  <state id="maintenance_unreachable"/>
    #|</scxml>
  match (Ok(@scxml.parse(lock_xml)) catch { e => Err(e.to_string()) }) {
    Err(e) => println("  error: " + e)
    Ok(doc) => {
      let report = @scxml.model_check(
        doc,
        safety_cond=Some("!(door_open && alarm_armed)"),
      )
      println(
        "  explored_states=" +
        report.explored_states.to_string() +
        ", deadlocks=" +
        report.deadlocks.length().to_string() +
        ", safety_violations=" +
        report.invariant_violations.length().to_string() +
        ", unreachable=" +
        report.unreachable_state_ids.length().to_string() +
        ", legal_config_errors=" +
        report.legal_config_violations.length().to_string(),
      )
      if report.invariant_violations.length() > 0 {
        let ce = report.invariant_violations[0]
        println("  counterexample_trace=" + join_csv(ce.event_trace))
      }
    }
  }
  println("")

  // Scenario 4: XState v5 JSON Interop + Mermaid/DOT/SVG Export
  println("[4/4] XState v5 JSON Interop & Mermaid/DOT/SVG Export")
  let xstate_src =
    #|{
    #|  "id": "traffic_light",
    #|  "initial": "green",
    #|  "states": {
    #|    "green": { "on": { "TIMER": "yellow" } },
    #|    "yellow": { "on": { "TIMER": "red" } },
    #|    "red": { "on": { "TIMER": "green" } }
    #|  }
    #|}
  match
    (Ok(@scxml.parse_xstate_json(xstate_src)) catch { e => Err(e.to_string()) }) {
    Err(e) => println("  error: " + e)
    Ok(doc) => {
      let interp = @scxml.Interpreter::new(doc)
      interp.start()
      interp.send("TIMER")
      let active = interp.active_leaf_states()
      let mermaid = @scxml.to_mermaid(doc, active~)
      let svg = @scxml.to_svg(doc, active~)
      println(
        "  active_after_TIMER=" +
        join_csv(active) +
        ", mermaid_chars=" +
        mermaid.length().to_string() +
        ", svg_chars=" +
        svg.length().to_string(),
      )
    }
  }
}

///|
fn main {
  let args = @env.args()
  let env_vars = @env.get_env_vars()
  let mut mode = ""
  for arg in args {
    if arg == "--run-env" ||
      arg == "--validate-env" ||
      arg == "--modelcheck-env" ||
      arg == "--mermaid-env" ||
      arg == "--svg-env" ||
      arg == "--xstate-env" ||
      arg == "--xml-env" {
      mode = arg
    }
  }
  if mode == "--run-env" {
    run_env_mode(env_vars)
  } else if mode == "--validate-env" {
    validate_env_mode(env_vars)
  } else if mode == "--modelcheck-env" {
    modelcheck_env_mode(env_vars)
  } else if mode != "" {
    export_env_mode(mode, env_vars)
  } else {
    run_demo_scenarios()
  }
}
