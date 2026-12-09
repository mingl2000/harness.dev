# SessionStart hook: anything printed to stdout is added to Claude's context.
# Gives Claude a quick picture of the repo state without spending tool calls.
$root = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { '.' }
try { Set-Location $root } catch { exit 0 }

$branch = git branch --show-current 2>$null
if ($LASTEXITCODE -ne 0) { $branch = 'not a git repo' }

Write-Output '## Repo state at session start'
Write-Output "Branch: $branch"
Write-Output 'Uncommitted changes:'
git status --short 2>$null | Select-Object -First 20
Write-Output 'Recent commits:'
git log --oneline -5 2>$null
exit 0
