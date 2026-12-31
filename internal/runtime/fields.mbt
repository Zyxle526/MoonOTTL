///|
fn parse_fields(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise Fault {
  let src = text_arg(args[0], ctx)
  let spec = text_arg(args[1], ctx)
  let out : Map[String, @model.Value] = Map([])
  if name == "ParseCSV" {
    if spec.is_empty() {
      raise Fault
    }
    let d = if args[2] is Literal(Text(s)) { s } else { "," }
    let p = if args[3] is Literal(Text(s)) { s } else { d }
    let headers = spec.split(p).to_array()
    let row = if args[4] is Literal(Text("ignoreQuotes")) {
      src.split(d).map(x => x.to_owned()).to_array()
    } else {
      guard d.iter().next() is Some(delimiter) else { raise Fault }
      let rows = @csv.decode(
        src,
        delimiter~,
        lazy_quotes=args[4] is Literal(Text("lazyQuotes")),
      ) catch {
        _ => raise Fault
      }
      guard rows.get(0) is Some(fields) else { raise Fault }
      fields
    }
    if row.length() != headers.length() {
      raise Fault
    }
    for i, key in headers {
      out[key.to_owned()] = Text(row[i])
    }
  } else {
    guard @syntax.grok(spec, args[2], args[3]) is Some((expanded, hints)) &&
      @re.try_compile(expanded) is Ok(re) else {
      raise Fault
    }
    if re.find(src) is Some(m) {
      for key in re.group_names() {
        guard m.group_by_name(key) is Some(s) else { continue }
        let mode = match hints.get(key) {
          Some("int" | "long") => "Int"
          Some("float" | "double") => "Double"
          Some("bool") => "Bool"
          _ => "String"
        }
        guard @syntax.convert(mode, Some(Text(s))) is Ok(Some(v)) else {
          raise Fault
        }
        out[key] = v
      }
    }
  }
  Object(out)
}
