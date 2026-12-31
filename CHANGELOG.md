# Changelog

## 0.2.0 (unpublished)

- Evaluate structured log bodies, explicit resource and scope paths, dynamic indices, arithmetic, time, byte and collection values. Each run has a private cache.
- Add independent conditions, ordered batch and JSON Lines replay, depth limits and first-difference reports.
- Publish shared model types through the root package. External consumers can use LogContext and inspect reports without internal imports.
- Breaking change. LogRecord.body is Value. Match Text(s) for plain text and use LogContext::new(s) for string inputs.
- Verify 109 deterministic standard functions with official snapshots and 3 more with property checks. See docs/compatibility.md for limitations.

## 0.1.0 (initial source version)

- Compile explicit OTTL log paths, typed scalar comparisons and short-circuit predicates.
- Run ordered updates and deletions on isolated records with optional change traces.
- Cross-check synthetic input against the OpenTelemetry OTTL v1.6.0 Go interpreter.
