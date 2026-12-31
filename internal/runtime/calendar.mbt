///|
fn calendar(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise Fault {
  if name == "Now" {
    return Timestamp(@env.now().reinterpret_as_int64() * 1000000L)
  }
  if name == "Time" {
    let src = text_arg(args[0], ctx)
    let format = text_arg(args[1], ctx)
    let zone = if args[2] is Missing { "UTC" } else { text_arg(args[2], ctx) }
    if !(args[3] is Missing) && text_arg(args[3], ctx) != "en" {
      raise Fault
    }
    guard @tz.Tz::from_str(zone) is Some(tz) else { raise Fault }
    validate_wall_time(format, src)
    guard @tz.strptime(format, src, tz) is Some(dt) else { raise Fault }
    return Zoned(dt.timestamp() * 1000000000L, zone)
  }
  let (n, zone) = match read(args[0], ctx) {
    Some(Timestamp(t)) => (t, "UTC")
    Some(Zoned(t, z)) => (t, z)
    _ => raise Fault
  }
  if name == "TruncateTime" {
    guard read(args[1], ctx) is Some(Duration(d)) else { raise Fault }
    if d <= 0L {
      return Zoned(n, zone)
    }
    // Go truncates relative to year 1. Compute the offset modulo d without overflow.
    let scale = d.reinterpret_as_uint64()
    let mut offset = 62135596800UL % scale
    for _ in 0..<9 {
      let twice = (offset + offset) % scale
      let four = (twice + twice) % scale
      offset = ((four + four) % scale + twice) % scale
    }
    let r = n % d
    let norm = if r < 0L { r + d } else { r }
    let excess = (norm.reinterpret_as_uint64() + offset) % scale
    return Zoned(n - excess.reinterpret_as_int64(), zone)
  }
  let sec = floor_div(n, 1000000000L)
  guard @tz.Tz::from_str(zone) is Some(tz) else { raise Fault }
  let dt = @tz.DateTime::make(
    sec,
    tz.offset_from_utc_date_time(@tz.NaiveDateTime::from_timestamp(sec)),
  )
  if name == "FormatTime" {
    return Text(@tz.strftime(text_arg(args[1], ctx), dt))
  }
  let t = dt.naive_local()
  Integer(
    match name {
      "Year" => t.year()
      "Month" => t.month()
      "Day" => t.day()
      "Hour" => t.hour()
      "Minute" => t.minute()
      "Second" => t.second()
      "Weekday" => t.weekday()
      "Nanosecond" => n - sec * 1000000000L
      _ => raise Fault
    },
  )
}
