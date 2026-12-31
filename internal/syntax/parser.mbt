///|
pub(all) enum Path {
  AttrMap
  CacheMap
  ScopeMap
  Scope(String)
  Clock(String, Bool)
  Id(String, Bool)
  Metadata(String)
  ResourceMap
  Indexed(Path, Array[Operand])
  Body
  Severity
  Cache(String)
  Attr(String)
  Resource(String)
}

///|
pub(all) enum Operand {
  Call(String, Array[Operand])
  Select(Operand, Array[Operand])
  ObjectLiteral(Array[(String, Operand)])
  ListLiteral(Array[Operand])
  Literal(@model.Value)
  Read(Path)
  Missing
  Arithmetic(Operand, Array[(String, Operand)])
  ParseInteger(Operand, Operand)
  Convert(String, Operand)
  Coalesce(Array[Operand])
}

///|
pub(all) enum Operator {
  Equal
  Different
  Less
  Greater
  AtMost
  AtLeast
}

///|
pub(all) enum Condition {
  Constant(Bool)
  Predicate(Operand)
  Negate(Condition)
  All(Array[Condition])
  Any(Array[Condition])
  Compare(Operand, Operator, Operand)
}

///|
pub(all) enum Action {
  Assign(Path, Operand, @model.SourceSpan)
  Keep(Operand)
  Delete(Operand)
}

///|
pub(all) struct Statement {
  condition : Condition
  action : Action
  span : @model.SourceSpan
  rule : Int32
}

///|
fn Parser::take(self : Parser, s : String) -> Bool {
  if self.current().raw == s {
    self.pos += 1
    true
  } else {
    false
  }
}

///|
fn Parser::root_path(self : Parser, _writable : Bool) -> Path raise Invalid {
  let resource = self.take("resource")
  let scope = self.take("scope") || self.take("instrumentation_scope")
  if !scope && !resource {
    self.expect("log")
  }
  self.expect(".")
  let tok = self.current()
  if scope || resource {
    if self.take("attributes") {
      return if scope { ScopeMap } else { ResourceMap }
    }
    if self.take("schema_url") ||
      self.take("dropped_attributes_count") ||
      (scope && (self.take("name") || self.take("version"))) {
      return Metadata((if scope { "scope." } else { "resource." }) + tok.raw)
    }
  } else {
    if self.take("time") || self.take("observed_time") {
      return Clock("log." + tok.raw + "_unix_nano", true)
    }
    if self.take("time_unix_nano") || self.take("observed_time_unix_nano") {
      return Clock("log." + tok.raw, false)
    }
    if self.take("event_name") ||
      self.take("flags") ||
      self.take("severity_number") ||
      self.take("dropped_attributes_count") {
      return Metadata("log." + tok.raw)
    }
    if self.take("trace_id") || self.take("span_id") {
      let view = self.take(".")
      if view {
        self.expect("string")
      }
      return Id("log." + tok.raw, view)
    }
    if self.take("body") {
      return Body
    }
    if self.take("severity_text") {
      return Severity
    }
    if self.take("cache") {
      return CacheMap
    }
    if self.take("attributes") {
      return AttrMap
    }
  }
  raise reject(self.rule, tok.span, "unsupported path", problem=Unsupported)
}

///|
fn Parser::primary(self : Parser) -> Operand raise Invalid {
  let tok = self.current()
  if tok.raw == "[" || tok.raw == "{" {
    return self.container()
  }
  if self.take("nil") {
    return Missing
  }
  if tok.raw.has_prefix("0x") {
    self.pos += 1
    let bytes = @hex.decode(tok.raw[2:]) catch {
      _ => raise reject(self.rule, tok.span, "malformed hex")
    }
    if bytes.length() == 0 {
      raise reject(self.rule, tok.span, "empty hex")
    }
    return Literal(Binary(bytes))
  }
  match tok.raw {
    "Index"
    | "Substring"
    | "Trim"
    | "HasPrefix"
    | "TrimPrefix"
    | "HasSuffix"
    | "TrimSuffix"
    | "ToLowerCase"
    | "ToUpperCase"
    | "Format" => {
      self.pos += 1
      let (names, required) = match tok.raw {
        "Index" => (["target", "value"], 2)
        "Substring" => (["target", "start", "length", "utf8_safe"], 3)
        "Trim" => (["target", "replacement"], 1)
        "HasPrefix" | "TrimPrefix" => (["target", "prefix"], 2)
        "HasSuffix" | "TrimSuffix" => (["target", "suffix"], 2)
        "Format" => (["format", "vals"], 2)
        _ => (["target"], 1)
      }
      let args = self.arguments(names, required~)
      if tok.raw != "Index" {
        self.require_string(args[0])
      }
      if tok.raw == "Format" {
        guard args[0] is Literal(Text(_)) && args[1] is ListLiteral(_) else {
          raise reject(
            self.rule,
            tok.span,
            "literal format and list required",
            problem=Signature,
          )
        }
      } else if tok.raw == "Substring" {
        guard args[3] is Missing || args[3] is Literal(Flag(_)) else {
          raise reject(
            self.rule,
            tok.span,
            "expected boolean",
            problem=Signature,
          )
        }
      } else if args.length() == 2 &&
        tok.raw != "Index" &&
        !(args[1] is Missing) {
        self.require_string(args[1])
      }
      return Call(tok.raw, args)
    }
    "ConvertCase" | "ToCamelCase" | "ToSnakeCase" => {
      self.pos += 1
      let args = self.arguments(
        if tok.raw == "ConvertCase" {
          ["target", "to_case"]
        } else {
          ["target"]
        },
      )
      self.require_string(args[0])
      if args.length() == 2 {
        guard args[1] is Literal(Text(mode)) &&
          ["upper", "lower", "snake", "camel"].contains(mode) else {
          raise reject(self.rule, tok.span, "unknown case", problem=Signature)
        }
      }
      return Call(tok.raw, args)
    }
    "ToKeyValueString" => {
      self.pos += 1
      let args = self.arguments(
        ["target", "delimiter", "pair_delimiter", "sort_output"],
        required=1,
      )
      let d = match args[1] {
        Missing => "="
        Literal(Text(x)) => x
        _ => raise reject(self.rule, tok.span, "invalid delimiter")
      }
      let p = match args[2] {
        Missing => " "
        Literal(Text(x)) => x
        _ => raise reject(self.rule, tok.span, "invalid separator")
      }
      if d == p ||
        d.is_empty() ||
        p.is_empty() ||
        !(args[3] is Missing || args[3] is Literal(Flag(_))) {
        raise reject(self.rule, tok.span, "invalid key-value arguments")
      }
      return Call(tok.raw, args)
    }
    "IsMatch" | "ExtractPatterns" => {
      self.pos += 1
      let args = self.arguments(["target", "pattern"])
      self.pattern(args[1], false)
      return Call(tok.raw, args)
    }
    "Sort" | "SliceToMap" => {
      self.pos += 1
      let args = self.arguments(
        if tok.raw == "Sort" {
          ["target", "order"]
        } else {
          ["target", "key_path", "value_path"]
        },
        required=1,
      )
      if tok.raw == "Sort" {
        if !(args[1] is Missing ||
          args[1] is Literal(Text("asc")) ||
          args[1] is Literal(Text("desc"))) {
          raise reject(self.rule, tok.span, "unknown sort order")
        }
      } else {
        for i in 1..<3 {
          if !(args[i] is Missing) {
            self.require_list(args[i], true)
          }
        }
      }
      return Call(tok.raw, args)
    }
    "ParseJSON" | "ParseKeyValue" => {
      self.pos += 1
      let json = tok.raw == "ParseJSON"
      let args = self.arguments(
        if json {
          ["target", "parse_ints"]
        } else {
          ["target", "delimiter", "pair_delimiter"]
        },
        required=1,
      )
      self.require_string(args[0])
      if json {
        if !(args[1] is Missing || args[1] is Literal(Flag(_))) {
          raise reject(self.rule, tok.span, "expected boolean")
        }
      } else {
        let d = match args[1] {
          Missing => "="
          Literal(Text(s)) => s
          _ => raise reject(self.rule, tok.span, "expected delimiter")
        }
        let p = match args[2] {
          Missing => " "
          Literal(Text(s)) => s
          _ => raise reject(self.rule, tok.span, "expected separator")
        }
        if d == p || d.is_empty() || p.is_empty() {
          raise reject(self.rule, tok.span, "invalid separators")
        }
      }
      return Call(tok.raw, args)
    }
    "ParseCSV" | "ExtractGrokPatterns" => {
      self.pos += 1
      let csv = tok.raw == "ParseCSV"
      let args = self.arguments(
        if csv {
          ["target", "header", "delimiter", "header_delimiter", "mode"]
        } else {
          ["target", "pattern", "named_captures_only", "pattern_definitions"]
        },
        required=2,
      )
      self.require_string(args[0])
      self.require_string(args[1])
      if csv {
        for i in 2..<4 {
          if !(args[i] is Missing) {
            guard args[i] is Literal(Text(s)) && s.char_length() == 1 else {
              raise reject(self.rule, tok.span, "expected a single delimiter")
            }
          }
        }
        if !(args[4] is Missing) {
          guard args[4] is Literal(Text(x)) &&
            ["strict", "lazyQuotes", "ignoreQuotes"].contains(x) else {
            raise reject(self.rule, tok.span, "unknown CSV mode")
          }
        }
      } else if args[1] is Literal(Text(pattern)) &&
        grok(pattern, args[2], args[3]) is None {
        raise reject(self.rule, tok.span, "invalid Grok pattern")
      }
      return Call(tok.raw, args)
    }
    "ParseXML" | "ParseSimplifiedXML" | "GetXML" => {
      self.pos += 1
      let args = self.arguments(
        if tok.raw == "GetXML" {
          ["target", "x_path"]
        } else {
          ["target"]
        },
      )
      self.require_string(args[0])
      if args.length() == 2 {
        guard args[1] is Literal(Text(path)) else {
          raise reject(self.rule, tok.span, "expected XPath")
        }
        ignore(@xp.compile(path, @xp.StaticContext::new())) catch {
          _ => raise reject(self.rule, tok.span, "invalid XPath")
        }
      }
      return Call(tok.raw, args)
    }
    "InsertXML"
    | "RemoveXML"
    | "ConvertAttributesToElementsXML"
    | "ConvertTextToElementsXML" => {
      self.pos += 1
      let (names, min) = match tok.raw {
        "InsertXML" => (["target", "x_path", "sub_document"], 3)
        "RemoveXML" => (["target", "x_path"], 2)
        "ConvertTextToElementsXML" => (["target", "x_path", "element_name"], 1)
        _ => (["target", "x_path"], 1)
      }
      let args = self.arguments(names, required=min)
      self.require_string(args[0])
      if args[1] is Missing || (min == 1 && args[1] is Literal(Text(""))) {
        args[1] = Literal(
          Text(if tok.raw == "ConvertTextToElementsXML" { "/" } else { "//@*" }),
        )
      }
      guard args[1] is Literal(Text(path)) else {
        raise reject(self.rule, tok.span, "expected XPath")
      }
      ignore(@xp.compile(path, @xp.StaticContext::new())) catch {
        _ => raise reject(self.rule, tok.span, "invalid XPath")
      }
      return Call(tok.raw, args)
    }
    "URL" | "IsInCIDR" | "CommunityID" => {
      self.pos += 1
      let (names, min) = match tok.raw {
        "URL" => (["uri"], 1)
        "CommunityID" =>
          (
            [
              "source_ip", "source_port", "destination_ip", "destination_port", "protocol",
              "seed",
            ],
            4,
          )
        _ => (["target", "networks"], 2)
      }
      let args = self.arguments(names, required=min)
      self.require_string(args[0])
      if tok.raw == "IsInCIDR" {
        guard args[1] is ListLiteral(items) else {
          raise reject(self.rule, tok.span, "expected networks")
        }
        for item in items {
          if item is Literal(Text(s)) && subnet(s) is None {
            raise reject(self.rule, tok.span, "invalid network")
          }
        }
      }
      return Call(tok.raw, args)
    }
    "UserAgent" | "Log" | "IsValidLuhn" => {
      self.pos += 1
      let args = self.arguments([
        if tok.raw == "UserAgent" {
          "user_agent"
        } else {
          "target"
        },
      ])
      if tok.raw == "UserAgent" {
        self.require_string(args[0])
      }
      if tok.raw == "Log" &&
        args[0] is Literal(v) &&
        convert("Double", Some(v)) is Err(_) {
        raise reject(self.rule, tok.span, "invalid number")
      }
      return Call(tok.raw, args)
    }
    "FNV"
    | "Murmur3Hash"
    | "Murmur3Hash128"
    | "XXH3"
    | "XXH128"
    | "MD5"
    | "SHA1"
    | "SHA256"
    | "SHA512" => {
      self.pos += 1
      let arg = self.predicate_arg()
      self.require_string(arg)
      return Call(tok.raw, [arg])
    }
    "UUID" | "UUIDv7" | "Now" => {
      self.pos += 1
      self.expect("(")
      self.expect(")")
      return Call(tok.raw, [])
    }
    "Time" | "FormatTime" => {
      self.pos += 1
      let names = if tok.raw == "Time" {
        ["time", "format", "location", "locale"]
      } else {
        ["time", "format"]
      }
      let args = self.arguments(names, required=2)
      guard args[1] is Literal(Text(fmt)) && !fmt.is_empty() else {
        raise reject(self.rule, tok.span, "expected literal format")
      }
      if args.length() > 2 && !(args[2] is Missing) {
        guard args[2] is Literal(Text(zone)) &&
          @tz.Tz::from_str(zone) is Some(_) else {
          raise reject(self.rule, tok.span, "unknown timezone")
        }
      }
      return Call(tok.raw, args)
    }
    "TruncateTime" => {
      self.pos += 1
      return Call(tok.raw, self.arguments(["time", "duration"]))
    }
    "Day"
    | "Hour"
    | "Minute"
    | "Month"
    | "Nanosecond"
    | "Second"
    | "Weekday"
    | "Year" => {
      self.pos += 1
      return Call(tok.raw, self.arguments(["time"]))
    }
    "Unix" => {
      self.pos += 1
      return Call(
        tok.raw,
        self.arguments(["seconds", "nanoseconds"], required=1),
      )
    }
    "UnixSeconds" | "UnixMilli" | "UnixNano" | "UnixMicro" => {
      self.pos += 1
      return Call(tok.raw, self.arguments(["time"]))
    }
    "Duration"
    | "Microseconds"
    | "Milliseconds"
    | "Nanoseconds"
    | "Hours"
    | "Minutes"
    | "Seconds" => {
      self.pos += 1
      let args = self.arguments(["duration"])
      if tok.raw == "Duration" {
        self.require_string(args[0])
      }
      return Call(tok.raw, args)
    }
    _ => ()
  }
  if self.take("Base64Encode") {
    let args = self.arguments(["target", "variant"], required=1)
    self.require_string(args[0])
    return Call(tok.raw, args)
  }
  if self.take("Decode") {
    let args = self.arguments(["target", "encoding"])
    self.require_string(args[1])
    if args[1] is Literal(Text(enc)) && !known_encoding(enc) {
      raise reject(
        self.rule,
        tok.span,
        "unsupported encoding",
        problem=Unsupported,
      )
    }
    return Call(tok.raw, args)
  }
  if self.take("Hex") || self.take("TraceID") || self.take("SpanID") {
    let v = self.predicate_arg()
    if v is Literal(x) {
      guard convert(tok.raw, Some(x)) is Ok(_) else {
        raise reject(
          self.rule,
          tok.span,
          "invalid byte literal",
          problem=Signature,
        )
      }
    }
    return Convert(tok.raw, v)
  }
  if tok.raw.has_prefix("SEVERITY_NUMBER_") {
    let names = [
      "SEVERITY_NUMBER_UNSPECIFIED", "SEVERITY_NUMBER_TRACE", "SEVERITY_NUMBER_TRACE2",
      "SEVERITY_NUMBER_TRACE3", "SEVERITY_NUMBER_TRACE4", "SEVERITY_NUMBER_DEBUG",
      "SEVERITY_NUMBER_DEBUG2", "SEVERITY_NUMBER_DEBUG3", "SEVERITY_NUMBER_DEBUG4",
      "SEVERITY_NUMBER_INFO", "SEVERITY_NUMBER_INFO2", "SEVERITY_NUMBER_INFO3", "SEVERITY_NUMBER_INFO4",
      "SEVERITY_NUMBER_WARN", "SEVERITY_NUMBER_WARN2", "SEVERITY_NUMBER_WARN3", "SEVERITY_NUMBER_WARN4",
      "SEVERITY_NUMBER_ERROR", "SEVERITY_NUMBER_ERROR2", "SEVERITY_NUMBER_ERROR3",
      "SEVERITY_NUMBER_ERROR4", "SEVERITY_NUMBER_FATAL", "SEVERITY_NUMBER_FATAL2",
      "SEVERITY_NUMBER_FATAL3", "SEVERITY_NUMBER_FATAL4",
    ]
    guard names.search(tok.raw) is Some(n) else {
      raise reject(self.rule, tok.span, "unknown severity")
    }
    self.pos += 1
    return Literal(Integer(n.to_int64()))
  }
  if self.take("ParseSeverity") {
    return Call(tok.raw, self.arguments(["target", "mapping"]))
  }
  if self.take("Keys") || self.take("Values") {
    return Call(tok.raw, self.arguments(["target"]))
  }
  if self.take("ContainsValue") {
    return Call(tok.raw, self.arguments(["target", "item"]))
  }
  if self.take("Concat") || self.take("Split") {
    let names = if tok.raw == "Concat" {
      ["vals", "delimiter"]
    } else {
      ["target", "delimiter"]
    }
    let args = self.arguments(names)
    if tok.raw == "Concat" {
      self.require_list(args[0], false)
    } else {
      self.require_string(args[0])
    }
    self.require_string(args[1])
    return Call(tok.raw, args)
  }
  if self.take("ParseInt") {
    let args = [Missing, Missing]
    self.slots(["target", "base"], i => {
      let v = self.argument()
      if v is Missing ||
        (
          v is Literal(_) &&
          (if i == 0 {
            !(v is Literal(Text(_)))
          } else {
            !(v is Literal(Integer(_)))
          })
        ) {
        raise reject(
          self.rule,
          tok.span,
          "expected text and base",
          problem=Signature,
        )
      }
      args[i] = v
    })
    return ParseInteger(args[0], args[1])
  }
  if self.take("Coalesce") {
    let items = []
    self.slots(["values"], _ => {
      self.expect("[")
      items.push(self.argument())
      while self.take(",") {
        items.push(self.argument())
      }
      self.expect("]")
    })
    return Coalesce(items)
  }
  match tok.raw {
    "Len"
    | "IsEmpty"
    | "IsMap"
    | "IsList"
    | "Double"
    | "IsDouble"
    | "IsBool"
    | "IsInt"
    | "IsString"
    | "Bool"
    | "Int"
    | "String" => {
      self.pos += 1
      let arg = self.predicate_arg()
      if arg is Literal(_) || arg is Missing {
        let v = if arg is Literal(v) { Some(v) } else { None }
        if (tok.raw == "IsDouble" && !(v is Some(Real(_)))) ||
          (tok.raw == "IsInt" && !(v is Some(Integer(_)))) ||
          (tok.raw == "IsString" && !(v is Some(Text(_)))) ||
          (tok.raw == "IsBool" && !(v is Some(Flag(_)))) ||
          convert(tok.raw, v) is Err(_) {
          raise reject(
            self.rule,
            tok.span,
            "invalid literal",
            problem=Signature,
          )
        }
      }
      return Convert(tok.raw, arg)
    }
    _ => ()
  }
  if tok.quoted is Some(_) {
    return Literal(Text(self.quoted_text()))
  }
  if self.take("true") {
    return Literal(Flag(true))
  }
  if self.take("false") {
    return Literal(Flag(false))
  }
  if tok.raw == "log" ||
    tok.raw == "resource" ||
    tok.raw == "scope" ||
    tok.raw == "instrumentation_scope" {
    return Read(self.path(false))
  }
  if self.tokens.get(self.pos + 1) is Some(t) && t.raw == "(" {
    raise reject(
      self.rule,
      tok.span,
      "unsupported value",
      problem=classify_function(tok.raw),
    )
  }
  let raw = self.current().raw
  if raw.contains(".") && raw != "." {
    let f = @string.parse_double(raw) catch {
      _ => raise reject(self.rule, tok.span, "invalid float")
    }
    self.pos += 1
    return Literal(Real(f))
  }
  guard !raw.is_empty() && raw.iter().all(c => c >= '0' && c <= '9') else {
    raise reject(self.rule, tok.span, "expected scalar or path")
  }
  // OTTL v1.6 parses the unsigned token as a signed magnitude before negation.
  let magnitude = @string.parse_int64(raw, radix=10) catch {
    _ => raise reject(self.rule, tok.span, "integer out of range")
  }
  self.pos += 1
  Literal(Integer(magnitude))
}

///|
fn Parser::argument(self : Parser) -> Operand raise Invalid {
  self.operand()
}

///|
fn Parser::condition(self : Parser, depth : Int32) -> Condition raise Invalid {
  let first = self.conjunction(depth)
  if !self.take("or") {
    return first
  }
  let parts = [first, self.conjunction(depth)]
  while self.take("or") {
    parts.push(self.conjunction(depth))
  }
  Any(parts)
}

///|
fn Parser::conjunction(self : Parser, depth : Int32) -> Condition raise Invalid {
  let first = self.factor(depth)
  if !self.take("and") {
    return first
  }
  let parts = [first, self.factor(depth)]
  while self.take("and") {
    parts.push(self.factor(depth))
  }
  All(parts)
}

///|
fn Parser::factor(self : Parser, depth : Int32) -> Condition raise Invalid {
  guard depth < 64 else {
    raise reject(
      self.rule,
      self.current().span,
      "condition too deep",
      problem=Limit,
    )
  }
  let negated = self.take("not")
  let item = if self.current().raw == "(" &&
    self.boolean_group() &&
    self.take("(") {
    let inner = self.condition(depth + 1)
    self.expect(")")
    inner
  } else {
    self.comparison()
  }
  if negated {
    Negate(item)
  } else {
    item
  }
}

///|
fn Parser::comparison(self : Parser) -> Condition raise Invalid {
  let left = self.argument()
  let op : Operator = match self.current().raw {
    "==" => Equal
    "!=" => Different
    "<" => Less
    ">" => Greater
    "<=" => AtMost
    ">=" => AtLeast
    _ => {
      if left is Call(_, _) || left is Convert(_, _) || left is Coalesce(_) {
        return Predicate(left)
      }
      if left is Literal(Flag(b)) {
        return Constant(b)
      }
      raise reject(self.rule, self.current().span, "comparison required")
    }
  }
  self.pos += 1
  Compare(left, op, self.argument())
}

///|
fn Parser::extent(
  self : Parser,
  start : @model.SourceSpan,
) -> @model.SourceSpan {
  let last = self.tokens[self.pos - 1].span
  { ..start, end_line: last.end_line, end_column: last.end_column, }
}

///|
fn Parser::slots(
  self : Parser,
  names : Array[String],
  consume : (Int32) -> Unit raise Invalid,
  required~ : Int32 = -1,
) -> Unit raise Invalid {
  if self.nesting >= 64 {
    raise reject(
      self.rule,
      self.current().span,
      "call nesting limit",
      problem=Limit,
    )
  }
  self.nesting += 1
  self.expect("(")
  let seen = Array::make(names.length(), false)
  let mut named = false
  for i in 0..<names.length() {
    let point = self.current().span
    if required >= 0 && self.current().raw == ")" {
      break
    }
    if self.current().raw == ")" {
      raise reject(self.rule, point, "missing argument", problem=Signature)
    }
    if i > 0 {
      self.expect(",")
    }
    let mut index = i
    if self.tokens.get(self.pos + 1) is Some(t) && t.raw == "=" {
      named = true
      let name = self.current().raw
      guard names.search(name) is Some(slot) else {
        raise reject(
          self.rule,
          self.current().span,
          "unknown parameter",
          problem=Signature,
        )
      }
      index = slot
      self.pos += 2
    } else if named {
      raise reject(
        self.rule,
        self.current().span,
        "positional after named",
        problem=Signature,
      )
    }
    if seen[index] {
      raise reject(
        self.rule,
        self.current().span,
        "duplicate parameter",
        problem=Signature,
      )
    }
    seen[index] = true
    consume(index)
  }
  for i in 0..<required {
    if !seen[i] {
      raise reject(
        self.rule,
        self.current().span,
        "missing argument",
        problem=Signature,
      )
    }
  }
  if self.current().raw == "," {
    raise reject(
      self.rule,
      self.current().span,
      "extra argument",
      problem=Signature,
    )
  }
  self.expect(")")
  self.nesting -= 1
}

///|
fn Parser::predicate_arg(self : Parser) -> Operand raise Invalid {
  let mut arg = Missing
  self.slots(["target"], _ => arg = self.argument())
  arg
}

///|
fn parse(src : String, rule : Int32, depth : Int32) -> Statement raise Invalid {
  let p = Parser::{ tokens: lex(src, rule, depth), rule, pos: 0, nesting: 0, }
  let span = p.current().span
  let action : Action = if p.take("set") {
    let mut target : Path = Body
    let mut value : Operand = Missing
    let mut begin = span
    let mut source = span
    p.slots(["target", "value"], i => {
      if i == 0 {
        target = p.path(true)
      } else {
        begin = p.current().span
        value = p.operand()
        source = p.extent(begin)
      }
    })
    if target is Severity && value is Literal(v) && !(v is Text(_)) {
      raise reject(rule, begin, "string required", problem=TypeMismatch)
    }
    Assign(target, value, source)
  } else if [
      "clear", "limit", "flatten", "merge_maps", "stringify_all", "truncate_all",
    ].contains(p.current().raw) {
    p.map_editor()
  } else if p.take("append") || p.take("delete_index") {
    let name = p.tokens[p.pos - 1].raw
    let appending = name == "append"
    let names = if appending {
      ["target", "value", "values"]
    } else {
      ["target", "start_index", "end_index"]
    }
    let args : Array[Operand] = [Missing, Missing, Missing]
    let mut path : Path = Body
    let mut supplied = false
    p.slots(
      names,
      i => {
        if i == 0 {
          path = p.path(true)
          args[0] = Read(path)
        } else {
          supplied = true
          args[i] = p.argument()
          if appending && i == 2 {
            p.require_list(args[i], false)
          }
        }
      },
      required=if appending { 1 } else { 2 },
    )
    if !supplied {
      raise reject(rule, span, "missing value", problem=Signature)
    }
    Assign(path, Call(name, args), span)
  } else if p.take("delete_matching_keys") ||
    p.take("keep_matching_keys") ||
    p.take("replace_all_patterns") ||
    p.take("replace_all_matches") {
    let name = p.tokens[p.pos - 1].raw
    let glob = name == "replace_all_matches"
    let mode = name == "replace_all_patterns"
    let names = if mode {
      [
        "target", "mode", "regex_pattern", "replacement", "function", "replacement_format",
      ]
    } else if glob {
      ["target", "pattern", "replacement", "function", "replacement_format"]
    } else {
      ["target", "pattern"]
    }
    let args : Array[Operand] = Array::make(6, Missing)
    let mut target : Path = Body
    p.slots(
      names,
      i => {
        if i == 0 {
          target = p.path(true)
          args[0] = Read(target)
        } else {
          let slot = if mode { i } else { i + 1 }
          args[slot] = p.replace_arg(slot == 4)
        }
      },
      required=if mode { 4 } else if glob { 3 } else { 2 },
    )
    if mode &&
      !(args[1] is Literal(Text("key")) || args[1] is Literal(Text("value"))) {
      raise reject(rule, span, "expected key or value")
    }
    p.pattern(args[2], glob)
    Assign(target, Call(name, args), span)
  } else if p.take("replace_pattern") || p.take("replace_match") {
    let name = p.tokens[p.pos - 1].raw
    let glob = name == "replace_match"
    let mut target : Path = Body
    let args : Array[Operand] = Array::make(5, Missing)
    p.slots(
      [
        "target",
        if glob {
          "pattern"
        } else {
          "regex_pattern"
        },
        "replacement",
        "function",
        "replacement_format",
      ],
      i => {
        if i == 0 {
          target = p.path(true)
          args[0] = Read(target)
        } else {
          args[i] = p.replace_arg(i == 3)
        }
      },
      required=3,
    )
    p.pattern(args[1], glob)
    Assign(target, Call(name, args), span)
  } else if p.take("keep_keys") {
    let mut keys : Operand = Missing
    p.slots(["target", "keys"], i => {
      if i == 0 {
        p.expect("log")
        p.expect(".")
        p.expect("attributes")
      } else {
        keys = p.argument()
        p.require_list(keys, true)
      }
    })
    Keep(keys)
  } else if p.take("delete_key") {
    let mut key : Operand = Missing
    p.slots(["target", "key"], i => {
      if i == 0 {
        p.expect("log")
        p.expect(".")
        p.expect("attributes")
      } else {
        key = p.operand()
        if key is Literal(v) && !(v is Text(_)) {
          raise reject(rule, span, "string key required", problem=Signature)
        }
      }
    })
    Delete(key)
  } else {
    raise reject(
      rule,
      span,
      "unknown editor",
      problem=classify_function(p.current().raw),
    )
  }
  let condition = if p.take("where") { p.condition(0) } else { Constant(true) }
  p.expect("")
  { condition, action, span: p.extent(span), rule, }
}

///|
pub fn bind(
  src : String,
  rule : Int32,
  depth : Int32,
) -> Result[Statement, @model.Diagnostic] {
  Ok(parse(src, rule, depth)) catch {
    Invalid(d) => Err(d)
  }
}

///|
// Registered names remain distinguishable from typos during incremental support.
fn classify_function(name : String) -> @model.Problem {
  match name {
    "Base64Encode"
    | "Bool"
    | "Coalesce"
    | "CommunityID"
    | "Concat"
    | "ContainsValue"
    | "ConvertAttributesToElementsXML"
    | "ConvertCase"
    | "ConvertTextToElementsXML"
    | "Day"
    | "Decode"
    | "Double"
    | "Duration"
    | "ExtractGrokPatterns"
    | "ExtractPatterns"
    | "FNV"
    | "Format"
    | "FormatTime"
    | "GetXML"
    | "HasPrefix"
    | "HasSuffix"
    | "Hex"
    | "Hour"
    | "Hours"
    | "Index"
    | "InsertXML"
    | "Int"
    | "IsBool"
    | "IsDouble"
    | "IsEmpty"
    | "IsInCIDR"
    | "IsInt"
    | "IsList"
    | "IsMap"
    | "IsMatch"
    | "IsString"
    | "IsValidLuhn"
    | "Keys"
    | "Len"
    | "Log"
    | "MD5"
    | "Microseconds"
    | "Milliseconds"
    | "Minute"
    | "Minutes"
    | "Month"
    | "Murmur3Hash"
    | "Murmur3Hash128"
    | "Nanosecond"
    | "Nanoseconds"
    | "Now"
    | "ParseCSV"
    | "ParseInt"
    | "ParseJSON"
    | "ParseKeyValue"
    | "ParseSeverity"
    | "ParseSimplifiedXML"
    | "ParseXML"
    | "RemoveXML"
    | "SHA1"
    | "SHA256"
    | "SHA512"
    | "Second"
    | "Seconds"
    | "SliceToMap"
    | "Sort"
    | "SpanID"
    | "Split"
    | "String"
    | "Substring"
    | "Time"
    | "ToCamelCase"
    | "ToKeyValueString"
    | "ToLowerCase"
    | "ToSnakeCase"
    | "ToUpperCase"
    | "TraceID"
    | "Trim"
    | "TrimPrefix"
    | "TrimSuffix"
    | "TruncateTime"
    | "URL"
    | "UUID"
    | "UUIDv7"
    | "Unix"
    | "UnixMicro"
    | "UnixMilli"
    | "UnixNano"
    | "UnixSeconds"
    | "UserAgent"
    | "Values"
    | "Weekday"
    | "XXH128"
    | "XXH3"
    | "Year"
    | "append"
    | "clear"
    | "delete_index"
    | "delete_key"
    | "delete_matching_keys"
    | "flatten"
    | "keep_keys"
    | "keep_matching_keys"
    | "limit"
    | "merge_maps"
    | "replace_all_matches"
    | "replace_all_patterns"
    | "replace_match"
    | "replace_pattern"
    | "set"
    | "stringify_all"
    | "truncate_all" => Unsupported
    _ => UnknownFunction
  }
}

///|
pub fn bind_condition(
  src : String,
  depth : Int32,
) -> Result[Condition, @model.Diagnostic] {
  try {
    let p = Parser::{ tokens: lex(src, 1, depth), rule: 1, pos: 0, nesting: 0, }
    let c = p.condition(0)
    p.expect("")
    Ok(c)
  } catch {
    Invalid(d) => Err(d)
  }
}
