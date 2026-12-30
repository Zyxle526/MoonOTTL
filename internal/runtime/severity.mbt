///|
fn severity(args : Array[@syntax.Operand], ctx : Working) -> String raise Fault {
  guard args[1] is ObjectLiteral(_) else { raise Fault }
  guard read(args[1], ctx) is Some(Object(mapping)) else { raise Fault }
  guard read(args[0], ctx) is Some(value) else { raise Fault }
  let mut matched = None
  for level, criteria in mapping {
    guard criteria is List(items) else { raise Fault }
    for item in items {
      guard item is Object(m) else { raise Fault }
      if m.get("equals") is Some(eq) {
        guard eq is List(names) else { raise Fault }
        for name in names {
          guard name is Text(_) else { raise Fault }
          if name == value {
            matched = Some(level)
          }
        }
      }
      if m.get("range") is Some(r) {
        let (low, high) = match r {
          Object(bounds) => {
            guard bounds.get("min") is Some(Integer(lo)) &&
              bounds.get("max") is Some(Integer(hi)) else {
              raise Fault
            }
            (lo, hi)
          }
          Text("2xx") => (200L, 299L)
          Text("3xx") => (300L, 399L)
          Text("4xx") => (400L, 499L)
          Text("5xx") => (500L, 599L)
          _ => raise Fault
        }
        if value is Integer(n) && low <= n && n <= high {
          matched = Some(level)
        }
      }
    }
  }
  guard matched is Some(level) else { raise Fault }
  level
}
