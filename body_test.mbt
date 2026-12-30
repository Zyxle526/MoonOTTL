///|
test "write escaped quotes without mutating input" {
  let program = @MoonOTTL.compile(["set(log.body, \"say \\\"hi\\\"\")"]).unwrap()
  let ctx : @MoonOTTL.LogContext = @MoonOTTL.LogContext::new("untouched")
  assert_true(program.run(ctx).unwrap().log.body == Text("say \"hi\""))
  assert_true(ctx.log.body == Text("untouched"))
}

///|
test "unterminated string points to the opening quote" {
  guard @MoonOTTL.compile(["set(log.body, \"unclosed)"]) is Err(d) else {
    fail("accepted invalid string")
  }
  assert_true(d.span.column == 15 && d.message == "unterminated string")
}

///|
test "results share no mutable child with input and excessive depth fails safely" {
  let original : Array[@MoonOTTL.Value] = [Integer(1L)]
  let ctx = @MoonOTTL.LogContext::new("test", attrs={ "x": List(original) })
  let p = @MoonOTTL.compile(["set(log.body,log.attributes[\"x\"])"]).unwrap()
  let result = p.run(ctx).unwrap()
  guard result.log.body is List(xs) else { fail("expected list") }
  xs[0] = Empty
  assert_true(original[0] == Integer(1L))
  assert_true(result.log.attrs.get("x") == Some(List(original)))
  let mut v : @MoonOTTL.Value = Empty
  for _ in 0..<66 {
    v = List([v])
  }
  guard p.run(@MoonOTTL.LogContext::new("", attrs={ "x": v })) is Err(d) else {
    fail("limit")
  }
  assert_true(d.problem == Limit)
}
