///|
/// Shared by literal validation and runtime getters.
pub fn convert(name : String, v : @model.Value?) -> Result[@model.Value?, Unit] {
  match (name, v) {
    ("IsString", _) => Ok(Some(Flag(v is Some(Text(_)))))
    ("IsBool", _) => Ok(Some(Flag(v is Some(Flag(_)))))
    ("IsInt", _) => Ok(Some(Flag(v is Some(Integer(_)))))
    ("IsDouble", _) => Ok(Some(Flag(v is Some(Real(_)))))
    ("Double", Some(Integer(n))) => Ok(Some(Real(n.to_double())))
    ("Double", Some(Flag(b))) => Ok(Some(Real(if b { 1.0 } else { 0.0 })))
    ("Double", Some(Text(s))) => {
      let f = @string.parse_double(s) catch { _ => return Err(()) }
      Ok(Some(Real(f)))
    }
    ("Int", Some(Real(f))) => Ok(Some(Integer(f.to_int64())))
    ("Bool", Some(Real(f))) => Ok(Some(Flag(f != 0.0)))
    ("String", Some(Real(f))) => Ok(Some(Text(f.to_string())))
    (_, None) => Ok(None)
    ("Bool", Some(Integer(n))) => Ok(Some(Flag(n != 0L)))
    ("Bool", Some(Text(s))) =>
      match s {
        "1" | "t" | "T" | "true" | "True" | "TRUE" => Ok(Some(Flag(true)))
        "0" | "f" | "F" | "false" | "False" | "FALSE" => Ok(Some(Flag(false)))
        _ => Err(())
      }
    ("Int", Some(Flag(b))) => Ok(Some(Integer(if b { 1L } else { 0L })))
    ("Int", Some(Text(s))) => {
      if s.contains("_") {
        return Err(())
      }
      let n = @string.parse_int64(s, radix=10) catch { _ => return Err(()) }
      Ok(Some(Integer(n)))
    }
    ("String", Some(Flag(b))) => Ok(Some(Text(b.to_string())))
    ("String", Some(Integer(n))) => Ok(Some(Text(n.to_string())))
    _ => Ok(v)
  }
}
