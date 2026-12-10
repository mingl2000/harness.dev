---
name: azure-context
description: Check which Azure account and subscription the user is signed in with (Az PowerShell), whether it is production, and whether writes are allowed. Use before any Azure work, or when an Azure call fails with an auth error.
allowed-tools: PowerShell(Get-AzContext *), PowerShell(Get-AzContext), PowerShell(Import-Module *), PowerShell(Get-HarnessAzureContext *)
---
The user signs in to Azure themselves with `Connect-AzAccount` (corporate login). You only read
the context they left; you never sign in, sign out, switch subscription or request tokens.

1. Run:
   ```powershell
   Import-Module ./tools/AzHarness/AzHarness.psd1 -Force; Get-HarnessAzureContext | Format-List
   ```
2. If `SignedIn` is False, or a call failed with an authentication error (AADSTS..., "Run
   Connect-AzAccount to login", expired token): stop and tell the user, in one short message:
   "Please run `Connect-AzAccount` in your PowerShell window (then
   `Set-AzContext -Subscription <dev subscription>`), and tell me when done." Do not retry,
   do not try another credential, do not use `az login`.
3. If signed in, report account, subscription name and id, and the `Reason` line. If
   `IsProduction` is True, say clearly that you will only read from it.
4. If the subscription is not the one the task needs, ask the user to switch it themselves.
