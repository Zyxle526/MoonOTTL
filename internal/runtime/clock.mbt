///|
fn floor_div(x : Int64, scale : Int64) -> Int64 {
  x / scale - (if x % scale < 0L { 1L } else { 0L })
}

///|
fn clock_call(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise Fault {
  let x = match read(args[0], ctx) {
    Some(Zoned(n, _)) => Some(@model.Timestamp(n))
    v => v
  }
  match (name, x) {
    ("Unix", Some(Integer(sec))) => {
      let n = match read(args[1], ctx) {
        None => 0L
        Some(Integer(v)) => v
        _ => raise Fault
      }
      Timestamp(sec * 1000000000L + n)
    }
    ("UnixSeconds", Some(Timestamp(n))) => Integer(floor_div(n, 1000000000L))
    ("UnixMilli", Some(Timestamp(n))) => Integer(floor_div(n, 1000000L))
    ("UnixMicro", Some(Timestamp(n))) => Integer(floor_div(n, 1000L))
    ("UnixNano", Some(Timestamp(n))) => Integer(n)
    ("Duration", Some(Text(s))) => Duration(parse_duration(s))
    ("Nanoseconds", Some(Duration(n))) => Integer(n)
    ("Microseconds", Some(Duration(n))) => Integer(n / 1000L)
    ("Milliseconds", Some(Duration(n))) => Integer(n / 1000000L)
    ("Hours" | "Minutes" | "Seconds", Some(Duration(n))) => {
      let scale = match name {
        "Hours" => 3600000000000L
        "Minutes" => 60000000000L
        _ => 1000000000L
      }
      Real(
        (n / scale).to_double() + (n % scale).to_double() / scale.to_double(),
      )
    }
    _ => raise Fault
  }
}

///|
fn parse_duration(s : String) -> Int64 raise Fault {
  if s == "0" || s == "-0" || s == "+0" {
    return 0L
  }
  let cs = s.to_array()
  let negative = s.has_prefix("-")
  let mut i = if negative || s.has_prefix("+") { 1 } else { 0 }
  if i == cs.length() {
    raise Fault
  }
  let mut total = 0UL
  let limit = if negative {
    9223372036854775808UL
  } else {
    9223372036854775807UL
  }
  while i < cs.length() {
    let start = i
    let mut n = 0UL
    while i < cs.length() && cs[i] >= '0' && cs[i] <= '9' {
      if n > 922337203685477580UL {
        raise Fault
      }
      n = n * 10UL + (cs[i].to_int() - 48).to_uint64()
      i += 1
    }
    let mut fraction = 0.0
    if cs.get(i) == Some('.') {
      i += 1
      let begin = i
      while i < cs.length() && cs[i] >= '0' && cs[i] <= '9' {
        i += 1
      }
      if i == start + 1 {
        raise Fault
      }
      if i > begin {
        fraction = @string.parse_double("0." + String::from_array(cs[begin:i])) catch {
          _ => raise Fault
        }
      }
    } else if i == start {
      raise Fault
    }
    guard cs.get(i) is Some(unit) else { raise Fault }
    i += 1
    let scale = match unit {
      'h' => 3600000000000UL
      's' => 1000000000UL
      'm' =>
        if cs.get(i) == Some('s') {
          i += 1
          1000000UL
        } else {
          60000000000UL
        }
      'n' | 'u' | 'µ' | 'μ' => {
        guard cs.get(i) == Some('s') else { raise Fault }
        i += 1
        if unit == 'n' {
          1UL
        } else {
          1000UL
        }
      }
      _ => raise Fault
    }
    if n > (limit - total) / scale {
      raise Fault
    }
    total += n * scale
    let part = (fraction * scale.to_double()).to_uint64()
    if part > limit - total {
      raise Fault
    }
    total += part
  }
  if negative {
    -total.reinterpret_as_int64()
  } else {
    total.reinterpret_as_int64()
  }
}
