///|
/// ASCII word boundaries follow strcase v0.3.0. See THIRD_PARTY_NOTICES.md.
fn case_name(s : String, camel : Bool) -> String {
  let letters = s.trim().to_owned().to_array()
  let buf = StringBuilder()
  let mut capitalize = true
  let mut previous = ' '
  for i, c in letters {
    let separator = c == ' ' || c == '-' || c == '.' || c == '_'
    if camel {
      if c.is_ascii_alphabetic() {
        buf.write_char(
          if capitalize {
            c.to_ascii_uppercase()
          } else if previous.is_ascii_uppercase() {
            c.to_ascii_lowercase()
          } else {
            c
          },
        )
      } else if c.is_ascii_digit() {
        buf.write_char(c)
      }
      capitalize = separator || c.is_ascii_digit()
    } else {
      let next = letters.get(i + 1).unwrap_or(' ')
      if (
          c.is_ascii_uppercase() &&
          (
            previous.is_ascii_lowercase() ||
            (previous.is_ascii_uppercase() && next.is_ascii_lowercase())
          )
        ) ||
        (c.is_ascii_digit() && previous.is_ascii_alphabetic()) ||
        (c.is_ascii_alphabetic() && previous.is_ascii_digit()) {
        buf.write_char('_')
      }
      buf.write_char(if separator { '_' } else { c.to_ascii_lowercase() })
    }
    previous = c
  }
  buf.to_string()
}

///|
fn key_values(
  args : Array[@syntax.Operand],
  ctx : Working,
) -> String raise Fault {
  guard read(args[0], ctx) is Some(Object(m)) else { raise Fault }
  let d = if args[1] is Missing { "=" } else { text_arg(args[1], ctx) }
  let p = if args[2] is Missing { " " } else { text_arg(args[2], ctx) }
  let keys = m.keys().to_array()
  if args[3] is Literal(Flag(true)) {
    keys.sort_by(text_order)
  }
  fn quote(x : String) -> String {
    let s = x.replace_all(old="\"", new="\\\"")
    if s.contains(d) || s.contains(p) {
      "\"" + s + "\""
    } else {
      s
    }
  }
  let pairs = []
  for k in keys {
    let value = match m[k] {
      Empty => ""
      v => {
        guard @syntax.convert("String", Some(v)) is Ok(Some(Text(x))) else {
          raise Fault
        }
        x
      }
    }
    pairs.push(quote(k) + d + quote(value))
  }
  pairs.join(p)
}
