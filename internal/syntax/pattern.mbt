///|
pub fn glob_pattern(s : String) -> String {
  let buf = StringBuilder()
  buf.write_string("^")
  let mut in_class = false
  let mut escaped = false
  for c in s {
    if escaped {
      buf.write_char('\\')
      buf.write_char(c)
      escaped = false
      continue
    }
    if c == '\\' {
      escaped = true
      continue
    }
    if c == '[' {
      in_class = true
    }
    if c == ']' {
      in_class = false
    }
    if in_class || c == ']' {
      buf.write_char(c)
      continue
    }
    match c {
      '*' => buf.write_string(".*")
      '?' => buf.write_char('.')
      '.' | '+' | '^' | '$' | '(' | ')' | '|' | '{' | '}' => {
        buf.write_char('\\')
        buf.write_char(c)
      }
      _ => buf.write_char(c)
    }
  }
  buf.write_char('$')
  buf.to_string()
}

///|
fn Parser::pattern(
  self : Parser,
  v : Operand,
  glob : Bool,
) -> Unit raise Invalid {
  self.require_string(v)
  if v is Literal(Text(s)) {
    let pattern = if glob { glob_pattern(s) } else { s }
    if @re.try_compile(pattern) is Err(_) {
      raise reject(
        self.rule,
        self.current().span,
        "invalid pattern",
        problem=Signature,
      )
    }
  }
}

///|
fn Parser::replace_arg(
  self : Parser,
  reference : Bool,
) -> Operand raise Invalid {
  if reference {
    let tok = self.current()
    guard [
      "ToLowerCase", "ToUpperCase", "ToCamelCase", "ToSnakeCase", "Trim", "Hex",
      "Base64Encode",
    ].contains(tok.raw) else {
      raise reject(
        self.rule,
        tok.span,
        "unsupported function reference",
        problem=Unsupported,
      )
    }
    self.pos += 1
    return Literal(Text(tok.raw))
  }
  let arg = self.argument()
  self.require_string(arg)
  arg
}
