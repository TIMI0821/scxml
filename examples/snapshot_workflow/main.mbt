///|
/// Production Order Fulfillment Saga with Crash-Recovery Snapshot Persistence
/// and Sans-I/O Pluggable ResourceResolver (`<invoke src="urn:sub:payment"/>`).
///
/// Run with: `moon run examples/snapshot_workflow`
fn main {
  let payment_sub_xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="charge">
    #|  <datamodel><data id="amount" expr="0"/></datamodel>
    #|  <state id="charge">
    #|    <transition cond="amount &gt; 0" target="paid"/>
    #|    <transition target="declined"/>
    #|  </state>
    #|  <final id="paid">
    #|    <donedata><param name="receipt" expr="'REC-' + amount"/></donedata>
    #|  </final>
    #|  <final id="declined"/>
    #|</scxml>
  let order_xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="pending_payment">
    #|  <datamodel>
    #|    <data id="order_total" expr="299"/>
    #|    <data id="receipt" expr="''"/>
    #|  </datamodel>
    #|  <state id="pending_payment">
    #|    <invoke type="scxml" id="pay" src="urn:sub:payment">
    #|      <param name="amount" expr="order_total"/>
    #|      <finalize>
    #|        <assign location="receipt" expr="_event.data.receipt"/>
    #|      </finalize>
    #|    </invoke>
    #|    <transition event="done.invoke.pay" target="awaiting_shipment"/>
    #|  </state>
    #|  <state id="awaiting_shipment">
    #|    <onentry>
    #|      <send id="sla_timer" event="sla.breach" delay="2s"/>
    #|    </onentry>
    #|    <onexit><cancel sendid="sla_timer"/></onexit>
    #|    <transition event="shipped" target="completed"/>
    #|    <transition event="sla.breach" target="escalated"/>
    #|  </state>
    #|  <state id="escalated">
    #|    <transition event="shipped" target="completed"/>
    #|  </state>
    #|  <final id="completed"/>
    #|</scxml>
  let resolver = Some(fn(uri : String) -> String? {
    if uri == "urn:sub:payment" {
      Some(payment_sub_xml)
    } else {
      None
    }
  })
  match (Ok(@scxml.parse(order_xml)) catch { e => Err(e.to_string()) }) {
    Err(e) => println("parse error: " + e)
    Ok(doc) => {
      // Phase 1: Start workflow on Worker A, invoke payment sub-machine via Sans-I/O resolver
      let worker_a = @scxml.Interpreter::new(
        doc,
        session_id="order-8842",
        resolver~,
      )
      worker_a.start()
      worker_a.advance_time(500L) // 500ms elapsed; 1500ms remaining on SLA timer

      // Persist Worker A state to JSON snapshot before simulated process crash/restart
      let snapshot_json = worker_a.export_snapshot_string(indent=0)

      // Phase 2: Restore onto brand-new Worker B from snapshot JSON
      match
        (Ok(@scxml.Interpreter::restore_snapshot_string(doc, snapshot_json)) catch {
          e => Err(e.to_string())
        }) {
        Err(e) => println("restore error: " + e)
        Ok(worker_b) => {
          // Advance 2000ms -> persisted SLA timer fires -> escalated -> shipped -> completed
          worker_b.advance_time(2000L)
          let escalated_ok = worker_b.is_in("escalated")
          worker_b.send("shipped")
          let receipt = match worker_b.get_var("receipt") {
            Some(v) => v.to_js_string()
            None => ""
          }
          println("=== Order Saga Crash-Recovery Snapshot Demo ===")
          println("snapshot_bytes=" + snapshot_json.length().to_string())
          println(
            "receipt=" +
            receipt +
            ", sla_timer_fired_after_restore=" +
            escalated_ok.to_string() +
            ", final_completed=" +
            worker_b.is_final().to_string(),
          )
        }
      }
    }
  }
}
