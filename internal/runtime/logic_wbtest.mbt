///|
test "unreachable operands are never read" {
  let mut reads = 0
  let lookup = fn(_ : @syntax.Operand) -> @model.Value? {
    reads += 1
    Some(Flag(false))
  }
  assert_true(
    matches(Any([Constant(true), Predicate(Missing)]), op => lookup(op)),
  )
  assert_false(
    matches(All([Constant(false), Predicate(Missing)]), op => lookup(op)),
  )
  assert_true(reads == 0)
  assert_false(matches(Predicate(Missing), op => lookup(op)))
  assert_true(reads == 1)
}
