///|
test "write escaped quotes without mutating input" {
  let program = @MoonOTTL.compile(["set(log.body, \"say \\\"hi\\\"\")"]).unwrap()
  let ctx : @MoonOTTL.LogContext = @MoonOTTL.LogContext::new("untouched")
  assert_true(program.run(ctx).unwrap().log.body == Text("say \"hi\""))
  assert_true(ctx.log.body == Text("untouched"))
}

///|
test "unterminated string points to the opening quote" {
  guard @MoonOTTL.compile(["set(log.body, \"unclosed)"]) is Err(d) else {
    fail("accepted invalid string")
  }
  assert_true(d.span.column == 15 && d.message == "unterminated string")
}

///|
test "results share no mutable child with input and excessive depth fails safely" {
  let original : Array[@MoonOTTL.Value] = [Integer(1L)]
  let ctx = @MoonOTTL.LogContext::new("test", attrs={ "x": List(original) })
  let p = @MoonOTTL.compile(["set(log.body,log.attributes[\"x\"])"]).unwrap()
  let result = p.run(ctx).unwrap()
  guard result.log.body is List(xs) else { fail("expected list") }
  xs[0] = Empty
  assert_true(original[0] == Integer(1L))
  assert_true(result.log.attrs.get("x") == Some(List(original)))
  let mut v : @MoonOTTL.Value = Empty
  for _ in 0..<66 {
    v = List([v])
  }
  guard p.run(@MoonOTTL.LogContext::new("", attrs={ "x": v })) is Err(d) else {
    fail("limit")
  }
  assert_true(d.problem == Limit)
}

///|
test "Now falls between host clock samples" {
  let p = @MoonOTTL.compile(["set(log.body,UnixMilli(Now()))"]).unwrap()
  let before = @env.now().reinterpret_as_int64()
  let result = p.run(@MoonOTTL.LogContext::new("")).unwrap()
  let after = @env.now().reinterpret_as_int64()
  guard result.log.body is Integer(t) else { fail("timestamp") }
  assert_true(t >= before && t <= after)
}

///|
test "UUID format, variant, freshness and UUIDv7 clock" {
  for (name, version) in [("UUID", '4'), ("UUIDv7", '7')] {
    let p = @MoonOTTL.compile(["set(log.body, " + name + "())"]).unwrap()
    let input = @MoonOTTL.LogContext::new("")
    assert_true(p.run(input, entropy=_ => Some(b"")) is Err(_))
    if @env.rand(16) is None {
      assert_true(p.run(input) is Err(_))
    } else {
      assert_true(p.run(input) is Ok(_))
    }
    let mut sequence = 0
    let mut previous = ""
    for _ in 0..<8 {
      let start = @env.now()
      let r = p
        .run(input, entropy=n => {
          sequence += 1
          Some(Bytes::make(n, sequence.to_byte()))
        })
        .unwrap()
      let end = @env.now()
      guard r.log.body is Text(id) else { fail("id") }
      assert_true(id.length() == 36 && id != previous)
      previous = id
      let mut stamp = 0UL
      for i, c in id {
        if i == 8 || i == 13 || i == 18 || i == 23 {
          assert_true(c == '-')
          continue
        }
        let n = match c {
          '0'..<='9' => c.to_int() - 48
          'a'..<='f' => c.to_int() - 87
          _ => fail("hex")
        }
        if i == 14 {
          assert_true(c == version)
        }
        if i == 19 {
          assert_true(n >= 8 && n <= 11)
        }
        if i < 13 {
          stamp = stamp * 16UL + n.to_uint64()
        }
      }
      if name == "UUIDv7" {
        assert_true(start <= stamp && stamp <= end)
      }
    }
  }
}
