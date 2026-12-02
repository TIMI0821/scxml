///|
test "xml: declaration, comments, CDATA, entities, namespaces, and round-trip" {
  let src =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<!-- sample comment -->
    #|<scxml xmlns="http://www.w3.org/2005/07/scxml" version="1.0" initial="s1">
    #|  <state id="s1">
    #|    <onentry>
    #|      <log expr="'a &lt; b &amp;&amp; c &gt; 0 &quot;ok&quot; &#65;&#x42;'"/>
    #|      <script><![CDATA[x = 1 < 2 && 3 > 1;]]></script>
    #|    </onentry>
    #|  </state>
    #|</scxml>
  let root = parse_xml(src)
  assert_eq(root.local_name(), "scxml")
  assert_eq(root.attr("initial"), Some("s1"))
  let st = root.child_elements()[0]
  assert_eq(st.attr("id"), Some("s1"))
  let onentry = st.child_elements()[0]
  let log_el = onentry.child_elements()[0]
  assert_eq(
    log_el.attr("expr"),
    Some("'a < b && c > 0 \"ok\" AB'"),
  )
  let script_el = onentry.child_elements()[1]
  assert_eq(script_el.text_content(), "x = 1 < 2 && 3 > 1;")

  // Round-trip serialization
  let reserialized = root.to_xml_string()
  let reparsed = parse_xml(reserialized)
  assert_eq(reparsed.local_name(), "scxml")
}

///|
test "parser & validator: hierarchical, parallel, history, if/elseif/else, and error detection" {
  let src =
    #|<scxml version="1.0" initial="p" datamodel="ecmascript">
    #|  <datamodel><data id="x" expr="1"/></datamodel>
    #|  <parallel id="p">
    #|    <state id="r1" initial="r1a">
    #|      <history id="h1" type="deep"><transition target="r1a"/></history>
    #|      <state id="r1a">
    #|        <onentry>
    #|          <if cond="x == 1"><log expr="'one'"/>
    #|          <elseif cond="x == 2"/><log expr="'two'"/>
    #|          <else/><log expr="'other'"/>
    #|          </if>
    #|        </onentry>
    #|        <transition event="go" target="r1b"/>
    #|      </state>
    #|      <state id="r1b"/>
    #|    </state>
    #|    <state id="r2">
    #|      <state id="r2a"/>
    #|    </state>
    #|  </parallel>
    #|  <final id="done"/>
    #|</scxml>
  let doc = parse_scxml(src)
  assert_true(is_valid(doc))
  assert_eq(doc.datamodel_kind, EcmaScriptDatamodel)
  assert_eq(doc.find_state("p").unwrap().kind, Parallel)
  assert_eq(doc.find_state("h1").unwrap().kind, History(Deep))
  assert_true(doc.is_descendant("r1a", "p"))

  // Broken target detected by validator
  let bad =
    #|<scxml version="1.0" initial="missing">
    #|  <state id="s1"><transition event="e" target="nowhere"/></state>
    #|</scxml>
  let bad_doc = parse_scxml(bad)
  assert_false(is_valid(bad_doc))
  let diags = validate(bad_doc)
  assert_true(diags.length() >= 2)
}
