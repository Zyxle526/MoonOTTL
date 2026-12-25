///|
pub using @model {
  type Value,
  type LogRecord,
  type LogContext,
  type SourceSpan,
  type Diagnostic,
  type RunReport,
}

///|
pub struct Program {
  priv statements : Array[@syntax.Statement]
}

///|
pub fn compile(rules : Array[String]) -> Result[Program, Diagnostic] {
  guard !rules.is_empty() else {
    return Err({
      rule: 1,
      span: { line: 1, column: 1, end_line: 1, end_column: 1, },
      message: "empty rule list",
    })
  }
  let statements = []
  for i, src in rules {
    match @syntax.bind(src, i + 1) {
      Ok(stmt) => statements.push(stmt)
      Err(d) => return Err(d)
    }
  }
  Ok({ statements, })
}

///|
pub fn Program::run(
  self : Program,
  ctx : LogContext,
) -> Result[RunReport, Diagnostic] {
  @runtime.execute(self.statements, ctx)
}
