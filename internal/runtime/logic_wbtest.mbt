///|
test "unreachable operands are never read" {
  let mut reads = 0
  let lookup = fn(_ : @syntax.Operand) -> @model.Value? {
    reads += 1
    None
  }
  assert_true(matches(Any([Constant(true), IsText(Missing)]), lookup))
  assert_false(matches(All([Constant(false), IsText(Missing)]), lookup))
  assert_true(reads == 0)
  assert_false(matches(IsText(Missing), lookup))
  assert_true(reads == 1)
}
