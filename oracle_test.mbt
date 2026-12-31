///|
#derive(FromJson)
priv struct WireLog {
  body : String
  severity : String
  attrs : Map[String, String]
}

///|
#derive(FromJson)
priv struct Step {
  resource : Map[String, String]
  scope : Map[String, String]
  meta : Map[String, String]
  cache : Map[String, String]
  log : WireLog
  matched : Bool
}

///|
#derive(FromJson)
priv struct Case {
  id : String
  rules : Array[String]
  log : WireLog
  resource : Map[String, String]
  steps : Array[Step]
}

///|
fn values(src : Map[String, String]) -> Map[String, @MoonOTTL.Value] raise {
  let out : Map[String, @MoonOTTL.Value] = Map([])
  for k, v in src {
    out[k] = decode_value(v)
  }
  out
}

///|
fn decode_value(v : String) -> @MoonOTTL.Value raise {
  let (tag, s) = v.split_at(2)
  match tag {
    "m:" => Object(values(@json.from_json(@json.parse(s))))
    "l:" => {
      let xs : Array[String] = @json.from_json(@json.parse(s))
      List(xs.map(x => decode_value(x)))
    }
    "x:" => Binary(@hex.decode(s))
    "f:" => Real(@string.parse_double(s))
    "n:" => Empty
    "s:" => Text(s.to_owned())
    "i:" => Integer(@string.parse_int64(s))
    "b:" => Flag(s == "true")
    _ => fail("unknown tag")
  }
}

///|
fn WireLog::record(self : WireLog) -> @MoonOTTL.LogRecord raise {
  {
    body: decode_value(self.body),
    severity: self.severity,
    attrs: values(self.attrs),
  }
}

// Infer changed paths from the official snapshots, independently of the AST.

///|
fn expected(
  before : @MoonOTTL.LogRecord,
  after : @MoonOTTL.LogRecord,
  matched : Bool,
) -> @MoonOTTL.Status {
  if !matched {
    return Skipped
  }
  if before.body != after.body {
    return Changed(Body)
  }
  if before.severity != after.severity {
    return Changed(Severity)
  }
  let changed = []
  for k, v in after.attrs {
    if before.attrs.get(k) != Some(v) {
      changed.push(k)
    }
  }
  for k, _ in before.attrs {
    if !after.attrs.contains(k) {
      changed.push(k)
    }
  }
  changed.sort()
  if changed.length() == 0 {
    Unchanged
  } else if changed.length() == 1 {
    Changed(Attribute(changed[0]))
  } else {
    Changed(Attributes(changed))
  }
}

///|
test "replay official OTTL fixtures" {
  for line in oracle_cases.split("\n") {
    check_success_case(line)
  }
}

///|
fn check_success_case(raw : StringView) -> Unit raise {
  let f : Case = @json.from_json(@json.parse(raw))
  if failing_prefix(f) is Some(n) {
    fail("\{f.id} first mismatch at prefix \{n}")
  }
}

///|
fn check_error_case(raw : StringView) -> Unit raise {
  let f : Boundary = @json.from_json(@json.parse(raw))
  let ctx = @MoonOTTL.LogContext::new("abc")
  let result = @MoonOTTL.compile(f.rules.unwrap())
  if f.stage == Some("compile") {
    guard result is Err(d) else { fail(f.id) }
    assert_true(
      d.phase == Compile && d.rule == f.rule.unwrap() && d.trace.is_empty(),
      msg=f.id,
    )
    return
  }
  guard result is Ok(p) else { fail("unexpected rejection: " + f.id) }
  guard p.run(ctx, trace=true) is Err(d) && p.run(ctx) is Err(off) else {
    fail(f.id)
  }
  assert_true(
    d.rule == f.rule.unwrap() &&
    d.trace.length() == d.rule &&
    d.trace[d.rule - 1].status == Failed,
    msg=f.id,
  )
  assert_true(
    off.trace.is_empty() &&
    off.rule == d.rule &&
    off.phase == d.phase &&
    off.problem == d.problem,
    msg=f.id,
  )
  assert_true(
    (d.phase == Evaluate && f.stage == Some("condition")) ||
    (d.phase == Execute && f.stage == Some("editor")),
    msg=f.id,
  )
}

///|
/// Each replay starts fresh, so even non-monotonic failures shrink to the
/// shortest failing prefix without assuming the final state diverges.
fn failing_prefix(f : Case) -> Int32? raise {
  let ctx : @MoonOTTL.LogContext = {
    log: f.log.record(),
    scope: Map([]),
    meta: Map([]),
    resource: values(f.resource),
  }
  assert_true(f.rules.length() == f.steps.length())
  let mut previous : Map[String, @MoonOTTL.Value] = Map([])
  let mut res = ctx.resource
  let mut scope = ctx.scope
  let mut meta = ctx.meta
  let mut before = ctx.log
  let prefix = []
  for i, step in f.steps {
    prefix.push(f.rules[i])
    guard @MoonOTTL.compile(prefix) is Ok(program) &&
      program.run(ctx, trace=true) is Ok(traced) &&
      program.run(ctx) is Ok(result) else {
      return Some(i + 1)
    }
    if result.log != step.log.record() ||
      result.cache != values(step.cache) ||
      result.log != traced.log ||
      result.resource != traced.resource ||
      result.scope != traced.scope ||
      result.cache != traced.cache ||
      result.meta != traced.meta ||
      !result.trace.is_empty() ||
      traced.trace.length() != i + 1 {
      return Some(i + 1)
    }
    let mut status = expected(before, result.log, step.matched)
    // A whole-map operation may remove all keys. Inspect the old map too.
    if previous.keys().any(k => !result.cache.contains(k)) {
      status = Changed(Cache("*"))
    }
    if res.keys().any(k => !result.resource.contains(k)) {
      status = Changed(Resource("attributes"))
    }
    if scope.keys().any(k => !result.scope.contains(k)) {
      status = Changed(Scope("attributes"))
    }
    for k, _ in meta {
      if !result.meta.contains(k) {
        status = Changed(Metadata(k))
      }
    }
    for k, v in result.cache {
      if previous.get(k) != Some(v) {
        status = Changed(Cache(k))
      }
    }
    if result.resource != values(step.resource) ||
      result.scope != values(step.scope) ||
      result.meta != values(step.meta) {
      return Some(i + 1)
    }
    for k, v in result.resource {
      if res.get(k) != Some(v) {
        status = Changed(Resource(k))
      }
    }
    for k, v in result.scope {
      if scope.get(k) != Some(v) {
        status = Changed(Scope(k))
      }
    }
    for k, v in result.meta {
      if meta.get(k) != Some(v) {
        status = Changed(Metadata(k))
      }
    }
    res = result.resource
    scope = result.scope
    meta = result.meta
    if traced.trace[i].status != status {
      return Some(i + 1)
    }
    previous = result.cache
    before = result.log
  }
  assert_true(ctx.resource == values(f.resource) && ctx.log == f.log.record())
  None
}

///|
test "mutated typed value, cache and hit shrink to a reproducible prefix" {
  for line in oracle_cases.split("\n") {
    let f : Case = @json.from_json(@json.parse(line))
    if f.id != "seed-00" {
      continue
    }
    let first = f.steps[0]
    let second = f.steps[1]
    f.steps[0] = { ..first, cache: Map([]), }
    assert_true(failing_prefix(f) == Some(1))
    f.steps[0] = first
    f.steps[1] = { ..second, log: { ..second.log, body: "i:1", }, }
    assert_true(failing_prefix(f) == Some(2))
    let reduced : Case = {
      ..f,
      rules: f.rules[:2].to_owned(),
      steps: f.steps[:2].to_owned(),
    }
    assert_true(failing_prefix(reduced) == Some(2))
    f.steps[1] = { ..second, matched: !second.matched, }
    assert_true(failing_prefix(f) == Some(2))
    f.steps[1] = second
    assert_true(failing_prefix(f) is None)
    return
  }
  fail("missing seeded case")
}

///|
test "resource writes remain private after success and failure" {
  let ctx = @MoonOTTL.LogContext::new("x", resource={ "x": Integer(2L) })
  let rule = "set(resource.attributes[\"x\"],42)"
  let p = @MoonOTTL.compile([rule]).unwrap()
  assert_true(p.run(ctx).unwrap().resource.get("x") == Some(Integer(42L)))
  assert_true(
    @MoonOTTL.compile([rule, "set(log.body,1/0)"]).unwrap().run(ctx) is Err(_),
  )
  assert_true(ctx.resource.get("x") == Some(Integer(2L)))
}

///|
#derive(FromJson)
priv struct Boundary {
  id : String
  condition : String?
  matched : Bool?
  rules : Array[String]?
  stage : String?
  rule : Int32?
}

///|
test "compare condition snapshots directly and verify first failure stage" {
  let ctx = @MoonOTTL.LogContext::new("abc")
  let mut compared = 0
  for line in boundary_cases.split("\n") {
    let f : Boundary = @json.from_json(@json.parse(line))
    if f.condition is Some(src) {
      let p = @MoonOTTL.compile_condition(src).unwrap()
      assert_true(p.eval(ctx).unwrap() == f.matched.unwrap(), msg=f.id)
      compared += 1
    } else {
      check_error_case(line)
      compared += 1
    }
  }
  assert_true(compared >= 6)
}

///|
test "standalone predicates require booleans and respect short circuit" {
  let ctx = @MoonOTTL.LogContext::new("bad")
  for
    src in [
      "Bool(log.body)", "Int(log.body) == 1", "Int(log.attributes[\"absent\"])",
    ] {
    guard @MoonOTTL.compile_condition(src).unwrap().eval(ctx) is Err(d) else {
      fail(src)
    }
    assert_true(d.phase == Evaluate)
  }
  assert_false(
    @MoonOTTL.compile_condition("false and Bool(log.body)")
    .unwrap()
    .eval(ctx)
    .unwrap(),
  )
}

///|
test "ParseInt rejects illegal bases, empty digits and overflow during evaluation" {
  for
    expr in [
      "ParseInt(\"x\",1)", "ParseInt(\"\",10)", "ParseInt(\"9223372036854775808\",10)",
      "ParseInt(\"1_0\",10)",
    ] {
    let p = @MoonOTTL.compile(["set(log.attributes[\"x\"], " + expr + ")"]).unwrap()
    guard p.run(@MoonOTTL.LogContext::new("")) is Err(d) else { fail(expr) }
    assert_true(d.phase == Execute)
  }
}
