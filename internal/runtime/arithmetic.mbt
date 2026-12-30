///|
fn calculate(
  a : @model.Value,
  b : @model.Value,
  op : String,
) -> @model.Value raise Fault {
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
