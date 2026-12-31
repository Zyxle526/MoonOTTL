///|
fn patterns(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value? raise Fault {
  let glob = name == "replace_match"
  let pattern = text_arg(args[1], ctx)
  guard @re.try_compile(
      if glob {
        @syntax.glob_pattern(pattern)
      } else {
        pattern
      },
    )
    is Ok(re) else {
    raise Fault
  }
  let input = read(args[0], ctx)
  if name == "IsMatch" {
    if input is None {
      return Some(Flag(false))
    }
    guard @syntax.convert("String", input) is Ok(Some(Text(s))) else {
      raise Fault
    }
    return Some(Flag(re.is_match(s)))
  }
  if name == "ExtractPatterns" {
    guard input is Some(Text(s)) else { raise Fault }
    let names = re.group_names()
    if names.is_empty() {
      raise Fault
    }
    let out = Map([])
    if re.find(s) is Some(m) {
      for key in names {
        out[key] = @model.Text(m.group_by_name(key).unwrap_or(""))
      }
    }
    return Some(Object(out))
  }
  guard input is Some(Text(s)) else { return input }
  let replacement = text_arg(args[2], ctx)
  if !re.is_match(s) {
    return input
  }
  let f = if args[3] is Missing { "" } else { text_arg(args[3], ctx) }
  let fmt = if args[4] is Missing { "%s" } else { text_arg(args[4], ctx) }
  // The upstream replace callback receives a single argument. Functions
  // with a second option fail to bind, but only for a matching pattern.
  if f == "Trim" ||
    f == "Base64Encode" ||
    (
      f != "" &&
      (!fmt.contains("%s") || fmt.replace_all(old="%s", new="").contains("%"))
    ) {
    raise Fault
  }
  let result = re.replace_all_with_fn(s, m => {
    let x = if glob { replacement } else { expand_match(m, replacement) }
    if f == "" {
      return x
    }
    let y = match f {
      "ToLowerCase" =>
        String::from_array(
          x.iter().map(c => @ucd.to_simple_lowercase(c)).to_array(),
        )
      "ToUpperCase" =>
        String::from_array(
          x.iter().map(c => @ucd.to_simple_uppercase(c)).to_array(),
        )
      "ToCamelCase" | "ToSnakeCase" => case_name(x, f == "ToCamelCase")
      _ => @hex.encode(@utf8.encode(x))
    }
    fmt.replace_all(old="%s", new=y)
  })
  Some(Text(result))
}

///|
fn expand_match(m : @re.Match, s : String) -> String {
  let chars = s.to_array()
  let out = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    i += 1
    if c != '$' {
      out.write_char(c)
      continue
    }
    if chars.get(i) == Some('$') {
      out.write_char('$')
      i += 1
      continue
    }
    let brace = chars.get(i) == Some('{')
    if brace {
      i += 1
    }
    let start = i
    while i < chars.length() &&
          (
            chars[i].is_ascii_alphabetic() ||
            chars[i].is_ascii_digit() ||
            chars[i] == '_'
          ) {
      i += 1
    }
    if start == i || (brace && chars.get(i) != Some('}')) {
      out.write_char('$')
      i = if brace { start - 1 } else { start }
      continue
    }
    let key = String::from_array(chars[start:i])
    if brace {
      i += 1
    }
    let group = m.group(@string.parse_int(key)) catch {
      _ => m.group_by_name(key)
    }
    out.write_string(group.unwrap_or(""))
  }
  out.to_string()
}
