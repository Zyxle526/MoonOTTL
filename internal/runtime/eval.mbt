///|
fn read(op : @syntax.Operand, ctx : @model.LogContext) -> @model.Value? {
  match op {
    Literal(v) => Some(v)
    Missing => None
    Read(Severity) => Some(Text(ctx.log.severity))
    Read(Body) => Some(Text(ctx.log.body))
    Read(Attr(key)) => ctx.log.attrs.get(key)
    Read(Resource(key)) => ctx.resource.get(key)
  }
}

///|
pub fn execute(
  stmt : @syntax.Statement,
  ctx : @model.LogContext,
) -> Result[@model.RunReport, @model.Diagnostic] {
  let log = { ..ctx.log, attrs: ctx.log.attrs.copy(), }
  guard matches(stmt.condition, op => read(op, ctx)) else {
    return Ok({ log, matched: false, })
  }
  guard read(stmt.value, ctx) is Some(v) else {
    return Err({ rule: stmt.rule, span: stmt.span, message: "missing source", })
  }
  match stmt.target {
    Body | Severity => {
      guard v is Text(body) else {
        return Err({
          rule: stmt.rule,
          span: stmt.span,
          message: "string required",
        })
      }
      let next = if stmt.target is Body {
        { ..log, body, }
      } else {
        { ..log, severity: body, }
      }
      Ok({ log: next, matched: true, })
    }
    Attr(k) => {
      log.attrs[k] = v
      Ok({ log, matched: true, })
    }
    Resource(_) =>
      Err({
        rule: stmt.rule,
        span: stmt.span,
        message: "resource is read-only",
      })
  }
}
