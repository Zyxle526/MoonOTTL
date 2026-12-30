///|
#derive(FromJson)
priv struct Rejection {
  id : String
  rules : Array[String]
  reason : String
}

///|
test "reject invalid OTTL and mark valid constructs outside our subset" {
  let mut count = 0
  for line in rejection_cases.split("\n") {
    let f : Rejection = @json.from_json(@json.parse(line))
    guard @MoonOTTL.compile(f.rules) is Err(d) else { fail(f.id) }
    assert_true(d.phase == Compile && d.rule == f.rules.length(), msg=f.id)
    match f.reason {
      "Invalid" => assert_true(!d.message.is_empty(), msg=f.id)
      "ReadOnly" => assert_true(d.problem == ReadOnly, msg=f.id)
      "Unsupported" => assert_true(d.problem == Unsupported, msg=f.id)
      _ => fail("unexpected fixture classification")
    }
    count += 1
  }
  assert_true(count >= 12)
}

///|
test "distinguish unknown names from incomplete signatures" {
  for
    rule in [
      "set(target=log.body,target=log.body)", "set(log.body,target=log.body)", "set(value=\"a\",value=\"b\")",
    ] {
    guard @MoonOTTL.compile([rule]) is Err(d) else { fail(rule) }
    assert_true(d.problem == Signature)
  }
  guard @MoonOTTL.compile(["mystery(log.body)"]) is Err(d) else {
    fail("unknown")
  }
  assert_true(d.problem == UnknownFunction)
}
