///|
test "diagnostics retain safe history and stop at the first error" {
  let ctx = @MoonOTTL.LogContext::new("PRIVATE_BODY", attrs={
    "secret": Text("PRIVATE_VALUE"),
  })
  let program = @MoonOTTL.compile([
    "delete_key(log.attributes, \"secret\")", "set(log.body, \"PRIVATE_LITERAL\")",
    "set(log.severity_text,\n  log.attributes[\"missing\"])", "set(log.body, \"never\")",
  ]).unwrap()
  guard program.run(ctx, trace=true) is Err(d) else { fail("missing source") }
  assert_true(d.phase == Execute && d.problem == MissingSource && d.rule == 3)
  assert_true(d.span.line == 2 && d.span.column == 3 && d.span.end_column == 28)
  assert_true(
    d.trace.map(s => s.status) ==
    [Changed(Attribute("secret")), Changed(Body), Failed],
  )
  assert_true(d.trace[2].span.line == 1 && d.trace[2].span.end_line == 2)
  assert_false(@debug.to_string(d).contains("PRIVATE"))
  assert_true(ctx.log.attrs.get("secret") == Some(Text("PRIVATE_VALUE")))
  assert_true(ctx.log.body == Text("PRIVATE_BODY"))
  guard program.run(ctx) is Err(off) else {
    fail("expected same error without trace")
  }
  assert_true(off.trace.is_empty() && off.problem == d.problem)
}

///|
test "Unicode source columns count code points including raw escapes" {
  let prefix = "set(log.body, \"月😀\\\"亮\") "
  let result = @MoonOTTL.compile(["\n" + prefix + "!!!"])
  guard result is Err(d) else { fail("unexpected suffix") }
  assert_true(d.phase == Compile && d.span.line == 2)
  assert_true(
    d.span.column == prefix.char_length() + 1 &&
    d.span.end_column == d.span.column + 1,
  )
  let report = @MoonOTTL.compile([prefix])
    .unwrap()
    .run(@MoonOTTL.LogContext::new(""), trace=true)
    .unwrap()
  assert_true(report.trace[0].span.end_column == prefix.char_length())
  assert_true(report.log.body == Text("月😀\"亮"))
}

///|
test "trace distinguishes skip, same value, changed value and failure" {
  let ctx = @MoonOTTL.LogContext::new("PRIVATE_BODY", attrs={
    "n": Integer(12L),
  })
  let p = @MoonOTTL.compile([
    "set(log.body, \"PRIVATE_LITERAL\") where false", "set(log.body, log.body)",
    "set(log.severity_text, \"WARN\")", "set(log.severity_text, log.attributes[\"n\"])",
  ]).unwrap()
  guard p.run(ctx, trace=true) is Err(d) else {
    fail("expected dynamic type error")
  }
  assert_true(d.problem == TypeMismatch && d.rule == 4)
  assert_true(
    d.trace.map(s => s.status) ==
    [Skipped, Unchanged, Changed(Severity), Failed],
  )
  assert_false(@debug.to_string(d).contains("PRIVATE"))
}

///|
test "rule and source capacity bounds" {
  let s = "set(log.body, \"😀\")"
  assert_true(
    @MoonOTTL.compile([s], max_chars=s.char_length(), max_rules=1) is Ok(_),
  )
  guard @MoonOTTL.compile([s, s], max_rules=1) is Err(e) else { fail("limit") }
  assert_true(e.problem == Limit && e.rule == 2)
  assert_true(@MoonOTTL.compile([s], max_chars=s.char_length() - 1) is Err(_))
}

///|
test "cache is scoped to one run even after a failed editor" {
  let p = @MoonOTTL.compile([
    "set(log.cache[\"v\"],log.body) where log.body != \"skip\"", "set(log.body,1/0) where log.body == \"fail\"",
    "set(log.body,log.cache[\"v\"]) where log.cache[\"v\"] != nil",
  ]).unwrap()
  let first = p.run(@MoonOTTL.LogContext::new("first")).unwrap()
  assert_true(first.cache.get("v") == Some(Text("first")))
  assert_true(p.run(@MoonOTTL.LogContext::new("fail")) is Err(_))
  let next = p.run(@MoonOTTL.LogContext::new("skip")).unwrap()
  assert_true(next.cache.is_empty() && next.log.body == Text("skip"))
}

///|
test "bulk replacement hides the old and new values" {
  let p = @MoonOTTL.compile([
    "replace_all_patterns(log.attributes,\"value\",\"private\",\"secret\")",
  ]).unwrap()
  let result = p
    .run(
      @MoonOTTL.LogContext::new("", attrs={
        "a": Text("private"),
        "b": Text("private"),
      }),
      trace=true,
    )
    .unwrap()
  assert_true(result.trace[0].status == Changed(Attributes(["a", "b"])))
  let rendered = @debug.to_string(result.trace)
  assert_false(rendered.contains("private") || rendered.contains("secret"))
}
