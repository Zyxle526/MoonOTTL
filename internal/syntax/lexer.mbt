///|
priv struct Token {
  raw : String
  quoted : String?
  span : @model.SourceSpan
}

///|
priv suberror Invalid {
  Invalid(@model.Diagnostic)
}

///|
fn reject(
  rule : Int32,
  span : @model.SourceSpan,
  message : String,
  problem~ : @model.Problem = Syntax,
) -> Invalid {
  Invalid({ rule, span, message, phase: Compile, problem, trace: [], })
}

///|
fn word(c : Char) -> Bool {
  (c >= 'A' && c <= 'Z') ||
  (c >= 'a' && c <= 'z') ||
  c == '_' ||
  (c >= '0' && c <= '9')
}

// Keep offsets in Unicode scalar values, independent of backend string encoding.

///|
fn lex(src : String, rule : Int32, depth : Int32) -> Array[Token] raise Invalid {
  let mut level = 0
  let cs = src.to_array()
  let out = []
  let mut i = 0
  let mut line = 1
  let mut base = 0
  while i < cs.length() {
    let c = cs[i]
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
      i += 1
      if c == '\n' {
        line += 1
        base = i
      }
      continue
    }
    let start = i
    let column = start - base + 1
    let point : @model.SourceSpan = {
      line,
      column,
      end_line: line,
      end_column: column + 1,
    }
    i += 1
    let mut quoted = None
    if c == '"' {
      let mut closed = false
      while i < cs.length() {
        let ch = cs[i]
        if ch == '\n' || ch == '\r' {
          break
        }
        i += 1
        if ch == '"' {
          closed = true
          break
        }
        if ch == '\\' && i < cs.length() {
          i += 1
        }
      }
      guard closed else { raise reject(rule, point, "unterminated string") }
      let raw = String::from_array(cs[start:i])
      let decoded = @json.parse(raw) catch {
        _ => raise reject(rule, point, "invalid string escape")
      }
      if decoded is String(s) {
        quoted = Some(s)
      }
    } else if (c == '=' || c == '!' || c == '<' || c == '>') &&
      cs.get(i) == Some('=') {
      i += 1
    } else if c == '0' && cs.get(i) == Some('x') {
      while i < cs.length() && word(cs[i]) {
        i += 1
      }
    } else if digit(c) || (c == '.' && i < cs.length() && digit(cs[i])) {
      while i < cs.length() && digit(cs[i]) {
        i += 1
      }
      if c == '.' || cs.get(i) == Some('.') {
        if c != '.' {
          i += 1
        }
        while i < cs.length() && digit(cs[i]) {
          i += 1
        }
        if cs.get(i) == Some('e') || cs.get(i) == Some('E') {
          i += 1
          if cs.get(i) == Some('+') || cs.get(i) == Some('-') {
            i += 1
          }
          guard i < cs.length() && digit(cs[i]) else {
            raise reject(rule, point, "invalid exponent")
          }
          while i < cs.length() && digit(cs[i]) {
            i += 1
          }
        }
      }
    } else if word(c) {
      while i < cs.length() && word(cs[i]) {
        i += 1
      }
    }
    let raw = String::from_array(cs[start:i])
    match raw {
      "(" | "[" | "{" => {
        level += 1
        if level > depth {
          raise reject(rule, point, "expression nesting limit", problem=Limit)
        }
      }
      ")" | "]" | "}" => level -= 1
      _ => ()
    }
    out.push({ raw, quoted, span: { ..point, end_column: i - base + 1, }, })
  }
  let column = i - base + 1
  out.push({
    raw: "",
    quoted: None,
    span: { line, column, end_line: line, end_column: column, },
  })
  out
}

///|
priv struct Parser {
  tokens : Array[Token]
  rule : Int32
  mut pos : Int32
  mut nesting : Int32
}

///|
fn Parser::current(self : Parser) -> Token {
  self.tokens[self.pos]
}

///|
fn Parser::expect(self : Parser, raw : String) -> Unit raise Invalid {
  guard self.current().raw == raw else {
    let token = self.current()
    let unsupported = token.raw == "[" ||
      token.raw == "." ||
      token.raw == "+" ||
      token.raw == "*" ||
      token.raw == "/"
    raise reject(
      self.rule,
      token.span,
      "unexpected token",
      problem=if unsupported { Unsupported } else { Syntax },
    )
  }
  if raw != "" {
    self.pos += 1
  }
}

///|
fn Parser::quoted_text(self : Parser) -> String raise Invalid {
  guard self.current().quoted is Some(s) else {
    raise reject(self.rule, self.current().span, "string required")
  }
  self.pos += 1
  s
}

///|
fn digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}
