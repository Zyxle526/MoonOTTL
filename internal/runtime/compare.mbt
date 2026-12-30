// Go orders valid UTF-8 lexicographically. Scalar ordering also handles
// non-BMP characters correctly on MoonBit targets using UTF-16.

///|
fn text_order(a : String, b : String) -> Int32 {
  let right = b.iter()
  for c in a {
    guard right.next() is Some(d) else { return 1 }
    if c != d {
      return c.compare(d)
    }
  }
  if right.next() is None {
    0
  } else {
    -1
  }
}

///|
fn matches(
  cond : @syntax.Condition,
  resolve : (@syntax.Operand) -> @model.Value? raise Fault,
) -> Bool raise Fault {
  match cond {
    Constant(b) => b
    Predicate(arg) =>
      match resolve(arg) {
        Some(Flag(b)) => b
        _ => raise Fault
      }
    Negate(child) => !matches(child, resolve)
    All(parts) => {
      for child in parts {
        if !matches(child, resolve) {
          return false
        }
      }
      true
    }
    Any(parts) => {
      for child in parts {
        if matches(child, resolve) {
          return true
        }
      }
      false
    }
    Compare(left, op, right) => {
      let order = match (resolve(left), resolve(right)) {
        (Some(Zoned(a, _)), Some(Zoned(b, _)))
        | (Some(Timestamp(a)), Some(Zoned(b, _)))
        | (Some(Zoned(a, _)), Some(Timestamp(b)))
        | (Some(Timestamp(a)), Some(Timestamp(b)))
        | (Some(Duration(a)), Some(Duration(b)))
        | (Some(Integer(a)), Some(Integer(b))) => a.compare(b)
        (Some(Real(a)), Some(Real(b))) => a.compare(b)
        (Some(Integer(a)), Some(Real(b))) => a.to_double().compare(b)
        (Some(Real(a)), Some(Integer(b))) => a.compare(b.to_double())
        (Some(Text(a)), Some(Text(b))) => text_order(a, b)
        (Some(Flag(a)), Some(Flag(b))) =>
          if a == b {
            0
          } else if a {
            1
          } else {
            -1
          }
        (None, None) => 0
        _ => return op is Different
      }
      match op {
        Equal => order == 0
        Different => order != 0
        Less => order < 0
        Greater => order > 0
        AtMost => order <= 0
        AtLeast => order >= 0
      }
    }
  }
}
