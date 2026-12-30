///|
fn read(op : @syntax.Operand, ctx : @model.LogContext) -> @model.Value? {
  match op {
    Literal(v) => Some(v)
    IsString(x) => Some(Flag(read(x, ctx) is Some(Text(_))))
    Missing => None
    Read(Severity) => Some(Text(ctx.log.severity))
    Read(Body) => Some(Text(ctx.log.body))
    Read(Attr(key)) => ctx.log.attrs.get(key)
    Read(Resource(key)) => ctx.resource.get(key)
  }
}

///|
fn apply_edit(
  stmt : @syntax.Statement,
  current : @model.LogContext,
) -> Result[(@model.LogRecord, @model.Status), @model.Diagnostic] {
  let log = current.log
  if !matches(stmt.condition, op => read(op, current)) {
    return Ok((log, Skipped))
  }
  match stmt.action {
    Delete(src) => {
      guard read(src, current) is Some(Text(key)) else {
        return Err({
          phase: Execute,
          rule: stmt.rule,
          span: stmt.span,
          problem: TypeMismatch,
          message: "string key required",
          trace: [],
        })
      }
      let removed = log.attrs.remove_and_get(key)
      Ok(
        (log, if removed is None { Unchanged } else { Changed(Attribute(key)) }),
      )
    }
    Assign(path, src, span) => {
      guard read(src, current) is Some(v) else {
        return Err({
          phase: Execute,
          problem: MissingSource,
          rule: stmt.rule,
          span,
          message: "missing source",
          trace: [],
        })
      }
      match path {
        Body | Severity => {
          guard v is Text(body) else {
            return Err({
              phase: Execute,
              problem: TypeMismatch,
              rule: stmt.rule,
              span,
              message: "string required",
              trace: [],
            })
          }
          if path is Body {
            Ok(
              (
                { ..log, body, },
                if body == log.body {
                  Unchanged
                } else {
                  Changed(Body)
                },
              ),
            )
          } else {
            Ok(
              (
                { ..log, severity: body, },
                if body == log.severity {
                  Unchanged
                } else {
                  Changed(Severity)
                },
              ),
            )
          }
        }
        Attr(k) => {
          if log.attrs.get(k) == Some(v) {
            return Ok((log, Unchanged))
          }
          log.attrs[k] = v
          Ok((log, Changed(Attribute(k))))
        }
        Resource(_) =>
          Err({
            phase: Execute,
            problem: ReadOnly,
            rule: stmt.rule,
            span,
            message: "resource is read-only",
            trace: [],
          })
      }
    }
  }
}

// Mutation is restricted to one private working copy per call.

///|
pub fn execute(
  statements : Array[@syntax.Statement],
  ctx : @model.LogContext,
  trace_enabled : Bool,
) -> Result[@model.RunReport, @model.Diagnostic] {
  let mut log = { ..ctx.log, attrs: ctx.log.attrs.copy(), }
  let trace : Array[@model.TraceStep] = []
  for stmt in statements {
    match apply_edit(stmt, { ..ctx, log, }) {
      Ok((next, status)) => {
        if trace_enabled {
          trace.push({ rule: stmt.rule, span: stmt.span, status, })
        }
        log = next
      }
      Err(d) => {
        if trace_enabled {
          trace.push({ rule: stmt.rule, span: stmt.span, status: Failed, })
        }
        return Err({ ..d, trace, })
      }
    }
  }
  Ok({ log, trace, })
}
