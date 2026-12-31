///|
/// Numbering starts at one. None means a program ended before this rule.
/// Changed carries the affected path, even when both sides wrote different values there.
pub(all) struct Difference {
  record : Int32
  rule : Int32
  left : @model.Status?
  right : @model.Status?
}

///|
fn limit_error(
  rule : Int32,
  span : @model.SourceSpan,
  phase : @model.Phase,
) -> @model.Diagnostic {
  {
    rule,
    span,
    phase,
    problem: Limit,
    message: "container nesting limit",
    trace: [],
  }
}

///|
fn within(v : @model.Value, remaining : Int32) -> Bool {
  if remaining < 0 {
    return false
  }
  match v {
    Object(m) => within_map(m, remaining)
    List(xs) => xs.iter().all(x => within(x, remaining - 1))
    _ => true
  }
}

///|
fn within_map(m : Map[String, @model.Value], remaining : Int32) -> Bool {
  for _, v in m {
    if !within(v, remaining - 1) {
      return false
    }
  }
  true
}

///|
fn within_input(ctx : @model.LogContext, d : Int32) -> Bool {
  within(ctx.log.body, d) &&
  within_map(ctx.log.attrs, d) &&
  within_map(ctx.resource, d) &&
  within_map(ctx.scope, d) &&
  within_map(ctx.meta, d)
}

///|
fn within_destination(
  path : @model.ChangePath,
  log : @model.LogRecord,
  w : Working,
) -> Bool {
  match path {
    Severity | Metadata(_) => true
    Body => within(log.body, w.depth)
    Attribute(k) =>
      match log.attrs.get(k) {
        None => true
        Some(v) => within(v, w.depth - 1)
      }
    Attributes(keys) =>
      keys
      .iter()
      .all(k => {
        match log.attrs.get(k) {
          None => true
          Some(v) => within(v, w.depth - 1)
        }
      })
    Resource(_) => within_map(w.resource, w.depth)
    Scope(_) => within_map(w.scope, w.depth)
    Cache(_) => within_map(w.cache, w.depth)
  }
}

///|
fn start_side(ctx : @model.LogContext, depth : Int32) -> Working? {
  if !within_input(ctx, depth) {
    return None
  }
  Some({
    log: isolate(ctx),
    resource: isolated_map(ctx.resource),
    scope: isolated_map(ctx.scope),
    meta: isolated_map(ctx.meta),
    cache: Map([]),
    entropy: None,
    depth,
  }) catch {
    Fault => None
  }
}

///|
fn advance(
  w : Working?,
  stmt : @syntax.Statement?,
) -> (Working?, @model.Status?, (@model.Phase, @model.Problem)?) {
  guard stmt is Some(s) else { return (w, None, None) }
  guard w is Some(state) else {
    return (None, Some(Failed), Some((Execute, Limit)))
  }
  match apply_edit(s, state) {
    Err(d) => (None, Some(Failed), Some((d.phase, d.problem)))
    Ok((log, status)) => (Some({ ..state, log, }), Some(status), None)
  }
}

///|
pub fn compare(
  left : Array[@syntax.Statement],
  right : Array[@syntax.Statement],
  inputs : Array[@model.LogContext],
  ld : Int32,
  rd : Int32,
) -> Difference? {
  for n, ctx in inputs {
    let mut a = start_side(ctx, ld)
    let mut b = start_side(ctx, rd)
    for i in 0..<left.length().max(right.length()) {
      let (x, l, e) = advance(a, left.get(i))
      let (y, r, f) = advance(b, right.get(i))
      if l != r ||
        e != f ||
        (
          x is Some(u) &&
          y is Some(v) &&
          (
            u.log != v.log ||
            u.resource != v.resource ||
            u.scope != v.scope ||
            u.meta != v.meta ||
            u.cache != v.cache
          )
        ) {
        return Some({ record: n + 1, rule: i + 1, left: l, right: r, })
      }
      if e is Some(_) {
        break
      }
      a = x
      b = y
    }
  }
  None
}
