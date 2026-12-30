///|
#derive(Eq, Debug)
pub(all) enum Value {
  Object(Map[String, Value])
  List(Array[Value])
  Empty
  Text(String)
  Integer(Int64)
  Real(Double)
  Flag(Bool)
}

///|
#derive(Eq, Debug)
pub(all) struct LogRecord {
  body : Value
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
  { log: { body: Text(body), severity, attrs, }, resource, }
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
#derive(Eq, Debug)
pub(all) enum Phase {
  Compile
  Evaluate
  Execute
}

///|
#derive(Eq, Debug)
pub(all) enum Problem {
  Syntax
  Signature
  UnknownFunction
  Unsupported
  ReadOnly
  Limit
  MissingSource
  TypeMismatch
}

///|
#derive(Eq, Debug)
pub(all) enum ChangePath {
  Body
  Severity
  Attributes(Array[String])
  Attribute(String)
  Cache(String)
}

///|
#derive(Eq, Debug)
pub(all) enum Status {
  Skipped
  Unchanged
  Changed(ChangePath)
  Failed
}

///|
#derive(Eq, Debug)
pub(all) struct TraceStep {
  rule : Int32
  span : SourceSpan
  status : Status
}

///|
#derive(Eq, Debug)
pub(all) struct Diagnostic {
  phase : Phase
  problem : Problem
  trace : Array[TraceStep]
  rule : Int32
  span : SourceSpan
  message : String
}

///|
pub(all) struct RunReport {
  cache : Map[String, Value]
  trace : Array[TraceStep]
  log : LogRecord
}
