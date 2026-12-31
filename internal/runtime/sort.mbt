///|
fn extract(
  item : @model.Value,
  path : @syntax.Operand,
) -> @model.Value raise Fault {
  guard path is ListLiteral(steps) && !steps.is_empty() else { raise Fault }
  let mut current = item
  for step in steps {
    guard current is Object(m) &&
      step is Literal(Text(k)) &&
      m.get(k) is Some(x) else {
      raise Fault
    }
    current = x
  }
  current
}

///|
fn rearrange(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise Fault {
  guard read(args[0], ctx) is Some(List(xs)) else { raise Fault }
  if name == "SliceToMap" {
    let out = Map([])
    for i, item in xs {
      let key = if args[1] is Missing {
        i.to_string()
      } else {
        guard extract(item, args[1]) is Text(k) else { raise Fault }
        k
      }
      out[key] = if args[2] is Missing { item } else { extract(item, args[2]) }
    }
    return Object(out)
  }
  let desc = args[1] is Literal(Text("desc"))
  let mut string_mode = false
  let mut real_mode = false
  for x in xs {
    match x {
      Integer(_) => ()
      Real(_) => real_mode = true
      Text(_) | Flag(_) | Empty => string_mode = true
      _ => return List(xs)
    }
  }
  let items = xs.copy()
  items.sort_by((a, b) => {
    let ord = if string_mode {
      text_order(sort_text(a), sort_text(b))
    } else if !real_mode && a is Integer(x) && b is Integer(y) {
      x.compare(y)
    } else {
      sort_number(a).compare(sort_number(b))
    }
    if desc {
      -ord
    } else {
      ord
    }
  })
  List(items)
}

///|
fn sort_text(x : @model.Value) -> String {
  match @syntax.convert("String", Some(x)) {
    Ok(Some(Text(s))) => s
    _ => ""
  }
}

///|
fn sort_number(x : @model.Value) -> Double {
  match x {
    Integer(n) => n.to_double()
    Real(n) => n
    _ => 0.0
  }
}
