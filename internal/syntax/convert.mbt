///|
/// Shared by literal validation and runtime getters.
pub fn convert(name : String, v : @model.Value?) -> Result[@model.Value?, Unit] {
  match (name, v) {
    ("Hex" | "SpanID" | "TraceID", Some(x)) => {
      let bytes = match x {
        Binary(b) => b
        Text(s) => @utf8.encode(s)
        Integer(i) => i.reinterpret_as_uint64().to_be_bytes()
        Real(f) => f.reinterpret_as_uint64().to_be_bytes()
        Flag(b) => if b { b"\x01" } else { b"\x00" }
        _ => return Err(())
      }
      if name == "Hex" {
        return Ok(Some(Text(@hex.encode(bytes))))
      }
      let n = if name == "SpanID" { 8 } else { 16 }
      if bytes.length() == n {
        return Ok(Some(Identifier(bytes)))
      }
      if bytes.length() != 2 * n {
        return Err(())
      }
      let b = @hex.decode(@utf8.decode(bytes)) catch { _ => return Err(()) }
      Ok(Some(Identifier(b)))
    }
    ("SpanID" | "TraceID", None) => Err(())
    ("IsMap", _) => Ok(Some(Flag(v is Some(Object(_)))))
    ("IsList", _) => Ok(Some(Flag(v is Some(List(_)))))
    ("IsEmpty", _) =>
      Ok(
        Some(
          Flag(
            match v {
              None | Some(Empty) => true
              Some(Binary(b)) => b.length() == 0
              Some(Identifier(b)) => b.iter().all(x => x == 0)
              Some(Text(x)) => x.is_empty()
              Some(Integer(x)) => x == 0L
              Some(Real(x)) => x == 0.0
              Some(Flag(x)) => !x
              Some(Object(x)) => x.is_empty()
              Some(Zoned(_, _)) | Some(Timestamp(_)) => false
              Some(Duration(x)) => x == 0L
              Some(List(x)) => x.is_empty()
            },
          ),
        ),
      )
    ("Len", _) => {
      let size = match v {
        Some(Binary(x)) => x.length()
        Some(Object(x)) => x.length()
        Some(List(x)) => x.length()
        Some(Text(x)) => @utf8.encode(x).length()
        _ => return Err(())
      }
      Ok(Some(Integer(size.to_int64())))
    }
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

///|
fn known_encoding(name : String) -> Bool {
  match name {
    "base64"
    | "base64-url"
    | "base64-raw"
    | "base64-raw-url"
    | "utf-8"
    | "UTF-8"
    | "utf8"
    | "ascii"
    | "iso-8859-1" => true
    _ => false
  }
}
