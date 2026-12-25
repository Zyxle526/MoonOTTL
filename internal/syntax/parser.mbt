///|
pub(all) struct Statement {
  body : String
}

///|
fn parse(src : String, rule : Int32) -> Statement raise Invalid {
  let p = Parser::{ tokens: lex(src, rule), rule, pos: 0, }
  p.expect("set")
  p.expect("(")
  p.expect("log")
  p.expect(".")
  p.expect("body")
  p.expect(",")
  let body = p.quoted_text()
  p.expect(")")
  p.expect("")
  { body, }
}

///|
pub fn bind(src : String, rule : Int32) -> Result[Statement, @model.Diagnostic] {
  Ok(parse(src, rule)) catch {
    Invalid(d) => Err(d)
  }
}
