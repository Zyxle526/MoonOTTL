///|
test "batch reuses a program but isolates records and stops on the failing row" {
  let p = @MoonOTTL.compile([
    "set(log.attributes[\"n\"],1)", "set(log.body, 1 / 0) where log.body == \"bad\"",
  ]).unwrap()
  let a = @MoonOTTL.LogContext::new("ok")
  let inputs = [a, @MoonOTTL.LogContext::new("bad"), a]
  assert_true(p.run_batch([]).processed == 0)
  let stop = p.run_batch(inputs, trace=true)
  assert_true(stop.processed == 2 && stop.first_error == Some(2))
  guard stop.rows[1].result is Err(RuleError(d)) else { fail("rule error") }
  assert_true(d.rule == 2 && d.trace.length() == 2)
  let all = p.run_batch(inputs, mode=Collect)
  assert_true(
    all.processed == 3 && all.rows[2].line == 3 && all.first_error == Some(2),
  )
  guard all.rows[0].result is Ok(x) && all.rows[2].result is Ok(y) else {
    fail("rows")
  }
  x.log.attrs.clear()
  assert_true(
    y.log.attrs.get("n") == Some(Integer(1)) && a.log.attrs.is_empty(),
  )
}

///|
test "JSONL retains physical lines, structured bodies and exact integers" {
  let p = @MoonOTTL.compile(["set(log.body,log.body)"]).unwrap()
  let data = "{}\r\n\nbad\n{\"a\":1,\"a\":2}\n[9007199254740993,null]\n"
  assert_true(
    p.run_jsonl("").processed == 0 && p.run_jsonl("\n").first_error == Some(1),
  )
  assert_true(p.run_jsonl(data).processed == 2)
  let all = p.run_jsonl(data, mode=Collect)
  assert_true(all.processed == 5 && all.first_error == Some(2))
  for i in 1..<4 {
    assert_true(all.rows[i].result is Err(InvalidJson))
  }
  guard all.rows[4].result is Ok(r) else { fail("last") }
  assert_true(r.log.body == List([Integer(9007199254740993L), Empty]))
}
