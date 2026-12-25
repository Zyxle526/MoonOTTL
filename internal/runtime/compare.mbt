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
  resolve : (@syntax.Operand) -> @model.Value?,
) -> Bool {
  match cond {
    Constant(b) => b
    IsText(arg) => resolve(arg) is Some(Text(_))
    Negate(child) => !matches(child, resolve)
    All(parts) => parts.iter().all(child => matches(child, resolve))
    Any(parts) => parts.iter().any(child => matches(child, resolve))
    Compare(left, op, right) => {
      let order = match (resolve(left), resolve(right)) {
        (Some(Integer(a)), Some(Integer(b))) => a.compare(b)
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
