<#
.SYNOPSIS
  One entry point for humans, Copilot hooks, Copilot cloud agent, and CI (replaces the Makefile).
.EXAMPLE
  .\make.ps1 check
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet('help', 'install', 'test', 'lint', 'format', 'typecheck', 'check', 'review', 'loop', 'clean')]
    [string]$Target = 'help'
)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

# Override with $env:PY, e.g. $env:PY = '.venv\Scripts\python.exe'
$Py = if ($env:PY) { $env:PY } else { 'python' }

function Invoke-Step {
    param([string[]]$Cmd)
    Write-Host "> $($Cmd -join ' ')" -ForegroundColor DarkGray
    & $Cmd[0] $Cmd[1..($Cmd.Length - 1)]
    if ($LASTEXITCODE -ne 0) { throw "Command failed ($LASTEXITCODE): $($Cmd -join ' ')" }
}

function Invoke-Lint {
    Invoke-Step @($Py, '-m', 'ruff', 'check', '.')
    Invoke-Step @($Py, '-m', 'ruff', 'format', '--check', '.')
}
function Invoke-Typecheck { Invoke-Step @($Py, '-m', 'mypy') }
function Invoke-Test { Invoke-Step @($Py, '-m', 'pytest') }

switch ($Target) {
    'help' {
        @'
Targets:
  install     Install the app plus dev tools
  test        Run the test suite
  lint        Lint without changing files
  format      Auto-fix lint issues and format
  typecheck   Static type check
  check       Everything CI runs (lint + typecheck + test): the "quality gate"
  review      Copilot CLI review of your branch vs main, read-only, written to review.md
  loop        Work through feature_list.json with the Copilot CLI (on a branch)
  clean       Remove caches and build output
'@ | Write-Host
    }
    'install' { Invoke-Step @($Py, '-m', 'pip', 'install', '-e', '.[dev]') }
    'test' { Invoke-Test }
    'lint' { Invoke-Lint }
    'format' {
        Invoke-Step @($Py, '-m', 'ruff', 'check', '--fix', '.')
        Invoke-Step @($Py, '-m', 'ruff', 'format', '.')
    }
    'typecheck' { Invoke-Typecheck }
    'check' { Invoke-Lint; Invoke-Typecheck; Invoke-Test }
    'review' { & (Join-Path $PSScriptRoot 'scripts/copilot_review.ps1') 'origin/main' }
    'loop' { & (Join-Path $PSScriptRoot 'scripts/run_unattended.ps1') -MaxSessions 5 }
    'clean' {
        $paths = @('.pytest_cache', '.ruff_cache', '.mypy_cache', 'build', 'dist', '.coverage') +
            @(Get-ChildItem -Path . , src -Filter *.egg-info -Directory -ErrorAction SilentlyContinue |
                ForEach-Object FullName)
        foreach ($p in $paths) {
            if (Test-Path $p) { Remove-Item -Recurse -Force $p }
        }
    }
}
