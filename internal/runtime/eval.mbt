///|
priv suberror Fault {
  Fault
}

///|
pub fn evaluate(
  cond : @syntax.Condition,
  ctx : @model.LogContext,
  rule : Int32,
  span : @model.SourceSpan,
) -> Result[Bool, @model.Diagnostic] {
  Ok(matches(cond, op => read(op, ctx))) catch {
    Fault =>
      Err({
        rule,
        span,
        phase: Evaluate,
        problem: TypeMismatch,
        message: "condition evaluation failed",
        trace: [],
      })
  }
}

///|
fn read(
  op : @syntax.Operand,
  ctx : @model.LogContext,
) -> @model.Value? raise Fault {
  match op {
    Literal(v) => Some(v)
    Arithmetic(first, rest) => {
      guard read(first, ctx) is Some(v) else { raise Fault }
      let mut value = v
      for (op, right) in rest {
        guard read(right, ctx) is Some(b) else { raise Fault }
        value = calculate(value, b, op)
      }
      Some(value)
    }
    Convert(name, x) =>
      match @syntax.convert(name, read(x, ctx)) {
        Ok(v) => v
        Err(_) => raise Fault
      }
    ParseInteger(src, base) => {
      guard read(src, ctx) is Some(Text(s)) else { raise Fault }
      guard read(base, ctx) is Some(Integer(n)) &&
        n >= 0L &&
        n <= 36L &&
        n != 1L else {
        raise Fault
      }
      Some(Integer(parse_base(s, n.to_int())))
    }
    Coalesce(args) => {
      for arg in args {
        if read(arg, ctx) is Some(v) {
          return Some(v)
        }
      }
      None
    }
    Missing => None
    Read(Severity) => Some(Text(ctx.log.severity))
    Read(Body) => Some(Text(ctx.log.body))
    Read(Attr(key)) => present(ctx.log.attrs.get(key))
    Read(Resource(key)) => present(ctx.resource.get(key))
  }
}

///|
fn apply_edit(
  stmt : @syntax.Statement,
  current : @model.LogContext,
) -> Result[(@model.LogRecord, @model.Status), @model.Diagnostic] {
  let log = current.log
  match evaluate(stmt.condition, current, stmt.rule, stmt.span) {
    Ok(false) => return Ok((log, Skipped))
    Err(d) => return Err(d)
    Ok(true) => ()
  }
  edit(stmt, current) catch {
    Fault =>
      Err({
        rule: stmt.rule,
        span: stmt.span,
        phase: Execute,
        problem: TypeMismatch,
        message: "editor evaluation failed",
        trace: [],
      })
  }
}

///|
fn edit(
  stmt : @syntax.Statement,
  current : @model.LogContext,
) -> Result[(@model.LogRecord, @model.Status), @model.Diagnostic] raise Fault {
  let log = current.log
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
        if path is Attr(k) {
          if log.attrs.get(k) == Some(Empty) {
            return Ok((log, Unchanged))
          }
          log.attrs[k] = Empty
          return Ok((log, Changed(Attribute(k))))
        }
        if path is Body {
          return Ok(
            (
              { ..log, body: "", },
              if log.body == "" {
                Unchanged
              } else {
                Changed(Body)
              },
            ),
          )
        }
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

///|
fn present(value : @model.Value?) -> @model.Value? {
  if value is Some(Empty) {
    None
  } else {
    value
  }
}

///|
fn parse_base(s : String, base : Int32) -> Int64 raise Fault {
  let neg = s.has_prefix("-")
  let mut digits = if neg || s.has_prefix("+") { s[1:].to_owned() } else { s }
  let mut radix = base
  let mut prefix = false
  if base == 0 {
    radix = 10
    if digits.has_prefix("0") {
      radix = 8
      for
        (tag, n) in [
          ("0x", 16),
          ("0X", 16),
          ("0b", 2),
          ("0B", 2),
          ("0o", 8),
          ("0O", 8),
        ] {
        if digits.has_prefix(tag) {
          prefix = true
          radix = n
          digits = digits[2:].to_owned()
          break
        }
      }
    }
  }
  if digits.is_empty() || digits.contains("-") || digits.contains("+") {
    raise Fault
  }
  if digits.contains("_") {
    if base != 0 ||
      (!prefix && digits.has_prefix("_")) ||
      digits.has_suffix("_") ||
      digits.contains("__") {
      raise Fault
    }
    digits = digits.replace_all(old="_", new="")
  }
  @string.parse_int64(if neg { "-" + digits } else { digits }, radix~) catch {
    _ => raise Fault
  }
}
