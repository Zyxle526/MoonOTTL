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
  let removed = before.attrs
    .keys()
    .filter(k => !after.attrs.contains(k))
    .to_array()
  if removed.length() > 1 {
    removed.sort()
    return Changed(Attributes(removed))
  }
  for k, v in before.attrs {
    if after.attrs.get(k) != Some(v) {
      return Changed(Attribute(k))
    }
  }
  for k, _ in after.attrs {
    if before.attrs.get(k) is None {
      return Changed(Attribute(k))
    }
  }
  Unchanged
}

///|
test "replay official OTTL fixtures" {
  for line in oracle_cases.split("\n") {
    let f : Case = @json.from_json(@json.parse(line))
    let ctx : @MoonOTTL.LogContext = {
      log: f.log.record(),
      scope: Map([]),
      meta: Map([]),
      resource: values(f.resource),
    }
    assert_true(f.rules.length() == f.steps.length())
    let program = @MoonOTTL.compile(f.rules).unwrap()
    let traced = program.run(ctx, trace=true).unwrap()
    let plain = program.run(ctx).unwrap()
    assert_true(plain.log == traced.log && plain.trace.is_empty())
    assert_true(traced.trace.length() == f.steps.length())
    let mut previous : Map[String, @MoonOTTL.Value] = Map([])
    let mut res = ctx.resource
    let mut scope = ctx.scope
    let mut meta = ctx.meta
    let mut before = ctx.log
    let prefix = []
    for i, step in f.steps {
      prefix.push(f.rules[i])
      let result = @MoonOTTL.compile(prefix).unwrap().run(ctx).unwrap()
      assert_true(result.log == step.log.record(), msg=f.id)
      assert_true(result.cache == values(step.cache), msg=f.id)
      let mut status = expected(before, result.log, step.matched)
      for k, v in result.cache {
        if previous.get(k) != Some(v) {
          status = Changed(Cache(k))
        }
      }
      assert_true(
        result.resource == values(step.resource) &&
        result.scope == values(step.scope) &&
        result.meta == values(step.meta),
        msg=f.id,
      )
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
      assert_true(traced.trace[i].status == status, msg=f.id)
      previous = result.cache
      before = result.log
    }
    assert_true(
      ctx.resource == values(f.resource) &&
      res == traced.resource &&
      scope == traced.scope &&
      meta == traced.meta,
    )
    assert_true(previous == traced.cache && plain.cache == previous)
    assert_true(before == traced.log && ctx.log == f.log.record())
  }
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
    } else if f.stage == Some("compile") {
      guard @MoonOTTL.compile(f.rules.unwrap()) is Err(d) else { fail(f.id) }
      assert_true(d.phase == Compile && d.rule == f.rule.unwrap(), msg=f.id)
      compared += 1
    } else {
      let p = @MoonOTTL.compile(f.rules.unwrap()).unwrap()
      guard p.run(ctx, trace=true) is Err(d) else { fail(f.id) }
      assert_true(
        d.rule == f.rule.unwrap() &&
        d.trace.length() == d.rule &&
        d.trace[d.rule - 1].status == Failed,
        msg=f.id,
      )
      assert_true(
        (d.phase == Evaluate && f.stage == Some("condition")) ||
        (d.phase == Execute && f.stage == Some("editor")),
        msg=f.id,
      )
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
