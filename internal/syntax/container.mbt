///|
fn Parser::path(self : Parser, writable : Bool) -> Path raise Invalid {
  let root = self.root_path(writable)
  let indices = self.indices()
  if indices.is_empty() {
    root
  } else {
    Indexed(root, indices)
  }
}

///|
fn Parser::indices(self : Parser) -> Array[Operand] raise Invalid {
  let indices = []
  while self.take("[") {
    if indices.length() >= 64 {
      raise reject(
        self.rule,
        self.current().span,
        "path too deep",
        problem=Limit,
      )
    }
    let key = self.primary()
    guard key is Literal(Text(_)) || key is Literal(Integer(_)) else {
      raise reject(self.rule, self.current().span, "expected key or index")
    }
    indices.push(key)
    self.expect("]")
  }
  indices
}

///|
fn Parser::container(self : Parser) -> Operand raise Invalid {
  if self.nesting >= 64 {
    raise reject(
      self.rule,
      self.current().span,
      "container too deep",
      problem=Limit,
    )
  }
  self.nesting += 1
  let result : Operand = if self.take("[") {
    let xs = []
    if !self.take("]") {
      xs.push(self.argument())
      while self.take(",") {
        xs.push(self.argument())
      }
      self.expect("]")
    }
    ListLiteral(xs)
  } else {
    self.expect("{")
    let entries = []
    if !self.take("}") {
      while true {
        let key = self.quoted_text()
        self.expect(":")
        entries.push((key, self.argument()))
        if !self.take(",") {
          break
        }
      }
      self.expect("}")
    }
    ObjectLiteral(entries)
  }
  self.nesting -= 1
  result
}
