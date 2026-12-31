///|
pub using @model {
  type Phase,
  type Problem,
  type ChangePath,
  type Status,
  type TraceStep,
  type Value,
  type LogRecord,
  type LogContext,
  type SourceSpan,
  type Diagnostic,
  type RunReport,
}

///|
struct Program {
  statements : Array[@syntax.Statement]
}

///|
/// Compile once. Rule numbers and Unicode source coordinates start at one.
pub fn compile(
  rules : Array[String],
  max_rules~ : Int32 = 1024,
  max_chars~ : Int32 = 65536,
) -> Result[Program, Diagnostic] {
  guard !rules.is_empty() else {
    return Err({
      rule: 1,
      span: { line: 1, column: 1, end_line: 1, end_column: 1, },
      message: "empty rule list",
      phase: Compile,
      problem: Syntax,
      trace: [],
    })
  }
  let statements = []
  for i, src in rules {
    if i >= max_rules || src.char_length() > max_chars {
      return Err({
        rule: i + 1,
        span: { line: 1, column: 1, end_line: 1, end_column: 1, },
        message: "rule limit exceeded",
        phase: Compile,
        problem: Limit,
        trace: [],
      })
    }
    match @syntax.bind(src, i + 1) {
      Ok(stmt) => statements.push(stmt)
      Err(d) => return Err(d)
    }
  }
  Ok({ statements, })
}

///|
/// Evaluate on an isolated copy. Traces never include payload values.
pub fn Program::run(
  self : Program,
  ctx : LogContext,
  trace~ : Bool = false,
  entropy? : (Int32) -> Bytes?,
) -> Result[RunReport, Diagnostic] {
  @runtime.execute(self.statements, ctx, trace, entropy)
}

///|
struct Condition {
  expr : @syntax.Condition
  span : SourceSpan
}

///|
pub fn compile_condition(src : String) -> Result[Condition, Diagnostic] {
  let lines = src.split("\n").to_array()
  match @syntax.bind_condition(src) {
    Err(d) => Err(d)
    Ok(expr) =>
      Ok({
        expr,
        span: {
          line: 1,
          column: 1,
          end_line: lines.length(),
          end_column: lines[lines.length() - 1].char_length() + 1,
        },
      })
  }
}

///|
pub fn Condition::eval(
  self : Condition,
  ctx : LogContext,
  entropy? : (Int32) -> Bytes?,
) -> Result[Bool, Diagnostic] {
  @runtime.evaluate(self.expr, ctx, 1, self.span, entropy)
}
