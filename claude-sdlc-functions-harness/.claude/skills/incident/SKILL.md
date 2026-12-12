---
name: incident
description: Maintain stage - turn a control-band breach, alert, security finding or production incident into a new change (incident intent.md with evidence), a failing test, and a new eval so the same class of failure is caught in CI. Read-only against Azure. Use when monitoring fires or someone reports a production problem.
argument-hint: "<what happened, or the control-bands.json / alert link>"
allowed-tools: PowerShell(./scripts/Get-AppInsightsException.ps1 *), PowerShell(./scripts/Test-ControlBand.ps1 *), PowerShell(Invoke-AzOperationalInsightsQuery *), PowerShell(./sdlc.ps1 new *), mcp__azure
---
Incident: $ARGUMENTS

Everything against Azure is read-only. Never restart, scale, redeploy or change settings in
production: proposals go through a PR (or a pre-approved runbook a human triggers).

1. Tier (from scripts/Test-ControlBand.ps1 or the alert): 1 = log only, stop here with a note;
   2 = diagnose; 3 = diagnose and propose. If unknown, treat it as 2.
2. Diagnose: check the sign-in (/azure-context), then gather evidence with /triage-appinsights
   steps (top exceptions, failing operations, dependencies) and recent deploys
   (`git log --since`, the deploy workflow runs). Do not paste user data or tokens.
3. Open the change: `./sdlc.ps1 new '<incident title>' -Kind incident`, switch to its branch, and
   fill intent.md from `sdlc/templates/incident.md` (problem with metric, rule and tier,
   evidence, outcome, eval to add). `status: proposed`.
4. Add the eval: `evals/cases/E-<next>-<slug>.json` that would have caught it (see /evals).
5. Tier 3 only: continue with /bugfix (failing test first, test lock) up to a proposed plan.md.
   A human approves the plan; the fix ships through review and the pipeline like any change.
6. Summarise for on-call: what breached, likely cause, the change id, the eval added, and who
   must act next.
