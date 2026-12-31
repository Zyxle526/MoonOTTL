///|
/// chrono_tz 0.1.9 calls an aborting date constructor from strptime.
/// Check the numeric fields before giving the library untrusted input.
fn validate_wall_time(pattern : String, source : String) -> Unit raise Fault {
  let fmt = pattern.iter()
  let chars = source.to_array()
  let mut at = 0
  let mut year = 1970L
  let mut month = 1L
  let mut day = 1L
  fn digits(width : Int32) -> Int64 raise Fault {
    let mut result = 0L
    for _ in 0..<width {
      guard chars.get(at) is Some(c) && c >= '0' && c <= '9' else {
        raise Fault
      }
      result = result * 10L + (c.to_int() - 48).to_int64()
      at += 1
    }
    result
  }
  for token in fmt {
    if token != '%' {
      guard chars.get(at) == Some(token) else { raise Fault }
      at += 1
      continue
    }
    guard fmt.next() is Some(spec) else { raise Fault }
    match spec {
      'Y' => year = digits(4)
      'y' => {
        let y = digits(2)
        year = if y <= 68L { y + 2000L } else { y + 1900L }
      }
      'm' => month = digits(2)
      'd' => day = digits(2)
      'H' => if digits(2) > 23L { raise Fault }
      'M' | 'S' => if digits(2) > 59L { raise Fault }
      'Z' | 'a' | 'A' | 'b' | 'B' => {
        let start = at
        while at < chars.length() &&
              (
                (chars[at] >= 'a' && chars[at] <= 'z') ||
                (chars[at] >= 'A' && chars[at] <= 'Z')
              ) {
          at += 1
        }
        guard at > start else { raise Fault }
        if spec == 'b' || spec == 'B' {
          let name = String::from_array(chars[start:at])
          let months = [
            "January", "February", "March", "April", "May", "June", "July", "August",
            "September", "October", "November", "December",
          ]
          guard months.search_by(m => {
              if spec == 'b' {
                m[:3].to_owned() == name
              } else {
                m == name
              }
            })
            is Some(i) else {
            raise Fault
          }
          month = i.to_int64() + 1L
        }
      }
      'z' => {
        guard chars.get(at) == Some('+') || chars.get(at) == Some('-') else {
          raise Fault
        }
        at += 1
        if digits(2) > 23L {
          raise Fault
        }
        if chars.get(at) == Some(':') {
          at += 1
        }
        if digits(2) > 59L {
          raise Fault
        }
      }
      '%' => {
        guard chars.get(at) == Some('%') else { raise Fault }
        at += 1
      }
      _ => raise Fault
    }
  }
  let days = @tz.NaiveDateTime::days_in_month(year, month)
  if at != chars.length() || day < 1L || day > days {
    raise Fault
  }
}
