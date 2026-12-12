---
name: add-function-endpoint
description: Add an HTTP-triggered Azure Function endpoint to src/TaskApp.Functions with unit tests, following the TasksFunctions pattern. Use when the user asks for a new API endpoint, route or Function.
argument-hint: "<METHOD> <route> - <what it does>"
---
Add the endpoint described in: $ARGUMENTS

1. Read `src/TaskApp.Functions/TasksFunctions.cs` and `tests/TaskApp.Tests/TasksFunctionsTests.cs`;
   they are the pattern. If the request is ambiguous (route, auth level, request/response shape,
   error cases), ask before writing code.
2. Put business rules in TaskApp.Core (pure, tested there). The Function stays a thin adapter:
   parse and validate input, call Core, map results to status codes
   (200/201 with a Location, 400 with ProblemDetails, 404, 415 for non-JSON bodies).
3. Write the failing tests first in `tests/TaskApp.Tests/<Name>FunctionsTests.cs`: happy path,
   each validation failure (and that nothing was written), not-found, and auth-relevant cases.
   Call the method directly with `new DefaultHttpContext().Request`; no Functions host, no Azure.
4. Implement: `[Function("VerbNoun")]`, `[HttpTrigger(AuthorizationLevel.Function, "<verb>", Route = "...")]`.
   Use `AuthorizationLevel.Anonymous` only for health/probe endpoints, and say so.
   `CancellationToken` last on async methods, `[LoggerMessage]` for logs, no secrets in logs.
   New dependencies are registered in Program.cs.
5. If it needs new Azure resources or app settings, update infra/ Bicep (and
   local.settings.sample.json) and run /bicep-whatif DEV; do not deploy. Check docs/azure/ first:
   the resource may already exist, owned by another team; then reference it, don't create it.
   New permissions for the app's identity are a request for the RBAC owners, not Bicep.
6. Run `./build.ps1 check`. If Azure Functions Core Tools are installed, also smoke it:
   `func start --script-root src/TaskApp.Functions` and call the route; report the response.
7. Summarise: route, auth level, files changed, tests added, the commands you ran and their output.
