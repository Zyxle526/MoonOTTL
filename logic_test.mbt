///|
test "reject non-conditions and incorrect converter arity" {
  for
    cond in [
      "42", "log.body", "IsString()", "IsString(log.body, 1)", "(true", "not",
    ] {
    assert_true(
      @MoonOTTL.compile(["set(log.body, \"x\") where " + cond]) is Err(_),
    )
  }
}

///|
test "bounded group nesting" {
  let nested = "(".repeat(80) + "true" + ")".repeat(80)
  assert_true(
    @MoonOTTL.compile(["set(log.body, \"x\") where " + nested]) is Err(_),
  )
}
