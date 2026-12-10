---
applyTo: "**/*.cs"
---
- Target .NET 10 / C# latest. Nullable is on: no `!` to silence warnings; fix the null flow or
  throw `ArgumentNullException.ThrowIfNull` at the boundary.
- File-scoped namespaces, one public type per file, file name = type name.
- Prefer records and `init` properties for data, `sealed` for classes not designed for
  inheritance, collection expressions (`[]`) and pattern matching where they read better.
- Async all the way: methods returning Task end in `Async`, take a `CancellationToken` last, and
  never block with `.Result` or `.Wait()`. No `async void` outside event handlers.
- Validate arguments at public entry points (`ArgumentException.ThrowIfNullOrWhiteSpace` etc.).
  Throw specific exceptions; never catch `Exception` just to swallow it.
- No `DateTime.Now`/`UtcNow` in logic: take a `TimeProvider`. No static mutable state.
- Don't suppress analyzer warnings with `#pragma` or `[SuppressMessage]` without a one-line
  justification; prefer fixing the code. Never turn off TreatWarningsAsErrors.
- Use `System.Text.Json`, not Newtonsoft, unless the project already depends on it.
