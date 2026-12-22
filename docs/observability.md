# Observability

This document summarizes projections, diagnostics, OTLP export, and telemetry data formats.

The persistent session event log is the runtime source of observability data. Observability must use the injected interfaces and must not introduce unbounded global logs or leak secrets into logs. OTLP export, signals, and derived trace/metric semantics must follow the documented restrictions.
