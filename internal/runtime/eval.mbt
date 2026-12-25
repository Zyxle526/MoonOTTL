///|
pub fn execute(
  stmt : @syntax.Statement,
  ctx : @model.LogContext,
) -> @model.RunReport {
  let _ = ctx
  { log: { body: stmt.body, }, }
}
