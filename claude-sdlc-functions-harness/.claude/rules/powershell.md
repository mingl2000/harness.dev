---
paths: ["**/*.ps1", "**/*.psm1", "**/*.psd1"]
---
- Target PowerShell 7.4+ (`#Requires -Version 7.4` in scripts). If a script must also run in
  Windows PowerShell 5.1, say so in its header and add '5.1' to PSUseCompatibleSyntax.
- Start scripts with `[CmdletBinding()]`, `$ErrorActionPreference = 'Stop'` and
  `Set-StrictMode -Version Latest`. Use `param()` blocks with types and validation attributes.
- Approved verbs only (`Get-Verb`), singular nouns, full cmdlet and parameter names: no aliases
  (`ls`, `%`, `?`) in committed code.
- Functions that change state (New/Set/Remove/...) use `[CmdletBinding(SupportsShouldProcess)]`
  and `$PSCmdlet.ShouldProcess`.
- Paths: `Join-Path`, `-LiteralPath`, `$PSScriptRoot`. Never build paths with string concatenation
  or assume `\` or `/`; scripts must run on Windows, Linux and macOS.
- External commands: check `$LASTEXITCODE` after each one (see Invoke-Native in build.ps1).
- Output objects, not formatted text; use Write-Verbose / Write-Information for progress.
  No Write-Host, no `Invoke-Expression`, no plain-text passwords
  (`ConvertTo-SecureString -AsPlainText`).
- Every public function gets comment-based help (.SYNOPSIS, .EXAMPLE) and a Pester test in
  tests/powershell/<Module>.Tests.ps1.
