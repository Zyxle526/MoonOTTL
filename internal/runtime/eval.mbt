///|
priv suberror Fault {
  Fault
}

///|
priv struct Working {
  depth : Int32
  entropy : ((Int32) -> Bytes?)?
  scope : Map[String, @model.Value]
  meta : Map[String, @model.Value]
  log : @model.LogRecord
  resource : Map[String, @model.Value]
  cache : Map[String, @model.Value]
}

///|
pub fn evaluate(
  cond : @syntax.Condition,
  ctx : @model.LogContext,
  rule : Int32,
  span : @model.SourceSpan,
  entropy : ((Int32) -> Bytes?)?,
  depth : Int32,
) -> Result[Bool, @model.Diagnostic] {
  if !within_input(ctx, depth) {
    return Err(limit_error(rule, span, Evaluate))
  }
  check_condition(
    cond,
    {
      entropy,
      depth,
      log: ctx.log,
      scope: ctx.scope,
      meta: ctx.meta,
      resource: ctx.resource,
      cache: Map([]),
    },
    rule,
    span,
  )
}

///|
fn check_condition(
  cond : @syntax.Condition,
  ctx : Working,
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
fn read(op : @syntax.Operand, ctx : Working) -> @model.Value? raise Fault {
  match op {
    Literal(v) => Some(v)
    Select(src, indices) => {
      let mut v = read(src, ctx)
      for k in indices {
        v = lookup(v, read(k, ctx))
      }
      v
    }
    Call(name, args) => invoke(name, args, ctx)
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
    Read(ScopeMap) => Some(Object(ctx.scope))
    Read(Scope(k)) => present(ctx.scope.get(k))
    Read(Clock(k, typed)) => {
      guard ctx.meta.get(k).unwrap_or(Integer(0L)) is Integer(n) else {
        raise Fault
      }
      Some(if typed { Timestamp(n) } else { Integer(n) })
    }
    Read(Id(k, view)) => {
      let b = match ctx.meta.get(k) {
        Some(Binary(b)) => b
        _ => zero_id(k)
      }
      if view {
        Some(Text(@hex.encode(b)))
      } else {
        Some(Identifier(b))
      }
    }
    Read(Metadata(k)) =>
      Some(
        ctx.meta
        .get(k)
        .unwrap_or(
          if k.has_suffix("count") ||
            k == "log.flags" ||
            k == "log.severity_number" {
            Integer(0L)
          } else {
            Text("")
          },
        ),
      )
    Read(AttrMap) => Some(Object(ctx.log.attrs))
    Read(CacheMap) => Some(Object(ctx.cache))
    Read(ResourceMap) => Some(Object(ctx.resource))
    Read(Body) => present(Some(ctx.log.body))
    ObjectLiteral(pairs) => {
      let m = Map([])
      for (key, x) in pairs {
        m[key] = read(x, ctx).unwrap_or(Empty)
      }
      Some(Object(m))
    }
    ListLiteral(xs) => Some(List(xs.map(x => read(x, ctx).unwrap_or(Empty))))
    Read(Indexed(root, indices)) => {
      let mut v = read(Read(root), ctx)
      for key in indices {
        v = lookup(v, read(key, ctx))
      }
      v
    }
    Read(Cache(key)) => present(ctx.cache.get(key))
    Read(Attr(key)) => present(ctx.log.attrs.get(key))
    Read(Resource(key)) => present(ctx.resource.get(key))
  }
}

///|
fn apply_edit(
  stmt : @syntax.Statement,
  current : Working,
) -> Result[(@model.LogRecord, @model.Status), @model.Diagnostic] {
  let log = current.log
  match check_condition(stmt.condition, current, stmt.rule, stmt.span) {
    Ok(false) => return Ok((log, Skipped))
    Err(d) => return Err(d)
    Ok(true) => ()
  }
  let result = edit(stmt, current) catch {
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
  // Inputs are checked on isolation. Deletions cannot add depth, and
  // assignment only changes one destination. Avoid scanning untouched maps.
  if result is Ok((next, Changed(path))) &&
    stmt.action is Assign(_, _, _) &&
    !within_destination(path, next, current) {
    return Err(limit_error(stmt.rule, stmt.span, Execute))
  }
  result
}

///|
fn edit(
  stmt : @syntax.Statement,
  current : Working,
) -> Result[(@model.LogRecord, @model.Status), @model.Diagnostic] raise Fault {
  let log = current.log
  match stmt.action {
    Keep(src) => {
      guard read(src, current) is Some(List(keys)) else { raise Fault }
      let keep = Map([])
      for key in keys {
        guard key is Text(k) else { raise Fault }
        keep[k] = true
      }
      let removed = log.attrs.keys().filter(k => !keep.contains(k)).to_array()
      removed.sort()
      for k in removed {
        log.attrs.remove(k)
      }
      Ok(
        (
          log,
          if removed.is_empty() {
            Unchanged
          } else if removed.length() == 1 {
            Changed(Attribute(removed[0]))
          } else {
            Changed(Attributes(removed))
          },
        ),
      )
    }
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
    Assign(target, src, span) => {
      let evaluated = read(src, current)
      if evaluated is None &&
        src is Call(name, _) &&
        name.has_prefix("replace_") {
        return Ok((log, Unchanged))
      }
      let raw = evaluated.unwrap_or(Empty)
      let resolved = resolve_target(target, current)
      let (path, v) = match resolved {
        Indexed(root, indices) =>
          (
            root,
            updated(
              read(Read(root), current).unwrap_or(Empty),
              indices,
              0,
              raw,
              current,
            ),
          )
        _ => (resolved, copy_value(raw, 0))
      }
      match path {
        Indexed(_, _) => raise Fault
        ScopeMap | AttrMap | CacheMap | ResourceMap => {
          guard v is Object(m) else { raise Fault }
          let dst = match path {
            AttrMap => log.attrs
            CacheMap => current.cache
            ScopeMap => current.scope
            _ => current.resource
          }
          let keys = []
          for k, x in dst {
            if m.get(k) != Some(x) {
              keys.push(k)
            }
          }
          for k, _ in m {
            if !dst.contains(k) {
              keys.push(k)
            }
          }
          if keys.is_empty() {
            return Ok((log, Unchanged))
          }
          dst.clear()
          for k, x in m {
            dst[k] = x
          }
          keys.sort()
          let changed : @model.ChangePath = match path {
            AttrMap =>
              if keys.length() == 1 {
                Attribute(keys[0])
              } else {
                Attributes(keys)
              }
            ScopeMap => Scope("attributes")
            ResourceMap => Resource("attributes")
            _ => Cache("*")
          }
          Ok((log, Changed(changed)))
        }
        Body =>
          Ok(
            (
              { ..log, body: v, },
              if v == log.body {
                Unchanged
              } else {
                Changed(Body)
              },
            ),
          )
        Severity => {
          guard v is Text(body) else {
            return Err({
              phase: Execute,
              problem: if v is Empty {
                MissingSource
              } else {
                TypeMismatch
              },
              rule: stmt.rule,
              span,
              message: "string required",
              trace: [],
            })
          }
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
        Cache(k) => {
          if current.cache.get(k) == Some(v) {
            return Ok((log, Unchanged))
          }
          current.cache[k] = v
          Ok((log, Changed(Cache(k))))
        }
        Attr(k) => {
          if log.attrs.get(k) == Some(v) {
            return Ok((log, Unchanged))
          }
          log.attrs[k] = v
          Ok((log, Changed(Attribute(k))))
        }
        Scope(k) => Ok((log, put(current.scope, k, v, Scope(k))))
        Resource(k) => Ok((log, put(current.resource, k, v, Resource(k))))
        Clock(k, typed) => {
          let n = match (typed, v) {
            (true, Zoned(x, _)) | (true, Timestamp(x)) | (false, Integer(x)) =>
              x
            _ => return Ok((log, Unchanged))
          }
          if current.meta.get(k).unwrap_or(Integer(0L)) == Integer(n) {
            return Ok((log, Unchanged))
          }
          if n == 0L {
            current.meta.remove(k)
          } else {
            current.meta[k] = Integer(n)
          }
          Ok((log, Changed(Metadata(k))))
        }
        Id(k, view) => {
          let b = match (v, view) {
            (Identifier(bytes), false) => bytes
            (Text(s), true) => @hex.decode(s) catch { _ => raise Fault }
            _ => raise Fault
          }
          let zero = zero_id(k)
          if b.length() != zero.length() {
            raise Fault
          }
          if current.meta.get(k).unwrap_or(Binary(zero)) == Binary(b) {
            return Ok((log, Unchanged))
          }
          if b == zero {
            current.meta.remove(k)
          } else {
            current.meta[k] = Binary(b)
          }
          Ok((log, Changed(Metadata(k))))
        }
        Metadata(k) => {
          let value : @model.Value = if k.has_suffix("count") ||
            k == "log.flags" ||
            k == "log.severity_number" {
            guard v is Integer(n) else { return Ok((log, Unchanged)) }
            if k == "log.severity_number" {
              Integer(n.to_int().to_int64())
            } else {
              Integer(n & 4294967295L)
            }
          } else {
            guard v is Text(_) else { return Ok((log, Unchanged)) }
            v
          }
          if read(Read(path), current) == Some(value) {
            return Ok((log, Unchanged))
          }
          if value == Integer(0L) || value == Text("") {
            current.meta.remove(k)
          } else {
            current.meta[k] = value
          }
          Ok((log, Changed(Metadata(k))))
        }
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
  entropy : ((Int32) -> Bytes?)?,
  depth : Int32,
) -> Result[@model.RunReport, @model.Diagnostic] {
  if depth < 64 && !within_input(ctx, depth) {
    return Err(limit_error(1, statements[0].span, Execute))
  }
  let (original, resource, scope, meta) = (
    isolate(ctx),
    isolated_map(ctx.resource),
    isolated_map(ctx.scope),
    isolated_map(ctx.meta),
  ) catch {
    Fault =>
      return Err({
        rule: 1,
        span: statements[0].span,
        phase: Execute,
        problem: Limit,
        message: "input nesting limit",
        trace: [],
      })
  }
  let mut log = original
  let trace : Array[@model.TraceStep] = []
  let cache = Map([])
  for stmt in statements {
    match
      apply_edit(stmt, { resource, scope, meta, log, cache, entropy, depth, }) {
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
  Ok({ log, trace, cache, resource, scope, meta, })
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

///|
fn put(
  m : Map[String, @model.Value],
  k : String,
  v : @model.Value,
  path : @model.ChangePath,
) -> @model.Status {
  if m.get(k) == Some(v) {
    return Unchanged
  }
  m[k] = v
  Changed(path)
}
