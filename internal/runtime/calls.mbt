///|
fn text_arg(op : @syntax.Operand, ctx : Working) -> String raise Fault {
  guard read(op, ctx) is Some(Text(s)) else { raise Fault }
  s
}

///|
fn invoke(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value? raise Fault {
  match name {
    "Split" => {
      let src = text_arg(args[0], ctx)
      let sep = text_arg(args[1], ctx)
      if sep.is_empty() {
        return Some(
          List(src.iter().map(c => @model.Text(c.to_string())).to_array()),
        )
      }
      Some(List(src.split(sep).map(s => @model.Text(s.to_owned())).to_array()))
    }
    "Concat" => {
      let sep = text_arg(args[1], ctx)
      guard read(args[0], ctx) is Some(List(xs)) else { raise Fault }
      let parts = []
      for x in xs {
        if x is Empty {
          parts.push("<nil>")
          continue
        }
        guard @syntax.convert("String", Some(x)) is Ok(Some(Text(s))) else {
          raise Fault
        }
        parts.push(s)
      }
      Some(Text(parts.join(sep)))
    }
    _ => raise Fault
  }
}
