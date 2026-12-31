///|
fn sample(body : String) -> @MoonOTTL.LogContext {
  @MoonOTTL.LogContext::new(body)
}

///|
fn one(rule : String) -> @MoonOTTL.Program {
  @MoonOTTL.compile([rule]).unwrap()
}

///|
test "empty program reports the first source position" {
  guard @MoonOTTL.compile([]) is Err(d) else { fail("empty") }
  assert_true(
    d.phase == Compile &&
    d.problem == Syntax &&
    d.rule == 1 &&
    d.span.column == 1 &&
    d.trace.is_empty(),
  )
}

///|
test "blank predicate is rejected before a context is supplied" {
  guard @MoonOTTL.compile_condition(" \n\t") is Err(d) else { fail("empty") }
  assert_true(d.phase == Compile && d.span.line == 2)
}

///|
test "predicate character budget counts a non BMP scalar once" {
  let src = "log.body == \"🦋\""
  assert_true(
    @MoonOTTL.compile_condition(src, max_chars=src.char_length())
    .unwrap()
    .eval(sample("🦋"))
    .unwrap(),
  )
  guard @MoonOTTL.compile_condition(src, max_chars=src.char_length() - 1)
    is Err(d) else {
    fail("budget")
  }
  assert_true(d.problem == Limit)
}

///|
test "delimiters inside strings never consume expression depth" {
  let p = @MoonOTTL.compile(
    ["set(log.body,\"([{{[[\")"],
    max_expression_depth=1,
  ).unwrap()
  assert_true(p.run(sample("")).unwrap().log.body == Text("([{{[["))
}

///|
test "condition diagnostic spans every line and excludes the end column" {
  let c = @MoonOTTL.compile_condition("true and\n Bool(log.body)").unwrap()
  guard c.eval(sample("PRIVATE")) is Err(d) else { fail("bad bool") }
  assert_true(
    d.phase == Evaluate &&
    d.span.end_line == 2 &&
    d.span.end_column == 16 &&
    d.trace.is_empty(),
  )
  assert_false(@debug.to_string(d).contains("PRIVATE"))
}

///|
test "limits reject even unreachable input before evaluating a predicate" {
  let c = @MoonOTTL.compile_condition("true", max_container_depth=1).unwrap()
  let ctx = @MoonOTTL.LogContext::new("", scope={
    "k": Object({ "nested": Flag(true) }),
  })
  guard c.eval(ctx) is Err(d) else { fail("depth") }
  assert_true(d.phase == Evaluate && d.problem == Limit)
}

///|
test "deep empty containers count against the input depth budget" {
  let p = @MoonOTTL.compile(["set(log.body,0)"], max_container_depth=1).unwrap()
  let rows = p.run_jsonl("[]\n[{}]\n{\"k\":[]}", mode=Collect)
  assert_true(
    rows.first_error == Some(2) && rows.rows[2].result is Err(RuleError(_)),
  )
}

///|
test "default copy limit also applies to empty innermost lists" {
  let p = one("set(log.body,1)")
  let data = "[".repeat(65) + "]".repeat(65)
  guard p.run_jsonl(data).rows[0].result is Err(RuleError(d)) else {
    fail("depth")
  }
  assert_true(d.problem == Limit && d.trace.is_empty())
}

///|
test "depth error on a write retains previous trace without touching the caller" {
  let ctx = sample("original")
  let p = @MoonOTTL.compile(
    ["set(log.body,1)", "set(log.body,[[2]])"],
    max_container_depth=1,
  ).unwrap()
  guard p.run(ctx, trace=true) is Err(d) else { fail("depth") }
  assert_true(
    d.problem == Limit &&
    d.rule == 2 &&
    d.trace[1].status == Failed &&
    ctx.log.body == Text("original"),
  )
}

///|
test "json lines preserve escaped line breaks as content" {
  let r = one("set(log.body,log.body)").run_jsonl("\"a\\nb\"\r\n\"c\"")
  assert_true(
    r.processed == 2 && r.rows[0].result.unwrap().log.body == Text("a\nb"),
  )
}

///|
test "json numbers preserve signed int64 endpoints and exponential real types" {
  let r = one("set(log.body,log.body)").run_jsonl(
    "[-9223372036854775808,9223372036854775807,1e3,-0.125]",
  )
  assert_true(
    r.rows[0].result.unwrap().log.body ==
    List([
      Integer(-9223372036854775808L),
      Integer(9223372036854775807L),
      Real(1000.0),
      Real(-0.125),
    ]),
  )
}

///|
test "json false and null survive separate rows without coercion" {
  let rows = one("set(log.severity_text,\"ok\")").run_jsonl(
      "false\nnull\n\"false\"",
    ).rows
  assert_true(
    rows.map(x => x.result.unwrap().log.body) ==
    [Flag(false), Empty, Text("false")],
  )
}

///|
test "overflowing floats and nested duplicate keys are invalid json rows" {
  let r = one("set(log.body,0)").run_jsonl(
    "1e999\n{\"o\":{\"n\":1,\"n\":2}}\n{}",
    mode=Collect,
  )
  assert_true(
    r.rows[0].result is Err(InvalidJson) &&
    r.rows[1].result is Err(InvalidJson) &&
    r.rows[2].result is Ok(_),
  )
}

///|
test "whitespace only rows are errors even between valid objects" {
  let r = one("set(log.body,0)").run_jsonl("{}\r\n  \t\r\n{}\r\n", mode=Collect)
  assert_true(
    r.first_error == Some(2) && r.processed == 3 && r.rows[2].line == 3,
  )
}

///|
test "collect keeps first error across decoding and evaluation failures" {
  let p = one("set(log.body,1) where Bool(log.body)")
  let r = p.run_jsonl("\"bad\"\n!\ntrue", mode=Collect, trace=true)
  guard r.rows[0].result is Err(RuleError(d)) else { fail("condition") }
  assert_true(
    d.phase == Evaluate &&
    d.trace[0].status == Failed &&
    r.first_error == Some(1),
  )
  assert_true(
    r.rows[1].result is Err(InvalidJson) &&
    r.rows[2].result.unwrap().log.body == Integer(1L),
  )
}

///|
test "stop after a runtime fault never consumes entropy for later rows" {
  let mut calls = 0
  let p = one("set(log.body,UUID())")
  let r = p.run_jsonl("1\n2\n3", entropy=_ => {
    calls += 1
    None
  })
  assert_true(r.processed == 1 && r.first_error == Some(1) && calls == 1)
}

///|
test "bad json bypasses editor callbacks in collect mode" {
  let mut calls = 0
  let r = one("set(log.body,UUID())").run_jsonl("bad\n1\nbad", mode=Collect, entropy=n => {
    calls += 1
    Some(Bytes::make(n, 0))
  })
  assert_true(
    calls == 1 &&
    r.rows[1].result.unwrap().log.body ==
    Text("00000000-0000-4000-8000-000000000000"),
  )
}

///|
test "batch entropy failure is local to a single row" {
  let mut calls = 0
  let r = one("set(log.body,UUIDv7())").run_batch(
    Array::make(3, sample("")),
    mode=Collect,
    entropy=n => {
      calls += 1
      if calls == 2 {
        None
      } else {
        Some(Bytes::make(n, 1))
      }
    },
  )
  assert_true(
    r.first_error == Some(2) && calls == 3 && r.rows[2].result is Ok(_),
  )
}

///|
test "standalone condition forwards entropy and masks version and variant bits" {
  let p = @MoonOTTL.compile_condition(
    "UUID() == \"ffffffff-ffff-4fff-bfff-ffffffffffff\"",
  ).unwrap()
  assert_true(
    p.eval(sample(""), entropy=n => Some(Bytes::make(n, 255))).unwrap(),
  )
}

///|
test "boolean shortcut skips a failing host callback" {
  let c = @MoonOTTL.compile_condition("true or UUID() == \"\"").unwrap()
  let mut requests = 0
  assert_true(
    c
    .eval(sample(""), entropy=_ => {
      requests += 1
      None
    })
    .unwrap(),
  )
  assert_eq(requests, 0)
}

///|
test "bad entropy in a predicate is an evaluation failure" {
  let c = @MoonOTTL.compile_condition("IsString(UUIDv7())").unwrap()
  guard c.eval(sample(""), entropy=n => Some(Bytes::make(n + 1, 0))) is Err(d) else {
    fail("entropy")
  }
  assert_true(d.phase == Evaluate && d.rule == 1)
}

///|
test "batch cache is not inherited from an earlier matching row" {
  let p = one("set(log.cache[\"k\"],log.body) where log.body != \"skip\"")
  let r = p.run_batch([sample("a"), sample("skip")], trace=true)
  assert_true(r.rows[0].result.unwrap().cache.get("k") == Some(Text("a")))
  let second = r.rows[1].result.unwrap()
  assert_true(second.cache.is_empty() && second.trace[0].status == Skipped)
}

///|
test "failure after resource and scope changes rolls both back" {
  let ctx = @MoonOTTL.LogContext::new("bad", scope={ "x": Integer(1L) }, resource={
    "y": Integer(2L),
  })
  let p = @MoonOTTL.compile([
    "set(resource.attributes[\"y\"],3)", "set(scope.attributes[\"x\"],4)", "set(log.body,1/0)",
  ]).unwrap()
  assert_true(p.run(ctx) is Err(_))
  assert_true(
    ctx.resource.get("y") == Some(Integer(2L)) &&
    ctx.scope.get("x") == Some(Integer(1L)),
  )
}

///|
test "outputs deep copy mutable children shared between two input layers" {
  let xs : Array[@MoonOTTL.Value] = [Integer(1L)]
  let ctx = @MoonOTTL.LogContext::new("", scope={ "k": List(xs) }, resource={
    "k": List(xs),
  })
  let r = one("set(log.body,1)").run(ctx).unwrap()
  guard r.resource.get("k") is Some(List(out)) else { fail("resource") }
  out.clear()
  assert_true(xs.length() == 1 && r.scope.get("k") == Some(List([Integer(1L)])))
}

///|
test "copying an attribute into cache snapshots the earlier value" {
  let p = @MoonOTTL.compile([
    "set(log.cache[\"prev\"],log.attributes[\"a\"])", "set(log.attributes[\"a\"][0],2)",
  ]).unwrap()
  let r = p
    .run(@MoonOTTL.LogContext::new("", attrs={ "a": List([Integer(1L)]) }))
    .unwrap()
  assert_true(
    r.cache.get("prev") == Some(List([Integer(1L)])) &&
    r.log.attrs.get("a") == Some(List([Integer(2L)])),
  )
}

///|
test "input rule array is not consulted after compilation" {
  let rules = ["set(log.body,1)"]
  let p = @MoonOTTL.compile(rules).unwrap()
  rules[0] = "set(log.body,2)"
  assert_true(p.run(sample("")).unwrap().log.body == Integer(1L))
}

///|
test "bad calendar input does not terminate JSONL collection" {
  let p = one("set(log.body,Day(Time(log.body,\"%Y-%m-%d\")))")
  let report = p.run_jsonl("\"2023-02-29\"\n\"2024-02-29\"", mode=Collect)
  assert_true(
    report.first_error == Some(1) &&
    report.rows[1].result.unwrap().log.body == Integer(29L),
  )
}
