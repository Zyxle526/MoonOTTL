///|
fn string_call(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise Fault {
  if name == "Index" && read(args[0], ctx) is Some(List(xs)) {
    let needle = read(args[1], ctx).unwrap_or(Empty)
    return Integer(xs.search(needle).unwrap_or(-1).to_int64())
  }
  let s = text_arg(args[0], ctx)
  match name {
    "ToLowerCase" | "ToUpperCase" => {
      let buf = StringBuilder()
      for c in s {
        buf.write_char(
          if name == "ToLowerCase" {
            @ucd.to_simple_lowercase(c)
          } else {
            @ucd.to_simple_uppercase(c)
          },
        )
      }
      Text(buf.to_string())
    }
    "Substring" => {
      guard read(args[1], ctx) is Some(Integer(start)) &&
        read(args[2], ctx) is Some(Integer(count)) else {
        raise Fault
      }
      let bytes = @utf8.encode(s)
      guard start >= 0L &&
        count > 0L &&
        count <= bytes.length().to_int64() - start else {
        raise Fault
      }
      let mut lo = start.to_int()
      let mut hi = lo + count.to_int()
      if args[3] is Literal(Flag(true)) {
        while lo < hi && (bytes[lo].to_int() & 192) == 128 {
          lo += 1
        }
        while hi > lo &&
              hi < bytes.length() &&
              (bytes[hi].to_int() & 192) == 128 {
          hi -= 1
        }
      }
      Text(
        @utf8.decode(bytes[lo:hi], ignore_bom=false) catch {
          _ => raise Fault
        },
      )
    }
    "Format" => {
      guard read(args[1], ctx) is Some(List(values)) else { raise Fault }
      Text(format_text(s, values))
    }
    _ => {
      let other = if args[1] is Missing { " " } else { text_arg(args[1], ctx) }
      match name {
        "HasPrefix" => Flag(s.has_prefix(other))
        "HasSuffix" => Flag(s.has_suffix(other))
        "TrimPrefix" =>
          Text(if s.strip_prefix(other) is Some(v) { v.to_owned() } else { s })
        "TrimSuffix" =>
          Text(if s.strip_suffix(other) is Some(v) { v.to_owned() } else { s })
        "Trim" => Text(s.trim(chars=other).to_owned())
        "Index" =>
          Integer(
            if s.find(other) is Some(i) {
              @utf8.encode(s[:i].to_owned()).length().to_int64()
            } else {
              -1L
            },
          )
        _ => raise Fault
      }
    }
  }
}

///|
fn format_text(
  pattern : String,
  values : Array[@model.Value],
) -> String raise Fault {
  let out = StringBuilder()
  let mut index = 0
  let chars = pattern.to_array()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    i += 1
    if c != '%' {
      out.write_char(c)
      continue
    }
    if chars.get(i) == Some('%') {
      out.write_char('%')
      i += 1
      continue
    }
    let zero = chars.get(i) == Some('0')
    let mut width = 0
    while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
      width = width * 10 + chars[i].to_int() - 48
      if width > 65536 {
        raise Fault
      }
      i += 1
    }
    guard chars.get(i) is Some(verb) else {
      out.write_string("%!(NOVERB)")
      break
    }
    i += 1
    guard values.get(index) is Some(v) else {
      out.write_string("%!" + verb.to_string() + "(MISSING)")
      continue
    }
    index += 1
    let text = match (verb, v) {
      ('s', Text(x)) => x
      ('d', Integer(n)) => n.to_string()
      ('x', Integer(n)) => n.to_string(radix=16)
      ('x', Text(x)) => @hex.encode(@utf8.encode(x))
      ('t', Flag(b)) => b.to_string()
      ('v', Empty) => "<nil>"
      _ => {
        guard @syntax.convert("String", Some(v)) is Ok(Some(Text(x))) else {
          raise Fault
        }
        if verb == 'v' {
          x
        } else {
          let kind = format_kind(v)
          "%!" + verb.to_string() + "(" + kind + "=" + x + ")"
        }
      }
    }
    let sign = zero && (verb == 'd' || verb == 'x') && text.has_prefix("-")
    if sign {
      out.write_char('-')
    }
    for _ in 0..<(width - text.char_length()) {
      out.write_char(if zero { '0' } else { ' ' })
    }
    out.write_string(if sign { text[1:].to_owned() } else { text })
  }
  if index < values.length() {
    out.write_string("%!(EXTRA ")
    for j in index..<values.length() {
      if j != index {
        out.write_string(", ")
      }
      let v = values[j]
      if v is Empty {
        out.write_string("<nil>")
        continue
      }
      guard @syntax.convert("String", Some(v)) is Ok(Some(Text(x))) else {
        raise Fault
      }
      out.write_string(format_kind(v) + "=" + x)
    }
    out.write_char(')')
  }
  out.to_string()
}

///|
fn format_kind(v : @model.Value) -> String raise Fault {
  match v {
    Text(_) => "string"
    Integer(_) => "int64"
    Real(_) => "float64"
    Flag(_) => "bool"
    _ => raise Fault
  }
}
