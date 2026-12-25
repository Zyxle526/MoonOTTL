///|
fn preview(
  label : String,
  program : @ottl.Program,
  ctx : @ottl.LogContext,
) -> @ottl.LogContext {
  let result = program.run(ctx, trace=true).unwrap()
  let log = result.log
  let service = match log.attrs.get("service") {
    Some(Text(s)) => s
    _ => "-"
  }
  let auth = if log.attrs.get("authorization") is None {
    "absent"
  } else {
    "present"
  }
  let states = result.trace.map(step => {
    match step.status {
      Changed(_) => "changed"
      Unchanged => "unchanged"
      Skipped => "skipped"
      Failed => "failed"
    }
  })
  println(
    "\{label} | service=\{service} auth=\{auth} severity=\{log.severity} | \{states.join(", ")}",
  )
  { ..ctx, log, }
}

///|
fn main {
  let program = @ottl.compile([
    "set(log.attributes[\"service\"], resource.attributes[\"service.name\"]) where log.attributes[\"service\"] == nil and IsString(resource.attributes[\"service.name\"])",
    "delete_key(log.attributes, \"authorization\")", "set(log.severity_text, \"INFO\") where log.attributes[\"service\"] == \"checkout\"",
  ]).unwrap()
  let input = @ottl.LogContext::new(
    "order",
    severity="DEBUG",
    attrs={ "authorization": Text("synthetic") },
    resource={ "service.name": Text("checkout") },
  )
  println("MoonOTTL | rules: tag, redact, grade")
  let cleaned = preview("normal", program, input)
  ignore(preview("missing", program, { ..input, resource: Map([]), }))
  let existing = @ottl.LogContext::new(
    "order",
    severity="WARN",
    attrs={ "service": Text("billing"), "authorization": Text("synthetic") },
    resource=input.resource,
  )
  ignore(preview("existing", program, existing))
  ignore(preview("replay", program, cleaned))
  guard input.log.attrs.get("authorization") == Some(Text("synthetic")) &&
    input.log.attrs.length() == 1 &&
    input.log.severity == "DEBUG" else {
    abort("input changed")
  }
  println("input unchanged: true")
}
