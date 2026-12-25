///|
test "compile validates the entire sequence before execution" {
  let r = @MoonOTTL.compile(["delete_key(log.attributes, \"x\")", "set("])
  guard r is Err(e) else { fail("expected failure") }
  assert_true(e.rule == 2)
}

///|
test "compiled program reuses no record state" {
  let rules = [
    "set(log.attributes[\"x\"], log.body)", "delete_key(log.attributes, \"secret\")",
  ]
  let program = @MoonOTTL.compile(rules).unwrap()
  rules.clear()
  let one = @MoonOTTL.LogContext::new("one", attrs={ "secret": Flag(true) })
  let two = @MoonOTTL.LogContext::new("two")
  let a = program.run(one).unwrap()
  let b = program.run(two).unwrap()
  assert_true(a.log.attrs.get("x") == Some(Text("one")))
  assert_true(b.log.attrs.get("x") == Some(Text("two")))
  assert_true(a.log.attrs.get("secret") == None)
  assert_true(one.log.attrs.get("secret") == Some(Flag(true)))
  b.log.attrs.clear()
  assert_true(a.log.attrs.length() == 1 && two.log.attrs.is_empty())
}
