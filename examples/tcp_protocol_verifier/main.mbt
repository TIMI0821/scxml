///|
/// RFC 9293 TCP Connection Lifecycle Formal Verification Example.
/// Demonstrates static validation, bounded BFS state-space exploration,
/// CTL `AG EF (In('CLOSED'))` liveness/livelock verification, shortest
/// handshake path discovery, and reachability graph export.
///
/// Run with: `moon run examples/tcp_protocol_verifier`
fn join_path(xs : Array[String]) -> String {
  let sb = StringBuilder()
  sb.write_string("[")
  for i = 0; i < xs.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(" -> ")
    }
    sb.write_string(xs[i])
  }
  sb.write_string("]")
  sb.to_string()
}

///|
fn main {
  let tcp_scxml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<scxml xmlns="http://www.w3.org/2005/07/scxml" version="1.0" datamodel="ecmascript" initial="CLOSED">
    #|  <state id="CLOSED">
    #|    <transition event="passive_open" target="LISTEN"/>
    #|    <transition event="active_open" target="SYN_SENT"/>
    #|  </state>
    #|  <state id="LISTEN">
    #|    <transition event="rcv_syn" target="SYN_RCVD"/>
    #|    <transition event="close" target="CLOSED"/>
    #|  </state>
    #|  <state id="SYN_SENT">
    #|    <transition event="rcv_syn_ack" target="ESTABLISHED"/>
    #|    <transition event="rcv_syn" target="SYN_RCVD"/>
    #|    <transition event="close" target="CLOSED"/>
    #|  </state>
    #|  <state id="SYN_RCVD">
    #|    <transition event="rcv_ack" target="ESTABLISHED"/>
    #|    <transition event="close" target="FIN_WAIT_1"/>
    #|    <transition event="rst" target="LISTEN"/>
    #|  </state>
    #|  <state id="ESTABLISHED">
    #|    <transition event="close" target="FIN_WAIT_1"/>
    #|    <transition event="rcv_fin" target="CLOSE_WAIT"/>
    #|  </state>
    #|  <state id="FIN_WAIT_1">
    #|    <transition event="rcv_ack" target="FIN_WAIT_2"/>
    #|    <transition event="rcv_fin" target="CLOSING"/>
    #|    <transition event="rcv_fin_ack" target="TIME_WAIT"/>
    #|  </state>
    #|  <state id="FIN_WAIT_2">
    #|    <transition event="rcv_fin" target="TIME_WAIT"/>
    #|  </state>
    #|  <state id="CLOSING">
    #|    <transition event="rcv_ack" target="TIME_WAIT"/>
    #|  </state>
    #|  <state id="TIME_WAIT">
    #|    <transition event="timeout_2msl" target="CLOSED"/>
    #|  </state>
    #|  <state id="CLOSE_WAIT">
    #|    <transition event="close" target="LAST_ACK"/>
    #|  </state>
    #|  <state id="LAST_ACK">
    #|    <transition event="rcv_ack" target="CLOSED"/>
    #|  </state>
    #|</scxml>
  match (Ok(@scxml.parse(tcp_scxml)) catch { e => Err(e.to_string()) }) {
    Err(e) => println("parse error: " + e)
    Ok(doc) => {
      let valid = @scxml.is_valid(doc)
      let mc = @scxml.model_check(doc)
      let live = @scxml.check_liveness(doc, goal_cond=Some("In('CLOSED')"))
      let handshake = match @scxml.find_shortest_path(doc, "ESTABLISHED") {
        Some(p) => join_path(p)
        None => "unreachable"
      }
      let reach_mmd = @scxml.to_reachability_mermaid(doc)
      let svg = @scxml.to_svg(doc, active=["ESTABLISHED"])
      println("=== RFC 9293 TCP Statechart Formal Verification ===")
      println("static_valid=" + valid.to_string())
      println(
        "explored_states=" +
        mc.explored_states.to_string() +
        ", unreachable=" +
        mc.unreachable_state_ids.length().to_string() +
        ", deadlocks=" +
        mc.deadlocks.length().to_string() +
        ", legal_config_errors=" +
        mc.legal_config_violations.length().to_string(),
      )
      println(
        "liveness_AG_EF_CLOSED=" +
        live.is_live().to_string() +
        ", trap_states=" +
        live.trap_states.length().to_string(),
      )
      println("shortest_path_to_ESTABLISHED=" + handshake)
      println(
        "reachability_mermaid_chars=" +
        reach_mmd.length().to_string() +
        ", svg_chars=" +
        svg.length().to_string(),
      )
    }
  }
}
