///|
fn Parser::map_editor(self : Parser) -> Action raise Invalid {
  let tok = self.current()
  self.pos += 1
  let (names, required) = match tok.raw {
    "flatten" => (["target", "prefix", "depth", "resolve_conflicts"], 1)
    "merge_maps" => (["target", "source", "strategy"], 3)
    "limit" => (["target", "limit", "priority_keys"], 3)
    "truncate_all" => (["target", "limit", "utf8_safe", "truncation_marker"], 2)
    _ => (["target"], 1)
  }
  let mut path : Path = Body
  let args : Array[Operand] = Array::make(names.length(), Missing)
  self.slots(
    names,
    i => {
      if i == 0 {
        path = self.path(true)
        args[0] = Read(path)
      } else {
        args[i] = self.argument()
      }
    },
    required~,
  )
  let err = reject(
    self.rule,
    tok.span,
    "invalid map editor arguments",
    problem=Signature,
  )
  match tok.raw {
    "limit" => {
      guard args[1] is Literal(Integer(n)) &&
        args[2] is ListLiteral(keys) &&
        n >= keys.length().to_int64() else {
        raise err
      }
      for key in keys {
        if !(key is Literal(Text(_))) {
          raise err
        }
      }
    }
    "truncate_all" => {
      guard args[1] is Literal(Integer(n)) && n >= 0L else { raise err }
      if !(args[2] is Missing || args[2] is Literal(Flag(_))) {
        raise err
      }
      if !(args[3] is Missing) {
        guard args[3] is Literal(Text(s)) &&
          @utf8.encode(s).length().to_int64() <= n else {
          raise err
        }
      }
    }
    "merge_maps" => {
      guard args[2] is Literal(Text(s)) &&
        ["insert", "update", "upsert"].contains(s) else {
        raise err
      }
    }
    "flatten" => {
      if !(args[1] is Missing || args[1] is Literal(Text(_))) {
        raise err
      }
      if !(args[2] is Missing) {
        guard args[2] is Literal(Integer(n)) && n >= 1L else { raise err }
      }
      if !(args[3] is Missing || args[3] is Literal(Flag(_))) {
        raise err
      }
    }
    _ => ()
  }
  Assign(path, Call(tok.raw, args), tok.span)
}
