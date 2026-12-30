///|
fn collection(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise Fault {
  let input = read(args[0], ctx).unwrap_or(Empty)
  if name == "clear" {
    return match input {
      Object(_) => Object(Map([]))
      List(_) => List([])
      Text(_) => Text("")
      Integer(_) => Integer(0L)
      Real(_) => Real(0.0)
      Flag(_) => Flag(false)
      Binary(_) => Binary(b"")
      _ => Empty
    }
  }
  guard input is Object(m) else { raise Fault }
  let out = m.copy()
  match name {
    "merge_maps" => {
      guard read(args[1], ctx) is Some(Object(source)) else { raise Fault }
      let strategy = text_arg(args[2], ctx)
      for k, v in source {
        if strategy == "upsert" ||
          (strategy == "insert" && !m.contains(k)) ||
          (strategy == "update" && m.contains(k)) {
          out[k] = v
        }
      }
    }
    "limit" => {
      guard args[1] is Literal(Integer(n)) &&
        read(args[2], ctx) is Some(List(keys)) else {
        raise Fault
      }
      let mut slots = n
      for key in keys {
        if key is Text(k) && m.contains(k) {
          slots -= 1L
        }
      }
      for k, _ in m {
        if keys.contains(Text(k)) {
          continue
        }
        if slots > 0L {
          slots -= 1L
        } else {
          out.remove(k)
        }
      }
    }
    "truncate_all" => {
      guard args[1] is Literal(Integer(n)) else { raise Fault }
      let marker = if args[3] is Literal(Text(x)) { x } else { "" }
      for k, v in m {
        guard v is Text(s) else { continue }
        let b = @utf8.encode(s)
        if b.length().to_int64() <= n {
          continue
        }
        let mut end = n.to_int() - @utf8.encode(marker).length()
        if !(args[2] is Literal(Flag(false))) {
          while end > 0 && (b[end].to_int() & 192) == 128 {
            end -= 1
          }
        }
        let prefix = @utf8.decode(b[:end], ignore_bom=false) catch {
          _ => raise Fault
        }
        out[k] = Text(prefix + marker)
      }
    }
    "stringify_all" =>
      for k, v in m {
        if v is Empty {
          out[k] = Text("")
          continue
        }
        guard @syntax.convert("String", Some(v)) is Ok(Some(Text(s))) else {
          raise Fault
        }
        out[k] = Text(s)
      }
    "flatten" => {
      let prefix = if args[1] is Literal(Text(x)) { x } else { "" }
      let depth = if args[2] is Literal(Integer(x)) { x } else { 64L }
      let resolve = args[3] is Literal(Flag(true))
      out.clear()
      flatten(out, prefix, input, depth + 1L, resolve)
    }
    _ => raise Fault
  }
  Object(out)
}

///|
fn flatten(
  out : Map[String, @model.Value],
  key : String,
  v : @model.Value,
  depth : Int64,
  resolve : Bool,
) -> Unit {
  let prefix = if key.is_empty() { "" } else { key + "." }
  if depth > 0L {
    match v {
      Object(m) => {
        for k, x in m {
          flatten(out, prefix + k, x, depth - 1L, resolve)
        }
        return
      }
      List(xs) => {
        for i, x in xs {
          let name = if resolve && !(x is Object(_) || x is List(_)) {
            key
          } else {
            prefix + i.to_string()
          }
          flatten(out, name, x, depth - 1L, resolve)
        }
        return
      }
      _ => ()
    }
  }
  let mut dest = key
  let mut n = 0
  while resolve && out.contains(dest) {
    dest = prefix + n.to_string()
    n += 1
  }
  out[dest] = v
}
