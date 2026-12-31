///|
fn luhn(s : String) -> Bool raise Fault {
  let digits = s.replace_all(old=" ", new="").to_array()
  if digits.is_empty() {
    return false
  }
  let mut sum = 0
  for i, c in digits {
    guard c.is_ascii_digit() else { raise Fault }
    let d = c.to_int() - 48
    sum += if (digits.length() - i) % 2 == 0 {
      if d > 4 {
        2 * d - 9
      } else {
        2 * d
      }
    } else {
      d
    }
  }
  sum % 10 == 0
}

///|
priv struct AgentRule {
  os : Bool
  pattern : @re.Regex
  replacements : Array[String]
}

///|
let cached_rules : Array[AgentRule] = []

///|
fn user_agent(s : String) -> @model.Value raise Fault {
  if cached_rules.is_empty() {
    for line in ua_json.split("\n") {
      let row : Array[String] = @json.from_json(@json.parse(line)) catch {
        _ => raise Fault
      }
      let src = if row[2] == "i" { "(?i)" + row[1] } else { row[1] }
      if @re.try_compile(src) is Ok(pattern) {
        cached_rules.push({
          os: row[0] == "os",
          pattern,
          replacements: row[3:].to_owned(),
        })
      }
    }
  }
  let out : Map[String, @model.Value] = {
    "user_agent.original": Text(s),
    "user_agent.version": Text(""),
  }
  for os in [false, true] {
    let prefix = if os { "os." } else { "user_agent." }
    out[prefix + "name"] = Text("Other")
    for rule in cached_rules {
      if rule.os != os {
        continue
      }
      guard rule.pattern.find(s) is Some(m) else { continue }
      let parts = rule.replacements.map(x => expand_match(m, x))
      if parts[0].is_empty() {
        continue
      }
      out[prefix + "name"] = Text(parts[0])
      let version = parts[1:].to_owned().filter(x => !x.is_empty()).join(".")
      if !version.is_empty() {
        out[prefix + "version"] = Text(version)
      }
      break
    }
  }
  Object(out)
}
