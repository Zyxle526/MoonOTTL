///|
test "empty input gives no difference even for unrelated programs" {
  assert_true(
    one("set(log.body,1)").first_difference(one("set(log.body,2)"), []) is None,
  )
}

///|
test "comparison detects depth limits on only one side" {
  let rules = ["set(log.body,0)"]
  let a = @MoonOTTL.compile(rules, max_container_depth=1).unwrap()
  let b = @MoonOTTL.compile(rules).unwrap()
  let ctx = @MoonOTTL.LogContext::new("x", attrs={ "a": List([]) })
  let d = a.first_difference(b, [ctx]).unwrap()
  assert_true(d.left == Some(Failed) && d.right == Some(Changed(Body)))
}

///|
test "comparison distinguishes an evaluation error from an editor error" {
  let a = one("set(log.body,1) where 1/0 > 0")
  let b = one("set(log.body,1/0)")
  let d = a.first_difference(b, [sample("")]).unwrap()
  assert_true(d.left == Some(Failed) && d.right == Some(Failed))
}

///|
test "comparison distinguishes missing source from wrong type" {
  let a = one("set(log.severity_text,log.attributes[\"missing\"])")
  let b = one("set(log.severity_text,log.attributes[\"n\"])")
  let ctx = @MoonOTTL.LogContext::new("x", attrs={ "n": Integer(1L) })
  assert_true(a.first_difference(b, [ctx]) is Some(_))
}

///|
test "an identical failure does not mask divergence on a later record" {
  let guard_rule = "set(log.body,1/0) where log.body == \"bad\""
  let a = @MoonOTTL.compile([guard_rule, "set(log.body,1)"]).unwrap()
  let b = @MoonOTTL.compile([guard_rule, "set(log.body,2)"]).unwrap()
  let d = a.first_difference(b, [sample("bad"), sample("good")]).unwrap()
  assert_true(d.record == 2 && d.rule == 2)
}

///|
test "comparison keeps skipped and unchanged distinct even with equal output" {
  let a = one("set(log.body,log.body) where false")
  let b = one("set(log.body,log.body)")
  let d = a.first_difference(b, [sample("")]).unwrap()
  assert_true(d.left == Some(Skipped) && d.right == Some(Unchanged))
}

///|
test "comparison treats source whitespace as non semantic" {
  let a = one("set(log.body,1)")
  let b = one("\n set( log.body, 1 ) ")
  assert_true(a.first_difference(b, [sample("")]) is None)
}

///|
test "semantically equivalent scope aliases compare equal" {
  let a = one("set(scope.name,\"sdk\")")
  let b = one("set(instrumentation_scope.name,\"sdk\")")
  assert_true(a.first_difference(b, [sample("")]) is None)
}

///|
test "error traces omit private values from both layers" {
  let input = @MoonOTTL.LogContext::new(
    "",
    scope={ "k": Text("PRIVATE_SCOPE") },
    resource={ "k": Text("PRIVATE_RESOURCE") },
  )
  let p = @MoonOTTL.compile([
    "set(log.body,scope.attributes[\"k\"])", "set(log.body,1) where Bool(resource.attributes[\"k\"])",
  ]).unwrap()
  guard p.run(input, trace=true) is Err(d) else { fail("predicate") }
  assert_true(
    d.rule == 2 &&
    d.trace.length() == 2 &&
    !@debug.to_string(d).contains("PRIVATE"),
  )
}

///|
test "wrong dynamic deletion key reports a typed failure" {
  let ctx = @MoonOTTL.LogContext::new("", attrs={ "k": Integer(0L) })
  guard one("delete_key(log.attributes,log.attributes[\"k\"])").run(
      ctx,
      trace=true,
    )
    is Err(d) else {
    fail("key")
  }
  assert_true(
    d.phase == Execute &&
    d.problem == TypeMismatch &&
    d.trace[0].status == Failed,
  )
}

///|
test "invalid clock storage is diagnosed before formatting" {
  let ctx = @MoonOTTL.LogContext::new("", meta={
    "log.time_unix_nano": Text("invalid"),
  })
  guard one("set(log.body,UnixSeconds(log.time))").run(ctx) is Err(d) else {
    fail("clock")
  }
  assert_true(d.phase == Execute && d.problem == TypeMismatch)
}

///|
test "metadata resets remove default values and subsequent writes are no ops" {
  let ctx = @MoonOTTL.LogContext::new("", meta={
    "log.flags": Integer(3L),
    "scope.name": Text("old"),
    "log.time_unix_nano": Integer(1L),
  })
  let p = @MoonOTTL.compile([
    "set(log.flags,0)", "set(scope.name,\"\")", "set(log.time_unix_nano,0)",
  ]).unwrap()
  let r = p.run(ctx, trace=true).unwrap()
  assert_true(
    r.meta.is_empty() && r.trace.iter().all(s => s.status is Changed(_)),
  )
  assert_true(
    p.run(sample(""), trace=true).unwrap().trace
    .iter()
    .all(s => s.status == Unchanged),
  )
}

///|
test "trace ID zeroing removes stored bytes and preserves the all zero view" {
  let ctx = @MoonOTTL.LogContext::new("", meta={
    "log.trace_id": Binary(Bytes::make(16, 1)),
  })
  let reset = "set(log.trace_id.string,\"00000000000000000000000000000000\")"
  let r = @MoonOTTL.compile([reset, reset, "set(log.body,log.trace_id.string)"])
    .unwrap()
    .run(ctx, trace=true)
    .unwrap()
  assert_true(
    r.meta.is_empty() &&
    r.trace[1].status == Unchanged &&
    r.log.body == Text("0".repeat(32)),
  )
}

///|
test "identifier copy retains bytes without string conversion" {
  let ctx = @MoonOTTL.LogContext::new("", meta={
    "log.span_id": Binary(b"12345678"),
  })
  let r = one("set(log.span_id,log.span_id)").run(ctx, trace=true).unwrap()
  assert_true(r.trace[0].status == Unchanged && r.meta == ctx.meta)
}

///|
test "malformed string view cannot overwrite existing span bytes" {
  let ctx = @MoonOTTL.LogContext::new("0102", meta={
    "log.span_id": Binary(b"12345678"),
  })
  assert_true(one("set(log.span_id.string,log.body)").run(ctx) is Err(_))
  assert_true(ctx.meta.get("log.span_id") == Some(Binary(b"12345678")))
}

///|
test "keeping all keys does not synthesize a change" {
  let r = one("keep_keys(log.attributes,[\"a\",\"b\"])")
    .run(@MoonOTTL.LogContext::new("", attrs={ "a": Flag(false) }), trace=true)
    .unwrap()
  assert_true(r.trace[0].status == Unchanged && r.log.attrs.length() == 1)
}

///|
test "resource write with equal value is idempotent" {
  let ctx = @MoonOTTL.LogContext::new("cart", resource={
    "service": Text("cart"),
  })
  let r = one("set(resource.attributes[\"service\"],log.body)")
    .run(ctx, trace=true)
    .unwrap()
  assert_true(r.trace[0].status == Unchanged && r.resource == ctx.resource)
}

///|
test "empty nested reads propagate absence through further selectors" {
  let c = @MoonOTTL.compile_condition(
    "log.attributes[\"missing\"][\"sub\"][1] == nil",
  ).unwrap()
  assert_true(c.eval(sample("")).unwrap())
}

///|
test "non container write through a scalar fails without replacing it" {
  let ctx = sample("private")
  guard one("set(log.body[\"sub\"],1)").run(ctx) is Err(d) else {
    fail("scalar")
  }
  assert_true(d.phase == Execute && ctx.log.body == Text("private"))
}

///|
test "collect trace distinguishes first and repeated cache assignments" {
  let p = @MoonOTTL.compile([
    "set(log.cache[\"x\"],1)", "set(log.cache[\"x\"],1)",
  ]).unwrap()
  let r = p.run_batch([sample("a"), sample("b")], mode=Collect, trace=true)
  for row in r.rows {
    assert_true(
      row.result.unwrap().trace.map(s => s.status) ==
      [Changed(Cache("x")), Unchanged],
    )
  }
}

///|
test "comparison detects a cache change invisible in the output log" {
  let a = one("set(log.cache[\"x\"],1)")
  let b = one("set(log.cache[\"x\"],2)")
  let d = a.first_difference(b, [sample("same")]).unwrap()
  assert_true(d.left == Some(Changed(Cache("x"))) && d.right == d.left)
}

///|
test "comparison detects a resource change invisible in the output log" {
  let a = one("set(resource.attributes[\"x\"],1)")
  let b = one("set(resource.attributes[\"x\"],2)")
  let d = a.first_difference(b, [sample("same")]).unwrap()
  assert_true(d.left == Some(Changed(Resource("x"))) && d.right == d.left)
}

///|
test "comparison detects a scope change invisible in the output log" {
  let a = one("set(scope.attributes[\"x\"],1)")
  let b = one("set(scope.attributes[\"x\"],2)")
  let d = a.first_difference(b, [sample("same")]).unwrap()
  assert_true(d.left == Some(Changed(Scope("x"))) && d.right == d.left)
}

///|
test "comparison detects a metadata change invisible in the output log" {
  let a = one("set(log.flags,1)")
  let b = one("set(log.flags,2)")
  let d = a.first_difference(b, [sample("same")]).unwrap()
  assert_true(
    d.left == Some(Changed(Metadata("log.flags"))) && d.right == d.left,
  )
}

///|
/// The Go v1.6.0 adapter panics on a ByteSliceLikeGetter callback.
/// Keep this out of the shared oracle and verify local handling explicitly.
test "Hex as replacement callback transforms only the captured bytes" {
  let p = one("replace_pattern(log.body,\"(bc)\",\"$1\",Hex)")
  let r = p.run(sample("abc"), trace=true).unwrap()
  assert_true(r.log.body == Text("a6263") && r.trace[0].status == Changed(Body))
}
