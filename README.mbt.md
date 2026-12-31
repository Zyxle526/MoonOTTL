# MoonOTTL

Preview OTTL log rules offline. Run these examples with `moon test README.mbt.md --deny-warn`.
The local build is 0.2.0. To test the packaged module from a fresh project,
run `pwsh -File tools/verify-consumer.ps1` from the repository root. It unzips
the local archive and runs a separate app on Native and Wasm-GC.
In a package manifest use `import { "Zyxle526/MoonOTTL" @ottl, }`.
The tests here use the default package name `@MoonOTTL`.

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

MoonOTTL requires text for severity. Rule numbers start at one.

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

## Replay JSON Lines and retain the bad line number

Each JSON value becomes the log body. A blank line is invalid. A trailing
newline is allowed. Collect continues after a failure. Stop, the default,
includes the failing row in the processed count.

```mbt check
///|
test "JSON Lines with one broken row" {
  let p = @MoonOTTL.compile(["set(log.body, log.body[\"service\"])"]).unwrap()
  let input = "{\"service\":\"cart\"}\nbad\n{\"service\":\"billing\"}\n"
  let all = p.run_jsonl(input, mode=Collect)
  assert_true(all.first_error == Some(2) && all.processed == 3)
  assert_true(all.rows[1].result is Err(InvalidJson))
  assert_true(all.rows[2].result.unwrap().log.body == Text("billing"))
  assert_true(p.run_jsonl(input).processed == 2)
}
```

## Compare two alert policies

Use deterministic rules for comparisons. Clocks and UUIDs can differ
between runs even with identical inputs. A Changed status includes a path.
The comparison also detects differing writes to the same path.

```mbt check
///|
test "alert severity changed" {
  let inputs = [
    @MoonOTTL.LogContext::new("ok"),
    @MoonOTTL.LogContext::new("slow"),
  ]
  let a = @MoonOTTL.compile([
    "set(log.severity_text, \"WARN\") where log.body == \"slow\"",
  ]).unwrap()
  let b = @MoonOTTL.compile([
    "set(log.severity_text, \"ERROR\") where log.body == \"slow\"",
  ]).unwrap()
  let diff = a.first_difference(b, inputs).unwrap()
  assert_true(diff.record == 2 && diff.rule == 1)
  assert_true(diff.left == Some(Changed(Severity)) && diff.left == diff.right)
  let rows = b.run_batch(inputs, trace=true)
  assert_eq(rows.rows[1].result.unwrap().log.severity, "ERROR")
}
```

## Limit nested input before applying changes

```mbt check
///|
test "bound input depth" {
  let p = @MoonOTTL.compile(["set(log.body, 1)"], max_container_depth=1).unwrap()
  let r = p.run_jsonl("[[1]]")
  guard r.rows[0].result is Err(RuleError(d)) else { fail("depth") }
  assert_true(d.problem == Limit)
}
```

## Extract a request ID

```mbt check
///|
test "read a named capture" {
  let p = @MoonOTTL.compile([
    "set(log.body, ExtractPatterns(log.body, \"id=(?P<id>[0-9]+)\")[\"id\"])",
  ]).unwrap()
  let r = p.run(@MoonOTTL.LogContext::new("GET / id=42")).unwrap()
  assert_true(r.log.body == Text("42"))
}
```

Host requirements and errors
----------------------------

`UUID` and `UUIDv7` use the platform entropy source. Supply
`entropy~` with a secure host callback returning exactly the requested bytes
when the target lacks one, including Wasm-GC on RC3. Missing entropy is a
runtime error. Trace paths may contain sensitive key names. Handle
`Err` for untrusted rules and logs. The examples unwrap known inputs.

See the [coverage table](docs/coverage.md), [benchmarks](docs/performance.md)
and [third-party notices](THIRD_PARTY_NOTICES.md). Apache-2.0.
