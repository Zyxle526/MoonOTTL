///|
test "preview" (b : @bench.T) {
  let rules = [
    "delete_key(log.attributes, \"token\")", "set(log.severity_text, \"WARN\") where log.body == \"slow\"",
  ]
  let ctx = @MoonOTTL.LogContext::new("slow", attrs={ "token": Text("demo") })
  b.bench(name="compile", fn() { b.keep(@MoonOTTL.compile(rules).unwrap()) })
  let p = @MoonOTTL.compile(rules).unwrap()
  for count in [1, 10000] {
    for trace in [false, true] {
      b.bench(name="run-\{count}-trace-\{trace}", fn() {
        for _ in 0..<count {
          b.keep(p.run(ctx, trace~).unwrap())
        }
      })
    }
  }
}
