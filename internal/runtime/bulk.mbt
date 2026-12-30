///|
fn bulk_pattern(
  name : String,
  args : Array[@syntax.Operand],
  ctx : Working,
) -> @model.Value raise Fault {
  guard read(args[0], ctx) is Some(Object(src)) else { raise Fault }
  let out = Map([])
  if name == "keep_matching_keys" || name == "delete_matching_keys" {
    guard @re.try_compile(text_arg(args[2], ctx)) is Ok(re) else { raise Fault }
    for k, v in src {
      if re.is_match(k) == (name == "keep_matching_keys") {
        out[k] = v
      }
    }
  } else {
    let key_mode = args[1] is Literal(Text("key"))
    let op = if name == "replace_all_matches" {
      "replace_match"
    } else {
      "replace_pattern"
    }
    for k, v in src {
      if !key_mode && !(v is Text(_)) {
        out[k] = v
        continue
      }
      let input = if key_mode { @model.Text(k) } else { v }
      let call = [@syntax.Literal(input), args[2], args[3], args[4], args[5]]
      guard patterns(op, call, ctx) is Some(Text(s)) else { raise Fault }
      if key_mode {
        out[s] = v
      } else {
        out[k] = @model.Text(s)
      }
    }
  }
  Object(out)
}
