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
  priv stmt : @syntax.Statement
}

///|
pub fn compile(rules : Array[String]) -> Result[Program, Diagnostic] {
  guard rules is [src] else {
    return Err({
      rule: 1,
      span: { line: 1, column: 1, end_line: 1, end_column: 1, },
      message: "one rule required",
    })
  }
  match @syntax.bind(src, 1) {
    Ok(stmt) => Ok({ stmt, })
    Err(d) => Err(d)
  }
}

///|
pub fn Program::run(
  self : Program,
  ctx : LogContext,
) -> Result[RunReport, Diagnostic] {
  @runtime.execute(self.stmt, ctx)
}
