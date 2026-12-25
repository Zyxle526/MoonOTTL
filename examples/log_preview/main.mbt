///|
fn main {
  let program = @ottl.compile(["set(log.body, \"ready\")"]).unwrap()
  let result = program.run({ log: { body: "incoming", }, }).unwrap()
  println(result.log.body)
}
