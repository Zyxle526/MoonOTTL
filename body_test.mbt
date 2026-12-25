///|
test "write escaped quotes without mutating input" {
  let program = @MoonOTTL.compile(["set(log.body, \"say \\\"hi\\\"\")"]).unwrap()
  let ctx : @MoonOTTL.LogContext = @MoonOTTL.LogContext::new("untouched")
  assert_true(program.run(ctx).unwrap().log.body == "say \"hi\"")
  assert_true(ctx.log.body == "untouched")
}

///|
test "unterminated string points to the opening quote" {
  guard @MoonOTTL.compile(["set(log.body, \"unclosed)"]) is Err(d) else {
    fail("accepted invalid string")
  }
  assert_true(d.span.column == 15 && d.message == "unterminated string")
}
