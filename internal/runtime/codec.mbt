///|
fn zero_id(key : String) -> Bytes {
  if key == "log.span_id" {
    Bytes::make(8, 0)
  } else {
    Bytes::make(16, 0)
  }
}

///|
fn codec(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> String raise Fault {
  let enc = if args[1] is Missing { "base64" } else { text_arg(args[1], ctx) }
  let data = match read(args[0], ctx) {
    Some(Binary(b)) => b
    Some(Text(s)) => @utf8.encode(s)
    _ => raise Fault
  }
  match enc {
    "base64" | "base64-raw" | "base64-url" | "base64-raw-url" => {
      let url_safe = enc.has_suffix("url")
      let padding = !enc.contains("raw")
      if name == "Base64Encode" {
        return @base64.encode(data, url_safe~, padding~)
      }
      let s = @utf8.decode_lossy(data)
        .replace_all(old="\r", new="")
        .replace_all(old="\n", new="")
      if (padding && s.length() % 4 != 0) || (!padding && s.contains("=")) {
        raise Fault
      }
      let decoded = @base64.decode(s, url_safe~, ignore_whitespace=false) catch {
        _ => raise Fault
      }
      @utf8.decode(decoded, ignore_bom=false) catch {
        _ => raise Fault
      }
    }
    _ => {
      if name != "Decode" {
        raise Fault
      }
      match enc {
        "utf-8" | "utf8" | "UTF-8" => @utf8.decode_lossy(data)
        "ascii" | "iso-8859-1" => {
          let out = StringBuilder()
          for b in data {
            out.write_char(
              if enc == "ascii" && b.to_int() > 127 {
                '�'
              } else {
                b.to_int().unsafe_to_char()
              },
            )
          }
          out.to_string()
        }
        _ => raise Fault
      }
    }
  }
}
