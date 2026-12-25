///|
fn read(op : @syntax.Operand, ctx : @model.LogContext) -> @model.Value? {
  match op {
    Literal(v) => Some(v)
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
  guard read(stmt.value, ctx) is Some(v) else {
    return Err({ rule: stmt.rule, span: stmt.span, message: "missing source", })
  }
  match stmt.target {
    Body => {
      guard v is Text(body) else {
        return Err({
          rule: stmt.rule,
          span: stmt.span,
          message: "string required",
        })
      }
      Ok({ log: { ..log, body, }, })
    }
    Attr(k) => {
      log.attrs[k] = v
      Ok({ log, })
    }
    Resource(_) =>
      Err({
        rule: stmt.rule,
        span: stmt.span,
        message: "resource is read-only",
      })
  }
}
