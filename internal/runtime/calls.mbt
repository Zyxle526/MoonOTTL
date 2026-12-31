///|
fn text_arg(op : @syntax.Operand, ctx : Working) -> String raise Fault {
  guard read(op, ctx) is Some(Text(s)) else { raise Fault }
  s
}

///|
fn invoke(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value? raise Fault {
  match name {
    "UUID" | "UUIDv7" => Some(Text(random_id(name == "UUIDv7", ctx.entropy)))
    "FNV" | "Murmur3Hash" | "Murmur3Hash128" | "XXH3" | "XXH128" =>
      Some(fingerprint(name, @utf8.encode(text_arg(args[0], ctx))))
    "MD5" | "SHA1" | "SHA256" | "SHA512" => {
      let bytes = @utf8.encode(text_arg(args[0], ctx))
      let digest = match name {
        "MD5" => @md5.sum(bytes)
        "SHA1" => @sha1.sum(bytes)
        "SHA256" => @sha256.sum256(bytes)
        _ => @sha512.sum512(bytes)
      }
      Some(Text(@hex.encode(digest)))
    }
    "UserAgent" => Some(user_agent(text_arg(args[0], ctx)))
    "Log" => {
      guard @syntax.convert("Double", read(args[0], ctx)) is Ok(Some(Real(n))) &&
        n > 0.0 else {
        raise Fault
      }
      Some(Real(@math.ln(n)))
    }
    "IsValidLuhn" => {
      guard @syntax.convert("String", read(args[0], ctx)) is Ok(Some(Text(s))) else {
        raise Fault
      }
      Some(Flag(luhn(s)))
    }
    "URL" | "IsInCIDR" | "CommunityID" =>
      Some(network(name, args, ctx) catch { _ => raise Fault })
    "InsertXML"
    | "RemoveXML"
    | "ConvertAttributesToElementsXML"
    | "ConvertTextToElementsXML"
    | "ParseXML"
    | "ParseSimplifiedXML"
    | "GetXML" => Some(xml_call(name, args, ctx) catch { _ => raise Fault })
    "ParseCSV" | "ExtractGrokPatterns" => Some(parse_fields(name, args, ctx))
    "ParseJSON" | "ParseKeyValue" => Some(parse_log(name, args, ctx))
    "Sort" | "SliceToMap" => Some(rearrange(name, args, ctx))
    "clear"
    | "limit"
    | "flatten"
    | "merge_maps"
    | "stringify_all"
    | "truncate_all" => Some(collection(name, args, ctx))
    "delete_matching_keys"
    | "keep_matching_keys"
    | "replace_all_patterns"
    | "replace_all_matches" => Some(bulk_pattern(name, args, ctx))
    "IsMatch" | "ExtractPatterns" | "replace_pattern" | "replace_match" =>
      patterns(name, args, ctx)
    "ToKeyValueString" => Some(Text(key_values(args, ctx)))
    "ConvertCase" | "ToCamelCase" | "ToSnakeCase" => {
      let mode = match name {
        "ToCamelCase" => "camel"
        "ToSnakeCase" => "snake"
        _ => text_arg(args[1], ctx)
      }
      if mode == "upper" || mode == "lower" {
        return Some(
          string_call(
            if mode == "upper" {
              "ToUpperCase"
            } else {
              "ToLowerCase"
            },
            args,
            ctx,
          ),
        )
      }
      Some(Text(case_name(text_arg(args[0], ctx), mode == "camel")))
    }
    "Index"
    | "Substring"
    | "Trim"
    | "HasPrefix"
    | "TrimPrefix"
    | "HasSuffix"
    | "TrimSuffix"
    | "ToLowerCase"
    | "ToUpperCase"
    | "Format" => Some(string_call(name, args, ctx))
    "Time"
    | "FormatTime"
    | "TruncateTime"
    | "Day"
    | "Hour"
    | "Minute"
    | "Month"
    | "Nanosecond"
    | "Second"
    | "Weekday"
    | "Year"
    | "Now" => Some(calendar(name, args, ctx))
    "Unix"
    | "UnixSeconds"
    | "UnixMilli"
    | "UnixMicro"
    | "UnixNano"
    | "Duration"
    | "Hours"
    | "Minutes"
    | "Seconds"
    | "Milliseconds"
    | "Microseconds"
    | "Nanoseconds" => Some(clock_call(name, args, ctx))
    "Base64Encode" | "Decode" => Some(Text(codec(name, args, ctx)))
    "ParseSeverity" => Some(Text(severity(args, ctx)))
    "Keys" | "Values" => {
      guard read(args[0], ctx) is Some(Object(m)) else { raise Fault }
      let items = []
      for k, v in m {
        items.push(if name == "Keys" { @model.Text(k) } else { v })
      }
      Some(List(items))
    }
    "ContainsValue" => {
      guard read(args[0], ctx) is Some(List(xs)) else { raise Fault }
      let v = read(args[1], ctx).unwrap_or(Empty)
      for x in xs {
        if x == v {
          return Some(Flag(true))
        }
        match (x, v) {
          (Integer(i), Real(f)) | (Real(f), Integer(i)) =>
            if i.to_double() == f {
              return Some(Flag(true))
            }
          _ => ()
        }
      }
      Some(Flag(false))
    }
    "append" => {
      let xs = match read(args[0], ctx) {
        None => []
        Some(List(xs)) => xs.copy()
        Some(Object(_)) => raise Fault
        Some(v) => [v]
      }
      if !(args[1] is Missing) {
        xs.push(read(args[1], ctx).unwrap_or(Empty))
      }
      if !(args[2] is Missing) {
        guard read(args[2], ctx) is Some(List(ys)) else { raise Fault }
        for y in ys {
          xs.push(y)
        }
      }
      Some(List(xs))
    }
    "delete_index" => {
      guard read(args[0], ctx) is Some(List(xs)) else { raise Fault }
      guard read(args[1], ctx) is Some(Integer(start)) else { raise Fault }
      let end = match read(args[2], ctx) {
        None => start + 1L
        Some(Integer(n)) => n
        _ => raise Fault
      }
      if start == 0L && end == xs.length().to_int64() {
        return Some(List([]))
      }
      guard start >= 0L &&
        start < xs.length().to_int64() &&
        end >= start &&
        end <= xs.length().to_int64() else {
        raise Fault
      }
      let out = []
      for i, x in xs {
        if i < start.to_int() || i >= end.to_int() {
          out.push(x)
        }
      }
      Some(List(out))
    }
    "Split" => {
      let src = text_arg(args[0], ctx)
      let sep = text_arg(args[1], ctx)
      if sep.is_empty() {
        return Some(
          List(src.iter().map(c => @model.Text(c.to_string())).to_array()),
        )
      }
      Some(List(src.split(sep).map(s => @model.Text(s.to_owned())).to_array()))
    }
    "Concat" => {
      let sep = text_arg(args[1], ctx)
      guard read(args[0], ctx) is Some(List(xs)) else { raise Fault }
      let parts = []
      for x in xs {
        if x is Empty {
          parts.push("<nil>")
          continue
        }
        guard @syntax.convert("String", Some(x)) is Ok(Some(Text(s))) else {
          raise Fault
        }
        parts.push(s)
      }
      Some(Text(parts.join(sep)))
    }
    _ => raise Fault
  }
}
