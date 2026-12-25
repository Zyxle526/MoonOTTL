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

// Only the private working copy is modified. Read each rule against the
// previous rule's output, including attribute deletions.

///|
pub fn execute(
  statements : Array[@syntax.Statement],
  ctx : @model.LogContext,
) -> Result[@model.RunReport, @model.Diagnostic] {
  let mut log = { ..ctx.log, attrs: ctx.log.attrs.copy(), }
  let matched = []
  for stmt in statements {
    let current = { ..ctx, log, }
    let hit = matches(stmt.condition, op => read(op, current))
    matched.push(hit)
    if !hit {
      continue
    }
    match stmt.action {
      Delete(key) => log.attrs.remove(key)
      Assign(path, src) => {
        guard read(src, current) is Some(v) else {
          return Err({
            rule: stmt.rule,
            span: stmt.span,
            message: "missing source",
          })
        }
        match path {
          Body | Severity => {
            guard v is Text(body) else {
              return Err({
                rule: stmt.rule,
                span: stmt.span,
                message: "string required",
              })
            }
            log = if path is Body {
              { ..log, body, }
            } else {
              { ..log, severity: body, }
            }
          }
          Attr(k) => log.attrs[k] = v
          Resource(_) =>
            return Err({
              rule: stmt.rule,
              span: stmt.span,
              message: "resource is read-only",
            })
        }
      }
    }
  }
  Ok({ log, matched, })
}
