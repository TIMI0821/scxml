///|
/// Minimal quickstart example for `TIMI0821/scxml` (MoonSCXML).
/// Run with: `moon run examples/quickstart`
fn main {
  let xml =
    #|<scxml version="1.0" datamodel="ecmascript" initial="idle">
    #|  <datamodel>
    #|    <data id="retries" expr="0"/>
    #|  </datamodel>
    #|  <state id="idle">
    #|    <transition event="start" target="working"/>
    #|  </state>
    #|  <state id="working">
    #|    <onentry><assign location="retries" expr="retries + 1"/></onentry>
    #|    <transition event="retry" cond="retries &lt; 3" target="working"/>
    #|    <transition event="done" target="completed"/>
    #|  </state>
    #|  <final id="completed"/>
    #|</scxml>
  match (Ok(@scxml.start(xml)) catch { e => Err(e.to_string()) }) {
    Err(err) => println("parse error: " + err)
    Ok(interp) => {
      interp.send("start")
      interp.send("retry")
      interp.send("done")
      let retries = match interp.get_var("retries") {
        Some(v) => v.to_js_string()
        None => "0"
      }
      let active_sb = StringBuilder()
      let leaves = interp.active_leaf_states()
      for i = 0; i < leaves.length(); i = i + 1 {
        if i > 0 {
          active_sb.write_string(", ")
        }
        active_sb.write_string(leaves[i])
      }
      println(
        "final=" +
        interp.is_final().to_string() +
        ", retries=" +
        retries +
        ", active=[" +
        active_sb.to_string() +
        "]",
      )
      let doc = interp.doc
      let report = @scxml.model_check(doc)
      println(
        "model_check: explored=" +
        report.explored_states.to_string() +
        ", clean=" +
        report.is_clean().to_string(),
      )
    }
  }
}
