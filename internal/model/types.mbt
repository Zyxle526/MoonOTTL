///|
#derive(Eq, Debug)
pub(all) enum Value {
  Text(String)
  Integer(Int64)
  Flag(Bool)
}

///|
#derive(Eq, Debug)
pub(all) struct LogRecord {
  body : String
  severity : String
  attrs : Map[String, Value]
}

///|
pub(all) struct LogContext {
  log : LogRecord
  resource : Map[String, Value]
}

///|
pub fn LogContext::new(
  body : String,
  severity~ : String = "",
  attrs~ : Map[String, Value] = Map([]),
  resource~ : Map[String, Value] = Map([]),
) -> LogContext {
  { log: { body, severity, attrs, }, resource, }
}

///|
#derive(Eq, Debug)
pub(all) struct SourceSpan {
  line : Int32
  column : Int32
  end_line : Int32
  end_column : Int32
}

///|
#derive(Debug)
pub(all) struct Diagnostic {
  rule : Int32
  span : SourceSpan
  message : String
}

///|
pub(all) struct RunReport {
  matched : Array[Bool]
  log : LogRecord
}
