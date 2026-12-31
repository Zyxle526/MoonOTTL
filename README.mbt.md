# MoonOTTL

Preview OTTL log rules offline. Run these examples with `moon test README.mbt.md --deny-warn`.
See [compatibility](docs/compatibility.md) for supported syntax and reference versions.

## Remove a credential before exporting a record

```mbt check
///|
test "clean" {
  let p = @MoonOTTL.compile(["delete_key(log.attributes, \"token\")"]).unwrap()
  let ctx = @MoonOTTL.LogContext::new("login", attrs={ "token": Text("demo") })
  let result = p.run(ctx, trace=true).unwrap()
  assert_true(result.log.attrs.is_empty())
  assert_true(result.trace[0].status == Changed(Attribute("token")))
  assert_true(ctx.log.attrs.contains("token"))
}
```

## Reuse a rule and inspect the second pass

```mbt check
///|
test "replay" {
  let p = @MoonOTTL.compile([
    "set(log.severity_text, \"WARN\") where log.body == \"slow\"",
  ]).unwrap()
  let ctx = @MoonOTTL.LogContext::new("slow")
  let first = p.run(ctx).unwrap()
  assert_eq(first.log.severity, "WARN")
  let second = p.run({ ..ctx, log: first.log, }, trace=true).unwrap()
  assert_true(second.trace[0].status == Unchanged)
}
```

## Keep the input intact after a failed write

The current scalar evaluator requires text for severity. Rule numbers start at one.

```mbt check
///|
test "failure isolation" {
  let ctx = @MoonOTTL.LogContext::new("login")
  let p = @MoonOTTL.compile([
    "set(log.attributes[\"attempt\"], 1)", "set(log.severity_text, log.attributes[\"attempt\"])",
  ]).unwrap()
  guard p.run(ctx, trace=true) is Err(d) else { fail("expected a type error") }
  assert_true(d.rule == 2 && d.trace[1].status == Failed)
  assert_true(ctx.log.attrs.is_empty())
}
```

## Evaluate a condition without an editor

```mbt check
///|
test "independent condition" {
  let check = @MoonOTTL.compile_condition(
    "Int(Coalesce([log.attributes[\"attempt\"], \"0\"])) > 2",
  ).unwrap()
  assert_false(check.eval(@MoonOTTL.LogContext::new("login")).unwrap())
  assert_true(
    check
    .eval(@MoonOTTL.LogContext::new("login", attrs={ "attempt": Text("3") }))
    .unwrap(),
  )
}
```

Assigning `nil` to an attribute preserves its key with an `Empty` value.
Use `delete_key` to remove it. Both read as `nil` in a comparison.

## Locate a failed rule

```mbt check
///|
test "failed condition" {
  let p = @MoonOTTL.compile([
    "set(log.attributes[\"total\"], 2 + 3 * 4)", "set(log.body, \"ok\") where log.attributes[\"total\"] / 0 > 2",
  ]).unwrap()
  guard p.run(@MoonOTTL.LogContext::new("slow"), trace=true) is Err(d) else {
    fail("division by zero")
  }
  assert_true(d.phase == Evaluate && d.rule == 2 && d.trace[1].status == Failed)
}
```

## Read a structured body

`LogRecord.body` now has type `Value`. Existing text inputs still use
`LogContext::new("...")`. Match the result against `Text`, `List`, `Object`
or another scalar variant.

```mbt check
///|
test "nested body" {
  let p = @MoonOTTL.compile([
    "set(log.body, {\"tags\": [\"api\", \"slow\"]})", "set(log.body, log.body[\"tags\"][1])",
  ]).unwrap()
  assert_true(
    p.run(@MoonOTTL.LogContext::new("")).unwrap().log.body == Text("slow"),
  )
}
```

Each run starts with an empty `log.cache`. The successful report exposes
the final cache for inspection. It can contain payload data. Use the trace
alone when reporting rule status without values.

## Reuse an intermediate result

```mbt check
///|
test "checkout preview" {
  let p = @MoonOTTL.compile([
    "set(log.cache[\"total\"], 2 + 3 * 4)", "set(log.body, Concat([\"checkout\", \"slow\"], \"-\")) where log.cache[\"total\"] > 10",
  ]).unwrap()
  let result = p.run(@MoonOTTL.LogContext::new("raw")).unwrap()
  assert_true(result.cache.get("total") == Some(Integer(14L)))
  assert_true(result.log.body == Text("checkout-slow"))
}
```

## Enrich an isolated resource

```mbt check
///|
test "scope to resource" {
  let ctx = @MoonOTTL.LogContext::new("order")
  let p = @MoonOTTL.compile([
    "set(scope.name, \"billing\")", "set(resource.attributes[\"service.name\"], instrumentation_scope.name)",
  ]).unwrap()
  let result = p.run(ctx).unwrap()
  assert_true(result.resource.get("service.name") == Some(Text("billing")))
  assert_true(ctx.resource.is_empty())
}
```

`scope` holds scope attributes. `meta` holds qualified fields such as
`scope.name`, `scope.version` and `resource.schema_url`.

## Map HTTP status codes

```mbt check
///|
test "grade an HTTP log" {
  let p = @MoonOTTL.compile([
    "set(log.severity_text, ParseSeverity(Int(log.body), {\"WARN\": [{\"range\": \"4xx\"}]}))",
    "set(log.severity_number, SEVERITY_NUMBER_WARN) where log.severity_text == \"WARN\"",
  ]).unwrap()
  let report = p.run(@MoonOTTL.LogContext::new("429")).unwrap()
  assert_eq(report.log.severity, "WARN")
  assert_true(report.meta.get("log.severity_number") == Some(Integer(13L)))
}
```

Use non-overlapping criteria. The upstream mapping has no guaranteed
iteration order when several levels match.

## Retain integer precision in JSON logs

```mbt check
///|
test "read JSON count" {
  let p = @MoonOTTL.compile([
    "set(log.body, ParseJSON(log.body, true)[\"count\"])",
  ]).unwrap()
  let ctx = @MoonOTTL.LogContext::new("{\"count\":9007199254740993}")
  assert_true(p.run(ctx).unwrap().log.body == Integer(9007199254740993L))
}
```
