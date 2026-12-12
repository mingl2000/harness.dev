---
paths: ["infra/**", "scripts/*Az*", "scripts/*Bicep*", "scripts/Deploy-*", "scripts/Export-*", "tools/AzHarness/**", "src/TaskApp.Functions/**", "azure-environments.json", "docs/azure/**"]
---
- Bicep only (no hand-written ARM JSON). `targetScope = 'resourceGroup'` always: the user is
  Contributor on the environment's resource group and nothing above it. Never add
  Microsoft.Authorization/roleAssignments, resource groups, policy, locks or subscription-scope
  modules; return needed role assignments in a `requiredRoleAssignments` output instead.
- Environments, regions and names come from azure-environments.json via
  `loadJsonContent('../azure-environments.json')`; parameters files only pick the environment.
  Per-region resources go in modules/regional.bicep, looped over the environment's regions.
- Names: `{prefix}{region}-{env}` with `buildName()` (patternOverrides for types that can't have
  dashes). Never hard-code a full name. Every param has `@description`.
- Many resources in the resource group belong to other teams (see docs/azure/environments.md).
  Reference them with `existing`; never redeclare or modify them in our Bicep.
- Identity and secrets: managed identity; `allowSharedKeyAccess: false` on storage where the app
  allows it. No secrets in params or outputs; if unavoidable, `@secure()` and Key Vault references.
- Security defaults: httpsOnly, minTlsVersion 1.2, ftpsState Disabled, no public blob access.
- Pin API versions explicitly; don't bump them in unrelated changes.
- After editing Bicep: `bicep build` + `bicep lint` (the edit hook runs them), then
  `./scripts/Invoke-BicepWhatIf.ps1 -Environment DEV` and show the user the summary, especially any
  Delete or Modify of data-bearing resources or of resources the repo didn't create.
- Azure PowerShell in scripts: Az modules only (not AzureRM, not the az CLI), `-ErrorAction Stop`,
  `Assert-HarnessAzureContext` first, `-Environment <ENV>` parameters resolved with
  Get-HarnessEnvironment, cross-subscription reads with Search-AzGraph -Subscription, and
  `Invoke-HarnessInEnvironment [-ForWrite]` for anything that needs the environment's subscription.
  `SupportsShouldProcess` on anything that changes Azure.
