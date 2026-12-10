---
applyTo: "tests/**"
---
- C#: xUnit v3. Use `TempDb` (tests/TaskApp.Tests/TempDbFixture.cs) for anything that touches
  storage; never write to the real tasks.json. Name tests `Method_does_thing` so failures read as
  sentences. One behaviour per test; `[Theory]` + `[InlineData]` for tables of cases.
- CLI tests call `CliApp.Run` in-process with StringWriters; don't spawn the exe.
- PowerShell: Pester 5 syntax (`Describe`/`It`/`Should -Be`, setup in `BeforeAll`). Use
  `$TestDrive` for files and restore any environment variable you change.
- Don't delete, skip or weaken an existing assertion to make a test pass. If the behaviour really
  changed, say so explicitly in your summary.
