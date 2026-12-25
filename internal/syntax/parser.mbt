///|
pub(all) enum Path {
  Body
  Severity
  Attr(String)
  Resource(String)
}

///|
pub(all) enum Operand {
  Literal(@model.Value)
  Read(Path)
  Missing
}

///|
pub(all) enum Operator {
  Equal
  Different
  Less
  Greater
  AtMost
  AtLeast
}

///|
pub(all) enum Condition {
  Constant(Bool)
  Compare(Operand, Operator, Operand)
}

///|
pub(all) struct Statement {
  condition : Condition
  target : Path
  value : Operand
  span : @model.SourceSpan
  rule : Int32
}

///|
fn Parser::take(self : Parser, s : String) -> Bool {
  if self.current().raw == s {
    self.pos += 1
    true
  } else {
    false
  }
}

///|
fn Parser::path(self : Parser, writable : Bool) -> Path raise Invalid {
  let point = self.current().span
  let resource = self.take("resource")
  if resource && writable {
    raise reject(self.rule, point, "resource is read-only")
  }
  if !resource {
    self.expect("log")
  }
  self.expect(".")
  if !resource && self.take("body") {
    return Body
  }
  if !resource && self.take("severity_text") {
    return Severity
  }
  self.expect("attributes")
  self.expect("[")
  let key = self.quoted_text()
  self.expect("]")
  if resource {
    Resource(key)
  } else {
    Attr(key)
  }
}

///|
fn Parser::operand(self : Parser) -> Operand raise Invalid {
  let tok = self.current()
  if tok.quoted is Some(_) {
    return Literal(Text(self.quoted_text()))
  }
  if self.take("true") {
    return Literal(Flag(true))
  }
  if self.take("false") {
    return Literal(Flag(false))
  }
  if tok.raw == "log" || tok.raw == "resource" {
    return Read(self.path(false))
  }
  let sign = if self.take("-") { "-" } else { "" }
  let raw = self.current().raw
  guard !raw.is_empty() && raw.iter().all(c => c >= '0' && c <= '9') else {
    raise reject(self.rule, tok.span, "expected scalar or path")
  }
  let n = @string.parse_int64(sign + raw, radix=10) catch {
    _ => raise reject(self.rule, tok.span, "integer out of range")
  }
  self.pos += 1
  Literal(Integer(n))
}

///|
fn Parser::argument(self : Parser) -> Operand raise Invalid {
  if self.take("nil") {
    Missing
  } else {
    self.operand()
  }
}

///|
fn Parser::condition(self : Parser) -> Condition raise Invalid {
  let left = self.argument()
  let op : Operator = match self.current().raw {
    "==" => Equal
    "!=" => Different
    "<" => Less
    ">" => Greater
    "<=" => AtMost
    ">=" => AtLeast
    _ => {
      if left is Literal(Flag(b)) {
        return Constant(b)
      }
      raise reject(self.rule, self.current().span, "comparison required")
    }
  }
  self.pos += 1
  Compare(left, op, self.argument())
}

///|
fn parse(src : String, rule : Int32) -> Statement raise Invalid {
  let p = Parser::{ tokens: lex(src, rule), rule, pos: 0, }
  let span = p.current().span
  p.expect("set")
  p.expect("(")
  let target = p.path(true)
  p.expect(",")
  let value = p.operand()
  p.expect(")")
  let condition = if p.take("where") { p.condition() } else { Constant(true) }
  p.expect("")
  { condition, target, value, span, rule, }
}

///|
pub fn bind(src : String, rule : Int32) -> Result[Statement, @model.Diagnostic] {
  Ok(parse(src, rule)) catch {
    Invalid(d) => Err(d)
  }
}
