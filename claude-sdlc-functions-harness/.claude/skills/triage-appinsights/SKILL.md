---
name: triage-appinsights
description: Triage exceptions from Application Insights for an environment - group them, find the failing code path, and propose a fix with a test. Read-only against Azure. Use when the user reports errors, failed requests or alerts.
argument-hint: "[environment: DEV|SIT|UAT|PRD] [hours]"
allowed-tools: PowerShell(./scripts/Get-AppInsightsException.ps1 *), PowerShell(Invoke-AzOperationalInsightsQuery *), mcp__azure
---
Arguments: $ARGUMENTS (default: DEV, last 24 hours). Everything here is read-only; production is
fine to read. Never change Azure resources while triaging.

1. Check the sign-in with the azure-context skill. If not signed in, ask the user to run
   `Connect-AzAccount` and stop.
2. Pull the top exceptions:
   `./scripts/Get-AppInsightsException.ps1 -Environment <ENV> -Hours <hours> -Top 10`
   It finds every Application Insights component in the environment's resource group (all
   regions; add `-Location eastus2` for one) and queries the workspaces behind them, which may be
   in a shared monitoring resource group. `-WorkspaceId <guid>` if the user gives one.
   AuthorizationFailed on a workspace: tell the user which team to ask for Log Analytics Reader. The azure MCP tools (monitor / workspace log
   query) are an alternative for ad-hoc KQL.
3. For the top 3 groups: map the stack frames in `Sample` to files in this repo (src/...). For a
   group worth digging into, query its operation to see the request and dependencies:
   `AppRequests | where OperationId == '<id>'` and `AppDependencies | where OperationId == '<id>'`.
4. Classify each: bug in our code, bad input we should reject with 400, dependency/transient
   failure (retry/timeout), or configuration (missing app setting, RBAC on the managed identity).
5. Report a table: exception, count, first/last seen, likely cause, file:line, proposed fix.
   Do not paste user data or tokens from the samples.
6. For the top code bug, offer /incident: it opens an incident change with this evidence, adds
   an eval, and continues with /bugfix (failing test first, then a plan a human approves).
   Configuration fixes go into infra/ Bicep (then /bicep-whatif). RBAC fixes are a written
   request for the team that owns permissions.
