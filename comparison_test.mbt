///|
test "first transient difference survives a later overwrite" {
  let ctx = [@MoonOTTL.LogContext::new("ok"), @MoonOTTL.LogContext::new("slow")]
  fn version(n : Int32) -> @MoonOTTL.Program {
    @MoonOTTL.compile([
      "set(log.cache[\"source\"], log.body)",
      "set(log.attributes[\"score\"], \{n}) where log.cache[\"source\"] == \"slow\"",
      "set(log.attributes[\"score\"], 0)",
    ]).unwrap()
  }
  let p = version(1)
  assert_true(p.first_difference(version(1), ctx) is None)
  guard p.first_difference(version(2), ctx) is Some(d) else { fail("missed") }
  assert_true(
    d.record == 2 &&
    d.rule == 2 &&
    d.left == Some(Changed(Attribute("score"))) &&
    d.left == d.right,
  )
  let q = @MoonOTTL.compile(["set(log.cache[\"source\"], log.body)"]).unwrap()
  guard q.first_difference(p, ctx) is Some(end) else { fail("length") }
  assert_true(end.left is None && end.right == Some(Skipped))
  let fail_p = @MoonOTTL.compile(["set(log.body,1 / 0)"]).unwrap()
  assert_true(fail_p.first_difference(fail_p, ctx) is None)
  assert_true(fail_p.first_difference(q, ctx).unwrap().left == Some(Failed))
}

///|
test "limits just below, exactly at and one over" {
  let s = "set(log.body,\"猫\")"
  for n in 1..<=3 {
    let ok = n <= 2
    assert_true(
      (@MoonOTTL.compile(Array::make(n, s), max_rules=2) is Ok(_)) == ok,
    )
    assert_true(
      (@MoonOTTL.compile([s + " ".repeat(n)], max_chars=s.char_length() + 2)
      is Ok(_)) ==
      ok,
    )
    let expr = "set(log.body," +
      "(".repeat(n - 1) +
      "1" +
      ")".repeat(n - 1) +
      ")"
    assert_true(
      (@MoonOTTL.compile([expr], max_expression_depth=2) is Ok(_)) == ok,
    )
    let cond = "(".repeat(n) + "log.body != nil" + ")".repeat(n)
    assert_true(
      (@MoonOTTL.compile_condition(cond, max_expression_depth=2) is Ok(_)) == ok,
    )
    let src = "[".repeat(n) + "0" + "]".repeat(n)
    let p = @MoonOTTL.compile([s], max_container_depth=2).unwrap()
    assert_true((p.run_jsonl(src).first_error is None) == ok)
    let w = @MoonOTTL.compile(
      ["set(log.body," + src + ")"],
      max_container_depth=2,
    ).unwrap()
    assert_true((w.run(@MoonOTTL.LogContext::new("")) is Ok(_)) == ok)
  }
  assert_true(@MoonOTTL.compile([s], max_expression_depth=65) is Err(_))
  assert_true(
    @MoonOTTL.compile_condition("true", max_container_depth=0) is Err(_),
  )
}

///|
test "destination checks bound nested assignments in every mutable map" {
  let ctx = @MoonOTTL.LogContext::new("x", attrs={ "old": Text("x") })
  for
    path in [
      "log.attributes", "resource.attributes", "log.cache", "scope.attributes",
    ] {
    let rule = "set(" + path + "[\"a\"], [1])"
    let p = @MoonOTTL.compile([rule], max_container_depth=1).unwrap()
    guard p.run(ctx) is Err(err) else { fail(path) }
    assert_true(err.problem == Limit && err.rule == 1)
    assert_true(
      @MoonOTTL.compile([rule], max_container_depth=2).unwrap().run(ctx)
      is Ok(_),
    )
  }
  assert_true(
    ctx.log.attrs.length() == 1 &&
    ctx.resource.is_empty() &&
    ctx.scope.is_empty(),
  )
}
