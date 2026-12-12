# Azure guide: environments, sign-in, discovery, infrastructure

The Azure half of the harness, unchanged from the Claude Code .NET-on-Azure harness it builds on.
The SDLC workflow (intent, spec, plan, gates, review, deploy, maintain) is in [USAGE.md](USAGE.md).

## Describe your environments: `azure-environments.json`

This file is the one place that knows your subscriptions, resource groups and naming. Every
`<...>` value is a placeholder; until you fill an environment in, the harness treats it as
unconfigured (read-only, and the session note tells Claude to ask you).

```jsonc
{
  "workload": "taskapp",
  "naming": {
    "pattern": "{prefix}{region}-{env}",              // your convention
    "patternOverrides": { "storageAccount": "{prefix}{region}{env}" },  // no dashes allowed
    "lowerCase": true
  },
  "resourceTypes": {                                   // prefix per resource type
    "functionApp":   { "type": "Microsoft.Web/sites",            "prefix": "<func-prefix>" },
    "keyVault":      { "type": "Microsoft.KeyVault/vaults",      "prefix": "<kv-prefix>" }
    // ... appServicePlan, appInsights, logAnalytics, storageAccount, serviceBus, sqlServer, cosmosDb, managedIdentity
  },
  "regionCodes": { "eastus2": "eus2", "centralus": "cus" },   // Azure location -> {region}
  "environments": {
    "DEV": { "code": "dev", "subscriptionId": "<DEV subscription id>", "subscriptionName": "<...>",
             "resourceGroup": "<DEV resource group>", "regions": ["eastus2", "centralus"],
             "production": false, "allowWrite": true },
    "SIT": { ..., "allowWrite": true },
    "UAT": { ..., "allowWrite": false },
    "PRD": { ..., "production": true, "allowWrite": false }
  },
  "extraProductionPatterns": []                        // more name wildcards to treat as production
}
```

| Key | Meaning |
| --- | --- |
| `naming.pattern` | Tokens: `{prefix}` (per resource type), `{region}` (from `regionCodes`), `{env}` (the environment `code`), `{workload}`. Used to build names in Bicep and scripts, and to parse names of resources you discover. |
| `resourceTypes.*.prefix` | Your organisation's prefix for that type. Remove types you don't use; add others with their ARM `type`. |
| `regionCodes` | How each Azure location appears in names. Add every region you deploy to. |
| `environments.<ENV>` | Subscription id + name, the resource group, the regions it spans. |
| `production` | Writes are always denied (hook, scripts, and settings). Changes go through `infra-deploy.yml`. |
| `allowWrite` | Whether Claude may *ask* you to change this environment. Default: DEV and SIT yes, UAT no. Never applies to production. |

You can point the harness at a file elsewhere with `$env:HARNESS_AZURE_CONFIG`. Commit the file:
it holds ids and names, no secrets.


## Azure sign-in: how Claude uses your Connect-AzAccount

You sign in; everything else reuses that sign-in:

| Consumer | How it gets your identity |
| --- | --- |
| Claude's PowerShell commands (`Get-Az*`, `Invoke-AzOperationalInsightsQuery`) | Az PowerShell **context autosave** (on by default) shares your `Connect-AzAccount` context with every new `pwsh` process. |
| Hooks and scripts (`tools/AzHarness`) | `Get-AzContext` only. `Assert-HarnessAzureContext` stops with "run Connect-AzAccount" guidance when there is none. |
| Azure MCP server (`.mcp.json`) | `AZURE_TOKEN_CREDENTIALS=AzurePowerShellCredential`: the server asks Az PowerShell for tokens, so it uses the same account. Started with `--read-only`. |
| Azure CLI (`az`) | Separate login, **not** shared. The harness uses Az PowerShell everywhere so you only sign in once. |
| Other environments | Reads use Azure Resource Graph (`Search-AzGraph -Subscription`), so DEV, SIT, UAT and PRD can be read without switching your context. Per-environment scripts switch with `Set-AzContext -Scope Process` and restore it afterwards, so your own window's context never changes. |

What is enforced:

- **No sign-in by Claude.** `Connect-AzAccount`, `Disconnect-AzAccount`, `az login`, `azd auth login`,
  `Get-AzAccessToken`, `az account get-access-token`, `Save/Import/Clear-AzContext` are denied by
  the `Guard-Azure` hook (and by deny rules in `.claude/settings.json`). Claude is told to stop and
  ask you to sign in, which is what you'll see when your token expires:
  *"Please run Connect-AzAccount in your PowerShell window, and tell me when done."*
- **Subscription switches ask you** (`Set-AzContext`, `az account set`).
- **Things other teams own are off limits.** Role assignments and definitions, resource groups,
  policies, locks, subscriptions, management groups, and subscription/management-group/tenant
  deployments (`New-AzRoleAssignment`, `New-AzResourceGroup`, `New-AzDeployment`,
  `az role assignment create`, `az group create`, ...) are denied with "owned by other teams".
  When a change needs one, Claude writes the request for you to send to that team instead (for
  example the `requiredRoleAssignments` output of the Bicep template).
- **Writes are checked against your environments.** Any Azure-changing command (New/Set/Remove/
  Update/Start/Stop/...-Az*, `az ... create/delete/update`, `azd up`, `func azure functionapp
  publish`, `Invoke-AzRestMethod -Method PUT`, `scripts/Deploy-Infra.ps1`, `terraform apply`) is:
  - **denied** if it names production (a PRD subscription, resource group or `*-prd` name), names
    the resource group of a read-only environment (`allowWrite: false`), or your current context
    is production, unconfigured, unknown, or missing;
  - otherwise **asked**: you get a permission prompt naming the environment, even in auto mode.
  - `Deploy-Infra.ps1 -Environment X` is judged by environment X, whatever your context is.
- **Reads and previews pass:** `Get-Az*`, KQL queries, `az ... list/show`, what-if (`-WhatIf`,
  `az deployment ... what-if`, `Invoke-BicepWhatIf.ps1`), including against production.
- **Secrets stay out of context:** `.env`, `local.settings.json`, `*.pfx`, publish profiles and
  `~/.azure` token caches are blocked for reads, edits and shell commands.

Corporate notes: conditional access, MFA and device compliance all happen in your own
`Connect-AzAccount`, so the harness works with them unchanged. If your org uses WAM / broker
sign-in, keep using it; the context is still saved. If your org disables context autosave, run
`Enable-AzContextAutosave -Scope CurrentUser` yourself (Claude can't), or start `claude` from the
same pwsh window you signed in from.


## Explore what is deployed

```
/discover-azure                      # all environments, drift against DEV
/discover-azure SIT PRD function apps
```

Read-only. `./scripts/Export-AzureInventory.ps1` queries Resource Graph for each environment's
resource group, then writes `docs/azure/inventory-<ENV>.json` and `docs/azure/environments.md`:
an environment table, resources per region, names that don't match your convention, and drift
(missing, extra or differently configured resources) compared with DEV. Environments you can't
read are listed under "Not inventoried" with the reason. Commit the files so future sessions
start from them; rerun when things change.

For questions, ask the `azure-explorer` agent (read-only, Sonnet): *"Which regions run the
function app in UAT, and how do its app settings differ from DEV?"* It answers from
`docs/azure/` and live read-only queries, and never changes anything.

## New Azure Function endpoint

Inside a change whose plan.md is approved (or on a `chore/` branch for something trivial):

```
/add-function-endpoint GET /api/tasks/{id} - return one task or 404
```

The skill follows `TasksFunctions` + `TasksFunctionsTests`: tests first (called with a
`DefaultHttpContext`, no host, no Azure), thin adapter over Core, `AuthorizationLevel.Function`,
`[LoggerMessage]` logging, Bicep and `local.settings.sample.json` updated if settings change.

## Infrastructure change

```
Add a Key Vault to infra/modules/regional.bicep that the Function App identity can read.
/bicep-whatif DEV
```

The Bicep is **resource-group scoped**: `infra/main.bicep` reads `azure-environments.json`
(`loadJsonContent`), takes `environment` from `main.<dev|sit|uat|prd>.bicepparam`, and deploys
`modules/regional.bicep` once per region in that environment, building names from your pattern.
It creates no role assignments; instead it outputs `requiredRoleAssignments` (principal, role,
scope) for the team that owns RBAC. Resources owned by other teams are referenced with `existing`.

Claude edits Bicep (lint runs on every edit), then `/bicep-whatif` builds, lints, runs
`./scripts/Invoke-BicepWhatIf.ps1 -Environment DEV` against that environment's subscription and
resource group, saves `artifacts/whatif-DEV.txt`, and summarises creates/modifies/deletes with
data-loss risk. What-if works for every environment, PRD included. Ask the `infra-reviewer` agent
for a second look. To deploy, say so; Claude runs `./scripts/Deploy-Infra.ps1 -Environment DEV`,
you get a permission prompt (settings + hook), and the script shows the what-if and asks for
confirmation again. It refuses production and any environment with `allowWrite: false`, never
creates the resource group, and prints the role assignments to request.

## Production errors

```
/triage-appinsights PRD 24
```

Read-only: finds the environment's Application Insights components (all regions, or one with
`-Location`) and their Log Analytics workspaces, which may live in another team's subscription,
then groups exceptions (`AppExceptions`) via `./scripts/Get-AppInsightsException.ps1`, maps stack
frames to files, classifies
causes, and offers a test-first fix. Uses your sign-in; if your account can't read prod logs,
you'll see an RBAC error, not a workaround. To turn what you find into work, use `/incident`:
it opens an incident change with the evidence and adds an eval (see USAGE.md, Maintain).


## Troubleshooting (Azure)

| Symptom | Fix |
| --- | --- |
| Session note says "Not signed in" though you are | Run `Get-AzContext` in a new pwsh window. If it's empty, context autosave is off: run `Enable-AzContextAutosave -Scope CurrentUser` and sign in again. |
| Azure MCP tools fail with auth errors | Same as above; the server uses Az PowerShell. If your org blocks that, remove `AZURE_TOKEN_CREDENTIALS` from `.mcp.json` to use the default chain (it includes Az PowerShell after Visual Studio, VS Code and az). Restart Claude after signing in. |
| `npx` server won't start on Windows | Check `node -v`. If Claude Code can't spawn `npx`, use `"command": "cmd", "args": ["/c", "npx", "-y", "@azure/mcp@3", ...]`. |
| A legitimate command is blocked by Guard-Azure | Read the reason. Production by name is intended. A false positive (for example a commit message that mentions `Connect-AzAccount`): rephrase it, or adjust the regex in `Guard-Azure.ps1` and add a test. |
| Hook JSON errors | A hook printed to stdout. Use `[Console]::Error.WriteLine`, and `$WarningPreference = 'SilentlyContinue'` when loading Az modules. |
| Hooks don't run on Windows | `pwsh` must be on PATH for the user running Claude Code (`where.exe pwsh`). |
| What-if fails "resource group not found" or "AuthorizationFailed" | Check the environment's `resourceGroup` and `subscriptionId`. The harness never creates resource groups; ask the platform team. |
| Session note says environments have placeholders | Fill in `azure-environments.json`; until then those environments are read-only. |
| `/discover-azure` lists an environment under "Not inventoried" | Usually no read access to that subscription, or `Az.ResourceGraph` missing (`./build.ps1 install-azure`). |
| Deploy fails on a role assignment or policy | Not yours to fix in Bicep: send the owning team the `requiredRoleAssignments` output or the policy error. |
| Stop hook keeps failing | Fix `./build.ps1 check` yourself, or `$env:HARNESS_STOP_GATE = '0'` for the session. |
| `bicep` not found | `winget install Microsoft.Bicep`, then open a new terminal. |

