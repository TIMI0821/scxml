///|
/// Production Order Fulfillment Saga demonstrating:
/// 1. Sans-I/O Pluggable `ResourceResolver` (`<invoke src="urn:sub:payment"/>`)
/// 2. Live mid-flight **active `<invoke>` child sub-machine** JSON snapshot (v2)
///    capturing BOTH parent state AND live child state + child virtual-clock timer
/// 3. Lossless crash-recovery restoration onto a fresh Worker B interpreter,
///    where the persisted child timer fires, emits `<donedata>`, runs parent
///    `<finalize>`, and completes the workflow identically.
///
/// Run with: `moon run examples/snapshot_workflow`
fn main {
  let payment_sub_xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="authorizing">
    #|  <datamodel><data id="amount" expr="0"/></datamodel>
    #|  <state id="authorizing">
    #|    <onentry>
    #|      <send id="bank_ack" event="bank.settled" delay="1s"/>
    #|    </onentry>
    #|    <transition event="bank.settled" cond="amount &gt; 0" target="paid"/>
    #|    <transition event="bank.settled" target="declined"/>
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
    #|    <transition event="done.invoke.pay" target="completed"/>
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
      // Phase 1: Start workflow on Worker A; child payment sub-machine is LIVE with 1s timer
      let worker_a = @scxml.Interpreter::new(
        doc,
        session_id="order-8842",
        resolver~,
      )
      worker_a.start()
      worker_a.advance_time(400L) // 400ms elapsed; child sub-machine still active (600ms left)
      let active_before = worker_a.active_invoke_ids().length()

      // Persist Worker A + LIVE child sub-machine to v2 JSON snapshot before simulated crash
      let snapshot_json = worker_a.export_snapshot_string(indent=0)

      // Phase 2: Restore onto brand-new Worker B from snapshot JSON
      match
        (Ok(
          @scxml.Interpreter::restore_snapshot_string(
            doc,
            snapshot_json,
            resolver~,
          ),
        ) catch {
          e => Err(e.to_string())
        }) {
        Err(e) => println("restore error: " + e)
        Ok(worker_b) => {
          let active_after = worker_b.active_invoke_ids().length()
          // Advance remaining 700ms -> restored child's timer fires -> <donedata> -> <finalize> -> completed!
          worker_b.advance_time(700L)
          let receipt = match worker_b.get_var("receipt") {
            Some(v) => v.to_js_string()
            None => ""
          }
          println("=== Order Saga Active Sub-Machine Crash-Recovery Demo ===")
          println(
            "snapshot_bytes=" +
            snapshot_json.length().to_string() +
            ", active_children_before=" +
            active_before.to_string() +
            ", active_children_after_restore=" +
            active_after.to_string(),
          )
          println(
            "receipt=" +
            receipt +
            ", final_completed=" +
            worker_b.is_final().to_string(),
          )
        }
      }
    }
  }
}
