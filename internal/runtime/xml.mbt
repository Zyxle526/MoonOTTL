///|
fn xml_call(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise {
  let src = text_arg(args[0], ctx)
  let doc = @xp.parse_document(src, max_depth=64)
  let root = doc.root()
  if name == "ParseXML" {
    for n in doc.children(root) {
      if doc.kind(n) is Element {
        return xml_map(doc, n)
      }
    }
    raise Fault
  }
  if name == "ParseSimplifiedXML" {
    return simplified(doc, root)
  }
  let path = text_arg(args[1], ctx)
  let query = @xp.compile(path, @xp.StaticContext::new())
  let matches = @xp.select(query, @xp.DynamicContext::new(doc, root)).nodes()
  if name != "GetXML" {
    let mut extra = "value"
    if name == "InsertXML" {
      let sub = @xp.parse_document(text_arg(args[2], ctx), max_depth=64)
      let inserted = StringBuilder()
      for node in sub.children(sub.root()) {
        inserted.write_string(xml_render(sub, node))
      }
      extra = inserted.to_string()
      for node in matches {
        if !(doc.kind(node) is Root || doc.kind(node) is Element) {
          raise Fault
        }
      }
      if matches.length().to_int64() * extra.length().to_int64() > 16777216L {
        raise Fault
      }
    } else if name == "ConvertTextToElementsXML" && !(args[2] is Missing) {
      extra = text_arg(args[2], ctx)
      ignore(@xp.parse_document("<" + extra + "/>"))
    }
    let selected = Map([])
    for node in matches {
      selected[doc.document_order(node)] = true
    }
    return Text(xml_render(doc, root, edit=Some({ name, selected, extra, })))
  }
  let buf = StringBuilder()
  let mut size = 0
  for n in matches {
    let s = xml_render(doc, n)
    size += s.length()
    if size > 1048576 && size > src.length() * 16 {
      raise Fault
    }
    buf.write_string(s)
  }
  Text(buf.to_string())
}

///|
fn xml_local(doc : @xp.Document, id : @xp.NodeId) -> String raise {
  guard doc.name(id) is Some(q) else { return "" }
  q.local_name()
}

///|
fn xml_map(doc : @xp.Document, n : @xp.NodeId) -> @model.Value raise {
  let m : Map[String, @model.Value] = { "tag": Text(xml_local(doc, n)) }
  let attrs : Map[String, @model.Value] = Map([])
  for a in doc.attributes(n) {
    attrs[xml_local(doc, a)] = Text(doc.string_value(a))
  }
  for ns in doc.namespaces(n) {
    let key = xml_local(doc, ns)
    if key == "xml" {
      continue
    }
    let mut inherited = false
    if doc.parent(n) is Some(parent) && doc.kind(parent) is Element {
      for other in doc.namespaces(parent) {
        if xml_local(doc, other) == key &&
          doc.string_value(ns) == doc.string_value(other) {
          inherited = true
        }
      }
    }
    if !inherited {
      attrs[if key == "" { "xmlns" } else { key }] = Text(doc.string_value(ns))
    }
  }
  let children = []
  let text = StringBuilder()
  for c in doc.children(n) {
    match doc.kind(c) {
      Element => children.push(xml_map(doc, c))
      Text => text.write_string(doc.string_value(c).trim().to_owned())
      _ => ()
    }
  }
  let content = text.to_string()
  if !content.is_empty() {
    m["content"] = Text(content)
  }
  if !attrs.is_empty() {
    m["attributes"] = Object(attrs)
  }
  if !children.is_empty() {
    m["children"] = List(children)
  }
  Object(m)
}

///|
fn simplified(doc : @xp.Document, n : @xp.NodeId) -> @model.Value raise {
  let m : Map[String, @model.Value] = Map([])
  let mut text = ""
  for child in doc.children(n) {
    if doc.kind(child) is Text && text == "" {
      text = doc.string_value(child)
    }
    guard doc.kind(child) is Element else { continue }
    let key = xml_local(doc, child)
    let value = simplified(doc, child)
    if value is Object(empty) && empty.is_empty() {
      continue
    }
    match m.get(key) {
      None => m[key] = value
      Some(List(xs)) => xs.push(value)
      Some(prev) => m[key] = List([prev, value])
    }
  }
  if m.is_empty() && !text.is_empty() {
    Text(text)
  } else {
    Object(m)
  }
}

///|
fn xml_escape(s : String) -> String {
  s
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&#34;")
  .replace_all(old="'", new="&#39;")
}

///|
priv struct XmlEdit {
  name : String
  selected : Map[Int32, Bool]
  extra : String
}

///|
fn xml_render(
  doc : @xp.Document,
  n : @xp.NodeId,
  edit~ : XmlEdit? = None,
  wrap~ : Bool = false,
) -> String raise {
  let selected = if edit is Some(e) &&
    e.selected.contains(doc.document_order(n)) {
    e.name
  } else {
    ""
  }
  if selected == "RemoveXML" {
    return ""
  }
  let kind = doc.kind(n)
  if kind is Text || kind is Attribute {
    return xml_escape(doc.string_value(n))
  }
  if !(kind is Element || kind is Root) {
    return ""
  }
  let tag = xml_local(doc, n)
  let buf = StringBuilder()
  let tail = StringBuilder()
  if kind is Element {
    buf.write_string("<" + tag)
    for a in doc.attributes(n) {
      let key = xml_local(doc, a)
      let value = xml_escape(doc.string_value(a))
      if edit is Some(e) && e.selected.contains(doc.document_order(a)) {
        if e.name == "RemoveXML" {
          continue
        }
        if e.name == "ConvertAttributesToElementsXML" {
          tail.write_string("<" + key + ">" + value + "</" + key + ">")
          continue
        }
      }
      buf.write_string(" " + key + "=\"" + value + "\"")
    }
    buf.write_string(">")
  }
  let nested = wrap || selected == "ConvertTextToElementsXML"
  let children = doc.children(n)
  for child in children {
    let s = xml_render(doc, child, edit~, wrap=nested)
    if nested &&
      children.length() > 1 &&
      doc.kind(child) is Text &&
      edit is Some(e) {
      buf.write_string("<" + e.extra + ">" + s + "</" + e.extra + ">")
    } else {
      buf.write_string(s)
    }
  }
  buf.write_string(tail.to_string())
  if selected == "InsertXML" && edit is Some(e) {
    buf.write_string(e.extra)
  }
  if kind is Element {
    buf.write_string("</" + tag + ">")
  }
  buf.to_string()
}
