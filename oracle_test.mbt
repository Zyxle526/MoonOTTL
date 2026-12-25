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
    let (tag, s) = v.split_at(2)
    out[k] = match tag {
      "s:" => Text(s.to_owned())
      "i:" => Integer(@string.parse_int64(s))
      "b:" => Flag(s == "true")
      _ => fail("unknown tag")
    }
  }
  out
}

///|
fn WireLog::record(self : WireLog) -> @MoonOTTL.LogRecord raise {
  { body: self.body, severity: self.severity, attrs: values(self.attrs), }
}

///|
test "replay official OTTL fixtures" {
  for line in oracle_cases.split("\n") {
    let f : Case = @json.from_json(@json.parse(line))
    let ctx : @MoonOTTL.LogContext = {
      log: f.log.record(),
      resource: values(f.resource),
    }
    assert_true(f.rules.length() == f.steps.length())
    let prefix = []
    for i, step in f.steps {
      prefix.push(f.rules[i])
      let result = @MoonOTTL.compile(prefix).unwrap().run(ctx).unwrap()
      assert_true(result.log == step.log.record(), msg=f.id)
      assert_true(result.matched[i] == step.matched, msg=f.id)
    }
    assert_true(ctx.log == f.log.record())
  }
}

///|
test "resource fields are read-only" {
  assert_true(
    @MoonOTTL.compile(["set(resource.attributes[\"x\"], 42)"]) is Err(_),
  )
}
