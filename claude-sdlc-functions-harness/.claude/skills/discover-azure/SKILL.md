---
name: discover-azure
description: Map the existing Azure resources of the DEV/SIT/UAT/PRD environments (each a subscription + resource group, resources in several regions) and write docs/azure/environments.md. Read-only. Use before Azure work, when the user asks what is deployed where, or when environments may have drifted.
argument-hint: "[environments, e.g. DEV SIT] [focus, e.g. 'function apps']"
allowed-tools: PowerShell(./scripts/Export-AzureInventory.ps1 *), PowerShell(./scripts/Export-AzureInventory.ps1), PowerShell(Import-Module ./tools/AzHarness/AzHarness.psd1 *), PowerShell(Get-HarnessEnvironment *), PowerShell(Get-HarnessResourceInventory *), PowerShell(Search-AzGraph *), mcp__azure
---
Arguments: $ARGUMENTS (default: every environment in azure-environments.json, drift against DEV).
Everything here is read-only. Resources and permissions belong to other teams; you are mapping
them, not changing them.

1. Check the setup:
   ```powershell
   Import-Module ./tools/AzHarness/AzHarness.psd1 -Force
   Get-HarnessEnvironment | Format-Table Name, SubscriptionName, ResourceGroup, Regions, Production, AllowWrite, Configured
   ```
   If an environment the user wants is not Configured, ask them for its subscription (name and id)
   and resource group, and the naming prefixes if `naming.resourceTypes` still has `<...>`, then
   update azure-environments.json (show the diff). Never guess ids.
2. Check the sign-in with the azure-context skill. Not signed in: ask the user to run
   `Connect-AzAccount` and stop.
3. Run `./scripts/Export-AzureInventory.ps1` (add `-Environment DEV, SIT` to limit). It uses Azure
   Resource Graph, so it reads every environment without switching subscription, and only what
   your RBAC allows. It writes `docs/azure/inventory-<ENV>.json` and `docs/azure/environments.md`.
4. Read `docs/azure/environments.md` and report briefly:
   - per environment: resource counts by region and type;
   - names that don't match the convention (they may be legacy, or the convention in
     azure-environments.json needs another prefix or a patternOverride: propose the edit);
   - drift: resources missing in an environment, extra ones, SKU/kind differences;
   - environments you could not read, and the exact error (usually RBAC: say which team to ask).
5. For a focus (for example "function apps"), go deeper read-only with `Search-AzGraph -Subscription
   <id> -Query "Resources | where resourceGroup =~ '<rg>' and type =~ 'microsoft.web/sites' | project name, location, properties.state, properties.siteConfig"`
   or the azure MCP tools. Never print secrets: skip connection strings, keys and app setting values.
6. Suggest committing docs/azure/ so later sessions (and teammates) start from the map.
