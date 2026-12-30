///|
/// A parenthesized numeric value can start the left side of a comparison.
fn Parser::boolean_group(self : Parser) -> Bool {
  let mut level = 0
  for i in self.pos..<self.tokens.length() {
    match self.tokens[i].raw {
      "(" => level += 1
      ")" => {
        level -= 1
        if level == 0 {
          return match self.tokens[i + 1].raw {
            "+" | "-" | "*" | "/" | ">" | "<" | ">=" | "<=" | "==" | "!=" =>
              false
            _ => true
          }
        }
      }
      _ => ()
    }
  }
  true
}

///|
fn Parser::operand(self : Parser) -> Operand raise Invalid {
  self.chain(false)
}

///|
fn Parser::atom(self : Parser) -> Operand raise Invalid {
  let neg = self.take("-")
  let signed = neg || self.take("+")
  let v = if self.take("(") {
    if self.nesting >= 64 {
      raise reject(
        self.rule,
        self.current().span,
        "expression too deep",
        problem=Limit,
      )
    }
    self.nesting += 1
    let inner = self.operand()
    self.expect(")")
    self.nesting -= 1
    inner
  } else {
    if signed && (self.current().raw == "-" || self.current().raw == "+") {
      raise reject(self.rule, self.current().span, "duplicate sign")
    }
    let value = self.primary()
    if self.current().raw == "[" {
      Select(value, self.indices())
    } else {
      value
    }
  }
  if signed {
    self.numeric(v)
  }
  if !neg {
    return v
  }
  match v {
    Literal(Integer(n)) => Literal(Integer(-n))
    Literal(Real(n)) => Literal(Real(-n))
    _ => Arithmetic(Literal(Integer(-1L)), [("*", v)])
  }
}

///|
fn Parser::numeric(self : Parser, v : Operand) -> Unit raise Invalid {
  match v {
    Literal(Text(_)) | Literal(Flag(_)) | Missing =>
      raise reject(self.rule, self.current().span, "numeric operand required")
    _ => ()
  }
}

///|
/// Flat chains preserve left associativity without recursing once per operator.
fn Parser::chain(self : Parser, product : Bool) -> Operand raise Invalid {
  let first = if product { self.atom() } else { self.chain(true) }
  let rest = []
  while true {
    let op = self.current().raw
    if product {
      if op != "*" && op != "/" {
        break
      }
    } else if op != "+" && op != "-" {
      break
    }
    self.numeric(first)
    self.pos += 1
    let right = if product { self.atom() } else { self.chain(true) }
    self.numeric(right)
    rest.push((op, right))
  }
  if rest.is_empty() {
    first
  } else {
    Arithmetic(first, rest)
  }
}
