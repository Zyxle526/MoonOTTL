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
fn xml_render(doc : @xp.Document, n : @xp.NodeId) -> String raise {
  if doc.kind(n) is Text || doc.kind(n) is Attribute {
    return xml_escape(doc.string_value(n))
  }
  if !(doc.kind(n) is Element) {
    return ""
  }
  let tag = xml_local(doc, n)
  let buf = StringBuilder()
  buf.write_string("<" + tag)
  for a in doc.attributes(n) {
    buf.write_string(
      " " + xml_local(doc, a) + "=\"" + xml_escape(doc.string_value(a)) + "\"",
    )
  }
  buf.write_string(">")
  for c in doc.children(n) {
    buf.write_string(xml_render(doc, c))
  }
  buf.write_string("</" + tag + ">")
  buf.to_string()
}
