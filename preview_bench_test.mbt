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

///|
test "nested preview" (b : @bench.T) {
  let p = @MoonOTTL.compile([
    "delete_key(log.attributes, \"token\")", "set(log.severity_text, \"WARN\") where log.body == \"slow\"",
  ]).unwrap()
  let children : Array[@MoonOTTL.Value] = Array::makei(16, i => {
    Object({ "index": Integer(i.to_int64()), "label": Text("checkout") })
  })
  let ctx = @MoonOTTL.LogContext::new("slow", attrs={
    "token": Text("demo"),
    "payload": Object({ "children": List(children) }),
  })
  for trace in [false, true] {
    b.bench(name="nested-1000-trace-\{trace}", fn() {
      for _ in 0..<1000 {
        b.keep(p.run(ctx, trace~).unwrap())
      }
    })
  }
}
