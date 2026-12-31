///|
pub fn ip(s : String) -> Bytes? {
  if !s.contains(":") {
    let parts = s.split(".").to_array()
    guard parts.length() == 4 else { return None }
    let bytes = []
    for part in parts {
      if part.is_empty() ||
        part.length() > 3 ||
        (part.length() > 1 && part.has_prefix("0")) ||
        !part.iter().all(c => c.is_ascii_digit()) {
        return None
      }
      let n = @string.parse_int(part, radix=10) catch { _ => return None }
      if n > 255 {
        return None
      }
      bytes.push(n.to_byte())
    }
    return Some(Bytes::from_array(bytes))
  }
  let sides = s.split("::").to_array()
  guard sides.length() <= 2 else { return None }
  let words : Array[Byte] = []
  let mut gap = 0
  for i, side in sides {
    if i == 1 {
      gap = words.length()
    }
    if side.is_empty() {
      continue
    }
    for part in side.split(":") {
      if part.contains(".") {
        guard s.has_suffix(part) && ip(part.to_owned()) is Some(b) else {
          return None
        }
        for x in b {
          words.push(x)
        }
        continue
      }
      if part.is_empty() ||
        part.length() > 4 ||
        !part.iter().all(c => c.is_ascii_hexdigit()) {
        return None
      }
      let n = @string.parse_int(part, radix=16) catch { _ => return None }
      words.push((n >> 8).to_byte())
      words.push(n.to_byte())
    }
  }
  if sides.length() == 2 {
    if words.length() >= 16 {
      return None
    }
    while words.length() < 16 {
      words.insert(gap, 0)
    }
  }
  if words.length() != 16 {
    return None
  }
  Some(Bytes::from_array(words))
}

///|
pub fn subnet(s : String) -> (Bytes, Int32)? {
  guard s.find("/") is Some(i) && ip(s[:i].to_owned()) is Some(b) else {
    return None
  }
  let n = @string.parse_int(s[i + 1:], radix=10) catch { _ => return None }
  if n < 0 || n > b.length() * 8 {
    return None
  }
  Some((b, n))
}
