---
paths: ["tests/**"]
---
- C#: xUnit v3. Use `TempDb` (tests/TaskApp.Tests/TempDbFixture.cs) for anything that touches
  storage; never write to the real tasks.json. Name tests `Method_does_thing` so failures read as
  sentences. One behaviour per test; `[Theory]` + `[InlineData]` for tables of cases.
- CLI tests call `CliApp.Run` in-process with StringWriters; don't spawn the exe.
- PowerShell: Pester 5 syntax (`Describe`/`It`/`Should -Be`, setup in `BeforeAll`). Use
  `$TestDrive` for files and restore any environment variable you change.
- Don't delete, skip or weaken an existing assertion to make a test pass. If the behaviour really
  changed, say so explicitly in your summary.
- Function endpoints: call the method directly with a `DefaultHttpContext().Request` (set Method,
  ContentType, Body, QueryString) and assert on the `IActionResult` type and value. Cover the
  happy path, each 400 case, and that a rejected request writes nothing.
- Azure code: never call real Azure from tests. In Pester, define a stub `Get-AzContext` and
  `Mock` it, or set `$env:HARNESS_AZURE_CONTEXT_JSON` for the hooks. In C#, put Azure SDK clients
  behind an interface or use the SDK's mockable clients.
