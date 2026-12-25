///|
#derive(Eq, Debug)
pub(all) struct LogRecord {
  body : String
}

///|
pub(all) struct LogContext {
  log : LogRecord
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
  log : LogRecord
}
