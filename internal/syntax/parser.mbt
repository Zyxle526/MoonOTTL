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
  IsText(Operand)
  Negate(Condition)
  All(Array[Condition])
  Any(Array[Condition])
  Compare(Operand, Operator, Operand)
}

///|
pub(all) enum Action {
  Assign(Path, Operand, @model.SourceSpan)
  Delete(String)
}

///|
pub(all) struct Statement {
  condition : Condition
  action : Action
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
    raise reject(self.rule, point, "resource is read-only", problem=ReadOnly)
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
  if self.current().raw != "attributes" {
    raise reject(
      self.rule,
      self.current().span,
      "unsupported path",
      problem=Unsupported,
    )
  }
  self.expect("attributes")
  self.expect("[")
  if self.current().quoted is None {
    raise reject(
      self.rule,
      self.current().span,
      "static key required",
      problem=Unsupported,
    )
  }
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
  if tok.raw == "nil" ||
    (self.tokens.get(self.pos + 1) is Some(t) && t.raw == "(") {
    raise reject(self.rule, tok.span, "unsupported value", problem=Unsupported)
  }
  let sign = if self.take("-") { "-" } else { "" }
  let raw = self.current().raw
  guard !raw.is_empty() && raw.iter().all(c => c >= '0' && c <= '9') else {
    raise reject(self.rule, tok.span, "expected scalar or path")
  }
  // OTTL v1.6 parses the unsigned token as a signed magnitude before negation.
  let magnitude = @string.parse_int64(raw, radix=10) catch {
    _ => raise reject(self.rule, tok.span, "integer out of range")
  }
  self.pos += 1
  Literal(Integer(if sign == "-" { -magnitude } else { magnitude }))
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
fn Parser::condition(self : Parser, depth : Int32) -> Condition raise Invalid {
  let first = self.conjunction(depth)
  if !self.take("or") {
    return first
  }
  let parts = [first, self.conjunction(depth)]
  while self.take("or") {
    parts.push(self.conjunction(depth))
  }
  Any(parts)
}

///|
fn Parser::conjunction(self : Parser, depth : Int32) -> Condition raise Invalid {
  let first = self.factor(depth)
  if !self.take("and") {
    return first
  }
  let parts = [first, self.factor(depth)]
  while self.take("and") {
    parts.push(self.factor(depth))
  }
  All(parts)
}

///|
fn Parser::factor(self : Parser, depth : Int32) -> Condition raise Invalid {
  guard depth < 64 else {
    raise reject(
      self.rule,
      self.current().span,
      "condition too deep",
      problem=Limit,
    )
  }
  let negated = self.take("not")
  let item = if self.take("(") {
    let inner = self.condition(depth + 1)
    self.expect(")")
    inner
  } else if self.take("IsString") {
    self.expect("(")
    let arg = self.argument()
    self.expect(")")
    IsText(arg)
  } else {
    self.comparison()
  }
  if negated {
    Negate(item)
  } else {
    item
  }
}

///|
fn Parser::comparison(self : Parser) -> Condition raise Invalid {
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
fn Parser::extent(
  self : Parser,
  start : @model.SourceSpan,
) -> @model.SourceSpan {
  let last = self.tokens[self.pos - 1].span
  { ..start, end_line: last.end_line, end_column: last.end_column, }
}

///|
fn parse(src : String, rule : Int32) -> Statement raise Invalid {
  let p = Parser::{ tokens: lex(src, rule), rule, pos: 0, }
  let span = p.current().span
  let action : Action = if p.take("set") {
    p.expect("(")
    let target = p.path(true)
    p.expect(",")
    let begin = p.current().span
    let value = p.operand()
    if (target is Body || target is Severity) &&
      value is Literal(v) &&
      !(v is Text(_)) {
      raise reject(rule, begin, "string required", problem=TypeMismatch)
    }
    Assign(target, value, p.extent(begin))
  } else if p.take("delete_key") {
    p.expect("(")
    p.expect("log")
    p.expect(".")
    p.expect("attributes")
    p.expect(",")
    Delete(p.quoted_text())
  } else {
    raise reject(rule, span, "unsupported editor", problem=Unsupported)
  }
  p.expect(")")
  let condition = if p.take("where") { p.condition(0) } else { Constant(true) }
  p.expect("")
  { condition, action, span: p.extent(span), rule, }
}

///|
pub fn bind(src : String, rule : Int32) -> Result[Statement, @model.Diagnostic] {
  Ok(parse(src, rule)) catch {
    Invalid(d) => Err(d)
  }
}
