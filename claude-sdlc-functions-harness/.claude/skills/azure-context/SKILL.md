---
name: azure-context
description: Check which Azure account and subscription the user is signed in with (Az PowerShell), which environment (DEV/SIT/UAT/PRD) it is, whether it is production, and whether writes are allowed. Use before any Azure work, or when an Azure call fails with an auth error.
allowed-tools: PowerShell(Get-AzContext *), PowerShell(Get-AzContext), PowerShell(Import-Module ./tools/AzHarness/AzHarness.psd1 *), PowerShell(Get-HarnessAzureContext *), PowerShell(Get-HarnessEnvironment *)
---
The user signs in to Azure themselves with `Connect-AzAccount` (corporate login). You only read
the context they left; you never sign in, sign out or request tokens, and you don't switch
subscription in their session (scripts switch per run with Invoke-HarnessInEnvironment).

1. Run:
   ```powershell
   Import-Module ./tools/AzHarness/AzHarness.psd1 -Force; Get-HarnessAzureContext | Format-List
   Get-HarnessEnvironment | Format-Table Name, SubscriptionName, ResourceGroup, Regions, Production, AllowWrite, Configured
   ```
2. If `SignedIn` is False, or a call failed with an authentication error (AADSTS..., "Run
   Connect-AzAccount to login", expired token): stop and tell the user, in one short message:
   "Please run `Connect-AzAccount` in your PowerShell window, and tell me when done." Do not
   retry, do not try another credential, do not use `az login`.
3. If signed in, report account, subscription, the matching environment and the `Reason` line.
   If `IsProduction` is True, say clearly that you will only read from it.
4. Permission errors (AuthorizationFailed, 403) are expected outside the resource groups the user
   is Contributor on: report the scope and suggest which team to ask, don't work around them.
