///|
fn Parser::arguments(
  self : Parser,
  names : Array[String],
  required~ : Int32 = -1,
) -> Array[Operand] raise Invalid {
  let args = Array::make(names.length(), Missing)
  self.slots(names, i => args[i] = self.argument(), required~)
  args
}

///|
fn Parser::require_string(self : Parser, v : Operand) -> Unit raise Invalid {
  match v {
    Literal(Text(_)) => ()
    Literal(_) | Missing | ObjectLiteral(_) | ListLiteral(_) =>
      raise reject(
        self.rule,
        self.current().span,
        "expected text",
        problem=Signature,
      )
    _ => ()
  }
}

///|
fn Parser::require_list(
  self : Parser,
  v : Operand,
  strings : Bool,
) -> Unit raise Invalid {
  match v {
    ListLiteral(xs) =>
      if strings {
        for x in xs {
          self.require_string(x)
        }
      }
    Literal(_) | Missing | ObjectLiteral(_) =>
      raise reject(
        self.rule,
        self.current().span,
        "expected list",
        problem=Signature,
      )
    _ => ()
  }
}
