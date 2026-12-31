///|
fn copy_value(v : @model.Value, depth : Int32) -> @model.Value raise Fault {
  if depth > 64 || (depth == 64 && (v is Object(_) || v is List(_))) {
    raise Fault
  }
  match v {
    Object(m) => {
      let copy = Map([])
      for k, item in m {
        copy[k] = copy_value(item, depth + 1)
      }
      Object(copy)
    }
    List(xs) => List(xs.map(x => copy_value(x, depth + 1)))
    _ => v
  }
}

///|
fn lookup(
  value : @model.Value?,
  key : @model.Value?,
) -> @model.Value? raise Fault {
  match (value, key) {
    (Some(Object(m)), Some(Text(k))) => present(m.get(k))
    (Some(List(xs)), Some(Integer(i))) => {
      guard i >= 0L && i < xs.length().to_int64() else { raise Fault }
      present(xs.get(i.to_int()))
    }
    (None, _) => None
    _ => raise Fault
  }
}

///|
fn updated(
  value : @model.Value,
  indices : Array[@syntax.Operand],
  i : Int32,
  v : @model.Value,
  ctx : Working,
) -> @model.Value raise Fault {
  if i == indices.length() {
    return copy_value(v, i)
  }
  match (value, read(indices[i], ctx)) {
    (Object(m), Some(Text(k))) => {
      let out = m.copy()
      out[k] = updated(m.get(k).unwrap_or(Empty), indices, i + 1, v, ctx)
      Object(out)
    }
    (Empty, Some(Text(_))) => updated(Object(Map([])), indices, i, v, ctx)
    (List(xs), Some(Integer(n))) => {
      guard n >= 0L && n < xs.length().to_int64() else { raise Fault }
      let out = xs.copy()
      out[n.to_int()] = updated(xs[n.to_int()], indices, i + 1, v, ctx)
      List(out)
    }
    _ => raise Fault
  }
}

///|
fn isolate(ctx : @model.LogContext) -> @model.LogRecord raise Fault {
  let attrs = isolated_map(ctx.log.attrs)
  { ..ctx.log, attrs, body: copy_value(ctx.log.body, 0), }
}

///|
fn resolve_target(
  target : @syntax.Path,
  ctx : Working,
) -> @syntax.Path raise Fault {
  guard target is Indexed(root, indices) else { return target }
  guard root is AttrMap ||
    root is CacheMap ||
    root is ScopeMap ||
    root is ResourceMap else {
    return target
  }
  guard read(indices[0], ctx) is Some(Text(key)) else { raise Fault }
  let field : @syntax.Path = match root {
    AttrMap => Attr(key)
    ScopeMap => Scope(key)
    CacheMap => Cache(key)
    _ => Resource(key)
  }
  if indices.length() == 1 {
    field
  } else {
    Indexed(field, indices[1:].to_owned())
  }
}

///|
fn isolated_map(
  m : Map[String, @model.Value],
) -> Map[String, @model.Value] raise Fault {
  let copy = Map([])
  if !m.is_empty() {
    for k, value in m {
      copy[k] = copy_value(value, 1)
    }
  }
  copy
}
