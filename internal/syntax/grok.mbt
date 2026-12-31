///|
let catalog : Map[String, String] = @json.from_json(@json.parse(grok_json)) catch {
  _ => Map([])
}

///|
pub fn grok(
  pattern : String,
  named : Operand,
  definitions : Operand,
) -> (String, Map[String, String])? {
  let extra = Map([])
  if definitions is ListLiteral(xs) {
    for v in xs {
      guard v is Literal(Text(s)) && s.find("=") is Some(i) && i > 0 else {
        return None
      }
      let key = s[:i].to_owned()
      if key.contains(":") {
        return None
      }
      extra[key] = s[i + 1:].to_owned()
    }
  } else if !(definitions is Missing) {
    return None
  }
  let mut src = pattern
  let hints = Map([])
  let only = named is Literal(Flag(true))
  let mut remaining = 512
  while src.find("%{") is Some(i) {
    if remaining == 0 || src.length() > 65536 {
      return None
    }
    remaining -= 1
    let tail = src[i + 2:].to_owned()
    guard tail.find("}") is Some(end) else { return None }
    let parts = tail[:end]
      .to_owned()
      .split(":")
      .map(x => x.to_owned())
      .to_array()
    guard (if extra.contains(parts[0]) {
        extra.get(parts[0])
        // The regexp backend can accept the integer prefix of a decimal
        // before entering a greedy optional fractional group. Prefer the
        // explicit decimal alternative for the built-in BASE10NUM alone.
      } else if parts[0] == "BASE10NUM" {
        Some("([+-]?[0-9]+\\.[0-9]+|[+-]?[0-9]+|\\.[0-9]+)")
      } else {
        catalog.get(parts[0])
      })
      is Some(raw) else {
      return None
    }
    let key = parts.get(1).unwrap_or(if only { "" } else { parts[0] })
    let group = if key.is_empty() {
      "(?:"
    } else {
      hints[key] = parts.get(2).unwrap_or("string")
      "(?P<" + key + ">"
    }
    src = src[:i].to_owned() + group + raw + ")" + tail[end + 1:].to_owned()
  }
  guard @re.try_compile(src) is Ok(re) else { return None }
  if only && re.group_names().is_empty() {
    return None
  }
  Some((src, hints))
}
