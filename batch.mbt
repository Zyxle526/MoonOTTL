///|
/// Stop includes the failing row. Collect attempts every row.
pub(all) enum ErrorMode {
  Stop
  Collect
}

///|
pub(all) enum RowError {
  InvalidJson
  RuleError(Diagnostic)
}

///|
pub(all) struct BatchRow {
  line : Int32
  result : Result[RunReport, RowError]
}

///|
pub(all) struct BatchReport {
  rows : Array[BatchRow]
  processed : Int32
  first_error : Int32?
}

///|
fn Program::replay(
  self : Program,
  inputs : Iter[LogContext?],
  mode : ErrorMode,
  trace : Bool,
  entropy : ((Int32) -> Bytes?)?,
) -> BatchReport {
  let rows = []
  let mut first_error = None
  for input in inputs {
    let line = rows.length() + 1
    let result : Result[RunReport, RowError] = match input {
      None => Err(InvalidJson)
      Some(ctx) =>
        match self.run(ctx, trace~, entropy?) {
          Ok(r) => Ok(r)
          Err(d) => Err(RuleError(d))
        }
    }
    rows.push({ line, result, })
    if result is Err(_) {
      if first_error is None {
        first_error = Some(line)
      }
      if mode is Stop {
        break
      }
    }
  }
  { rows, first_error, processed: rows.length(), }
}

///|
/// Rows are independent. Processed counts attempted rows, including failures.
pub fn Program::run_batch(
  self : Program,
  inputs : Array[LogContext],
  mode~ : ErrorMode = Stop,
  trace~ : Bool = false,
  entropy? : (Int32) -> Bytes?,
) -> BatchReport {
  self.replay(inputs.iter().map(x => Some(x)), mode, trace, entropy)
}

///|
/// One JSON value per log body. A final LF terminates the last record.
/// Blank lines and duplicate keys are errors. Positions are one-based.
pub fn Program::run_jsonl(
  self : Program,
  source : String,
  mode~ : ErrorMode = Stop,
  trace~ : Bool = false,
  entropy? : (Int32) -> Bytes?,
) -> BatchReport {
  if source.is_empty() {
    return { rows: [], processed: 0, first_error: None, }
  }
  let data = if source.has_suffix("\n") {
    source[:source.length() - 1]
  } else {
    source[:]
  }
  self.replay(data.split("\n").map(@runtime.decode_body), mode, trace, entropy)
}
