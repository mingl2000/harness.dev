---
paths: ["infra/**", "scripts/*Az*", "scripts/*Bicep*", "scripts/Deploy-*", "tools/AzHarness/**", "src/TaskApp.Functions/**", "azure-guard.json"]
---
- Bicep only (no hand-written ARM JSON). One `main.bicep` per deployable unit, parameters in
  `main.<env>.bicepparam`. `targetScope` explicit. Every param has `@description`; constrain with
  `@allowed`, `@minLength`/`@maxLength`, `@minValue`/`@maxValue`.
- Names follow `<abbr>-<workload>-<env>-<region>[-<nn>]` (storage: no dashes, lower case, max 24).
  Build them from a `suffix` variable; never hard-code a full name. Tag: workload, environment, managedBy.
- Identity and secrets: system-assigned managed identity + RBAC role assignments (`guid()` names,
  scoped to the resource). `allowSharedKeyAccess: false` on storage where the app allows it.
  No secrets in params or outputs; if unavoidable, `@secure()` and a Key Vault reference.
- Security defaults: httpsOnly, minTlsVersion 1.2, ftpsState Disabled, no public blob access.
- Pin API versions explicitly; don't bump them in unrelated changes.
- After editing Bicep: `bicep build` + `bicep lint` (the edit hook runs them), then
  `./scripts/Invoke-BicepWhatIf.ps1 -Environment dev` and show the user the summary, especially any
  Delete or Modify of data-bearing resources (storage, databases, Key Vault).
- Azure PowerShell in scripts: Az modules only (not AzureRM, not the az CLI), `-ErrorAction Stop`,
  `Assert-HarnessAzureContext` first (`-ForWrite` before changes), `SupportsShouldProcess` on
  anything that changes Azure.
