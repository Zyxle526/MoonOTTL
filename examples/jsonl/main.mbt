///|
fn main {
  let p = @ottl.compile(["set(log.body, log.body[\"service\"])"]).unwrap()
  let report = p.run_jsonl(
    "{\"service\":\"cart\"}\ninvalid\n{\"service\":\"billing\"}\n",
    mode=Collect,
  )
  for row in report.rows {
    let status = match row.result {
      Ok(r) => if r.log.body is Text(s) { s } else { "missing" }
      Err(InvalidJson) => "invalid JSON"
      Err(RuleError(d)) => "failed rule \{d.rule}"
    }
    println("\{row.line} \{status}")
  }
  println("processed \{report.processed}")
}
