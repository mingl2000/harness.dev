---
name: bicep-whatif
description: Validate infra/ Bicep and preview its changes in Azure with what-if (read-only), then summarise the risk. Use after any change to infra/, or before anyone deploys. Never deploys.
argument-hint: "[environment: DEV|SIT|UAT|PRD]"
allowed-tools: PowerShell(bicep build *), PowerShell(bicep lint *), PowerShell(./scripts/Invoke-BicepWhatIf.ps1 *)
---
Environment: $ARGUMENTS (DEV if empty). What-if is read-only, so any environment (production included)
is fine to preview. Deploying is a different, explicit step that is never part of this skill.

1. Offline checks: `bicep build infra/main.bicep` and `bicep lint infra/main.bicep`. Fix any
   error or warning first. The template is resource-group scoped and reads environments, regions
   and names from azure-environments.json; it must not contain role assignments, resource groups
   or subscription-scope resources (other teams own those).
2. Check the sign-in with the azure-context skill. If not signed in, stop and ask the user to run
   `Connect-AzAccount`; report the offline results meanwhile.
3. Run `./scripts/Invoke-BicepWhatIf.ps1 -Environment <ENV>`. It runs against that environment's
   subscription and resource group (switching only for the run) and writes
   `artifacts/whatif-<ENV>.txt`.
4. Summarise for the user in a short table: Create / Modify / Delete / NoChange counts, then every
   Delete and every Modify with the changed properties. Call out data-bearing resources
   (storage, databases, Key Vault, Log Analytics) and anything that changes identity, network
   exposure or SKU/cost. Modify/Delete of resources the repo's Bicep did not create usually means
   another team owns them: flag it loudly.
   List the `requiredRoleAssignments` output as a request for the RBAC owners.
5. Suggest the `infra-reviewer` agent for a second look on non-trivial changes.
6. Stop there. If the user wants it deployed to an environment with allowWrite (DEV/SIT by
   default) they will ask; then the command is `./scripts/Deploy-Infra.ps1 -Environment <ENV>`
   (it asks for confirmation). UAT/PRD go through the release pipeline, never from here.
