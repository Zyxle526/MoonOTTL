///|
#derive(Eq, Debug)
pub(all) enum Value {
  Object(Map[String, Value])
  List(Array[Value])
  Zoned(Int64, String)
  Timestamp(Int64)
  Duration(Int64)
  Binary(Bytes)
  Identifier(Bytes)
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
  scope : Map[String, Value]
  meta : Map[String, Value]
  log : LogRecord
  resource : Map[String, Value]
}

///|
pub fn LogContext::new(
  body : String,
  severity~ : String = "",
  attrs~ : Map[String, Value] = Map([]),
  scope~ : Map[String, Value] = Map([]),
  meta~ : Map[String, Value] = Map([]),
  resource~ : Map[String, Value] = Map([]),
) -> LogContext {
  { log: { body: Text(body), severity, attrs, }, scope, meta, resource, }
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
  Resource(String)
  Scope(String)
  Metadata(String)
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
  resource : Map[String, Value]
  scope : Map[String, Value]
  meta : Map[String, Value]
  cache : Map[String, Value]
  trace : Array[TraceStep]
  log : LogRecord
}

///|
/// Numbering starts at one. None means a program ended before this rule.
/// Changed carries the affected path, even when both sides wrote different values there.
pub(all) struct Difference {
  record : Int32
  rule : Int32
  left : Status?
  right : Status?
}
