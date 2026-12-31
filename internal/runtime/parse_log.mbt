///|
fn parse_log(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise Fault {
  let s = text_arg(args[0], ctx)
  if s.is_empty() {
    raise Fault
  }
  if name == "ParseJSON" {
    let json = @json.parse(s, preserve_number_repr=true) catch {
      _ => raise Fault
    }
    guard json is Object(_) || json is Array(_) else { raise Fault }
    return json_value(json, args[1] is Literal(Flag(true)))
  }
  let d = if args[1] is Literal(Text(x)) { x } else { "=" }
  let p = if args[2] is Literal(Text(x)) { x } else { " " }
  let chars = s.to_array()
  let mut current = StringBuilder()
  let mut quote = None
  let mut escaped = false
  let mut i = 0
  let pairs = []
  let sep = p.to_array()
  while i < chars.length() {
    let c = chars[i]
    if quote is None &&
      i + sep.length() <= chars.length() &&
      chars[i:i + sep.length()].to_owned() == sep {
      let pair = current.to_string()
      if !pair.is_empty() {
        pairs.push(pair)
      }
      current = StringBuilder()
      i += sep.length()
      continue
    }
    i += 1
    if !escaped {
      if quote is None && (c == '"' || c == '\'') {
        quote = Some(c)
        continue
      }
      if quote == Some(c) {
        quote = None
        continue
      }
      escaped = c == '\\'
    } else {
      escaped = false
    }
    current.write_char(c)
  }
  if quote is Some(_) {
    raise Fault
  }
  let last = current.to_string()
  if !last.is_empty() {
    pairs.push(last)
  }
  let result = Map([])
  for pair in pairs {
    guard pair.find(d) is Some(j) else { raise Fault }
    result[pair[:j].trim().to_owned()] = @model.Text(
      pair[j + d.length():].trim().to_owned(),
    )
  }
  Object(result)
}

///|
fn json_value(v : Json, ints : Bool) -> @model.Value raise Fault {
  match v {
    Null => Empty
    True => Flag(true)
    False => Flag(false)
    String(s) => Text(s)
    Number(n, repr~) => {
      if ints && repr is Some(s) {
        let int = Some(@string.parse_int64(s, radix=10)) catch { _ => None }
        if int is Some(x) {
          return Integer(x)
        }
      }
      if n.is_inf() {
        raise Fault
      }
      Real(n)
    }
    Array(xs) => List(xs.map(x => json_value(x, ints)))
    Object(obj) => {
      let m = Map([])
      for k, x in obj {
        m[k] = json_value(x, ints)
      }
      Object(m)
    }
  }
}

///|
pub fn decode_body(line : StringView) -> @model.LogContext? {
  let json = @json.parse(
    line,
    preserve_number_repr=true,
    reject_duplicate_keys=true,
  ) catch {
    _ => return None
  }
  let body = json_value(json, true) catch { _ => return None }
  let ctx = @model.LogContext::new("")
  Some({ ..ctx, log: { ..ctx.log, body, }, })
}
