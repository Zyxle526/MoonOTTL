///|
fn main {
  let program = @ottl.compile(["set(log.body, \"ready\")"]).unwrap()
  let result = program.run(@ottl.LogContext::new("incoming")).unwrap()
  println(result.log.body)
}
