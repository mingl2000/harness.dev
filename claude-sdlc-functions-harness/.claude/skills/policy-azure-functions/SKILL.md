---
name: policy-azure-functions
description: Platform team guidance for Azure Functions apps (.NET isolated worker, hosting plan, triggers, retries, idempotency, configuration, observability, cold start, limits). Apply when designing, planning or reviewing any Function, trigger, binding or Function App infrastructure.
user-invocable: false
---
Azure Functions platform guidance (owner: Platform team; replace with yours). Check current
limits with the microsoft-learn tools; they change.

1. .NET isolated worker model on a supported .NET version, `FunctionsApplication.CreateBuilder`
   with ASP.NET Core integration for HTTP. No in-process model.
2. Hosting: Flex Consumption unless the spec justifies Premium/Dedicated (VNet needs, always-on,
   long-running). State the expected scale and the maximum instance count.
3. Functions are short and stateless; long work goes to queues or Durable Functions. Respect the
   HTTP response timeout (230 s at the front end) and the plan's execution timeout.
4. Every non-HTTP trigger is idempotent and has a retry policy and poison handling. Timer
   triggers tolerate overlap and missed runs.
5. Configuration through app settings (Key Vault references for secrets); identity-based
   connections (`__fullyQualifiedNamespace`, `__serviceUri`) instead of connection strings.
6. Observability: Application Insights via OpenTelemetry or the worker's App Insights package;
   structured logs with `[LoggerMessage]`; a custom metric or log for each business outcome
   the spec measures; nothing sensitive in telemetry.
7. Dependencies are reused (static/DI HttpClient via IHttpClientFactory), never created per call.
8. Each region in azure-environments.json gets the same app; region-specific behaviour is a concern.
