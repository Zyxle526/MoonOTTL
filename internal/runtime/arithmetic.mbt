///|
fn calculate(
  a : @model.Value,
  b : @model.Value,
  op : String,
) -> @model.Value raise Fault {
  match (a, b, op) {
    (Zoned(x, z), Duration(y), "+") | (Duration(y), Zoned(x, z), "+") =>
      return Zoned(x + y, z)
    (Zoned(x, z), Duration(y), "-") => return Zoned(x - y, z)
    (Zoned(x, _), Zoned(y, _), "-")
    | (Timestamp(x), Zoned(y, _), "-")
    | (Zoned(x, _), Timestamp(y), "-") => return Duration(x - y)
    (Timestamp(x), Duration(y), "+") | (Duration(y), Timestamp(x), "+") =>
      return Timestamp(x + y)
    (Timestamp(x), Duration(y), "-") => return Timestamp(x - y)
    (Timestamp(x), Timestamp(y), "-") | (Duration(x), Duration(y), "-") =>
      return Duration(x - y)
    (Duration(x), Duration(y), "+") => return Duration(x + y)
    _ => ()
  }
  if a is Integer(x) && b is Integer(y) {
    return Integer(
      match op {
        "+" => x + y
        "-" => x - y
        "*" => x * y
        _ => {
          if y == 0L {
            raise Fault
          }
          if y == -1L {
            -x
          } else {
            x / y
          }
        }
      },
    )
  }
  let x = number(a)
  let y = number(b)
  Real(
    match op {
      "+" => x + y
      "-" => x - y
      "*" => x * y
      _ => {
        if y == 0.0 {
          raise Fault
        }
        x / y
      }
    },
  )
}

///|
fn number(v : @model.Value) -> Double raise Fault {
  match v {
    Real(x) => x
    Integer(x) => x.to_double()
    _ => raise Fault
  }
}
